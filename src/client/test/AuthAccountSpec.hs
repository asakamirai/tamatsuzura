{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 認証・CSRF・マルチユーザー分離・アカウント管理・公開共有テスト。
module AuthAccountSpec
    ( spec
    ) where

import           Control.Monad                        (foldM)
import qualified Data.Aeson                           as Aeson
import qualified Data.ByteString                      as BS
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.Either                          (fromRight)
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (fromMaybe, isJust, listToMaybe)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Calendar                   (fromGregorian)
import           Data.Time.Clock                      (UTCTime(..), addUTCTime, secondsToDiffTime)
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( ApiClient(..)
    , ApiClientError(..)
    , AppBasePath
    , HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , HttpTransport(..)
    , buildDeleteAccountRequest
    , buildListActiveSessionsRequest
    , buildRevokeOtherSessionsRequest
    , buildRevokeSessionByIdRequest
    , buildGetDocumentShareRequest
    , buildGetPublicSharedDocumentRequest
    , buildUpsertDocumentShareRequest
    , buildDeleteDocumentShareRequest
    , buildUnlockPublicSharedDocumentRequest
    , buildGetStorageUsageRequest
    , buildGetDocumentStorageUsageRequest
    , buildUpdateTrashRetentionRequest
    , csrfHeaderName
    , defaultApiBaseUrl
    , defaultAppBasePath
    , deriveAppBaseFromPathname
    , getDocument
    , isAuthMismatchError
    , mkHttpResponse
    , parseAppBasePath
    , resolveAppBasePath
    , withExpectedUserId
    )
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AsyncData(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , DocumentShareModalState(..)
    , PublicShareViewState(..)
    , ShareAction(..)
    , ShareExpiryPreset(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , InspectorTab(..)
    , MergeSession(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , SettingsTab(..)
    , applyAuthSessionChecked
    , applyAuthSubmitted
    , applyDocumentCreated
    , applyDocumentSaved
    , applyDocumentsResult
    , applyEditorEvent
    , applyHealthResult
    , applySessionExpired
    , computeBrowserTitle
    , computeQuotaPercent
    , computeTrashRemainingDays
    , currentAuthSession
    , currentUserId
    , defaultFilterState
    , statusNoticeMessage
    , draftFromDocument
    , editorDraftFromStored
    , emptyAccountSettingsState
    , emptyAuthFormState
    , formatTagsInput
    , initialClientState
    , initialMergeMetadataChoices
    , isCurrentDocumentDirty
    , shouldGuardUnload
    , parseDisplayNameInput
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , toStoredDraft
    , validateLoginForm
    , validateRegisterForm
    , BulkExportState(..)
    , ActiveBatchJob(..)
    , SyncLockState(..)
    , PublicPasscodeGate(..)
    , PublicSharePhase(..)
    , asyncReadyMaybe
    , hasAsyncLoadedOnce
    , publicShareDocumentMaybe
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    , BulkExportOfflineJob(..)
    , BulkExportOfflineStage(..)
    , mkJsHandle
    , mkReqSeq
    , mkSessionSeq
    , nextReqSeq
    , PreviewDebounceTag
    , ReqSeq
    , SessionSeq(..)
    , SessionsFetchTag
    , DocStorageUsageTag
    , mkCleanActiveEditor
    , PreviewCacheState(..)
    , BridgeSyncState(..)
    , ExtensionRuntimeState(..)
    , VersionInfoAction(..)
    , AccountSettingsAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , PendingEditorBody(..)
    , computeTextStats
    , decodeEditorEventJson
    , decodePendingBodyJson
    , emptyEditorStats
    , encodeEditorCommandJson
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.Ffi
    ( RawFetchResult(..)
    , decodeFetchEnvelope
    , defaultFetchTimeoutMs
    , encodeFetchMetaJson
    , encodeFetchMetaJsonWithOptions
    )
import           TamaTsuzura.Client.FileTransfer
    ( FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , prepareImportedDocumentRequest
    )
import           TamaTsuzura.Client.I18n
    ( AccountStorageUiMessages(..)
    , ShareUiMessages(..)
    , UiMessages(..)
    , formatLoginApiError
    , formatOtherSessionsRevokedNotice
    , formatRegisterApiError
    , formatDocStorageItemBreakdown
    , formatDocStorageSummary
    , formatStorageBytes
    , formatStorageDocsRatio
    , formatTrashRemainingBadge
    , jaMessages
    )
import           TamaTsuzura.Client.I18n.En           (enMessages)
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DocumentCursorPosition(..)
    , LocalCacheUsage(..)
    , NetworkStatus(..)
    , OfflineBodySearchResult(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , cachedAuthEffectiveExpiry
    , decodeCachedAuthProfileJson
    , decodeCachedDocumentMaybeJson
    , decodeCachedDocumentSummaryListJson
    , decodeLocalCacheUsageJson
    , decodeTabSyncEventJson
    , defaultMaxOfflineAuthTtlSeconds
    , encodeTabSyncEventJson
    , filterCachedSummariesByFilter
    , isCachedAuthProfileExpired
    , isLocalDocumentId
    , isMergeableConflict
    , mkLocalDocumentId
    , noopOfflineStore
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.Markdown          (parseMarkdownLocated)
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , RouteParseResult(..)
    , buildShareAbsoluteUrl
    , formatAppRoute
    , parseAppRoute
    )
import           TamaTsuzura.Client.Shortcuts         (ShortcutId(..))
import           TamaTsuzura.Client.View              (displayUserLabel, formatStaticAssetPath, viewClient)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , CreateDocumentRequest(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , HealthStatus(..)
    , UpdateDocumentRequest(..)
    , WorkspaceBootstrapResponse(..)
    , emptyFolderListResponse
    , emptyTagListResponse
    , emptyWorkspaceBootstrapResponse
    , healthOk
    , mkDocumentListResponse
    , mkListCursor
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , DeleteAccountRequest(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , LoginRequest(..)
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UpdateTrashRetentionRequest(..)
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , UserId
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkPassword
    , mkSessionId
    , mkUserId
    )
import           TamaTsuzura.Common.Diff              (UnifiedDiff(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentBody
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSetFromTexts
    , nextRevisionNumber
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , clampNonNegativeInt64
    , mkPositiveInt
    , mkPositiveInt64
    , mkTrashRetentionDays
    , zeroConflictIndex
    , zeroNonNegativeInt
    , zeroNonNegativeInt64
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , SharePasscodeUpdate(..)
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , mkSharePasscode
    , mkShareToken
    )
import           TamaTsuzura.Common.Merge             (ConflictChoice(..))
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation        (AuthValidationError(..), ValidationError(..), maxDocumentBodyBytes)
import           TamaTsuzura.ExtensionApi             (CommandId(..), ExtensionId(..))
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldNotSatisfy
    , shouldReturn
    , shouldSatisfy
    )
import           TestHelpers
    ( encodeStrict
    , mkOfflineTestFilter
    , renderMarkdownView
    , setRegistrationEnabled
    , setWsListRequestSeq
    , ActiveEditor(..)
    , ActiveMenu(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , canEditorUndo
    , conflictMergeMaybe
    , hasPendingBody
    , isActiveBodyDirty
    , isActiveMetaDirty
    , isCommandPaletteOpen
    , isShareModalOpen
    , mapActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , setActiveDraft
    , settingsModalTabMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , LruCache(..)
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , emptyLruCache
    , isMenuOpen
    , lruCacheEmpty
    , lruCacheSingleton
    , lruInsertWithTieBreaker
    , lruMember
    , lruNull
    , lruSize
    , lruTouch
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
    , withDocUpdatedAt
    , expectPureTagSet
    , withDraftBody
    , withDraftTags
    , withFilterStatus
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    , DeviceState(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , authModeUserProfile
    , expectWorkspace
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , withDev
    , withWs
    , workspaceModeMaybe
    , wsField
    )

-- | 認証・CSRF・マルチユーザー分離・アカウント管理・公開共有テスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client M3 authentication UI, CSRF, 401 handling, and multi-user isolation" $ do
        it "validates login/register forms, formats auth errors, and builds user display labels" $ do
            parseDisplayNameInput "   " `shouldBe` Right Nothing
            dn <- expectRight (mkDisplayName "アリス")
            parseDisplayNameInput " アリス " `shouldBe` Right (Just dn)
            parseDisplayNameInput "bad\nname" `shouldBe` Left (AuthValError DisplayNameContainsControlChar)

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

            formatLoginApiError jaMessages (ClientApiError 401 (mkApiError ErrUnauthorized "invalid" Nothing))
                `shouldBe` jaMessages.errInvalidCredentials
            formatRegisterApiError jaMessages (ClientApiError 409 (mkApiError ErrConflict "dup" Nothing))
                `shouldBe` jaMessages.errUsernameAlreadyExists
            formatRegisterApiError jaMessages (ClientApiError 403 (mkApiError ErrForbidden "closed" Nothing))
                `shouldBe` jaMessages.errRegistrationDisabled

            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob" "bob" Nothing
            displayUserLabel aliceSession.user `shouldBe` "アリス"
            displayUserLabel bobSession.user `shouldBe` "@bob"

        it "bootstraps with /api/health and /api/me, handles 401 login gate, register, and CSRF-authenticated workspace" $ do
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            aliceDoc <- mkSampleDocument "doc-alice-1" "アリスのメモ"
            (env, reqRef, _cmdRef, _savedRef, _delRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ req -> case (req.method, req.url) of
                        (MethodGet, "/api/health") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                        (MethodGet, "/api/me") ->
                            pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "Authentication required" Nothing))))
                        (MethodPost, "/api/auth/register") ->
                            pure (Right (mkHttpResponse 201 (encodeStrict aliceSession)))
                        (MethodGet, url) | "/api/workspace/bootstrap" `Txt.isPrefixOf` url ->
                            pure $ Right $ mkHttpResponse 200 $ encodeStrict $ emptyWorkspaceBootstrapResponse
                                { documents = Just (mkDocumentListResponse [toDocumentSummary aliceDoc] 1)
                                , tags      = Just emptyTagListResponse
                                , folders   = Just emptyFolderListResponse
                                }
                        (MethodGet, "/api/documents") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary aliceDoc] 1))))
                        (MethodGet, "/api/tags") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        (MethodPost, "/api/documents") ->
                            pure (Right (mkHttpResponse 201 (encodeStrict aliceDoc)))
                        _ ->
                            pure (Right (mkHttpResponse 200 (encodeStrict aliceDoc)))
                    )
                    (pure (Right []))
                    (pure FilePickCancelled)

            -- M73 Phase 1: Initialize skips /api/health on the critical path and fetches only /api/me;
            -- upon 401 unauthenticated transition it lazily fetches /api/health to populate registrationEnabled.
            (sBoot, bootActs) <- runUpdateStep env (LifecycleAct Initialize) (initialClientState bundledExtensions)
            sBoot.session `shouldBe` SessionBooting
            bootReqs <- readIORef reqRef
            map (\ r -> (r.method, r.url)) bootReqs
                `shouldBe` [(MethodGet, "/api/me")]

            -- Receiving 401 from /api/me transitions cleanly to login screen without error banner
            -- and lazily calls /api/health once so registrationEnabled is synchronized.
            (sAfterBoot, _) <- runActionQueue env bootActs sBoot
            afterBootReqs <- readIORef reqRef
            map (\ r -> (r.method, r.url)) afterBootReqs
                `shouldBe` [(MethodGet, "/api/me"), (MethodGet, "/api/health")]
            case sAfterBoot.session of
                SessionUnauthenticated form _ _ -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.formError `shouldBe` Nothing
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)
            sAfterBoot.device.lastError `shouldBe` Nothing
            sAfterBoot.device.connectionStatus `shouldBe` ConnOnline

            -- Switch to register tab, fill valid fields, submit -> authenticated & workspace loaded
            writeIORef reqRef []
            (sReg1, _) <- runUpdateStep env (AuthAct (SwitchAuthMode AuthModeRegister)) sAfterBoot
            (sReg2, _) <- runUpdateStep env (AuthAct (UpdateAuthUsername "Alice")) sReg1
            (sReg3, _) <- runUpdateStep env (AuthAct (UpdateAuthDisplayName "アリス")) sReg2
            (sReg4, _) <- runUpdateStep env (AuthAct (UpdateAuthPassword "alice-secret-123")) sReg3
            (sReg5, _) <- runUpdateStep env (AuthAct (UpdateAuthPasswordConfirm "alice-secret-123")) sReg4
            (sSubmitting, submitActs) <- runUpdateStep env (AuthAct SubmitAuthForm) sReg5
            (sAuthed, _) <- runActionQueue env submitActs sSubmitting
            wsAuthed <- expectWorkspace sAuthed
            currentAuthSession sAuthed `shouldBe` Just aliceSession
            statusNoticeMessage sAuthed `shouldBe` Just jaMessages.noticeRegistered
            wsAuthed.list.totalDocuments `shouldBe` 1

            -- Creating a document attaches session's X-CSRF-Token header
            writeIORef reqRef []
            (sCreating, createActs) <- runUpdateStep env (DocumentsAct RequestCreateDocument) sAuthed
            createReqs <- readIORef reqRef
            case createReqs of
                [postReq] -> do
                    postReq.method `shouldBe` MethodPost
                    postReq.url `shouldBe` "/api/documents"
                    lookup csrfHeaderName postReq.headers `shouldBe` Just (toText aliceSession.csrfToken)
                other -> expectationFailure ("Expected single POST /api/documents, got: " <> show other)
            (sCreated, _) <- runActionQueue env createActs sCreating
            selectedDocumentMaybe sCreated `shouldBe` Just aliceDoc

        it "expires session to login screen on 401 while preserving IndexedDB drafts and protecting active login input" $ do
            doc <- mkSampleDocument "doc-401" "作業中メモ"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let localSd :: StoredDraft
                localSd = toStoredDraft uid doc (withDraftBody (DocumentBody "未保存の重要本文") (draftFromDocument doc)) sampleLaterUtcTime

                dirtyState :: ClientState
                dirtyState = withEditorDocAndDraft doc (editorDraftFromStored localSd)
                    (withWs (\ ws -> ws
                        { list   = ws.list
                            { documentSummaries = [toDocumentSummary doc]
                            , totalDocuments    = 1
                            }
                        , editor = ws.editor { mobilePane = PaneEditor }
                        , drafts = ws.drafts { storedDrafts = Map.singleton doc.id localSd }
                        }) authBase)
            (env, _reqRef, cmdRef, _savedRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "Session expired" Nothing)))))
                    (pure (Right [localSd]))
                    (pure FilePickCancelled)

            -- Saving triggers 401 -> clears workspace, resets CodeMirror, shows session expired error, keeps IndexedDB draft
            (sSaving, saveActs) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) dirtyState
            (sExpired, _) <- runActionQueue env saveActs sSaving
            case sExpired.session of
                SessionUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected SessionUnauthenticated after 401, got: " <> show other)
            sExpired.device.lastError `shouldBe` Just jaMessages.errSessionExpired
            wsField (.list.documentSummaries) sExpired `shouldBe` Nothing
            selectedDocumentMaybe sExpired `shouldBe` Nothing
            wsField (.drafts.storedDrafts) sExpired `shouldBe` Nothing
            wsField (.editor.mobilePane) sExpired `shouldBe` Nothing
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- Late 401 response from previous session must not wipe user's active login form input
            (sTyping, _) <- runUpdateStep env (AuthAct (UpdateAuthUsername "alice")) sExpired
            (sAfterLate401, _) <- runUpdateStep env
                (DocumentsAct (TagsLoaded authBase.device.authSessionSeq StatusActive (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))))
                sTyping
            case sAfterLate401.session of
                SessionUnauthenticated form _ _ -> form.usernameInput `shouldBe` "alice"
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
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    )
                    (pure (Right [sdAlice, sdBob, sdLegacy]))
                    (pure FilePickCancelled)

            -- Dirty doc triggers NavLogout guard before sending POST /api/auth/logout
            let aliceDirty :: ClientState
                aliceDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docAlice (editorDraftFromStored sdAlice)
                        (withWs (\ ws -> ws { drafts = ws.drafts { storedDrafts = Map.singleton docAlice.id sdAlice } }) (mkAuthenticatedStateFor aliceSession))
            (sLogoutGuard, actsGuard) <- runUpdateStep env (AuthAct RequestLogout) aliceDirty
            pendingNavigationMaybe sLogoutGuard `shouldBe` Just NavLogout
            actsGuard `shouldBe` []
            readIORef reqRef >>= (`shouldBe` [])

            -- Confirming discard deletes Alice's discarded draft, calls POST /api/auth/logout with CSRF, and resets editor
            (sLoggingOut, logoutActs) <- runUpdateStep env (DocumentsAct ConfirmDiscardNavigation) sLogoutGuard
            readIORef deletedIdsRef >>= (`shouldBe` [docAlice.id])
            logoutReqs <- readIORef reqRef
            case logoutReqs of
                [logoutReq] -> do
                    logoutReq.method `shouldBe` MethodPost
                    logoutReq.url `shouldBe` "/api/auth/logout"
                    lookup csrfHeaderName logoutReq.headers `shouldBe` Just (toText aliceSession.csrfToken)
                other -> expectationFailure ("Expected POST /api/auth/logout, got: " <> show other)
            (sLoggedOut, _) <- runActionQueue env logoutActs sLoggingOut
            case sLoggedOut.session of
                SessionUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected SessionUnauthenticated after logout, got: " <> show other)
            statusNoticeMessage sLoggedOut `shouldBe` Just jaMessages.noticeLoggedOut
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- When Bob logs in, DraftsLoaded filters strictly by Bob's userId (Alice's newer draft and legacy Nothing ownerId are hidden)
            let bobState :: ClientState
                bobState = mkAuthenticatedStateFor bobSession
            (sBobDrafts, bobActs) <- runUpdateStep env
                (OfflineSyncAct (DraftsLoaded bobState.device.authSessionSeq (Right [sdAlice, sdBob, sdLegacy])))
                bobState
            wsBobDrafts <- expectWorkspace sBobDrafts
            Map.keys wsBobDrafts.drafts.storedDrafts `shouldBe` [docBob.id]
            wsBobDrafts.editor.autoOpeningDraftId `shouldBe` Just docBob.id
            (sBobRestored, _) <- runActionQueue env bobActs sBobDrafts
            selectedDocumentMaybe sBobRestored `shouldBe` Just docBob
            (activeDraftOrEmpty sBobRestored).body `shouldBe` DocumentBody "ボブ未保存"

        it "handles login 401 failure, ignores RefreshAll/duplicate submit while submitting, and handles logout 401/network errors" $ do
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/auth/login") ->
                    pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "Invalid credentials" Nothing))))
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
            (sSubmitting, submitActs) <- runUpdateStep env (AuthAct SubmitAuthForm) loginFormState
            writeIORef reqRef []
            (sDupSubmit, dupActs) <- runUpdateStep env (AuthAct SubmitAuthForm) sSubmitting
            dupActs `shouldBe` []
            sDupSubmit `shouldBe` sSubmitting
            (sDuringRefresh, refActs) <- runUpdateStep env (AuthAct RefreshAll) sSubmitting
            refActs `shouldBe` []
            sDuringRefresh `shouldBe` sSubmitting
            readIORef reqRef >>= (`shouldBe` [])

            -- Receiving 401 login failure clears isSubmitting and shows invalid credentials error
            (sLoginFailed, _) <- runActionQueue env submitActs sSubmitting
            case sLoginFailed.session of
                SessionUnauthenticated form _ _ -> do
                    form.isSubmitting `shouldBe` False
                    form.formError `shouldBe` Just jaMessages.errInvalidCredentials
                other -> expectationFailure ("Expected SessionUnauthenticated with error, got: " <> show other)

            -- Logout network failure keeps user authenticated and resets isLoggingOut
            authBase <- mkAuthenticatedState
            (sLogoutStart, logoutNetActs) <- runUpdateStep env (AuthAct RequestLogout) authBase
            wsLogoutStart <- expectWorkspace sLogoutStart
            wsLogoutStart.ui.isLoggingOut `shouldBe` True
            -- RefreshAll while logging out is ignored
            writeIORef reqRef []
            (sRefreshWhileLogout, _) <- runUpdateStep env (AuthAct RefreshAll) sLogoutStart
            sRefreshWhileLogout `shouldBe` sLogoutStart
            readIORef reqRef >>= (`shouldBe` [])
            (sLogoutNetErr, _) <- runActionQueue env logoutNetActs sLogoutStart
            wsLogoutNetErr <- expectWorkspace sLogoutNetErr
            wsLogoutNetErr.ui.isLoggingOut `shouldBe` False
            currentAuthSession sLogoutNetErr `shouldSatisfy` (/= Nothing)
            sLogoutNetErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errNetworkPrefix)

            -- Logout returning 401 (already expired server-side) still transitions cleanly to unauthenticated
            writeIORef cmdRef []
            (sLogout401, _) <- runUpdateStep env
                (AuthAct (LoggedOut authBase.device.authSessionSeq (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing)))))
                sLogoutStart
            case sLogout401.session of
                SessionUnauthenticated{} -> pure ()
                other -> expectationFailure ("Expected SessionUnauthenticated on logout 401, got: " <> show other)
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
            logoutDoc <- mkSampleDocument "doc-logout-modal" "ログアウト確認"
            let logoutModalState :: ClientState
                logoutModalState = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDoc logoutDoc
                        (withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavLogout) } }) authStateSample)

                authedHtml :: Text
                authedHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () logoutModalState (viewClient jaMessages logoutModalState)))

            checkingHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authCheckingMessage
            checkingHtml `shouldSatisfy` Txt.isInfixOf "tt-app-booting"
            checkingHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionLogout)

            loginHtml `shouldSatisfy` Txt.isInfixOf jaMessages.authLoginHeading
            loginHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-app-booting")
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

            -- M89: In-app brand icons on header, login/register card, and public share header (root & subdirectory AppBasePath)
            loginHtml `shouldSatisfy` Txt.isInfixOf "src=\"/icons/icon-64.png\""
            loginHtml `shouldSatisfy` Txt.isInfixOf "tt-header-brand-icon"
            loginHtml `shouldSatisfy` Txt.isInfixOf "src=\"/icons/icon-192.png\""
            loginHtml `shouldSatisfy` Txt.isInfixOf "tt-auth-brand-icon"
            loginHtml `shouldSatisfy` Txt.isInfixOf "alt=\"\""
            authedHtml `shouldSatisfy` Txt.isInfixOf "src=\"/icons/icon-64.png\""
            authedHtml `shouldSatisfy` Txt.isInfixOf "tt-header-brand-icon"

            let subBase :: AppBasePath
                subBase = fromMaybe defaultAppBasePath (parseAppBasePath "/editor")

                subBaseState :: ClientState
                subBaseState = checkingState
                    { device = checkingState.device
                        { routing = checkingState.device.routing { appBasePath = subBase }
                        }
                    }

                subLoginState :: ClientState
                subLoginState = resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    Nothing
                    Nothing
                    subBaseState

                subLoginHtml :: Text
                subLoginHtml = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () subLoginState (viewClient jaMessages subLoginState)))

            formatStaticAssetPath defaultAppBasePath "/icons/icon-64.png" `shouldBe` "/icons/icon-64.png"
            formatStaticAssetPath defaultAppBasePath "icons/icon-64.png" `shouldBe` "/icons/icon-64.png"
            formatStaticAssetPath defaultAppBasePath "//evil.example/x.png" `shouldBe` "/evil.example/x.png"
            formatStaticAssetPath defaultAppBasePath "///icons/icon-64.png" `shouldBe` "/icons/icon-64.png"
            formatStaticAssetPath defaultAppBasePath "" `shouldBe` "/"
            formatStaticAssetPath subBase "/icons/icon-64.png" `shouldBe` "/editor/icons/icon-64.png"
            formatStaticAssetPath subBase "icons/icon-192.png" `shouldBe` "/editor/icons/icon-192.png"
            formatStaticAssetPath subBase "//icons/icon-64.png" `shouldBe` "/editor/icons/icon-64.png"
            formatStaticAssetPath subBase "" `shouldBe` "/editor/"
            subLoginHtml `shouldSatisfy` Txt.isInfixOf "src=\"/editor/icons/icon-64.png\""
            subLoginHtml `shouldSatisfy` Txt.isInfixOf "src=\"/editor/icons/icon-192.png\""

        it "handles pure auth state transitions (applyAuthSessionChecked, applyAuthSubmitted, applySessionExpired, currentUserId)" $ do
            session <- mkSampleAuthSession "user-pure" "pureuser" Nothing
            let s0 :: ClientState
                s0 = initialClientState bundledExtensions

                sAuthed :: ClientState
                sAuthed = applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right session) s0

                sExpired :: ClientState
                sExpired = applySessionExpired jaMessages sAuthed

                sSubmitted :: ClientState
                sSubmitted = applyAuthSubmitted jaMessages sExpired.device.authSessionSeq AuthModeLogin (Right session) sExpired
            currentUserId s0 `shouldBe` Nothing
            currentUserId sAuthed `shouldBe` Just session.user.id
            currentUserId sExpired `shouldBe` Nothing
            sExpired.device.lastError `shouldBe` Just jaMessages.errSessionExpired
            currentUserId sSubmitted `shouldBe` Just session.user.id
            statusNoticeMessage sSubmitted `shouldBe` Just jaMessages.noticeLoggedIn


    describe "M13 closed registration health sync" $ do
        it "forces AuthModeLogin, blocks SwitchAuthMode AuthModeRegister, and hides register tab when registration_enabled is false" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            let baseState :: ClientState
                baseState = (initialClientState bundledExtensions)
                    { session = SessionUnauthenticated (emptyAuthFormState { mode = AuthModeRegister }) Nothing False
                    }

                closedHealth :: HealthStatus
                closedHealth = HealthStatus
                    { status              = "ok"
                    , registrationEnabled = False
                    }
            (sClosed, _) <- runUpdateStep env (AuthAct (HealthChecked (Right closedHealth))) baseState
            sClosed.device.registrationEnabled `shouldBe` False
            case sClosed.session of
                SessionUnauthenticated f _ _ -> f.mode `shouldBe` AuthModeLogin
                other                        -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            (sStillLogin, _) <- runUpdateStep env (AuthAct (SwitchAuthMode AuthModeRegister)) sClosed
            case sStillLogin.session of
                SessionUnauthenticated f _ _ -> f.mode `shouldBe` AuthModeLogin
                other                        -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            let htmlClosed :: Text
                htmlClosed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sStillLogin (viewClient jaMessages sStillLogin)))
            htmlClosed `shouldSatisfy` (not . Txt.isInfixOf "role=\"tablist\"")

            let htmlOpen :: Text
                htmlOpen = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () baseState (viewClient jaMessages baseState)))
            htmlOpen `shouldSatisfy` Txt.isInfixOf "role=\"tablist\""

            -- HealthChecked (Left ...) preserves registrationEnabled (both True and False)
            (sErrFromTrue, _) <- runUpdateStep env (AuthAct (HealthChecked (Left (ClientNetworkError "offline")))) baseState
            sErrFromTrue.device.registrationEnabled `shouldBe` True
            (sErrFromFalse, _) <- runUpdateStep env (AuthAct (HealthChecked (Left (ClientNetworkError "offline")))) sStillLogin
            sErrFromFalse.device.registrationEnabled `shouldBe` False

            -- registrationEnabled = False survives AuthSessionChecked (Left 401) and LoggedOut
            let unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (mkApiError ErrUnauthorized "unauth" Nothing)
            (sAfter401, _) <- runUpdateStep env (AuthAct (AuthSessionChecked sStillLogin.device.authSessionSeq (Left unauthErr))) sStillLogin
            sAfter401.device.registrationEnabled `shouldBe` False
            (sAfterLogout, _) <- runUpdateStep env (AuthAct (LoggedOut sStillLogin.device.authSessionSeq (Right ()))) sStillLogin
            sAfterLogout.device.registrationEnabled `shouldBe` False

            -- HealthChecked (Right healthOk) re-enables register tab
            (sReopened, _) <- runUpdateStep env (AuthAct (HealthChecked (Right healthOk))) sAfterLogout
            sReopened.device.registrationEnabled `shouldBe` True
            (sCanSwitchReg, _) <- runUpdateStep env (AuthAct (SwitchAuthMode AuthModeRegister)) sReopened
            case sCanSwitchReg.session of
                SessionUnauthenticated f _ _ -> f.mode `shouldBe` AuthModeRegister
                other                        -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)


    describe "M13 account settings modal (profile, password, revoke-all)" $ do
        it "updates display name, handles password change (including wrong current_password without logout), and revokes all sessions" $ do
            authBase <- mkAuthenticatedState
            rotatedSession <- mkSampleAuthSession "user-alice" "alice" (Just "新アリス")
            newCsrf <- expectRight (mkCsrfToken "99DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuZZ")
            let rotatedWithNewCsrf :: AuthSessionResponse
                rotatedWithNewCsrf = rotatedSession { csrfToken = newCsrf }
            (env, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodPut, "/api/me/profile") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict rotatedSession.user)))
                    (MethodPut, "/api/me/password") ->
                        case req.body of
                            Just b | BS.isInfixOf "wrong-cur" b ->
                                pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "bad current" (Just "current_password")))))
                            _ ->
                                pure (Right (mkHttpResponse 200 (encodeStrict rotatedWithNewCsrf)))
                    (MethodPost, "/api/auth/sessions/revoke-all") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (RevokeSessionsResponse (clampNonNegativeInt 2)))))
                    _ -> pure (Left ("unexpected: " <> req.url))

            -- 1. Open modal and verify HTML renders account settings tab inside unified Settings modal
            (sOpen, _) <- runUpdateStep env (AccountSettingsAct ToggleAccountSettings) authBase
            wsOpen <- expectWorkspace sOpen
            settingsModalTabMaybe sOpen `shouldBe` Just SettingsTabAccount
            wsOpen.account.accountSettings.accountDisplayNameInput `shouldBe` "アリス"
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOpen (viewClient jaMessages sOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-account-modal"

            -- 2. Update display name
            (sProf, _) <- runActionQueue env [AccountSettingsAct (InputAccountDisplayName "新アリス"), AccountSettingsAct SubmitAccountProfile] sOpen
            fmap (fmap toText . (.user.displayName)) (currentAuthSession sProf) `shouldBe` Just (Just "新アリス")
            statusNoticeMessage sProf `shouldBe` Just jaMessages.noticeProfileUpdated

            -- 3. Wrong current password returns 401 field="current_password" and does NOT log out
            (sBadPw, _) <- runActionQueue env
                [ AccountSettingsAct (InputCurrentPassword "wrong-cur")
                , AccountSettingsAct (InputNewPassword "new-secret-pass-1")
                , AccountSettingsAct (InputNewPasswordConfirm "new-secret-pass-1")
                , AccountSettingsAct SubmitChangePassword
                ]
                sProf
            wsBadPw <- expectWorkspace sBadPw
            currentAuthSession sBadPw `shouldSatisfy` isJust
            wsBadPw.account.accountSettings.panelError `shouldBe` Just jaMessages.errCurrentPasswordIncorrect

            -- 4. Valid password change updates csrfToken and clears password inputs
            (sGoodPw, _) <- runActionQueue env
                [ AccountSettingsAct (InputCurrentPassword "correct-cur")
                , AccountSettingsAct (InputNewPassword "new-secret-pass-1")
                , AccountSettingsAct (InputNewPasswordConfirm "new-secret-pass-1")
                , AccountSettingsAct SubmitChangePassword
                ]
                sBadPw
            wsGoodPw <- expectWorkspace sGoodPw
            fmap (.csrfToken) (currentAuthSession sGoodPw) `shouldBe` Just newCsrf
            wsGoodPw.account.accountSettings.currentPasswordInput `shouldBe` ""
            wsGoodPw.account.accountSettings.newPasswordInput `shouldBe` ""
            statusNoticeMessage sGoodPw `shouldBe` Just jaMessages.noticePasswordChanged

            -- 5. ConfirmRevokeAllSessions logs out to SessionUnauthenticated
            (sRevoked, _) <- runActionQueue env [AccountSettingsAct RequestRevokeAllSessions, AccountSettingsAct ConfirmRevokeAllSessions] sGoodPw
            case sRevoked.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)
            statusNoticeMessage sRevoked `shouldBe` Just jaMessages.noticeAllSessionsRevoked

        it "redacts AccountSettingsState passwords, validates client inputs, blocks close while busy, logs out on true 401, and disables button in ModeOffline" $ do
            authBase <- mkAuthenticatedState
            qMaxDocs2000 <- expectRight (mkPositiveInt 2000)
            qMaxStorage100M <- expectRight (mkPositiveInt64 104857600)
            qMaxRevs1000 <- expectRight (mkPositiveInt 1000)
            let mockStorage200 :: StorageUsageResponse
                mockStorage200 = StorageUsageResponse
                    { activeDocuments             = zeroNonNegativeInt
                    , trashedDocuments            = zeroNonNegativeInt
                    , maxDocumentsPerUser         = qMaxDocs2000
                    , activeBytes                 = zeroNonNegativeInt64
                    , trashedBytes                = zeroNonNegativeInt64
                    , preferencesBytes            = zeroNonNegativeInt64
                    , totalBytes                  = zeroNonNegativeInt64
                    , maxTotalStorageBytesPerUser = qMaxStorage100M
                    , maxRevisionsPerDocument     = qMaxRevs1000
                    , trashRetentionDays          = Nothing
                    }
            (env, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/me/storage-usage") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict mockStorage200)))
                    (MethodGet, "/api/auth/sessions") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (ActiveSessionListResponse []))))
                    _ ->
                        pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "session expired" Nothing))))

            -- Show redacts password inputs
            (sTyped, _) <- runActionQueue env
                [ AccountSettingsAct ToggleAccountSettings
                , AccountSettingsAct (InputCurrentPassword "super-secret-cur")
                , AccountSettingsAct (InputNewPassword "super-secret-new")
                , AccountSettingsAct (InputNewPasswordConfirm "different-new")
                ]
                authBase
            wsTyped <- expectWorkspace sTyped
            let shownAcc :: Text
                shownAcc = Txt.pack (show wsTyped.account.accountSettings)
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "super-secret-cur")
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "super-secret-new")
            shownAcc `shouldSatisfy` (not . Txt.isInfixOf "different-new")

            -- Client-side validation: password mismatch, short password, control-char display name
            (sMismatch, _) <- runUpdateStep env (AccountSettingsAct SubmitChangePassword) sTyped
            wsMismatch <- expectWorkspace sMismatch
            wsMismatch.account.accountSettings.panelError `shouldBe` Just jaMessages.valPasswordMismatch

            (sShortPw, _) <- runActionQueue env [AccountSettingsAct (InputNewPassword "short77"), AccountSettingsAct (InputNewPasswordConfirm "short77"), AccountSettingsAct SubmitChangePassword] sTyped
            wsShortPw <- expectWorkspace sShortPw
            wsShortPw.account.accountSettings.panelError `shouldSatisfy` isJust

            (sBadDisp, _) <- runActionQueue env [AccountSettingsAct (InputAccountDisplayName "bad\nname"), AccountSettingsAct SubmitAccountProfile] sTyped
            wsBadDisp <- expectWorkspace sBadDisp
            wsBadDisp.account.accountSettings.panelError `shouldSatisfy` isJust

            -- Closing modal clears passwords, but closing while busy is blocked
            let sBusy :: ClientState
                sBusy = withWs (\ ws -> ws { account = ws.account { accountSettings = ws.account.accountSettings { isSavingProfile = True } } }) sTyped
            (sStillOpen, _) <- runUpdateStep env (AccountSettingsAct ToggleAccountSettings) sBusy
            settingsModalTabMaybe sStillOpen `shouldBe` Just SettingsTabAccount

            (sClosed, _) <- runUpdateStep env (AccountSettingsAct ToggleAccountSettings) sTyped
            wsClosed <- expectWorkspace sClosed
            settingsModalTabMaybe sClosed `shouldBe` Nothing
            wsClosed.account.accountSettings.currentPasswordInput `shouldBe` ""

            -- True session-expired 401 (field = Nothing) on PUT /api/me/password logs out
            (sExpired, _) <- runActionQueue env
                [ AccountSettingsAct ToggleAccountSettings
                , AccountSettingsAct (InputCurrentPassword "valid-cur")
                , AccountSettingsAct (InputNewPassword "valid-new-123")
                , AccountSettingsAct (InputNewPasswordConfirm "valid-new-123")
                , AccountSettingsAct SubmitChangePassword
                ]
                authBase
            case sExpired.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on session-expired 401, got: " <> show other)

            -- M71 Phase 2: ModeOffline renders clickable tt-user-pill-btn so users can open Account Settings in read-only mode
            let offlineAuthSt :: ClientState
                offlineAuthSt = modifyWorkspaceMode (ModeOffline . authModeUserProfile) authBase
                offlineHtml :: Text
                offlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () offlineAuthSt (viewClient jaMessages offlineAuthSt)))
            offlineHtml `shouldSatisfy` Txt.isInfixOf "tt-user-pill"
            offlineHtml `shouldSatisfy` Txt.isInfixOf "tt-user-pill-btn"

        it "supports M14 Phase 1: bodyDirty debounce flush, incremental dirty flags, and debounced ModeSplit preview" $ do
            -- 1. EditorBridge decodes bodyDirty and pending body payloads with docId/syncVersion
            let dirtyJson :: Text
                dirtyJson = "{\"type\":\"bodyDirty\",\"stats\":{\"lineCount\":2,\"charCount\":9,\"cursorLine\":2,\"cursorCol\":4},\"docId\":\"doc-m14-p1\",\"syncVersion\":1}"
            decodeEditorEventJson dirtyJson
                `shouldBe` Right (EvtBodyDirty (EditorStats 2 9 2 4 0 0 9 0 1) (Just "doc-m14-p1") (Just 1))
            decodePendingBodyJson "" `shouldBe` Nothing
            decodePendingBodyJson "{\"body\":\"最新の本文\",\"stats\":{\"lineCount\":1,\"charCount\":5,\"cursorLine\":1,\"cursorCol\":6},\"docId\":\"doc-m14-p1\",\"syncVersion\":1}"
                `shouldBe` Just (PendingEditorBody "最新の本文" (EditorStats 1 5 1 6 0 0 5 0 1) (Just "doc-m14-p1") (Just 1))

            -- 2. EvtBodyDirty marks document dirty immediately and flushes pending body before SaveCurrentDocument
            doc <- mkSampleDocument "doc-m14-p1" "M14P1"
            authBase <- mkAuthenticatedState
            guardLogRef <- newIORef ([] :: [Bool])
            savedBodyRef <- newIORef ("" :: Text)
            let sOpen :: ClientState
                sOpen = applyDocumentCreated jaMessages (Right doc) authBase
            pendingRef <- newIORef (Just (PendingEditorBody "デバウンス中の本文" (EditorStats 1 9 1 10 0 0 9 0 1) (Just (toText doc.id)) (Just sOpen.device.editorSyncVersion)))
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
                staleDocEvt = applyEditorEvent (EvtBodyChanged "別文書" emptyEditorStats (Just "other-doc") (Just sOpen.device.editorSyncVersion)) sOpen
                staleVerEvt :: ClientState
                staleVerEvt = applyEditorEvent (EvtBodyChanged "旧バージョン" emptyEditorStats (Just (toText doc.id)) (Just (sOpen.device.editorSyncVersion + 99))) sOpen
            (activeDraftOrEmpty staleDocEvt).body `shouldBe` doc.body
            (activeDraftOrEmpty staleVerEvt).body `shouldBe` doc.body

            -- Trashed document ignores EvtBodyDirty
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
                sTrashed :: ClientState
                sTrashed = applyDocumentCreated jaMessages (Right trashedDoc) authBase
            hasPendingBody (applyEditorEvent (EvtBodyDirty emptyEditorStats Nothing Nothing) sTrashed) `shouldBe` False

            -- First keystroke emits lightweight EvtBodyDirty -> dirty & beforeunload guard immediately True
            (sDirty, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyDirty (EditorStats 1 9 1 10 0 0 9 0 1) (Just (toText doc.id)) (Just sOpen.device.editorSyncVersion)))) sOpen
            hasPendingBody sDirty `shouldBe` True
            isCurrentDocumentDirty sDirty `shouldBe` True
            sDirty.device.bridgeSync.lastBeforeUnloadGuard `shouldBe` True
            readIORef guardLogRef `shouldReturn` [True]

            -- Clicking Save while body sync is still debounced pulls latest body before PUT
            (sSaved, _) <- runActionQueue env [DocumentsAct SaveCurrentDocument] sDirty
            readIORef savedBodyRef `shouldReturn` "デバウンス中の本文"
            hasPendingBody sSaved `shouldBe` False
            isCurrentDocumentDirty sSaved `shouldBe` False
            sSaved.device.bridgeSync.lastBeforeUnloadGuard `shouldBe` False

            -- Saving while a new debounced edit is pending preserves hasPendingEditorBody
            let sInFlightWithPending :: ClientState
                sInFlightWithPending = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    (withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc (activeDraftOrEmpty sSaved)) } }) sSaved)
                sSavedKeepPending :: ClientState
                sSavedKeepPending = applyDocumentSaved jaMessages doc.id (Right (withDocBody (DocumentBody "デバウンス中の本文") doc)) sInFlightWithPending
            hasPendingBody sSavedKeepPending `shouldBe` True
            isCurrentDocumentDirty sSavedKeepPending `shouldBe` True

            -- PendingBodySynced Nothing clears hasPendingEditorBody and proceeds with next action
            (sPendingNothing, _) <- runUpdateStep env (PendingBodySynced (DocumentsAct (SetEditorViewMode ModePreview)) Nothing) sDirty
            wsPendingNothing <- expectWorkspace sPendingNothing
            hasPendingBody sPendingNothing `shouldBe` False
            wsPendingNothing.editor.editorViewMode `shouldBe` ModePreview

            -- 3. Incremental dirty flags track metadata separately from body
            (sTitleChanged, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle "別タイトル")) sSaved
            isActiveMetaDirty sTitleChanged `shouldBe` True
            isActiveBodyDirty sTitleChanged `shouldBe` False
            isCurrentDocumentDirty sTitleChanged `shouldBe` True
            (sTitleReverted, _) <- runUpdateStep env (DocumentsAct (UpdateDraftTitle (toText doc.title))) sTitleChanged
            isActiveMetaDirty sTitleReverted `shouldBe` False
            isCurrentDocumentDirty sTitleReverted `shouldBe` False

            -- 4. ModeSplit debounces Markdown preview re-parsing via FlushSplitPreview sequence numbers
            (sSplit, _) <- runUpdateStep env (DocumentsAct (SetEditorViewMode ModeSplit)) sTitleReverted
            wsSplit <- expectWorkspace sSplit
            wsSplit.editor.previewCache.hasCachedPreview `shouldBe` True
            wsSplit.editor.previewCache.cachedPreviewSource `shouldBe` "デバウンス中の本文"
            (sTyped1, emitted1) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyChanged "# 1回目" (EditorStats 1 5 1 6 0 0 5 0 1) Nothing Nothing))) sSplit
            wsTyped1 <- expectWorkspace sTyped1
            -- Preview cache is NOT synchronously re-parsed in ModeSplit, and View renders cached AST
            wsTyped1.editor.previewCache.cachedPreviewSource `shouldBe` "デバウンス中の本文"
            let splitHtmlBeforeFlush :: Text
                splitHtmlBeforeFlush = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () sTyped1 (viewClient jaMessages sTyped1)))
            splitHtmlBeforeFlush `shouldSatisfy` Txt.isInfixOf "デバウンス中の本文"
            splitHtmlBeforeFlush `shouldSatisfy` (not . Txt.isInfixOf "<h1>1回目</h1>")

            let seq1 :: ReqSeq PreviewDebounceTag
                seq1 = wsTyped1.editor.previewCache.previewDebounceSeq
            emitted1 `shouldSatisfy` elem (EditorAct (FlushSplitPreview seq1))

            (sTyped2, emitted2) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyChanged "# 2回目" (EditorStats 1 5 1 6 0 0 5 0 1) Nothing Nothing))) sTyped1
            wsTyped2 <- expectWorkspace sTyped2
            let seq2 :: ReqSeq PreviewDebounceTag
                seq2 = wsTyped2.editor.previewCache.previewDebounceSeq
            seq2 `shouldBe` nextReqSeq seq1
            emitted2 `shouldSatisfy` elem (EditorAct (FlushSplitPreview seq2))

            -- Stale FlushSplitPreview is ignored
            (sAfterStaleFlush, _) <- runUpdateStep env (EditorAct (FlushSplitPreview seq1)) sTyped2
            wsAfterStaleFlush <- expectWorkspace sAfterStaleFlush
            wsAfterStaleFlush.editor.previewCache.cachedPreviewSource `shouldBe` "デバウンス中の本文"

            -- Latest FlushSplitPreview updates cachedPreviewSource & cachedPreviewBlocks
            (sAfterLatestFlush, _) <- runUpdateStep env (EditorAct (FlushSplitPreview seq2)) sAfterStaleFlush
            wsAfterLatestFlush <- expectWorkspace sAfterLatestFlush
            wsAfterLatestFlush.editor.previewCache.cachedPreviewSource `shouldBe` "# 2回目"
            wsAfterLatestFlush.editor.previewCache.cachedPreviewBlocks `shouldBe` parseMarkdownLocated "# 2回目"

        it "supports M14 Phase 2: fetch envelope without double-JSON, timeout meta, on-demand cached_docs, and LRU eviction" $ do
            -- 1. Ffi fetch meta + lightweight envelope (no double-JSON escaping of large bodies)
            let metaJson :: Text
                metaJson = encodeFetchMetaJson "PUT" [("Content-Type", "application/json")] defaultFetchTimeoutMs
            metaJson `shouldSatisfy` Txt.isInfixOf "\"method\":\"PUT\""
            metaJson `shouldSatisfy` Txt.isInfixOf ("\"timeoutMs\":" <> Txt.pack (show defaultFetchTimeoutMs))
            metaJson `shouldSatisfy` (not . Txt.isInfixOf "\"body\"")
            decodeFetchEnvelope "OK\n200\n{\"line1\":\"a\\nb\"}\nsecond"
                `shouldBe` RawFetchOk 200 Nothing Nothing (TxtEnc.encodeUtf8 "{\"line1\":\"a\\nb\"}\nsecond")
            decodeFetchEnvelope "OK\n204\n" `shouldBe` RawFetchOk 204 Nothing Nothing ""
            decodeFetchEnvelope "OK\n200\n\nbody" `shouldBe` RawFetchOk 200 Nothing Nothing "\nbody"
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
                -- Access order: c1 at tick 1, c2 at tick 2, then re-touch c1 -> inserting c3 with limit 2 evicts c2
                cLru1 = lruInsertWithTieBreaker (const False) (\ did item -> (item.cachedAt, did)) c1.document.id c1 (emptyLruCache 2)
                cLru2 = lruInsertWithTieBreaker (const False) (\ did item -> (item.cachedAt, did)) c2.document.id c2 cLru1
                cLru2t = lruTouch c1.document.id cLru2
                cLru3 = lruInsertWithTieBreaker (const False) (\ did item -> (item.cachedAt, did)) c3.document.id c3 cLru2t
                -- Protect all existing keys: no eviction occurs even if over limit
                cLruProtected = lruInsertWithTieBreaker (`Set.member` Set.fromList [doc1.id, doc2.id]) (\ did item -> (item.cachedAt, did)) c3.document.id c3 (cLru2 { capacity = 1 })
                -- maxEntries <= 0 clamps to 1
                cLruClamped = lruInsertWithTieBreaker (const False) (\ did item -> (item.cachedAt, did)) c3.document.id c3 (cLru2 { capacity = 0 })
            Map.keysSet cLru3.entries `shouldBe` Set.fromList [doc1.id, doc3.id]
            Map.keysSet cLru3.accessOrder `shouldBe` Set.fromList [doc1.id, doc3.id]
            Map.keysSet cLruProtected.entries `shouldBe` Set.fromList [doc1.id, doc2.id, doc3.id]
            Map.keysSet cLruClamped.entries `shouldBe` Set.singleton doc3.id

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
            map (.id) (filterCachedSummariesByFilter uid (mkOfflineTestFilter StatusActive "LRU" Nothing FolderFilterAll SortUpdatedDesc) [cs1, toCachedDocumentSummary c2, CachedDocumentSummary bobUid (toDocumentSummary doc3) t3])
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
                        { listCachedDocumentSummaries = \ _ -> pure (Right [toCachedDocumentSummary cAuth1])
                        , listCachedDocuments = \ _ -> pure (Right [cAuth1, CachedDocument authUid (withDocDeletedAt (Just sampleUtcTime) doc2) t2])
                        , getCachedDocument = \ _ did -> do
                            modifyIORef' fetchedIdsRef (\ xs -> xs <> [did])
                            pure (Right (if did == doc1.id then Just cAuth1 else Nothing))
                        }
                    }
                sOffline :: ClientState
                sOffline = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (withWs (\ ws -> ws { cache = ws.cache { isServingOfflineCache = True } }) authBase)
            (sLoadedSum, _) <- runActionQueue env
                [OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Right [toCachedDocumentSummary cAuth1]) (Right []) (Right []))]
                sOffline
            wsLoadedSum <- expectWorkspace sLoadedSum
            Map.size wsLoadedSum.cache.cachedDocSummaries `shouldBe` 1
            lruSize wsLoadedSum.cache.cachedDocLru `shouldBe` 0
            map (.id) wsLoadedSum.list.documentSummaries `shouldBe` [doc1.id]

            -- Opening document offline fetches full body on demand via getCachedDocument
            (sOpened, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument doc1.id)] sLoadedSum
            wsOpened <- expectWorkspace sOpened
            readIORef fetchedIdsRef `shouldReturn` [doc1.id]
            fmap (.body) (selectedDocumentMaybe sOpened) `shouldBe` Just (DocumentBody "オンデマンド取得本文")
            lruMember doc1.id wsOpened.cache.cachedDocLru `shouldBe` True

            -- CachedDocumentLoaded guards: wrong owner, stale openingDocumentId, stale authSessionSeq, missing item
            (sWrongOwner, _) <- runUpdateStep env
                (OfflineSyncAct (CachedDocumentLoaded authBase.device.authSessionSeq doc1.id False Nothing (Right (Just cBob1))))
                (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc1.id } }) sLoadedSum)
            selectedDocumentMaybe sWrongOwner `shouldBe` Nothing
            sWrongOwner.device.lastError `shouldBe` Just jaMessages.errNotFoundMessage

            (sStaleOpen, _) <- runUpdateStep env
                (OfflineSyncAct (CachedDocumentLoaded authBase.device.authSessionSeq doc1.id False Nothing (Right (Just cAuth1))))
                (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc2.id } }) sLoadedSum)
            selectedDocumentMaybe sStaleOpen `shouldBe` Nothing

            (sStaleSeq, _) <- runUpdateStep env
                (OfflineSyncAct (CachedDocumentLoaded (mkSessionSeq (authBase.device.authSessionSeq.unWrap + 99)) doc1.id False Nothing (Right (Just cAuth1))))
                (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc1.id } }) sLoadedSum)
            selectedDocumentMaybe sStaleSeq `shouldBe` Nothing

            (sDbErr, _) <- runUpdateStep env
                (OfflineSyncAct (CachedDocumentLoaded authBase.device.authSessionSeq doc1.id False Nothing (Left "disk io error")))
                (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc1.id } }) sLoadedSum)
            sDbErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "disk io error")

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
                [ OfflineSyncAct (DraftsLoaded authBase.device.authSessionSeq (Right [storedDraft]))
                , OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Right [toCachedDocumentSummary cAuth1]) (Right []) (Right []))
                ]
                sOffline
            selectedDocId sDraftFirst `shouldBe` Just doc1.id
            (activeDraftOrEmpty sDraftFirst).body `shouldBe` DocumentBody "未保存ドラフト内容"

            -- Offline RequestBulkExport loads active docs on demand and propagates IndexedDB errors
            (sBulkOk, _) <- runActionQueue env [BackupZipAct RequestBulkExport] sLoadedSum
            sBulkOk.device.lastError `shouldBe` Nothing
            bulkExports <- readIORef exportsRef
            length bulkExports `shouldBe` 1

            let envBulkFail :: ClientEnv
                envBulkFail = env
                    { offlineStore = env.offlineStore { listCachedDocumentSummaries = \ _ -> pure (Left "idb unavailable") }
                    }
            (sBulkErr, _) <- runActionQueue envBulkFail [BackupZipAct RequestBulkExport] sLoadedSum
            sBulkErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "idb unavailable")

            -- Online GET network error falls back on-demand to IndexedDB when summary is known
            writeIORef fetchedIdsRef []
            let sOnlineWithSummary :: ClientState
                sOnlineWithSummary = withDev (\ d -> d { networkStatus = NetworkOnline })
                    (withWs (\ ws -> ws { cache = ws.cache { isServingOfflineCache = False } }) sLoadedSum)
            (sFallback, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument doc1.id)] sOnlineWithSummary
            readIORef fetchedIdsRef `shouldReturn` [doc1.id]
            fmap (.body) (selectedDocumentMaybe sFallback) `shouldBe` Just (DocumentBody "オンデマンド取得本文")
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
                [OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Right manySummaries) (Right []) (Right []))]
                sOffline
            sManyFinal <- foldM (\ acc d -> fst <$> runActionQueue envMany [DocumentsAct (RequestOpenDocument d.id)] acc) sManyInit manyDocs
            wsManyFinal <- expectWorkspace sManyFinal
            Map.size wsManyFinal.cache.cachedDocSummaries `shouldBe` 10
            lruSize wsManyFinal.cache.cachedDocLru `shouldSatisfy` (<= 8)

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
                    , isPinned      = Nothing
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            getCalledRef <- newIORef False
            (envOnline, _, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, _) -> do
                    writeIORef getCalledRef True
                    pure (Right (mkHttpResponse 200 (encodeStrict (withDocBody (DocumentBody "サーバ旧版") doc))))
                _ -> pure (Right (mkHttpResponse 200 "{}"))
            let sWithPending :: ClientState
                sWithPending = withDev (\ d -> d { networkStatus = NetworkOnline })
                    (withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton doc.id pending } }) authBase)
            (sOpenedPending, _) <- runActionQueue envOnline [DocumentsAct (RequestOpenDocument doc.id)] sWithPending
            readIORef getCalledRef `shouldReturn` False
            fmap (.body) (selectedDocumentMaybe sOpenedPending) `shouldBe` Just (DocumentBody "未同期ローカル最新版")

            -- Even if an in-flight GET response arrives while pendingSaves exists, DocumentLoaded protects local unsynced body
            (sDocLoadedWithPending, _) <- runUpdateStep envOnline
                (DocumentsAct (DocumentLoaded authBase.device.authSessionSeq doc.id (Right (withDocBody (DocumentBody "サーバ旧版") doc))))
                (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc.id } }) sWithPending)
            fmap (.body) (selectedDocumentMaybe sDocLoadedWithPending) `shouldBe` Just (DocumentBody "未同期ローカル最新版")

            -- 3. Startup race barrier: OfflineSummariesLoaded waits for DraftsLoaded during bootstrap so local-create drafts are not orphaned
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 1)
            let localDoc :: Document
                localDoc = Document
                    { summary = DocumentSummary
                        { id        = localId
                        , title     = doc.title
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "オフライン作成本文"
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
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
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
                promotedDoc = withDocumentSummary (\ sm -> sm { id = doc.id, lifecycle = sm.lifecycle }) localDoc
            (envPromoBase, _, cmdRefPromo) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents") -> pure (Right (mkHttpResponse 201 (encodeStrict promotedDoc)))
                (MethodGet, url)
                    | url == "/api/documents/" <> toText doc.id ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (withDocBody (DocumentBody "サーバ確定最新版") promotedDoc))))
                    | otherwise ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
            let envPromo :: ClientEnv
                envPromo = envPromoBase
                    { offlineStore = envPromoBase.offlineStore
                        { getCachedDocument = \ _ did -> pure (Right (if did == localId then Just (CachedDocument uid localDoc sampleUtcTime) else Nothing))
                        }
                    }
                sBooting :: ClientState
                sBooting = withWs (\ ws -> ws
                    { drafts = ws.drafts { draftsLoading = True }
                    , cache  = ws.cache { offlineStoreLoading = True }
                    }) authBase
            -- OfflineSummariesLoaded arrives first: must NOT start POST sync before DraftsLoaded arrives
            -- (even if HealthChecked arrives in between!)
            (sMid0, midActs) <- runUpdateStep envPromo
                (OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Right [toCachedDocumentSummary (CachedDocument uid localDoc sampleUtcTime)]) (Right [localPending]) (Right [])))
                sBooting
            wsMid0 <- expectWorkspace sMid0
            wsMid0.cache.offlineStoreLoading `shouldBe` False
            wsMid0.sync.syncingDocId `shouldBe` Nothing
            midActs `shouldBe` []
            (sMid, healthActs) <- runUpdateStep envPromo (AuthAct (HealthChecked (Right healthOk))) sMid0
            wsMid <- expectWorkspace sMid
            wsMid.sync.syncingDocId `shouldBe` Nothing
            healthActs `shouldBe` []

            -- Once DraftsLoaded arrives, draft is restored and ID promotion sends CmdRenameDocumentId preserving Undo history
            (sPromoted, _) <- runActionQueue envPromo [OfflineSyncAct (DraftsLoaded authBase.device.authSessionSeq (Right [localDraft]))] sMid
            selectedDocId sPromoted `shouldBe` Just doc.id
            (activeDraftOrEmpty sPromoted).body `shouldBe` DocumentBody "オフライン作成後の追記ドラフト"
            promoCmds <- readIORef cmdRefPromo
            promoCmds `shouldSatisfy` elem (CmdRenameDocumentId (toText localId) (toText doc.id))

            -- Post-promotion EvtBodyChanged with new docId and current editorSyncVersion passes matchesEditorOrigin
            (sEditedAfterPromo, _) <- runUpdateStep envPromo
                (EditorAct (EditorEventReceived (EvtBodyChanged "昇格後の追加入力" emptyEditorStats (Just (toText doc.id)) (Just sPromoted.device.editorSyncVersion))))
                sPromoted
            (activeDraftOrEmpty sEditedAfterPromo).body `shouldBe` DocumentBody "昇格後の追加入力"

            -- Reverse startup order (DraftsLoaded before OfflineSummariesLoaded) and error non-deadlock
            (sRev1, revActs1) <- runUpdateStep envPromo (OfflineSyncAct (DraftsLoaded authBase.device.authSessionSeq (Right [localDraft]))) sBooting
            wsRev1 <- expectWorkspace sRev1
            wsRev1.drafts.draftsLoading `shouldBe` False
            revActs1 `shouldBe` []
            (sRev2, _) <- runActionQueue envPromo
                [OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Left "idb err") (Right []) (Right []))]
                sRev1
            wsRev2 <- expectWorkspace sRev2
            wsRev2.cache.offlineStoreLoading `shouldBe` False

            -- After pendingSaves clears, online RequestOpenDocument fetches fresh server version normally
            (sReopened, _) <- runActionQueue envPromo [DocumentsAct (RequestOpenDocument doc.id)] (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) sPromoted)
            fmap (.body) (selectedDocumentMaybe sReopened) `shouldBe` Just (DocumentBody "サーバ確定最新版")

            -- Manual SaveCurrentDocument on local-created doc sends CmdRenameDocumentId
            writeIORef cmdRefPromo []
            let sLocalSelected :: ClientState
                sLocalSelected = withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton localId localPending } })
                    (applyDocumentCreated jaMessages (Right localDoc) authBase)
            (sManualPromoted, _) <- runActionQueue envPromo [DocumentsAct SaveCurrentDocument] sLocalSelected
            selectedDocId sManualPromoted `shouldBe` Just doc.id
            manualCmds <- readIORef cmdRefPromo
            manualCmds `shouldSatisfy` elem (CmdRenameDocumentId (toText localId) (toText doc.id))

            -- applyPendingSaveToDocument preserves cached revision while overriding body
            let cachedOlder :: CachedDocument
                cachedOlder = CachedDocument uid (withDocBody (DocumentBody "キャッシュ旧版") doc) sampleUtcTime
                sWithCacheAndPending :: ClientState
                sWithCacheAndPending = withWs (\ ws -> ws { cache = ws.cache { cachedDocLru = lruCacheSingleton doc.id cachedOlder } }) sWithPending
            (sMergedOpen, _) <- runActionQueue envOnline [DocumentsAct (RequestOpenDocument doc.id)] sWithCacheAndPending
            fmap (.body) (selectedDocumentMaybe sMergedOpen) `shouldBe` Just (DocumentBody "未同期ローカル最新版")
            fmap (.revision) (selectedDocumentMaybe sMergedOpen) `shouldBe` Just doc.revision

            -- 4. Offline save unifies in-memory pendingSaves.queuedAt with getCurrentUtcTime (sampleLaterUtcTime)
            writeIORef cmdRef []
            let sCleanOffline :: ClientState
                sCleanOffline = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            (sQueued, _) <- runActionQueue envOnline
                [ EditorAct (EditorEventReceived (EvtBodyChanged "オフライン保存で時刻統一" emptyEditorStats Nothing Nothing))
                , DocumentsAct SaveCurrentDocument
                ]
                sCleanOffline
            wsQueued <- expectWorkspace sQueued
            fmap (.queuedAt) (Map.lookup doc.id wsQueued.sync.pendingSaves) `shouldBe` Just sampleLaterUtcTime

            -- PendingSavePersisted reports write error and ignores stale authSessionSeq
            (sPersistErr, _) <- runUpdateStep envOnline
                (OfflineSyncAct (PendingSavePersisted authBase.device.authSessionSeq doc.id sampleLaterUtcTime (Left "quota exceeded") (Right ())))
                sQueued
            sPersistErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "quota exceeded")
            (sPersistStale, _) <- runUpdateStep envOnline
                (OfflineSyncAct (PendingSavePersisted (mkSessionSeq (authBase.device.authSessionSeq.unWrap + 99)) doc.id sampleUtcTime (Left "ignored") (Right ())))
                sQueued
            sPersistStale.device.lastError `shouldBe` Nothing

        it "supports M15 Phase 2: IndexedDB failure beforeunload protection, putCachedDocument error handling, and ModeOffline modal/UI safety" $ do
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
                        opened = withDev (\ d -> d { networkStatus = NetworkOffline }) (applyDocumentCreated jaMessages (Right doc) authBase)
                    in  applyEditorEvent (EvtBodyChanged "重要データ" emptyEditorStats Nothing Nothing) opened

            -- Step 1: SaveCurrentDocument increments pendingOfflineWrites so beforeunload guard stays True before IndexedDB finishes
            (sSavingIdb, actsIdb) <- runUpdateStep envFail (DocumentsAct SaveCurrentDocument) sEditedOffline
            wsSavingIdb <- expectWorkspace sSavingIdb
            wsSavingIdb.sync.pendingOfflineWrites `shouldBe` 1
            shouldGuardUnload sSavingIdb `shouldBe` True
            sSavingIdb.device.bridgeSync.lastBeforeUnloadGuard `shouldBe` True
            readIORef guardLogRef `shouldReturn` [True]

            -- Step 2: QuotaExceededError rolls back selectedDocument & pendingSaves, keeps dirty even after subsequent editor event, and preserves beforeunload guard
            (sAfterFail, _) <- runActionQueue envFail actsIdb sSavingIdb
            wsAfterFail <- expectWorkspace sAfterFail
            wsAfterFail.sync.pendingOfflineWrites `shouldBe` 0
            Set.member doc.id wsAfterFail.sync.failedOfflineWriteDocIds `shouldBe` True
            fmap (.body) (selectedDocumentMaybe sAfterFail) `shouldBe` Just doc.body
            isCurrentDocumentDirty sAfterFail `shouldBe` True
            shouldGuardUnload sAfterFail `shouldBe` True
            Map.member doc.id wsAfterFail.sync.pendingSaves `shouldBe` False
            sAfterFail.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "QuotaExceededError")
            (sStillDirtyAfterEvt, _) <- runUpdateStep envFail
                (EditorAct (EditorEventReceived (EvtBodyChanged "重要データ" emptyEditorStats Nothing Nothing)))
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
            (sRecoveredOk, _) <- runActionQueue envOk [DocumentsAct SaveCurrentDocument] sStillDirtyAfterEvt
            wsRecoveredOk <- expectWorkspace sRecoveredOk
            Set.member doc.id wsRecoveredOk.sync.failedOfflineWriteDocIds `shouldBe` False
            shouldGuardUnload sRecoveredOk `shouldBe` False
            readIORef guardLogRef `shouldReturn` [True, False]

            -- Step 4: putCachedDocument failure is surfaced via CachedDocWriteChecked (and ignores stale authSessionSeq)
            (sCacheErr, _) <- runUpdateStep envFail (OfflineSyncAct (CachedDocWriteChecked authBase.device.authSessionSeq (Left "cache quota"))) authBase
            sCacheErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "cache quota")
            (sCacheStale, _) <- runUpdateStep envFail (OfflineSyncAct (CachedDocWriteChecked (mkSessionSeq (authBase.device.authSessionSeq.unWrap + 99)) (Left "ignored"))) authBase
            sCacheStale.device.lastError `shouldBe` Nothing

            -- 2. ModeOffline blocks opening online-only modals, never sticks Confirm*, and still allows discarding local- docs
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 7)
            let offlineAuth :: ClientState
                offlineAuth = modifyWorkspaceMode (ModeOffline . authModeUserProfile) (applyDocumentCreated jaMessages (Right doc) authBase)
            (sNoPermModal, _) <- runUpdateStep envFail (DocumentsAct (RequestPermanentDelete doc.id)) offlineAuth
            confirmPermanentDeleteMaybe sNoPermModal `shouldBe` Nothing
            (sNoRevModal, _) <- runUpdateStep envFail (RevisionDiffAct (RequestRestoreRevision (nextRevisionNumber doc.revision))) offlineAuth
            confirmRestoreRevMaybe sNoRevModal `shouldBe` Nothing

            -- Local-created doc discard remains permitted in ModeOffline
            (sLocalPermModal, _) <- runUpdateStep envFail (DocumentsAct (RequestPermanentDelete localId)) offlineAuth
            confirmPermanentDeleteMaybe sLocalPermModal `shouldBe` Just localId
            (sLocalDiscarded, _) <- runUpdateStep envFail (DocumentsAct (ConfirmPermanentDelete localId)) sLocalPermModal
            confirmPermanentDeleteMaybe sLocalDiscarded `shouldBe` Nothing

            -- Even if confirm modal was already open before session degraded, confirming closes modal cleanly without sticking
            let stuckPerm :: ClientState
                stuckPerm = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPermanentDelete doc.id) } }) offlineAuth
                stuckRev :: ClientState
                stuckRev = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgRestoreRevision doc.revision) } }) offlineAuth
            (sUnstuckPerm, _) <- runUpdateStep envFail (DocumentsAct (ConfirmPermanentDelete doc.id)) stuckPerm
            confirmPermanentDeleteMaybe sUnstuckPerm `shouldBe` Nothing
            (sUnstuckRev, _) <- runUpdateStep envFail (RevisionDiffAct (ConfirmRestoreRevision doc.revision)) stuckRev
            confirmRestoreRevMaybe sUnstuckRev `shouldBe` Nothing

            -- View disables online-only history & move-to-trash buttons for server docs in ModeOffline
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
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = doc.id
                        , revision         = doc.revision
                        , parentRevisionId = Nothing
                        , title            = doc.title
                        , format           = FormatMarkdown
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = doc.body
                    , diff = UnifiedDiff ""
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
                    , isPinned      = Nothing
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Just (BaseMetadataSnapshot (Just folderBase) tagsBase Nothing)
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                serverChangedMeta :: Document
                serverChangedMeta = withDocumentSummary
                    (\ sm -> sm
                        { title     = titleServer
                        , format    = FormatPlainText
                        , folder    = Just folderServer
                        , tags      = tagsServer
                        , lifecycle = DocActive False
                        , revision  = nextRevisionNumber doc.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "サーバ本文") doc)
                autoChoices :: Map.Map MetadataField MetadataChoice
                autoChoices = initialMergeMetadataChoices baseDetail localUnchangedMeta serverChangedMeta
            Map.lookup MetaFieldTitle autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldFormat autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldFolder autoChoices `shouldBe` Just MetaChooseTheirs
            Map.lookup MetaFieldTags autoChoices `shouldBe` Just MetaChooseTheirs

            -- 2. DocumentInTrash 409 is classified as ConflictInTrash (non-mergeable) with dedicated guidance
            let trash409Resp :: HttpResponse
                trash409Resp = mkHttpResponse 409 $ LazyBS.toStrict $ Aeson.encode $
                    mkApiError ErrConflict "Document is in trash and must be restored before editing" (Just "deleted_at")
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
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (mkDocumentListResponse [toDocumentSummary doc] 1)))))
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
                dirtyDocState = mapActiveEditor
                    (\ ed -> ed
                        { draft     = withDraftBody (DocumentBody "ゴミ箱衝突編集") (draftFromDocument doc)
                        , bodyDirty = True
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            (sTrashConflict, _) <- runActionQueue env [DocumentsAct SaveCurrentDocument] dirtyDocState
            wsTrashConflict <- expectWorkspace sTrashConflict
            case Map.lookup doc.id wsTrashConflict.sync.syncConflicts of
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
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                withLocalPending :: ClientState
                withLocalPending = withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton localId localPending } }) authBase

            -- When another tab holds the sync lock, no POST is sent
            writeIORef lockAllowedRef False
            writeIORef reqLogRef []
            (sLockDenied, _) <- runActionQueue env [OfflineSyncAct TriggerSyncQueue] withLocalPending
            wsLockDenied <- expectWorkspace sLockDenied
            isSyncLockHeld wsLockDenied.sync.syncLockState `shouldBe` False
            readIORef reqLogRef `shouldReturn` []

            -- When lock is granted, POST includes Idempotency-Key == localId and broadcasts TabDocSaved
            writeIORef lockAllowedRef True
            writeIORef reqLogRef []
            writeIORef broadcastLogRef []
            (sSynced, _) <- runActionQueue env [OfflineSyncAct TriggerSyncQueue] withLocalPending
            wsSynced <- expectWorkspace sSynced
            Map.null wsSynced.sync.pendingSaves `shouldBe` True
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
                dirtyOtherTab = withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton doc.id localUnchangedMeta } }) dirtyDocState
            (sDirtyNotified, _) <- runUpdateStep env (OfflineSyncAct (TabEventReceived (TabDocSaved uid Nothing doc.id (nextRevisionNumber doc.revision)))) dirtyOtherTab
            wsDirtyNotified <- expectWorkspace sDirtyNotified
            statusNoticeMessage sDirtyNotified `shouldBe` Just jaMessages.noticeOtherTabUpdated
            (activeDraftOrEmpty sDirtyNotified).body `shouldBe` DocumentBody "ゴミ箱衝突編集"
            Map.member doc.id wsDirtyNotified.sync.pendingSaves `shouldBe` False

            let cleanOtherTab :: ClientState
                cleanOtherTab = applyDocumentCreated jaMessages (Right doc) authBase
            (sCleanReloaded, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocSaved uid Nothing doc.id (nextRevisionNumber doc.revision)))] cleanOtherTab
            fmap (.title) (selectedDocumentMaybe sCleanReloaded) `shouldBe` Just titleServer

            -- 5. Multiple HTTP 404 orphaned drafts are rescued independently, and 404 conflict disables ApplyConflictLocalCopy
            orphanId1 <- expectRight (mkDocumentId "orphan-404-1")
            orphanId2 <- expectRight (mkDocumentId "orphan-404-2")
            let sd1 = StoredDraft orphanId1 (Just uid) "孤立1" (DocumentBody "b1") FormatMarkdown "" "" sampleUtcTime sampleUtcTime
                sd2 = StoredDraft orphanId2 (Just uid) "孤立2" (DocumentBody "b2") FormatMarkdown "" "" sampleUtcTime sampleLaterUtcTime
                withTwoDrafts = withWs (\ ws -> ws { drafts = ws.drafts { storedDrafts = Map.fromList [(orphanId1, sd1), (orphanId2, sd2)] } }) authBase
            (sOrph1, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded authBase.device.authSessionSeq orphanId1 (Left (ClientHttpError 404 "Not Found")))) (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just orphanId1 } }) withTwoDrafts)
            (sOrph2, _) <- runUpdateStep env (DocumentsAct (DocumentLoaded authBase.device.authSessionSeq orphanId2 (Left (ClientHttpError 404 "Not Found")))) (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just orphanId2 } }) sOrph1)
            wsOrph2 <- expectWorkspace sOrph2
            Map.keys wsOrph2.drafts.orphanedDrafts `shouldBe` [orphanId1, orphanId2]

            let conflict404 = SyncConflict orphanId1 uid localUnchangedMeta sampleUtcTime jaMessages.errSyncNotFoundReason ConflictServerNotFound
                state404 = withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton orphanId1 conflict404 } }) authBase
            (sNoApply404, acts404) <- runUpdateStep env (OfflineSyncAct (ApplyConflictLocalCopy orphanId1)) state404
            acts404 `shouldBe` []
            pendingNavigationMaybe sNoApply404 `shouldBe` Nothing
            let html404 :: Text
                html404 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () state404 (viewClient jaMessages state404)))
            html404 `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionApplyConflictLocal)
            html404 `shouldSatisfy` Txt.isInfixOf jaMessages.actionRecoverConflictAsNew

            -- 6. ConflictInTrash hides both 3-way merge and apply buttons; DiscardOrphanedDraft removes only target orphan
            let htmlTrashConflict :: Text
                htmlTrashConflict = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sTrashConflict (viewClient jaMessages sTrashConflict)))
            htmlTrashConflict `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionOpenConflictMerge)
            htmlTrashConflict `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionApplyConflictLocal)
            (sOrphDiscardOne, _) <- runUpdateStep env (OfflineSyncAct (DiscardOrphanedDraft orphanId1)) sOrph2
            wsOrphDiscardOne <- expectWorkspace sOrphDiscardOne
            Map.keys wsOrphDiscardOne.drafts.orphanedDrafts `shouldBe` [orphanId2]

            -- 7. Cross-tab local-* promotion while dirty promotes selectedDocument.id without losing dirty edits
            let localDocDirty :: Document
                localDocDirty = Document (DocumentSummary localId doc.title FormatMarkdown Nothing emptyTagSet (DocActive False) initialRevisionNumber sampleUtcTime sampleUtcTime) (DocumentBody "v1")
                dirtyLocalState :: ClientState
                dirtyLocalState = mapActiveEditor
                    (\ ed -> ed
                        { draft     = withDraftBody (DocumentBody "v2-dirty-in-tab-b") (draftFromDocument localDocDirty)
                        , bodyDirty = True
                        })
                    (applyDocumentCreated jaMessages (Right localDocDirty) authBase)
            (sPromotedDirty, _) <- runUpdateStep env (OfflineSyncAct (TabEventReceived (TabDocSaved uid (Just localId) doc.id initialRevisionNumber))) dirtyLocalState
            selectedDocId sPromotedDirty `shouldBe` Just doc.id
            (activeDraftOrEmpty sPromotedDirty).body `shouldBe` DocumentBody "v2-dirty-in-tab-b"
            statusNoticeMessage sPromotedDirty `shouldBe` Just jaMessages.noticeOtherTabUpdated

            -- 8. Stale SyncLockAcquired releases the lock; TabSyncLockReleased triggers retry on waiting tab
            releasedCountRef <- newIORef (0 :: Int)
            let envLockTrack :: ClientEnv
                envLockTrack = env
                    { offlineStore = env.offlineStore
                        { releaseSyncLock = modifyIORef' releasedCountRef (+ 1)
                        }
                    }
            _ <- runUpdateStep envLockTrack (OfflineSyncAct (SyncLockAcquired (mkSessionSeq (authBase.device.authSessionSeq.unWrap + 99)) True)) authBase
            readIORef releasedCountRef `shouldReturn` 1
            writeIORef lockAllowedRef True
            writeIORef reqLogRef []
            (sWokenSync, _) <- runActionQueue envLockTrack [OfflineSyncAct (TabEventReceived (TabSyncLockReleased uid))] sLockDenied
            wsWokenSync <- expectWorkspace sWokenSync
            Map.null wsWokenSync.sync.pendingSaves `shouldBe` True

        it "supports M16 Phase 1 mobile overflow menus, ModeSplit narrow fallback, and data-keep-editor-focus markers" $ do
            authBase <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m16p1" "モバイル執筆"
            let baseState :: ClientState
                baseState = withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModeSplit } })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (mkDocumentListResponse [] 0))))))
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Narrow viewport falls back ModeSplit -> ModeEdit and blocks re-entering ModeSplit while narrow
            (sNarrow, _) <- runUpdateStep env (LifecycleAct (ViewportNarrowChanged True)) baseState
            wsNarrow <- expectWorkspace sNarrow
            sNarrow.device.isNarrowViewport `shouldBe` True
            wsNarrow.editor.editorViewMode `shouldBe` ModeEdit
            (sBlockedSplit, _) <- runUpdateStep env (DocumentsAct (SetEditorViewMode ModeSplit)) sNarrow
            wsBlockedSplit <- expectWorkspace sBlockedSplit
            wsBlockedSplit.editor.editorViewMode `shouldBe` ModeEdit

            -- 2. Header and toolbar overflow menus toggle mutually exclusively and close on CloseOverflowMenus
            (sHeaderOpen, _) <- runUpdateStep env (DisplayAct ToggleHeaderMenu) sNarrow
            isMenuOpen MenuHeader sHeaderOpen `shouldBe` True
            isMenuOpen MenuEditorToolbar sHeaderOpen `shouldBe` False
            (sToolbarOpen, _) <- runUpdateStep env (DisplayAct ToggleToolbarMenu) sHeaderOpen
            isMenuOpen MenuHeader sToolbarOpen `shouldBe` False
            isMenuOpen MenuEditorToolbar sToolbarOpen `shouldBe` True
            (sClosed, _) <- runUpdateStep env (DisplayAct CloseOverflowMenus) sToolbarOpen
            isMenuOpen MenuHeader sClosed `shouldBe` False
            isMenuOpen MenuEditorToolbar sClosed `shouldBe` False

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
                pendingOpenState = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) sToolbarOpen
            (sAfterPending, _) <- runActionQueue env [DocumentsAct ReturnToList] pendingOpenState
            isMenuOpen MenuEditorToolbar sAfterPending `shouldBe` False
            (sWideAgain, _) <- runUpdateStep env (LifecycleAct (ViewportNarrowChanged False)) sToolbarOpen
            isMenuOpen MenuEditorToolbar sWideAgain `shouldBe` False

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
                                then pure (Right (mkHttpResponse 500 (LazyBS.toStrict (Aeson.encode (mkApiError ErrInternalServer "boom" Nothing)))))
                                else pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (withDocUpdatedAt sampleLaterUtcTime docA)))))
                        (MethodGet, u) | "/api/documents/doc-m16p2-a" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode docA))))
                        (MethodGet, u) | "/api/documents/doc-m16p2-b" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode docB))))
                        (MethodGet, u) | "/api/documents" `Txt.isInfixOf` u ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2)))))
                        (MethodGet, "/api/tags") ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode emptyTagListResponse))))
                        (MethodGet, "/api/folders") ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode emptyFolderListResponse))))
                        _ ->
                            pure (Right (mkHttpResponse 200 (LazyBS.toStrict (Aeson.encode (mkDocumentListResponse [] 0)))))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Ctrl+S / SaveCurrentDocument is a no-op when document is clean
            let cleanDocState :: ClientState
                cleanDocState = applyDocumentCreated jaMessages (Right docA) authBase
            writeIORef reqLogRef []
            (sNoSave, actsNoSave) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) cleanDocState
            wsNoSave <- expectWorkspace sNoSave
            actsNoSave `shouldBe` []
            wsNoSave.editor.activeSave `shouldBe` Nothing
            readIORef reqLogRef `shouldReturn` []

            -- 2. Unsaved modal "Save and move" saves first then executes pending navigation; keeps draft on failure
            let dirtyNavState :: ClientState
                dirtyNavState = mapActiveEditor
                    (\ ed -> ed
                        { draft     = withDraftBody (DocumentBody "保存して移動する本文") (draftFromDocument docA)
                        , bodyDirty = True
                        })
                    (withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavReturnToList) } }) cleanDocState)
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () dirtyNavState (viewClient jaMessages dirtyNavState)))
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionSaveAndContinue
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-modal-scrim"
            modalHtml `shouldSatisfy` Txt.isInfixOf "data-modal-close=\"true\""

            writeIORef exportFailRef False
            (sSavedAndMoved, _) <- runActionQueue env [DocumentsAct ConfirmSaveAndNavigate] dirtyNavState
            wsSavedAndMoved <- expectWorkspace sSavedAndMoved
            pendingNavigationMaybe sSavedAndMoved `shouldBe` Nothing
            wsSavedAndMoved.ui.pendingNavAfterSave `shouldBe` Nothing
            wsSavedAndMoved.editor.mobilePane `shouldBe` PaneList

            writeIORef exportFailRef True
            (sSaveFailedStay, _) <- runActionQueue env [DocumentsAct ConfirmSaveAndNavigate] dirtyNavState
            wsSaveFailedStay <- expectWorkspace sSaveFailedStay
            wsSaveFailedStay.ui.pendingNavAfterSave `shouldBe` Nothing
            wsSaveFailedStay.editor.mobilePane `shouldBe` PaneEditor
            (activeDraftOrEmpty sSaveFailedStay).body `shouldBe` DocumentBody "保存して移動する本文"

            -- 3. Clearing search input triggers automatic list reload
            writeIORef reqLogRef []
            let searchingState :: ClientState
                searchingState = withWs (\ ws -> ws { list = ws.list { filterState = ws.list.filterState { searchInput = "Alpha" } } }) authBase
            (_, searchActs) <- runUpdateStep env (DocumentsAct (UpdateListSearchInput "")) searchingState
            length searchActs `shouldSatisfy` (> 0)

            -- 4. applyDocumentCreated preserves SortTitleAsc order
            let sortedBase :: ClientState
                sortedBase = withWs (\ ws -> ws
                    { list = ws.list
                        { filterState       = ws.list.filterState { sortOrder = SortTitleAsc }
                        , documentSummaries = [toDocumentSummary docA, toDocumentSummary docB]
                        , totalDocuments    = 2
                        }
                    }) authBase
                afterCreate :: ClientState
                afterCreate = applyDocumentCreated jaMessages (Right docMid) sortedBase
            wsAfterCreate <- expectWorkspace afterCreate
            map (.id) wsAfterCreate.list.documentSummaries `shouldBe` [docA.id, docMid.id, docB.id]

            -- 5. 2nd+ tag inline suggestions highlight selected tags and filter partial 2nd+ input (ASCII/fullwidth)
            t1 <- expectRight (mkTag "work")
            t2 <- expectRight (mkTag "haskell")
            let tagState :: ClientState
                tagState = setActiveDraft (withDraftTags "work, " (draftFromDocument docA))
                    (withWs (\ ws -> ws
                        { organize = ws.organize { availableTags = [t1, t2] }
                        , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                        }) cleanDocState)
                tagHtml :: Text
                tagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () tagState (viewClient jaMessages tagState)))
            tagHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            tagHtml `shouldSatisfy` Txt.isInfixOf "#work"
            tagHtml `shouldSatisfy` Txt.isInfixOf "#haskell"
            let fullwidthTagState :: ClientState
                fullwidthTagState = setActiveDraft (withDraftTags "work、" (draftFromDocument docA)) tagState
                fullwidthTagHtml :: Text
                fullwidthTagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () fullwidthTagState (viewClient jaMessages fullwidthTagState)))
            fullwidthTagHtml `shouldSatisfy` Txt.isInfixOf "#haskell"
            let spacelessTagState :: ClientState
                spacelessTagState = setActiveDraft (withDraftTags "work,ha" (draftFromDocument docA)) tagState
                spacelessTagHtml :: Text
                spacelessTagHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () spacelessTagState (viewClient jaMessages spacelessTagState)))
                spacelessTagGroupHtml :: Text
                spacelessTagGroupHtml = fst (Txt.breakOn "</div>" (snd (Txt.breakOn "tt-tag-suggestions" spacelessTagHtml)))
            spacelessTagGroupHtml `shouldSatisfy` Txt.isInfixOf ">#haskell<"
            spacelessTagGroupHtml `shouldSatisfy` (not . Txt.isInfixOf ">#work<")

            -- 6. Incremental bulk export reports progress, cancels cleanly, and discards stale responses
            (sExpStart, expPageActs) <- runUpdateStep env (BackupZipAct RequestBulkExport) authBase
            wsExpStart <- expectWorkspace sExpStart
            wsExpStart.transfer.bulkExport.isBulkExporting `shouldBe` True
            wsExpStart.transfer.bulkExport.bulkExportProgress `shouldBe` Just (0, 0)
            (sExpStep1, expDocActs) <- case expPageActs of
                (act : _) -> runUpdateStep env act sExpStart
                []        -> expectationFailure "Expected BulkExportPageLoaded" >> pure (sExpStart, [])
            wsExpStep1 <- expectWorkspace sExpStep1
            wsExpStep1.transfer.bulkExport.bulkExportProgress `shouldBe` Just (0, 2)
            (sExpCancelled, _) <- runUpdateStep env (BackupZipAct CancelBulkExport) sExpStep1
            wsExpCancelled <- expectWorkspace sExpCancelled
            wsExpCancelled.transfer.bulkExport.isBulkExporting `shouldBe` False
            wsExpCancelled.transfer.bulkExport.bulkExportProgress `shouldBe` Nothing
            statusNoticeMessage sExpCancelled `shouldBe` Just jaMessages.noticeBulkExportCancelled
            -- Stale doc response after cancel is discarded
            (sAfterStale, staleNextActs) <- case expDocActs of
                (act : _) -> runUpdateStep env act sExpCancelled
                []        -> pure (sExpCancelled, [])
            wsAfterStale <- expectWorkspace sAfterStale
            staleNextActs `shouldBe` []
            wsAfterStale.transfer.bulkExport.isBulkExporting `shouldBe` False
            statusNoticeMessage sAfterStale `shouldBe` Just jaMessages.noticeBulkExportCancelled

            -- 7. Offline ConfirmSaveAndNavigate navigates only after PendingSavePersisted succeeds
            uid <- expectRight (mkUserId "user-alice")
            let offlineDirty :: ClientState
                offlineDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docA (withDraftBody (DocumentBody "オフライン保存して移動") (draftFromDocument docA))
                        (withDev (\ d -> d { networkStatus = NetworkOffline })
                            (withWs (\ ws -> ws { cache = ws.cache { cachedDocLru = lruCacheSingleton docB.id (CachedDocument uid docB sampleUtcTime) } }) authBase))
            (sOffModal, _) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docB.id)) offlineDirty
            pendingNavigationMaybe sOffModal `shouldBe` Just (NavOpenDocument docB.id)
            (sOffDone, _) <- runActionQueue env [DocumentsAct ConfirmSaveAndNavigate] sOffModal
            wsOffDone <- expectWorkspace sOffDone
            selectedDocId sOffDone `shouldBe` Just docB.id
            wsOffDone.ui.pendingNavAfterSave `shouldBe` Nothing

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
                sOpen = withWs (\ ws -> ws
                    { tools = ws.tools
                        { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.insert (ExtensionId "text-transform") ws.tools.extRuntime.enabledExtensions }
                        }
                    }) $ mapActiveEditor
                    (\ ed -> ed
                        { draft       = withDraftBody (DocumentBody "top\nc\na\nb\nbottom") (draftFromDocument doc)
                        , editorStats = (computeTextStats "top\nc\na\nb\nbottom") { selectionStart = 4, selectionEnd = 9 }
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- Update parameter (order = desc) and open command palette (auto-focuses input)
            writeIORef cmdRef []
            (sParam, _) <- runUpdateStep env (ExtensionAct (UpdateExtensionParam (ExtensionId "text-transform") (CommandId "sort-lines") "order" "desc")) sOpen
            (sPalette, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBuiltinShortcut ScCommandPalette))) sParam
            isCommandPaletteOpen sPalette `shouldBe` True
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdFocusCommandPaletteInput)
            (sFiltered, _) <- runUpdateStep env (PaletteAct (UpdateCommandPaletteQuery "ソート")) sPalette
            let paletteHtml :: Text
                paletteHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sFiltered (viewClient jaMessages sFiltered)))
            paletteHtml `shouldSatisfy` Txt.isInfixOf jaMessages.commandPaletteTitle
            paletteHtml `shouldSatisfy` Txt.isInfixOf "行をソート"
            -- Running command from palette transforms only selected lines in descending order, closes palette, and sends selection in CmdSyncDocument
            writeIORef cmdRef []
            (sRan, _) <- runActionQueue env [ExtensionAct (RunExtensionCommand (ExtensionId "text-transform") (CommandId "sort-lines"))] sFiltered
            isCommandPaletteOpen sRan `shouldBe` False
            (activeDraftOrEmpty sRan).body `shouldBe` DocumentBody "top\nc\nb\na\nbottom"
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
                sDirty = mapActiveEditor
                    (\ ed -> ed
                        { draft     = editedDraft
                        , bodyDirty = True
                        , canUndo   = True
                        })
                    (withWs (\ ws -> ws { drafts = ws.drafts { storedDrafts = Map.singleton docA.id existingStored } })
                        (applyDocumentCreated jaMessages (Right docA) authBase))
            -- Request import -> opens unsaved modal
            (sImpModal, _) <- runActionQueue env0 [BackupZipAct RequestImportDocument] sDirty
            pendingNavigationMaybe sImpModal `shouldBe` Just NavImportDocument
            -- Confirm discard -> file picker cancels -> draft, storedDrafts, and canUndo remain intact
            writeIORef deletedIdsRef []
            (sImpCancelled, _) <- runActionQueue env0 [DocumentsAct ConfirmDiscardNavigation] sImpModal
            wsImpCancelled <- expectWorkspace sImpCancelled
            (activeDraftOrEmpty sImpCancelled).body `shouldBe` DocumentBody "未保存の大切な文章"
            canEditorUndo sImpCancelled `shouldBe` True
            Map.member docA.id wsImpCancelled.drafts.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])
            wsImpCancelled.ui.pendingImportDiscardDocId `shouldBe` Nothing
            -- Now pick an actual file -> import succeeds -> old draft is deleted
            writeIORef pickRef (FilePickSelected (ImportedFile "imported.md" "hello"))
            (sImpModal2, _) <- runActionQueue env0 [BackupZipAct RequestImportDocument] sImpCancelled
            (sImpDone, _) <- runActionQueue env0 [DocumentsAct ConfirmDiscardNavigation] sImpModal2
            wsImpDone <- expectWorkspace sImpDone
            selectedDocId sImpDone `shouldBe` Just docImported.id
            Map.member docA.id wsImpDone.drafts.storedDrafts `shouldBe` False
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
            (sSaveImpModal, _) <- runActionQueue envCountPick [BackupZipAct RequestImportDocument] sDirty
            (sSaveImpDone, _) <- runActionQueue envCountPick [DocumentsAct ConfirmSaveAndNavigate] sSaveImpModal
            readIORef pickCalledRef >>= (`shouldBe` 0)
            statusNoticeMessage sSaveImpDone `shouldBe` Just jaMessages.noticeSavedRetryImport

            -- 3. Offline logout is blocked; online logout with pendingSaves opens confirmation modal
            let sOfflineAuth :: ClientState
                sOfflineAuth = case currentAuthSession authBase of
                    Just sess -> resetWorkspaceForOfflineCached sess.user Nothing authBase
                    Nothing   -> authBase
            (sOffLogout, _) <- runActionQueue env0 [AuthAct RequestLogout] sOfflineAuth
            case workspaceModeMaybe sOffLogout of
                Just ModeOffline{} -> pure ()
                other              -> expectationFailure ("Expected ModeOffline while awaiting confirmation, got: " <> show other)
            pendingNavigationMaybe sOffLogout `shouldBe` Just NavLogout

            let sOnlineOfflineNet :: ClientState
                sOnlineOfflineNet = withDev (\ d -> d { networkStatus = NetworkOffline }) authBase
            (sNetOffLogout, _) <- runActionQueue env0 [AuthAct RequestLogout] sOnlineOfflineNet
            wsNetOffLogout <- expectWorkspace sNetOffLogout
            pendingNavigationMaybe sNetOffLogout `shouldBe` Just NavLogout
            wsNetOffLogout.ui.isLoggingOut `shouldBe` False

            let samplePending :: PendingSyncSave
                samplePending = PendingSyncSave
                    { docId         = docA.id
                    , ownerId       = uid
                    , title         = docA.title
                    , body          = docA.body
                    , format        = docA.format
                    , folder        = docA.folder
                    , tags          = docA.tags
                    , isPinned      = Nothing
                    , baseRevision  = docA.revision
                    , baseUpdatedAt = Just docA.updatedAt
                    , baseMetadata  = Just (BaseMetadataSnapshot docA.folder docA.tags (Just docA.isPinned))
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                sCleanWithPending :: ClientState
                sCleanWithPending = withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton docA.id samplePending } }) authBase
            (sWarnLogout, _) <- runActionQueue env0 [AuthAct RequestLogout] sCleanWithPending
            pendingNavigationMaybe sWarnLogout `shouldBe` Just NavLogout
            let warnModalHtml :: Text
                warnModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sWarnLogout (viewClient jaMessages sWarnLogout)))
            warnModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutPendingOnlyBody

            -- 4. Explicit save (DocumentSaved) 404 -> stashed as ConflictServerNotFound
            docB <- mkSampleDocument "doc-m18p1-b" "他端末削除文書"
            let notFoundErr :: ApiClientError
                notFoundErr = ClientApiError 404 (mkApiError ErrNotFound "not found" Nothing)

                sSaving404 :: ClientState
                sSaving404 = withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp docB (withDraftBody (DocumentBody "404保存内容") (draftFromDocument docB))) } })
                    (applyDocumentCreated jaMessages (Right docB) authBase)
            (sAfter404, _) <- runActionQueue env0 [DocumentsAct (DocumentSaved sSaving404.device.authSessionSeq docB.id (Left notFoundErr))] sSaving404
            wsAfter404 <- expectWorkspace sAfter404
            case Map.lookup docB.id wsAfter404.sync.syncConflicts of
                Just c -> do
                    c.kind `shouldBe` ConflictServerNotFound
                    c.localSave.body `shouldBe` DocumentBody "404保存内容"
                Nothing -> expectationFailure "Expected ConflictServerNotFound to be stashed on 404 save"

            -- 5. Save failure after LRU eviction (doc not in selectedDocument or cachedDocuments) still preserves sentDraft
            docOther <- mkSampleDocument "doc-m18p1-other" "移動先文書"
            let sEvictedSaving :: ClientState
                sEvictedSaving = withWs (\ ws -> ws
                    { editor = ws.editor
                        { activeSave = Just (mkActiveSaveOp docB (withDraftBody (DocumentBody "LRU追い出し後保存内容") (draftFromDocument docB)))
                        }
                    , cache  = ws.cache { cachedDocLru = lruCacheEmpty }
                    }) (applyDocumentCreated jaMessages (Right docOther) authBase)
            (sAfterEvictedNetErr, _) <- runActionQueue env0
                [DocumentsAct (DocumentSaved sEvictedSaving.device.authSessionSeq docB.id (Left (ClientNetworkError "timeout")))]
                sEvictedSaving
            wsAfterEvictedNetErr <- expectWorkspace sAfterEvictedNetErr
            case Map.lookup docB.id wsAfterEvictedNetErr.sync.pendingSaves of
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
                    , syncVersion = Just sDirty.device.editorSyncVersion
                    }
                envWithPending :: ClientEnv
                envWithPending = env0 { consumePendingBody = pure (Just pending180) }
                sWith180 :: ClientState
                sWith180 = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True }) sDirty
                unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (mkApiError ErrUnauthorized "unauthorized" Nothing)
            (sAfter401, _) <- runActionQueue envWithPending [DocumentsAct (TagsLoaded sWith180.device.authSessionSeq StatusActive (Left unauthErr))] sWith180
            case sAfter401.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after 401, got: " <> show other)
            savedAfter401 <- readIORef savedDraftsRef
            savedAfter401 `shouldSatisfy` any (\ sd -> sd.docId == docA.id && sd.body == DocumentBody "直近180ms以内の未送信テキスト")
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            -- 7. Additional edge cases: import failure clears pendingImportDiscardDocId without discarding draft,
            --    offline transition while NavLogout modal is open protects draft/undo on ConfirmDiscardNavigation,
            --    LRU protects savingDocument across 9+ docs, View renders disabled offline logout & dirty+pending modal,
            --    and setActiveDraftContext syncs only on metadata/doc/auth changes (not body-only edits).
            -- (a) MultiImportFinished with 0 successes & prepareImportedDocumentRequest failure keep draft and clear pendingImportDiscardDocId
            (sImpFailModal, _) <- runActionQueue env0 [BackupZipAct RequestImportDocument] sDirty
            writeIORef deletedIdsRef []
            let sPendingImp :: ClientState
                sPendingImp = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Nothing, pendingImportDiscardDocId = Just docA.id } }) sImpFailModal
            (sMultiZero, _) <- runActionQueue env0 [BackupZipAct (MultiImportFinished sPendingImp.device.authSessionSeq (Right ([], 1, Just "bad")))] sPendingImp
            wsMultiZero <- expectWorkspace sMultiZero
            wsMultiZero.ui.pendingImportDiscardDocId `shouldBe` Nothing
            Map.member docA.id wsMultiZero.drafts.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])
            (sPrepFail, _) <- runActionQueue env0 [BackupZipAct (ImportFilePicked (FilePickSelected (ImportedFile "too-big.md" (Txt.replicate (maxDocumentBodyBytes + 1) "a"))))] sPendingImp
            wsPrepFail <- expectWorkspace sPrepFail
            wsPrepFail.ui.pendingImportDiscardDocId `shouldBe` Nothing
            sPrepFail.device.lastError `shouldSatisfy` isJust
            Map.member docA.id wsPrepFail.drafts.storedDrafts `shouldBe` True

            -- (b) NavLogout modal open -> network drops to offline -> ConfirmDiscardNavigation executes offline local logout
            let sLogoutModalOffline :: ClientState
                sLogoutModalOffline = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavLogout) } }) sDirty)
            clearedOfflineRef <- newIORef ([] :: [UserId])
            let envOffDiscard :: ClientEnv
                envOffDiscard = env0
                    { offlineStore = env0.offlineStore
                        { clearUserOfflineData = \ targetUid -> modifyIORef' clearedOfflineRef (<> [targetUid])
                        }
                    }
            (sAfterOffDiscard, _) <- runActionQueue envOffDiscard [DocumentsAct ConfirmDiscardNavigation] sLogoutModalOffline
            pendingNavigationMaybe sAfterOffDiscard `shouldBe` Nothing
            statusNoticeMessage sAfterOffDiscard `shouldBe` Just jaMessages.noticeOfflineLocalLoggedOut
            case sAfterOffDiscard.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after offline local logout, got: " <> show other)
            readIORef clearedOfflineRef `shouldReturn` [uid]

            -- (c) View renders enabled offline local logout + tooltip when offline, and dirty+pending logout modal text
            let offBtnHtml :: Text
                offBtnHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sOnlineOfflineNet (viewClient jaMessages sOnlineOfflineNet)))
            offBtnHtml `shouldSatisfy` Txt.isInfixOf jaMessages.tooltipLogoutOfflineLocal
            let sDirtyAndPendingLogout :: ClientState
                sDirtyAndPendingLogout = withWs (\ ws -> ws
                    { sync = ws.sync { pendingSaves = Map.singleton docA.id samplePending }
                    , ui   = ws.ui { activeConfirm = Just (DlgPendingNav NavLogout) }
                    }) sDirty
                dirtyPendingHtml :: Text
                dirtyPendingHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sDirtyAndPendingLogout (viewClient jaMessages sDirtyAndPendingLogout)))
            dirtyPendingHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedLogoutPendingBody

            -- (d) insertCachedDocWithLru protects savingDocument even when 10 other docs are cached
            let sWithSaving :: ClientState
                sWithSaving = withWs (\ ws -> ws
                    { editor = ws.editor { activeSave = Just (mkActiveSaveOp docA (draftFromDocument docA)) }
                    , cache  = ws.cache { cachedDocLru = lruCacheSingleton docA.id (CachedDocument uid docA sampleUtcTime) }
                    }) authBase
            extraDocs <- mapM (\ idx -> mkSampleDocument ("doc-lru-extra-" <> Txt.pack (show (idx :: Int))) ("文書" <> Txt.pack (show idx))) [1 .. 10]
            sAfterManyCache <- foldM
                (\ acc d -> do
                    let accOpening = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just d.id } }) acc
                    (nextAcc, _) <- runActionQueue env0 [DocumentsAct (DocumentLoaded acc.device.authSessionSeq d.id (Right d))] accOpening
                    pure nextAcc
                )
                sWithSaving
                extraDocs
            wsAfterManyCache <- expectWorkspace sAfterManyCache
            lruMember docA.id wsAfterManyCache.cache.cachedDocLru `shouldBe` True

            -- (e) setActiveDraftContext tracks doc/metadata/auth transitions without firing on body-only edits
            ctxLogRef <- newIORef ([] :: [Maybe StoredDraft])
            let envTrackCtx :: ClientEnv
                envTrackCtx = env0
                    { draftStorage = env0.draftStorage
                        { setActiveDraftContext = \ mSd -> modifyIORef' ctxLogRef (\ xs -> xs <> [mSd])
                        }
                    }
            (sCtx1, _) <- runActionQueue envTrackCtx [DocumentsAct (UpdateDraftTitle "新しいタイトル")] sDirty
            ctx1 <- readIORef ctxLogRef
            length ctx1 `shouldBe` 1
            fmap (.titleInput) (case ctx1 of { [x] -> x; _ -> Nothing }) `shouldBe` Just "新しいタイトル"
            -- Body-only edit must not re-sync activeDraftContext
            writeIORef ctxLogRef []
            let bodyEvt :: EditorEvent
                bodyEvt = EvtBodyChanged "本文だけ更新" (computeTextStats "本文だけ更新") (Just (toText docA.id)) (Just sCtx1.device.editorSyncVersion)
            (sCtx2, _) <- runActionQueue envTrackCtx [EditorAct (EditorEventReceived bodyEvt)] sCtx1
            readIORef ctxLogRef >>= (`shouldBe` [])
            -- Session expiry clears activeDraftContext with Nothing
            (_, _) <- runActionQueue envTrackCtx [DocumentsAct (TagsLoaded sCtx2.device.authSessionSeq StatusActive (Left unauthErr))] sCtx2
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
                doc1Tagged = withDocumentSummary
                    (\ sm -> sm
                        { folder    = Just folderA
                        , tags      = expectPureTagSet tagA
                        , lifecycle = DocActive doc1.isPinned
                        })
                    (withDocBody (DocumentBody "秘密の本文キーワード") doc1)
            -- 1. ModeOnline + NetworkOffline: online-only actions blocked, offline import creates local-* doc
            (env0, reqRef, _, _, _, _) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                    (pure (Right []))
                    (pure (FilePickSelected (ImportedFile "offline-memo.md" "# オフライン取り込み\n本文")))
            let sAuthOffline :: ClientState
                sAuthOffline = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (applyDocumentCreated jaMessages (Right doc1Tagged) authBase)
            -- M71 Phase 2: ToggleAccountSettings opens in offline read-only mode without issuing HTTP requests;
            -- ToggleRevisionHistory and SoftDeleteDocument (non-local) remain blocked while NetworkOffline
            writeIORef reqRef []
            (sOffAcc, _) <- runActionQueue env0 [AccountSettingsAct ToggleAccountSettings] sAuthOffline
            settingsModalTabMaybe sOffAcc `shouldBe` Just SettingsTabAccount
            readIORef reqRef >>= (`shouldBe` [])
            (sNoHist, _) <- runActionQueue env0 [RevisionDiffAct ToggleRevisionHistory] sAuthOffline
            wsNoHist <- expectWorkspace sNoHist
            wsNoHist.tools.revisionHistory.isOpen `shouldBe` False
            writeIORef reqRef []
            (_, _) <- runActionQueue env0 [DocumentsAct (SoftDeleteDocument doc1Tagged.id)] sAuthOffline
            readIORef reqRef >>= (`shouldBe` [])
            -- Offline import succeeds via local-* fallback without HTTP POST
            (sOffImported, _) <- runActionQueue env0 [BackupZipAct RequestImportDocument] sAuthOffline
            wsOffImported <- expectWorkspace sOffImported
            readIORef reqRef >>= (`shouldBe` [])
            case selectedDocumentMaybe sOffImported of
                Just impDoc -> do
                    isLocalDocumentId impDoc.id `shouldBe` True
                    Map.member impDoc.id wsOffImported.sync.pendingSaves `shouldBe` True
                    Map.member impDoc.id wsOffImported.cache.cachedDocSummaries `shouldBe` True
                Nothing -> expectationFailure "Expected offline import to create and select a local-* document"

            -- 2. Offline startup aggregates availableTags/availableFolders and >8-doc body search merges IndexedDB hits
            let cs1 :: CachedDocumentSummary
                cs1 = toCachedDocumentSummary (CachedDocument uid doc1Tagged sampleUtcTime)
                cs2 :: CachedDocumentSummary
                cs2 = toCachedDocumentSummary (CachedDocument uid doc2 sampleLaterUtcTime)
            (sOffSummary, _) <- runActionQueue env0
                [OfflineSyncAct (OfflineSummariesLoaded authBase.device.authSessionSeq (Right [cs1, cs2]) (Right []) (Right []))]
                (withDev (\ d -> d { networkStatus = NetworkOffline })
                    (withWs (\ ws -> ws
                        { drafts = ws.drafts { draftsLoading = True }
                        , cache  = ws.cache
                            { isServingOfflineCache = True
                            , offlineStoreLoading   = True
                            }
                        }) authBase))
            wsOffSummary <- expectWorkspace sOffSummary
            wsOffSummary.organize.availableTags `shouldBe` [tagA]
            wsOffSummary.organize.availableFolders `shouldBe` [folderA]
            let envSearch :: ClientEnv
                envSearch = env0
                    { offlineStore = env0.offlineStore
                        { searchCachedDocumentsWithMatches = \ _ q ->
                            if Txt.isInfixOf "秘密" q
                                then pure (Right (OfflineBodySearchResult [doc1Tagged.id] Map.empty))
                                else pure (Right (OfflineBodySearchResult [] Map.empty))
                        }
                    }
                sSearchInit :: ClientState
                sSearchInit = withWs (\ ws -> ws
                    { list  = ws.list { filterState = ws.list.filterState { searchInput = "秘密" } }
                    , cache = ws.cache { cachedDocLru = lruCacheEmpty } -- doc1Tagged is evicted from 8-doc in-memory LRU
                    }) sOffSummary
            (sSearched, _) <- runActionQueue envSearch [DocumentsAct SubmitListSearch] sSearchInit
            wsSearched <- expectWorkspace sSearched
            map (.id) wsSearched.list.documentSummaries `shouldBe` [doc1Tagged.id]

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
                sBootDrafts = withWs (\ ws -> ws
                    { drafts = ws.drafts { draftsLoading = True }
                    , cache  = ws.cache { offlineStoreLoading = False }
                    }) authBase
            (sProbed, _) <- runActionQueue envProbe [OfflineSyncAct (DraftsLoaded sBootDrafts.device.authSessionSeq (Right [sdOrph1, sdOrph2]))] sBootDrafts
            wsProbed <- expectWorkspace sProbed
            Map.member docOrph1.id wsProbed.drafts.orphanedDrafts `shouldBe` True
            Map.member docOrph2.id wsProbed.drafts.orphanedDrafts `shouldBe` True

            -- 4. Unsynced local-* documents remain visible in online list responses (applyDocumentsResult)
            localId <- expectRight (mkLocalDocumentId sampleLaterUtcTime 42)
            localTitle <- expectRight (mkDocumentTitle "未同期ローカル文書")
            let localDoc :: Document
                localDoc = Document (DocumentSummary localId localTitle FormatMarkdown Nothing emptyTagSet (DocActive False) initialRevisionNumber sampleLaterUtcTime sampleLaterUtcTime) (DocumentBody "local")
                localPs :: PendingSyncSave
                localPs = PendingSyncSave localId uid localTitle (DocumentBody "local") FormatMarkdown Nothing emptyTagSet Nothing initialRevisionNumber (Just sampleLaterUtcTime) Nothing True sampleLaterUtcTime Nothing Nothing
                sWithLocalPending :: ClientState
                sWithLocalPending = withWs (\ ws -> ws
                    { list  = setWsListRequestSeq (mkReqSeq 1) ws.list
                    , cache = ws.cache
                        { cachedDocSummaries = Map.singleton localId (toCachedDocumentSummary (CachedDocument uid localDoc sampleLaterUtcTime))
                        }
                    , sync  = ws.sync { pendingSaves = Map.singleton localId localPs }
                    }) authBase
                sOnlineListed :: ClientState
                sOnlineListed = applyDocumentsResult jaMessages (mkReqSeq 1) (Right (mkDocumentListResponse [toDocumentSummary doc2] 1)) sWithLocalPending
            wsOnlineListed <- expectWorkspace sOnlineListed
            map (.id) wsOnlineListed.list.documentSummaries `shouldSatisfy` elem localId
            wsOnlineListed.list.totalDocuments `shouldBe` 2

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
                sLockReq = withWs (\ ws -> ws { sync = ws.sync { syncLockState = SyncLockAcquiring False } }) sWithLocalPending
            (sAfterRel, _) <- runUpdateStep envLockRetry (OfflineSyncAct (TabEventReceived (TabSyncLockReleased uid))) sLockReq
            wsAfterRel <- expectWorkspace sAfterRel
            shouldRetrySyncAfterLockFail wsAfterRel.sync.syncLockState `shouldBe` True
            (sAfterFail, retryActs) <- runUpdateStep envLockRetry (OfflineSyncAct (SyncLockAcquired sAfterRel.device.authSessionSeq False)) sAfterRel
            wsAfterFail <- expectWorkspace sAfterFail
            shouldRetrySyncAfterLockFail wsAfterFail.sync.syncLockState `shouldBe` False
            isSyncLockAcquiring wsAfterFail.sync.syncLockState `shouldBe` True
            length retryActs `shouldBe` 1

            -- TabPendingReloaded updates cachedDocSummaries & offline list
            let sOffTab :: ClientState
                sOffTab = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (withWs (\ ws -> ws { cache = ws.cache { isServingOfflineCache = True } }) authBase)
            (sTabMerged, _) <- runActionQueue env0
                [OfflineSyncAct (TabPendingReloaded sOffTab.device.authSessionSeq (Right [cs1]) (Right [localPs]) (Right []))]
                sOffTab
            wsTabMerged <- expectWorkspace sTabMerged
            Map.member doc1Tagged.id wsTabMerged.cache.cachedDocSummaries `shouldBe` True
            wsTabMerged.organize.availableTags `shouldBe` [tagA]

            -- Conflict write failure rolls back pendingSaves and syncConflicts
            let envFailConflict :: ClientEnv
                envFailConflict = env0
                    { offlineStore = env0.offlineStore
                        { putSyncConflict = \ _ -> pure (Left "QuotaExceededError")
                        }
                    }
                conflictErr :: ApiClientError
                conflictErr = ClientApiError 409 (mkApiError ErrConflict "conflict" Nothing)
                sConflictSave :: ClientState
                sConflictSave = withWs (\ ws -> ws
                    { editor = ws.editor
                        { activeSave = Just (mkActiveSaveOp doc2 (withDraftBody (DocumentBody "競合本文") (draftFromDocument doc2)))
                        }
                    , sync   = ws.sync { pendingSaves = Map.singleton doc2.id (localPs { docId = doc2.id, isLocalCreate = False }) }
                    }) (applyDocumentCreated jaMessages (Right doc2) authBase)
            (sRolledConflict, _) <- runActionQueue envFailConflict [DocumentsAct (DocumentSaved sConflictSave.device.authSessionSeq doc2.id (Left conflictErr))] sConflictSave
            wsRolledConflict <- expectWorkspace sRolledConflict
            Map.member doc2.id wsRolledConflict.sync.syncConflicts `shouldBe` False
            Map.member doc2.id wsRolledConflict.sync.pendingSaves `shouldBe` True
            Set.member doc2.id wsRolledConflict.sync.failedOfflineWriteDocIds `shouldBe` True

            -- View shows TriggerSyncQueue button even when both syncConflicts and pendingSaves exist
            let sc :: SyncConflict
                sc = SyncConflict doc2.id uid (localPs { docId = doc2.id, isLocalCreate = False }) sampleLaterUtcTime "conflict" ConflictRevisionMismatch
                sBothConflictAndPending :: ClientState
                sBothConflictAndPending = withWs (\ ws -> ws
                    { sync = ws.sync
                        { pendingSaves  = Map.singleton localId localPs
                        , syncConflicts = Map.singleton doc2.id sc
                        }
                    }) authBase
                syncBarHtml :: Text
                syncBarHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sBothConflictAndPending (viewClient jaMessages sBothConflictAndPending)))
            syncBarHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionSyncNow

            -- 6. LoadMoreDocuments sends cursor from documentsNextCursor and applyMoreDocumentsResult preserves local count in totalDocuments
            writeIORef reqRef []
            cur1 <- expectRight (mkListCursor "auth_cursor_1")
            let sPaged :: ClientState
                sPaged = withWs (\ ws -> ws { list = ws.list { totalDocuments = 5, documentsNextCursor = Just cur1 } }) sOnlineListed
            wsPaged <- expectWorkspace sPaged
            (_, _) <- runUpdateStep env0 (DocumentsAct LoadMoreDocuments) sPaged
            pageReqs <- readIORef reqRef
            case pageReqs of
                (r : _) -> do
                    r.url `shouldSatisfy` Txt.isInfixOf "cursor=auth_cursor_1"
                    r.url `shouldNotSatisfy` Txt.isInfixOf "offset="
                [] -> expectationFailure "Expected LoadMoreDocuments HTTP request"
            (sMore, _) <- runActionQueue env0
                [DocumentsAct (MoreDocumentsLoaded sPaged.device.authSessionSeq wsPaged.list.listRequestSeq (Right (mkDocumentListResponse [toDocumentSummary doc1Tagged] 4)))]
                sPaged
            wsMore <- expectWorkspace sMore
            wsMore.list.totalDocuments `shouldBe` 5
            wsMore.list.documentsNextCursor `shouldBe` Nothing

            -- 7. TabDocDeleted updates offline documentSummaries and clears clean selected local doc;
            --    TabPendingReloaded evicts stale in-memory cachedDocuments so updated summaries are not shadowed;
            --    DismissSyncConflict clears conflictWriteRollbacks so late failure cannot resurrect dismissed conflict.
            let sOffSelectedLocal :: ClientState
                sOffSelectedLocal = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws
                        { list  = ws.list
                            { documentSummaries = [toDocumentSummary localDoc]
                            , totalDocuments    = 1
                            }
                        , cache = ws.cache
                            { isServingOfflineCache = True
                            , cachedDocLru          = lruCacheSingleton localId (CachedDocument uid localDoc sampleLaterUtcTime)
                            , cachedDocSummaries    = Map.singleton localId (toCachedDocumentSummary (CachedDocument uid localDoc sampleLaterUtcTime))
                            }
                        }) (applyDocumentCreated jaMessages (Right localDoc) authBase)
            (sAfterTabDel, _) <- runActionQueue env0 [OfflineSyncAct (TabEventReceived (TabDocDeleted uid localId TabPermanentDelete))] sOffSelectedLocal
            wsAfterTabDel <- expectWorkspace sAfterTabDel
            selectedDocumentMaybe sAfterTabDel `shouldBe` Nothing
            wsAfterTabDel.list.documentSummaries `shouldBe` []

            let sStaleCacheTab :: ClientState
                sStaleCacheTab = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws
                        { cache = ws.cache
                            { isServingOfflineCache = True
                            , cachedDocLru          = lruCacheSingleton doc1Tagged.id (CachedDocument uid doc1 sampleUtcTime)
                            , cachedDocSummaries    = Map.singleton doc1Tagged.id (toCachedDocumentSummary (CachedDocument uid doc1 sampleUtcTime))
                            }
                        }) authBase
            (sRefreshedTab, _) <- runActionQueue env0 [OfflineSyncAct (TabPendingReloaded sStaleCacheTab.device.authSessionSeq (Right [cs1]) (Right []) (Right []))] sStaleCacheTab
            wsRefreshedTab <- expectWorkspace sRefreshedTab
            lruMember doc1Tagged.id wsRefreshedTab.cache.cachedDocLru `shouldBe` False
            wsRefreshedTab.organize.availableTags `shouldBe` [tagA]

            let sWithRollback :: ClientState
                sWithRollback = withWs (\ ws -> ws
                    { sync = ws.sync
                        { syncConflicts          = Map.singleton doc2.id sc
                        , conflictWriteRollbacks = Map.singleton doc2.id (Just (localPs { docId = doc2.id, isLocalCreate = False }), Nothing)
                        , pendingOfflineWrites   = 1
                        }
                    }) authBase
            (sDismissed, _) <- runActionQueue env0 [OfflineSyncAct (DismissSyncConflict doc2.id), OfflineSyncAct (SyncConflictPersisted sWithRollback.device.authSessionSeq doc2.id (Left "late-err"))] sWithRollback
            wsDismissed <- expectWorkspace sDismissed
            Map.member doc2.id wsDismissed.sync.syncConflicts `shouldBe` False
            Map.member doc2.id wsDismissed.sync.pendingSaves `shouldBe` False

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
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = docBase.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = docBase.title
                        , format           = FormatMarkdown
                        , contentHash      = revHash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "header\noriginal\nfooter\n"
                    , diff = UnifiedDiff ""
                    }
                serverDoc1 :: Document
                serverDoc1 = Document
                    { summary = DocumentSummary
                        { id        = docBase.id
                        , title     = srvTitle
                        , format    = FormatMarkdown
                        , folder    = Just folderSrv
                        , tags      = expectPureTagSet tagSrv
                        , lifecycle = DocActive False
                        , revision  = nextRevisionNumber initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleLaterUtcTime
                        }
                    , body = DocumentBody "header\nserver-v2\nfooter\n"
                    }
                serverDoc2 :: Document
                serverDoc2 = withDocRevision (nextRevisionNumber serverDoc1.revision)
                    (withDocBody (DocumentBody "header\nserver-v2\nfooter\nserver-v3-tail\n") serverDoc1)
                localPs :: PendingSyncSave
                localPs = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = uid
                    , title         = docBase.title -- unmodified locally vs base!
                    , body          = DocumentBody "header\nlocal-v2\nfooter\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing -- unmodified locally vs base!
                    , tags          = expectPureTagSet tagBase -- unmodified locally vs base!
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Just (BaseMetadataSnapshot Nothing (expectPureTagSet tagBase) Nothing)
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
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
                sWithConflict = withWs (\ ws -> ws
                    { drafts = ws.drafts { storedDrafts = Map.singleton docBase.id sd }
                    , sync   = ws.sync { syncConflicts = Map.singleton docBase.id sc }
                    }) authBase
            -- DismissSyncConflict clears storedDrafts + calls deleteStoredDraft
            writeIORef deletedIdsRef []
            (sDismissed, _) <- runActionQueue envM [OfflineSyncAct (DismissSyncConflict docBase.id)] sWithConflict
            wsDismissed <- expectWorkspace sDismissed
            Map.member docBase.id wsDismissed.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldSatisfy` elem docBase.id)

            -- 3. RecoverConflictAsNewDocument on currently selected same doc skips confirm ONLY when draft matches conflict.localSave;
            --    if user edited further after conflict, unsaved confirmation modal is still shown to prevent data loss.
            let sDirtySameMatches :: ClientState
                sDirtySameMatches = mapActiveEditor
                    (\ ed -> ed
                        { draft = EditorDraft
                            { titleInput  = toText localPs.title
                            , body        = localPs.body
                            , format      = localPs.format
                            , folderInput = ""
                            , tagsInput   = formatTagsInput localPs.tags
                            }
                        , bodyDirty = True
                        })
                    (applyDocumentCreated jaMessages (Right docBase) sWithConflict)
            (sRecovered, _) <- runActionQueue envM [OfflineSyncAct (RecoverConflictAsNewDocument docBase.id)] sDirtySameMatches
            wsRecovered <- expectWorkspace sRecovered
            pendingNavigationMaybe sRecovered `shouldBe` Nothing
            Map.member docBase.id wsRecovered.sync.syncConflicts `shouldBe` False

            let sDirtySameExtraEdit :: ClientState
                sDirtySameExtraEdit = setActiveDraft
                    (withDraftBody (DocumentBody "さらに追記した未保存内容") (activeDraftOrEmpty sDirtySameMatches))
                    sDirtySameMatches
            (sMustConfirm, _) <- runActionQueue envM [OfflineSyncAct (RecoverConflictAsNewDocument docBase.id)] sDirtySameExtraEdit
            pendingNavigationMaybe sMustConfirm `shouldBe` Just (NavRecoverConflictAsNew docBase.id)

            -- DismissSyncConflict preserves storedDraft when doc is currently dirty-selected
            writeIORef deletedIdsRef []
            (sDismissDirty, _) <- runActionQueue envM [OfflineSyncAct (DismissSyncConflict docBase.id)] sDirtySameExtraEdit
            wsDismissDirty <- expectWorkspace sDismissDirty
            Map.member docBase.id wsDismissDirty.drafts.storedDrafts `shouldBe` True
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- 4. OpenConflictMerge -> BASE displayed in metadata UI, SelectAllMergeChoices ChooseOurs preserves unmodified server metadata,
            --    and consecutive 409 advances BASE to prevMs.serverDocument so already-resolved conflict does not resurface and re-save succeeds cleanly!
            (sMergeOpen, _) <- runActionQueue envM [DraftCenterMergeAct (OpenConflictMerge docBase.id)] sWithConflict
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sMergeOpen (viewClient jaMessages sMergeOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf (jaMessages.mergeLabelBase <> ": 元タイトル")
            -- SelectAllMergeChoices ChooseOurs must keep MetaChooseTheirs for title/folder/tags that were unmodified locally
            (sAllOurs, _) <- runActionQueue envM [DraftCenterMergeAct (SelectAllMergeChoices ChooseOurs)] sMergeOpen
            case conflictMergeMaybe sAllOurs of
                Just (MergeReady ms) -> do
                    Map.lookup MetaFieldTitle ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFolder ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldTags ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)
            -- Edit conflict with ChooseCustom (without trailing newline!) and save -> hits 409 -> reloads serverDoc2 with BASE=serverDoc1 (r2),
            -- resulting in 0 conflicts (auto-merged with server-v3-tail!) and allowing immediate SaveResolvedMerge to succeed!
            (sCustomChosen, _) <- runActionQueue envM [DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex (ChooseCustom "hand-edited-line"))] sAllOurs
            (sAfter409Reload, _) <- runActionQueue envM [DraftCenterMergeAct SaveResolvedMerge] sCustomChosen
            sAfter409Reload.device.lastError `shouldBe` Nothing
            statusNoticeMessage sAfter409Reload `shouldBe` Just jaMessages.noticeMergeReloaded
            case conflictMergeMaybe sAfter409Reload of
                Just (MergeReady reloadedMs) -> do
                    reloadedMs.baseRevision `shouldBe` serverDoc1.revision
                    reloadedMs.serverDocument.revision `shouldBe` serverDoc2.revision
                    reloadedMs.localSave.body `shouldBe` DocumentBody "header\nhand-edited-line\nfooter\n"
                    reloadedMs.mergeOutcome.hasConflicts `shouldBe` False
                    reloadedMs.isSavingMerge `shouldBe` False
                other -> expectationFailure ("Expected MergeReady after consecutive 409 reload, got: " <> show other)
            (sFinalMerged, _) <- runActionQueue envM [DraftCenterMergeAct SaveResolvedMerge] sAfter409Reload
            conflictMergeMaybe sFinalMerged `shouldBe` Nothing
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
            (sMergeTrashed, _) <- runActionQueue envTrashed [DraftCenterMergeAct (OpenConflictMerge docBase.id)] sWithConflict
            wsMergeTrashed <- expectWorkspace sMergeTrashed
            conflictMergeMaybe sMergeTrashed `shouldBe` Nothing
            fmap (.kind) (Map.lookup docBase.id wsMergeTrashed.sync.syncConflicts) `shouldBe` Just ConflictInTrash
            (sApplyTrashed, _) <- runActionQueue envTrashed [OfflineSyncAct (ApplyConflictLocalCopy docBase.id)] sWithConflict
            wsApplyTrashed <- expectWorkspace sApplyTrashed
            selectedDocumentMaybe sApplyTrashed `shouldBe` Nothing
            fmap (.kind) (Map.lookup docBase.id wsApplyTrashed.sync.syncConflicts) `shouldBe` Just ConflictInTrash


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
                stAuth = withEditorDoc doc (applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right session) (initialClientState []))

            -- 1. Online logout wipes all offline data, clears contexts, resets editor, and does NOT flush cursor
            (sOut, _) <- runActionQueue env [AuthAct RequestLogout] stAuth
            case sOut.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after logout, got: " <> show other)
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
            (sRevoked, _) <- runActionQueue env [AccountSettingsAct ConfirmRevokeAllSessions] stAuth
            case sRevoked.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after revoke-all, got: " <> show other)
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
                stDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc (withDraftBody (DocumentBody "401直前の未保存編集") (draftFromDocument doc))
                        (applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right session) (initialClientState []))

                unauthErr :: ApiClientError
                unauthErr = ClientApiError 401 (mkApiError ErrUnauthorized "unauthorized" Nothing)

            (sExp, _) <- runActionQueue env [DocumentsAct (TagsLoaded stDirty.device.authSessionSeq StatusActive (Left unauthErr))] stDirty
            case sExp.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on 401, got: " <> show other)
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

            (sBoot, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState [])
            case sBoot.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated when offline auth is expired, got: " <> show other)
            sBoot.device.lastError `shouldBe` Just jaMessages.errOfflineAuthExpired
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
            (sBootLegacy, _) <- runActionQueue envLegacy [LifecycleAct Initialize] (initialClientState [])
            case sBootLegacy.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated when legacy 7d TTL expired, got: " <> show other)
            sBootLegacy.device.lastError `shouldBe` Just jaMessages.errOfflineAuthExpired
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
                        , appendBulkExportDocWithRevisions = \ _ d _ -> do
                            modifyIORef' appendedRef (<> [d.id])
                            pure (Right ())
                        , finishBulkExport = \ _ _ -> do
                            writeIORef finishedRef True
                            pure (Right ())
                        }
                    }

                stExporting :: ClientState
                stExporting = withWs (\ ws -> ws
                    { transfer = ws.transfer
                        { bulkExport     = ws.transfer.bulkExport
                        { isBulkExporting  = True
                        , bulkExportSeq    = mkReqSeq 1
                        , bulkExportHandle = Just (mkJsHandle 1)
                        }
                        , activeBatchJob = Just $ JobBulkExportOffline BulkExportOfflineJob
                        { befJobSeq     = mkReqSeq 1
                        , befDoneCount  = 0
                        , befTotalCount = 1
                        , befStage      = BulkOfflineStreaming (mkJsHandle 1) (Just foreignDoc.id) [] []
                        }
                        }
                    }) (resetWorkspaceForOfflineCached aliceSession.user Nothing (initialClientState []))

                bobCachedDoc :: CachedDocument
                bobCachedDoc = CachedDocument bobSession.user.id foreignDoc sampleUtcTime

            (sAfter, _) <- runActionQueue env
                [BackupZipAct (OfflineBulkExportDocLoaded stExporting.device.authSessionSeq (mkReqSeq 1) (Right (Just bobCachedDoc)))]
                stExporting
            wsAfter <- expectWorkspace sAfter
            wsAfter.transfer.bulkExport.isBulkExporting `shouldBe` False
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
                stDirtyOffline = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc (withDraftBody (DocumentBody "未保存変更") (draftFromDocument doc)) stCleanOffline

            (sCleanModal, _) <- runActionQueue baseEnv [AuthAct RequestLogout] stCleanOffline
            pendingNavigationMaybe sCleanModal `shouldBe` Just NavLogout
            let cleanHtml :: Text
                cleanHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCleanModal (viewClient jaMessages sCleanModal)))
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutTitle
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutBody
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionOfflineLocalLogout

            (sDirtyModal, _) <- runActionQueue baseEnv [AuthAct RequestLogout] stDirtyOffline
            pendingNavigationMaybe sDirtyModal `shouldBe` Just NavLogout
            let dirtyHtml :: Text
                dirtyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sDirtyModal (viewClient jaMessages sDirtyModal)))
            dirtyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmOfflineLogoutUnsyncedBody

            -- ConfirmSaveAndNavigate must be a no-op for offline NavLogout
            (sIgnoredSave, _) <- runActionQueue baseEnv [DocumentsAct ConfirmSaveAndNavigate] sDirtyModal
            wsIgnoredSave <- expectWorkspace sIgnoredSave
            pendingNavigationMaybe sIgnoredSave `shouldBe` Just NavLogout
            wsIgnoredSave.ui.pendingNavAfterSave `shouldBe` Nothing

            -- Reconnecting online while clean NavLogout modal is open renders clean confirmation (NOT bogus unsaved modal)
            let sReconnectedClean :: ClientState
                sReconnectedClean = withDev (\ d -> d { networkStatus = NetworkOnline })
                    $ withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
                        (applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right session) (initialClientState []))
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
                    (MethodGet, "/api/me")     -> pure (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
                    (MethodGet, "/api/health")  -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    _                           -> pure (Left "unexpected")
                )
                (pure (Right []))
                (pure FilePickCancelled)

            let stWithOtherDraft :: ClientState
                stWithOtherDraft = withWs (\ ws -> ws { drafts = ws.drafts { storedDrafts = Map.singleton otherDoc.id otherDraft } })
                    (applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right session) (initialClientState []))
            (sBlocked, _) <- runActionQueue baseEnv [AuthAct RequestLogout] stWithOtherDraft
            wsBlocked <- expectWorkspace sBlocked
            pendingNavigationMaybe sBlocked `shouldBe` Just NavLogout
            wsBlocked.ui.isLoggingOut `shouldBe` False
            let blockedHtml :: Text
                blockedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sBlocked (viewClient jaMessages sBlocked)))
            blockedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLogoutPendingOnlyBody

            -- Online dirty doc with its own autosaved storedDraft (and no pendingSaves/syncConflicts) uses confirmUnsavedLogoutBody
            let stDirtyWithOwnDraft :: ClientState
                stDirtyWithOwnDraft = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDoc otherDoc
                        (withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavLogout) } }) stWithOtherDraft)
                dirtyOwnDraftHtml :: Text
                dirtyOwnDraftHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDirtyWithOwnDraft (viewClient jaMessages stDirtyWithOwnDraft)))
            dirtyOwnDraftHtml `shouldSatisfy` Txt.isInfixOf jaMessages.confirmUnsavedLogoutBody
            dirtyOwnDraftHtml `shouldSatisfy` (not . Txt.isInfixOf jaMessages.confirmUnsavedLogoutPendingBody)

            -- Offline local logout with unrecovered other-document draft shows unsynced warning copy
            let stOfflineWithOrphan :: ClientState
                stOfflineWithOrphan = withWs (\ ws -> ws { drafts = ws.drafts { orphanedDrafts = Map.singleton otherDoc.id otherDraft } })
                    (resetWorkspaceForOfflineCached session.user Nothing (initialClientState []))
            (sOffOrphanModal, _) <- runActionQueue baseEnv [AuthAct RequestLogout] stOfflineWithOrphan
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
            (sBoot401, _) <- runActionQueue envBoot401 [LifecycleAct Initialize] (initialClientState [])
            case sBoot401.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on boot 401, got: " <> show other)
            readIORef authBootDeletedRef `shouldReturn` True
            readIORef clearedBootCacheRef `shouldReturn` [session.user.id]


    describe "M33 Phase 2: Multi-tab auth sync, X-TamaTsuzura-User-Id verification, and visibility auth check" $ do
        it "decodes OK2 fetch envelopes with optional X-TamaTsuzura-User-Id and rejects mismatched response owners" $ do
            decodeFetchEnvelope "OK3\n200\nuser-alice\nW/\"abc123\"\n{\"ok\":true}"
                `shouldBe` RawFetchOk 200 (Just "user-alice") (Just "W/\"abc123\"") "{\"ok\":true}"
            decodeFetchEnvelope "OK3\n304\nuser-alice\nW/\"abc123\"\n"
                `shouldBe` RawFetchOk 304 (Just "user-alice") (Just "W/\"abc123\"") ""
            decodeFetchEnvelope "OK2\n200\nuser-alice\n{\"ok\":true}"
                `shouldBe` RawFetchOk 200 (Just "user-alice") Nothing "{\"ok\":true}"
            decodeFetchEnvelope "OK2\n204\n\n"
                `shouldBe` RawFetchOk 204 Nothing Nothing ""
            decodeFetchEnvelope "OK\n200\nlegacy"
                `shouldBe` RawFetchOk 200 Nothing Nothing "legacy"
            decodeFetchEnvelope "ERR\ntimeout"
                `shouldBe` RawFetchFailed "timeout"

            aliceUid <- expectRight (mkUserId "user-alice")
            doc <- mkSampleDocument "doc-owner-check" "文書"
            let mkAuthClient :: Maybe Text -> ApiClient
                mkAuthClient mHeaderUid = withExpectedUserId (Just aliceUid) ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Right (HttpResponse 200 (encodeStrict doc) mHeaderUid Nothing)))
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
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
                    _                                -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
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
                stAlice = withEditorDoc doc (applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right aliceSession) (initialClientState []))

            -- 1. Logout broadcasts TabAuthStateChanged Nothing
            (_, _) <- runActionQueue env [AuthAct RequestLogout] stAlice
            readIORef broadcastRef >>= (`shouldSatisfy` elem (TabAuthStateChanged Nothing))

            -- 2. Same-user TabAuthStateChanged is a no-op
            writeIORef cancelledUsersRef []
            writeIORef cmdRef []
            (sSameTab, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabAuthStateChanged (Just aliceSession.user.id)))] stAlice
            workspaceModeMaybe sSameTab `shouldBe` Just (ModeOnline aliceSession)
            readIORef cancelledUsersRef `shouldReturn` []

            -- 3. Different-user or logout TabAuthStateChanged resets workspace, cancels pending writes, emits CmdResetEditor
            (sOtherTab, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabAuthStateChanged (Just bobSession.user.id)))] stAlice
            case sOtherTab.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on cross-tab switch, got: " <> show other)
            sOtherTab.device.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            selectedDocumentMaybe sOtherTab `shouldBe` Nothing
            readIORef cancelledUsersRef `shouldReturn` [aliceSession.user.id]
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)
            readIORef cachedWritesRef `shouldReturn` []

        it "resets workspace and blocks IndexedDB caching when X-TamaTsuzura-User-Id header mismatches current user" $ do
            aliceSession <- mkSampleAuthSession "user-hdr-alice" "hdralice" (Just "アリス")
            bobDoc <- mkSampleDocument "doc-bob-secret" "ボブの秘密"
            cancelledUsersRef <- newIORef ([] :: [UserId])
            cachedWritesRef <- newIORef ([] :: [CachedDocument])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (HttpResponse 200 (encodeStrict bobDoc) (Just "user-hdr-bob") Nothing)))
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
                stAlice = applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right aliceSession) (initialClientState [])

            (sAfterMismatch, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument bobDoc.id)] stAlice
            case sAfterMismatch.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on X-TamaTsuzura-User-Id mismatch, got: " <> show other)
            sAfterMismatch.device.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            selectedDocumentMaybe sAfterMismatch `shouldBe` Nothing
            readIORef cancelledUsersRef `shouldReturn` [aliceSession.user.id]
            readIORef cachedWritesRef `shouldReturn` []
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

        it "performs lightweight /api/me check on TabBecameVisible and resets on user switch or 401" $ do
            aliceSession <- mkSampleAuthSession "user-vis-alice" "visalice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-vis-bob"   "visbob"   (Just "ボブ")
            meRespRef    <- newIORef (Right (mkHttpResponse 200 (encodeStrict aliceSession)) :: Either Text HttpResponse)
            clearedCacheRef <- newIORef ([] :: [UserId])

            (baseEnv, _, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/me") -> readIORef meRespRef
                    _                      -> pure (Left "unexpected")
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
                stAlice = applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right aliceSession) (initialClientState [])

            -- Same user on visibility resume -> remains authenticated
            (sSameVis, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stAlice
            wsSameVis <- expectWorkspace sSameVis
            workspaceModeMaybe sSameVis `shouldBe` Just (ModeOnline aliceSession)
            wsSameVis.ui.isCheckingVisibilityAuth `shouldBe` False

            -- Different user on visibility resume -> resets workspace (both via body and X-TamaTsuzura-User-Id mismatch)
            writeIORef meRespRef (Right (mkHttpResponse 200 (encodeStrict bobSession)))
            (sSwitchVis, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stAlice
            case sSwitchVis.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated when visibility check detects user switch, got: " <> show other)
            sSwitchVis.device.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab
            readIORef cmdRef >>= (`shouldSatisfy` elem CmdResetEditor)

            writeIORef meRespRef (Right (HttpResponse 200 (encodeStrict aliceSession) (Just (toText bobSession.user.id)) Nothing))
            (sHeaderSwitchVis, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stAlice
            case sHeaderSwitchVis.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on visibility X-TamaTsuzura-User-Id mismatch, got: " <> show other)
            sHeaderSwitchVis.device.lastError `shouldBe` Just jaMessages.errSessionSwitchedOtherTab

            -- Stale VisibilityAuthChecked from an older authSessionSeq must not clear current isCheckingVisibilityAuth
            let stChecking :: ClientState
                stChecking = withWs (\ ws -> ws { ui = ws.ui { isCheckingVisibilityAuth = True } }) stAlice
            (sStaleVis, _) <- runUpdateStep env (AuthAct (VisibilityAuthChecked (mkSessionSeq (stAlice.device.authSessionSeq.unWrap - 1)) (Right aliceSession))) stChecking
            wsStaleVis <- expectWorkspace sStaleVis
            wsStaleVis.ui.isCheckingVisibilityAuth `shouldBe` True

            -- resetWorkspaceForOfflineCached resets isCheckingVisibilityAuth
            wsField (.ui.isCheckingVisibilityAuth) (resetWorkspaceForOfflineCached aliceSession.user Nothing stChecking) `shouldBe` Just False

            -- 401 on visibility resume -> handleSessionExpired wipes cached_docs
            writeIORef meRespRef (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
            (sExpVis, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stAlice
            case sExpVis.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated when visibility check gets 401, got: " <> show other)
            readIORef clearedCacheRef `shouldReturn` [aliceSession.user.id]

            -- Offline cached User A revalidating online as User B clears active draft/cursor contexts
            -- and emits CmdResetEditor BEFORE caching User B's auth profile (M86 cross-user staging guard)
            draftCtxLogRef  <- newIORef ([] :: [Maybe StoredDraft])
            cursorCtxLogRef <- newIORef ([] :: [Maybe (UserId, DocumentId)])
            switchOrderRef  <- newIORef ([] :: [Text])
            let envCtx :: ClientEnv
                envCtx = env
                    { draftStorage = env.draftStorage
                        { setActiveDraftContext = \ ctx -> modifyIORef' draftCtxLogRef (<> [ctx])
                        }
                    , offlineStore = env.offlineStore
                        { setActiveCursorContext = \ ctx -> modifyIORef' cursorCtxLogRef (<> [ctx])
                        , putCachedAuthProfile   = \ cap -> modifyIORef' switchOrderRef (<> ["putAuth:" <> toText cap.user.id])
                        }
                    , sendEditorCmd = \ cmd -> do
                        case cmd of
                            CmdResetEditor -> modifyIORef' switchOrderRef (<> ["resetEditor"])
                            _              -> pure ()
                        env.sendEditorCmd cmd
                    }
                stOfflineAlice :: ClientState
                stOfflineAlice = resetWorkspaceForOfflineCached aliceSession.user Nothing (initialClientState [])
            (sRevalSwitch, _) <- runUpdateStep envCtx (AuthAct (AuthSessionRevalidated stOfflineAlice.device.authSessionSeq False (Right bobSession))) stOfflineAlice
            workspaceModeMaybe sRevalSwitch `shouldBe` Just (ModeOnline bobSession)
            readIORef draftCtxLogRef >>= (`shouldSatisfy` elem Nothing)
            readIORef cursorCtxLogRef >>= (`shouldSatisfy` elem Nothing)
            readIORef switchOrderRef >>= (`shouldBe` ["resetEditor", "putAuth:" <> toText bobSession.user.id])


    describe "M44 password visibility toggles" $ do
        it "toggles auth form password fields independently, redacts AuthFormState Show, and auto-resets on mode switch and submit" $ do
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "bad credentials" Nothing)))))
            let unauthBase :: ClientState
                unauthBase =
                    (withDev (\ d -> d
                        { connectionStatus    = ConnOnline
                        , registrationEnabled = True
                        }) (initialClientState bundledExtensions))
                        { session = SessionUnauthenticated emptyAuthFormState Nothing False
                        }

            -- 1. AuthFormState Show redacts raw password and confirmation inputs
            (stTyped, _) <- runActionQueue env
                [ AuthAct (SwitchAuthMode AuthModeRegister)
                , AuthAct (UpdateAuthUsername "alice_m44")
                , AuthAct (UpdateAuthPassword "secret-auth-pw-123")
                , AuthAct (UpdateAuthPasswordConfirm "secret-confirm-pw-456")
                ]
                unauthBase
            let shownAuth :: Text
                shownAuth = Txt.pack (show stTyped.session)
            shownAuth `shouldSatisfy` (not . Txt.isInfixOf "secret-auth-pw-123")
            shownAuth `shouldSatisfy` (not . Txt.isInfixOf "secret-confirm-pw-456")
            shownAuth `shouldSatisfy` Txt.isInfixOf "<redacted>"

            -- 2. Register mode toggles password and confirmation independently; mode switch resets both
            (stRegToggled, _) <- runActionQueue env
                [ AuthAct ToggleAuthPasswordVisibility
                , AuthAct ToggleAuthPasswordConfirmVisibility
                ]
                stTyped
            case stRegToggled.session of
                SessionUnauthenticated form _ _ -> do
                    form.showPassword `shouldBe` True
                    form.showPasswordConfirm `shouldBe` True
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            (stRegOneOff, _) <- runUpdateStep env (AuthAct ToggleAuthPasswordVisibility) stRegToggled
            case stRegOneOff.session of
                SessionUnauthenticated form _ _ -> do
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` True
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            (stSwitchedLogin, _) <- runUpdateStep env (AuthAct (SwitchAuthMode AuthModeLogin)) stRegToggled
            case stSwitchedLogin.session of
                SessionUnauthenticated form _ _ -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 3. In login mode, confirm toggle is ignored; password toggle works and SwitchAuthMode resets it
            (stLoginToggled, _) <- runActionQueue env
                [ AuthAct ToggleAuthPasswordVisibility
                , AuthAct ToggleAuthPasswordConfirmVisibility
                ]
                stSwitchedLogin
            case stLoginToggled.session of
                SessionUnauthenticated form _ _ -> do
                    form.showPassword `shouldBe` True
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 4. Submitting login resets showPassword immediately and blocks toggles while isSubmitting
            (stSubmitting, _) <- runUpdateStep env (AuthAct SubmitAuthForm) stLoginToggled
            case stSubmitting.session of
                SessionUnauthenticated form _ _ -> do
                    form.isSubmitting `shouldBe` True
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            (stBlockedToggle, _) <- runUpdateStep env (AuthAct ToggleAuthPasswordVisibility) stSubmitting
            case stBlockedToggle.session of
                SessionUnauthenticated form _ _ -> form.showPassword `shouldBe` False
                other                           -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 5. applyAuthSubmitted error keeps visibility flags False even if set before call
            let stManualShow :: ClientState
                stManualShow = unauthBase
                    { session = SessionUnauthenticated emptyAuthFormState
                        { showPassword        = True
                        , showPasswordConfirm = True
                        }
                        Nothing
                        False
                    }
                stAfterErr :: ClientState
                stAfterErr = applyAuthSubmitted jaMessages (mkSessionSeq 0) AuthModeLogin (Left (ClientNetworkError "offline")) stManualShow
            case stAfterErr.session of
                SessionUnauthenticated form _ _ -> do
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 6. applyHealthResult with registrationEnabled=False forces login mode and resets both visibility flags
            let closedHealth :: HealthStatus
                closedHealth = HealthStatus
                    { status              = "ok"
                    , registrationEnabled = False
                    }
                stHealthDisabled :: ClientState
                stHealthDisabled = applyHealthResult jaMessages (Right closedHealth) stRegToggled
            case stHealthDisabled.session of
                SessionUnauthenticated form _ _ -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.passwordConfirmInput `shouldBe` ""
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 7. SubmitAuthForm in register mode resets both flags (both normal submit and registration-disabled fallback)
            (stRegValid, _) <- runActionQueue env
                [ AuthAct (UpdateAuthPassword "secret-auth-pw-123")
                , AuthAct (UpdateAuthPasswordConfirm "secret-auth-pw-123")
                , AuthAct ToggleAuthPasswordVisibility
                , AuthAct ToggleAuthPasswordConfirmVisibility
                ]
                stTyped
            (stRegSubmitting, _) <- runUpdateStep env (AuthAct SubmitAuthForm) stRegValid
            case stRegSubmitting.session of
                SessionUnauthenticated form _ _ -> do
                    form.isSubmitting `shouldBe` True
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            (stRegFallback, _) <- runUpdateStep env (AuthAct SubmitAuthForm)
                (withDev (setRegistrationEnabled False) stRegValid)
            case stRegFallback.session of
                SessionUnauthenticated form _ _ -> do
                    form.mode `shouldBe` AuthModeLogin
                    form.showPassword `shouldBe` False
                    form.showPasswordConfirm `shouldBe` False
                other -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

        it "toggles all three account settings password fields independently and resets on close, submit, and response" $ do
            authBase <- mkAuthenticatedState
            newSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            (envOk, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict newSession))))
            (envBadCur, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "bad current" (Just "current_password"))))))

            -- 1. Toggles ignored while modal is closed
            (stClosedToggle, _) <- runActionQueue envOk
                [ AccountSettingsAct ToggleCurrentPasswordVisibility
                , AccountSettingsAct ToggleNewPasswordVisibility
                , AccountSettingsAct ToggleNewPasswordConfirmVisibility
                ]
                authBase
            wsClosedToggle <- expectWorkspace stClosedToggle
            wsClosedToggle.account.accountSettings.showCurrentPassword `shouldBe` False
            wsClosedToggle.account.accountSettings.showNewPassword `shouldBe` False
            wsClosedToggle.account.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 2. Independent toggling when open
            (stOpen, _) <- runActionQueue envOk
                [ AccountSettingsAct ToggleAccountSettings
                , AccountSettingsAct (InputCurrentPassword "cur-pass-123")
                , AccountSettingsAct (InputNewPassword "new-pass-456")
                , AccountSettingsAct (InputNewPasswordConfirm "new-pass-456")
                , AccountSettingsAct ToggleCurrentPasswordVisibility
                , AccountSettingsAct ToggleNewPasswordConfirmVisibility
                ]
                authBase
            wsOpen <- expectWorkspace stOpen
            wsOpen.account.accountSettings.showCurrentPassword `shouldBe` True
            wsOpen.account.accountSettings.showNewPassword `shouldBe` False
            wsOpen.account.accountSettings.showNewPasswordConfirm `shouldBe` True

            -- 3. Blocked while busy
            let stBusy :: ClientState
                stBusy = withWs (\ ws -> ws { account = ws.account { accountSettings = ws.account.accountSettings { isSavingProfile = True } } }) stOpen
            (stBusyAfter, _) <- runUpdateStep envOk (AccountSettingsAct ToggleNewPasswordVisibility) stBusy
            wsBusyAfter <- expectWorkspace stBusyAfter
            wsBusyAfter.account.accountSettings.showNewPassword `shouldBe` False

            -- 4. Closing modal resets all visibility flags
            (stClosed, _) <- runUpdateStep envOk (AccountSettingsAct ToggleAccountSettings) stOpen
            wsClosed <- expectWorkspace stClosed
            wsClosed.account.accountSettings.showCurrentPassword `shouldBe` False
            wsClosed.account.accountSettings.showNewPassword `shouldBe` False
            wsClosed.account.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 5. SubmitChangePassword resets all flags immediately and PasswordChanged (401 current_password and 200) keeps them False
            (stSubmittingPw, _) <- runUpdateStep envBadCur (AccountSettingsAct SubmitChangePassword) stOpen
            wsSubmittingPw <- expectWorkspace stSubmittingPw
            wsSubmittingPw.account.accountSettings.isChangingPassword `shouldBe` True
            wsSubmittingPw.account.accountSettings.showCurrentPassword `shouldBe` False
            wsSubmittingPw.account.accountSettings.showNewPassword `shouldBe` False
            wsSubmittingPw.account.accountSettings.showNewPasswordConfirm `shouldBe` False

            (stBadCurDone, _) <- runActionQueue envBadCur [AccountSettingsAct SubmitChangePassword] stOpen
            wsBadCurDone <- expectWorkspace stBadCurDone
            wsBadCurDone.account.accountSettings.showCurrentPassword `shouldBe` False
            wsBadCurDone.account.accountSettings.showNewPassword `shouldBe` False
            wsBadCurDone.account.accountSettings.showNewPasswordConfirm `shouldBe` False

            (stGoodDone, _) <- runActionQueue envOk [AccountSettingsAct SubmitChangePassword] stOpen
            wsGoodDone <- expectWorkspace stGoodDone
            wsGoodDone.account.accountSettings.showCurrentPassword `shouldBe` False
            wsGoodDone.account.accountSettings.showNewPassword `shouldBe` False
            wsGoodDone.account.accountSettings.showNewPasswordConfirm `shouldBe` False

            -- 6. Session expiration resets account settings modal and all visibility flags
            let stSessionExpired :: ClientState
                stSessionExpired = applySessionExpired jaMessages stOpen
            settingsModalTabMaybe stSessionExpired `shouldBe` Nothing
            case stSessionExpired.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on session expiry, got: " <> show other)
            wsField (.account.accountSettings) stSessionExpired `shouldBe` Nothing

        it "renders accessible per-field password toggles with safe attributes across auth screen and account modal" $ do
            authBase <- mkAuthenticatedState
            let renderStateHtml :: ClientState -> Text
                renderStateHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                regDefault :: ClientState
                regDefault =
                    (withDev (\ d -> d
                        { connectionStatus    = ConnOnline
                        , registrationEnabled = True
                        }) (initialClientState bundledExtensions))
                        { session = SessionUnauthenticated (emptyAuthFormState { mode = AuthModeRegister }) Nothing False
                        }

                regPwShown :: ClientState
                regPwShown =
                    regDefault
                        { session = SessionUnauthenticated emptyAuthFormState
                            { mode         = AuthModeRegister
                            , showPassword = True
                            }
                            Nothing
                            False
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
                accShown = withWs (\ ws -> ws
                    { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                    , account = ws.account
                        { accountSettings = emptyAccountSettingsState
                        { showNewPassword = True
                        }
                        }
                    }) authBase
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
                    { session = SessionUnauthenticated emptyAuthFormState
                        { mode         = AuthModeLogin
                        , isSubmitting = True
                        }
                        Nothing
                        False
                    }
                htmlSubmitting :: Text
                htmlSubmitting = renderStateHtml submittingAuth

                busyAcc :: ClientState
                busyAcc = withWs (\ ws -> ws
                    { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                    , account = ws.account
                        { accountSettings = emptyAccountSettingsState
                        { isChangingPassword = True
                        }
                        }
                    }) authBase
                htmlBusyAcc :: Text
                htmlBusyAcc = renderStateHtml busyAcc
            assertToggleDisabled "パスワードを表示" htmlSubmitting
            assertToggleDisabled "現在のパスワードを表示" htmlBusyAcc
            assertToggleDisabled "新しいパスワードを表示" htmlBusyAcc
            assertToggleDisabled "新しいパスワード（確認）を表示" htmlBusyAcc


    describe "M71 Phase 1 (Storage Usage, Local Cache Clear, Trash Auto-Expiration)" $ do
        it "builds storage-usage and trash-retention requests, decodes LocalCacheUsage, and formats JA/EN helpers" $ do
            csrf <- mkSampleCsrfToken
            let reqUsage :: HttpRequest
                reqUsage = buildGetStorageUsageRequest defaultApiBaseUrl
            reqUsage.method `shouldBe` MethodGet
            reqUsage.url `shouldBe` "/api/me/storage-usage"

            reqRet <- expectRight (buildUpdateTrashRetentionRequest defaultApiBaseUrl csrf (UpdateTrashRetentionRequest (Just 30)))
            reqRet.method `shouldBe` MethodPut
            reqRet.url `shouldBe` "/api/me/trash-retention"
            lookup csrfHeaderName reqRet.headers `shouldBe` Just (toText csrf)
            buildUpdateTrashRetentionRequest defaultApiBaseUrl csrf (UpdateTrashRetentionRequest (Just 0)) `shouldSatisfy` isLeftEither
            buildUpdateTrashRetentionRequest defaultApiBaseUrl csrf (UpdateTrashRetentionRequest (Just 3651)) `shouldSatisfy` isLeftEither

            let rawLocalJson :: Text
                rawLocalJson = "{\"ok\":true,\"cachedDocCount\":4,\"cachedBytes\":4096,\"draftCount\":2,\"pendingSaveCount\":1,\"conflictCount\":0,\"browserUsageBytes\":20480,\"browserQuotaBytes\":10485760}"
            decodedLocal <- expectRight (decodeLocalCacheUsageJson rawLocalJson)
            decodedLocal.cachedDocCount `shouldBe` 4
            decodedLocal.cachedBytes `shouldBe` 4096
            decodedLocal.draftCount `shouldBe` 2
            decodedLocal.pendingSaveCount `shouldBe` 1
            decodedLocal.browserUsageBytes `shouldBe` Just 20480
            decodedLocal.browserQuotaBytes `shouldBe` Just 10485760
            decodeLocalCacheUsageJson "{\"ok\":false,\"error\":\"idb failed\"}" `shouldSatisfy` isLeftEither

            computeQuotaPercent 0 100 `shouldBe` 0
            computeQuotaPercent 79 100 `shouldBe` 79
            computeQuotaPercent 80 100 `shouldBe` 80
            computeQuotaPercent 95 100 `shouldBe` 95
            computeQuotaPercent 150 100 `shouldBe` 100

            let tDel :: UTCTime
                tDel = sampleUtcTime
                tDay3 :: UTCTime
                tDay3 = addUTCTime (3 * 86400) tDel
                tDay6Half :: UTCTime
                tDay6Half = addUTCTime (6 * 86400 + 43200) tDel
                tExpired :: UTCTime
                tExpired = addUTCTime (7 * 86400) tDel
            computeTrashRemainingDays tDel 7 tDel `shouldBe` 7
            -- Clock skew (nowUtc slightly earlier than deletedAt) is clamped to retentionDays
            computeTrashRemainingDays tDel 7 (addUTCTime (-3600) tDel) `shouldBe` 7
            computeTrashRemainingDays tDel 7 tDay3 `shouldBe` 4
            computeTrashRemainingDays tDel 7 tDay6Half `shouldBe` 1
            computeTrashRemainingDays tDel 7 tExpired `shouldBe` 0

            formatStorageBytes 512 `shouldBe` "512 B"
            formatStorageBytes 2048 `shouldBe` "2.0 KiB"
            formatStorageBytes (3 * 1024 * 1024) `shouldBe` "3.0 MiB"
            formatStorageDocsRatio jaMessages 12 3 2000 `shouldBe` "15 / 2000 件（稼働中 12・ゴミ箱 3）"
            formatStorageDocsRatio enMessages 12 3 2000 `shouldBe` "15 / 2000 docs (12 active, 3 in Trash)"
            formatTrashRemainingBadge jaMessages 5 `shouldBe` "あと5日で削除"
            formatTrashRemainingBadge enMessages 5 `shouldBe` "5 days left"
            formatTrashRemainingBadge enMessages 1 `shouldBe` "1 day left"
            formatTrashRemainingBadge jaMessages 0 `shouldBe` "本日中に期限切れ"
            formatTrashRemainingBadge enMessages 0 `shouldBe` "Expires today"

        it "fetches storage usage and local cache on Account modal open, warns at >=80%, clears local cache while preserving drafts/pending, and updates trash retention with list badges" $ do
            authBase <- mkAuthenticatedState
            docActive <- mkSampleDocument "doc-m71-act" "Active Doc"
            docTrashed <- withDocDeletedAt (Just sampleUtcTime) <$> mkSampleDocument "doc-m71-trash" "Trashed Doc"
            qMaxDocs100 <- expectRight (mkPositiveInt 100)
            qMaxStorage1M <- expectRight (mkPositiveInt64 1000000)
            qMaxRevs1000 <- expectRight (mkPositiveInt 1000)
            qRet7 <- expectRight (mkTrashRetentionDays 7)
            let nowTwoDaysLater :: UTCTime
                nowTwoDaysLater = addUTCTime (5 * 86400) sampleUtcTime
                usage85 :: StorageUsageResponse
                usage85 = StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt 80
                    , trashedDocuments            = clampNonNegativeInt 5
                    , maxDocumentsPerUser         = qMaxDocs100
                    , activeBytes                 = clampNonNegativeInt64 800000
                    , trashedBytes                = clampNonNegativeInt64 50000
                    , preferencesBytes            = clampNonNegativeInt64 2000
                    , totalBytes                  = clampNonNegativeInt64 852000
                    , maxTotalStorageBytesPerUser = qMaxStorage1M
                    , maxRevisionsPerDocument     = qMaxRevs1000
                    , trashRetentionDays          = Nothing
                    }
                retResp7 :: TrashRetentionResponse
                retResp7 = TrashRetentionResponse
                    { trashRetentionDays = Just qRet7
                    , purgedCount        = zeroNonNegativeInt
                    }
                mockLocalUsage :: LocalCacheUsage
                mockLocalUsage = LocalCacheUsage
                    { cachedDocCount    = 3
                    , cachedBytes       = 12288
                    , draftCount        = 1
                    , pendingSaveCount  = 1
                    , conflictCount     = 0
                    , browserUsageBytes = Just 65536
                    , browserQuotaBytes = Just 104857600
                    }

            clearedRef <- newIORef (0 :: Int)
            let routerHandler :: HttpRequest -> IO (Either Text HttpResponse)
                routerHandler req
                    | req.method == MethodGet && req.url == "/api/me/storage-usage" =
                        pure (Right (mkHttpResponse 200 (encodeStrict usage85)))
                    | req.method == MethodPut && req.url == "/api/me/trash-retention" =
                        pure (Right (mkHttpResponse 200 (encodeStrict retResp7)))
                    | otherwise =
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docTrashed] 1))))

            (baseEnv, reqRef, _) <- mkMockClientEnv routerHandler
            let env :: ClientEnv
                env = baseEnv
                    { getCurrentUtcTime = pure nowTwoDaysLater
                    , offlineStore = noopOfflineStore
                        { readLocalCacheUsage = \ _ -> do
                            cnt <- readIORef clearedRef
                            pure $ Right $
                                if cnt > 0
                                    then mockLocalUsage { cachedDocCount = 0, cachedBytes = 0 }
                                    else mockLocalUsage
                        , clearUserCachedDocsChecked = \ _ -> do
                            modifyIORef' clearedRef (+ 1)
                            pure (Right ())
                        }
                    }

            aliceUid <- mkSampleUserId "user-alice"
            let sampleDraft :: StoredDraft
                sampleDraft = StoredDraft
                    { docId         = docActive.id
                    , ownerId       = Just aliceUid
                    , titleInput    = "Unsent Draft"
                    , body          = DocumentBody "Protected unsent draft body"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docActive.updatedAt
                    , savedAt       = sampleUtcTime
                    }
                samplePending :: PendingSyncSave
                samplePending = PendingSyncSave
                    { docId         = docActive.id
                    , ownerId       = aliceUid
                    , title         = docActive.title
                    , body          = docActive.body
                    , format        = docActive.format
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = docActive.revision
                    , baseUpdatedAt = Just docActive.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                seededState :: ClientState
                seededState = withEditorDoc docActive
                    (withWs (\ ws -> ws
                        { list   = ws.list
                            { documentSummaries = [toDocumentSummary docTrashed]
                            , filterState       = withFilterStatus StatusTrashed defaultFilterState
                            }
                        , drafts = ws.drafts { storedDrafts = Map.singleton docActive.id sampleDraft }
                        , cache  = ws.cache
                            { cachedDocLru       = lruCacheSingleton docActive.id (CachedDocument aliceUid docActive sampleUtcTime)
                            , cachedDocSummaries = Map.singleton docActive.id (toCachedDocumentSummary (CachedDocument aliceUid docActive sampleUtcTime))
                            }
                        , sync   = ws.sync { pendingSaves = Map.singleton docActive.id samplePending }
                        }) authBase)

            -- 1. Opening Account Settings fetches storage usage + local cache usage and renders 80% warning + revision limit
            (stOpened, _) <- runActionQueue env [AccountSettingsAct ToggleAccountSettings] seededState
            wsOpened <- expectWorkspace stOpened
            settingsModalTabMaybe stOpened `shouldBe` Just SettingsTabAccount
            asyncReadyMaybe wsOpened.account.accountSettings.storageUsage `shouldBe` Just usage85
            asyncReadyMaybe wsOpened.account.accountSettings.localCacheUsage `shouldBe` Just mockLocalUsage
            let modalHtmlJa :: Text
                modalHtmlJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpened (viewClient jaMessages stOpened)))
                modalHtmlEn :: Text
                modalHtmlEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpened (viewClient enMessages stOpened)))
            modalHtmlJa `shouldSatisfy` Txt.isInfixOf "tt-storage-quota-warning"
            modalHtmlJa `shouldSatisfy` Txt.isInfixOf "85 / 100 件（稼働中 80・ゴミ箱 5）"
            modalHtmlJa `shouldSatisfy` Txt.isInfixOf "最大 1000 件 / 文書"
            modalHtmlJa `shouldSatisfy` Txt.isInfixOf "キャッシュ済み: 3 件"
            modalHtmlEn `shouldSatisfy` Txt.isInfixOf "Storage Usage & Quotas"
            modalHtmlEn `shouldSatisfy` Txt.isInfixOf "85 / 100 docs (80 active, 5 in Trash)"
            modalHtmlEn `shouldSatisfy` Txt.isInfixOf "Up to 1000 revisions / doc"

            -- 2. Confirming local cache clear wipes cachedDocuments/cachedDocSummaries while preserving storedDrafts, pendingSaves & selectedDocument
            (stCleared, _) <- runActionQueue env [AccountSettingsAct RequestClearLocalCache, AccountSettingsAct ConfirmClearLocalCache] stOpened
            wsCleared <- expectWorkspace stCleared
            clearedCount <- readIORef clearedRef
            clearedCount `shouldBe` 1
            lruNull wsCleared.cache.cachedDocLru `shouldBe` True
            Map.null wsCleared.cache.cachedDocSummaries `shouldBe` True
            Map.member docActive.id wsCleared.drafts.storedDrafts `shouldBe` True
            Map.member docActive.id wsCleared.sync.pendingSaves `shouldBe` True
            selectedDocumentMaybe stCleared `shouldBe` Just docActive
            fmap (.cachedDocCount) (asyncReadyMaybe wsCleared.account.accountSettings.localCacheUsage) `shouldBe` Just 0

            -- 3. Selecting 7-day trash retention and saving updates state and renders remaining-days badge (2 days left -> soon warning!)
            (stSavedRet, _) <- runActionQueue env [AccountSettingsAct (SelectTrashRetentionDays (Just 7)), AccountSettingsAct SubmitTrashRetention] stCleared
            wsSavedRet <- expectWorkspace stSavedRet
            wsSavedRet.account.trashRetentionDays `shouldBe` Just 7
            wsSavedRet.account.accountSettings.trashRetentionDraft `shouldBe` Just 7
            reqs <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/trash-retention") reqs `shouldBe` True
            fmap (.trashRetentionDays) (asyncReadyMaybe wsSavedRet.account.accountSettings.storageUsage) `shouldBe` Just (Just qRet7)
            let listHtmlJa :: Text
                listHtmlJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSavedRet (viewClient jaMessages stSavedRet)))
                listHtmlEn :: Text
                listHtmlEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSavedRet (viewClient enMessages stSavedRet)))
            listHtmlJa `shouldSatisfy` Txt.isInfixOf "tt-doc-trash-expiry-soon"
            listHtmlJa `shouldSatisfy` Txt.isInfixOf "あと2日で削除"
            listHtmlEn `shouldSatisfy` Txt.isInfixOf "2 days left"

        it "M71 Phase 2: manages active sessions, supports offline read-only Account Settings, and handles self-service account deletion" $ do
            authBase <- mkAuthenticatedState
            csrf <- mkSampleCsrfToken
            sidCur <- expectRight (mkSessionId "sess-current-1")
            sidPhone <- expectRight (mkSessionId "sess-phone-2")
            sidTablet <- expectRight (mkSessionId "sess-tablet-3")
            delPw <- expectRight (mkPassword "valid-delete-pass-1")

            -- 1. Pure request builders for sessions and account deletion
            let reqList = buildListActiveSessionsRequest defaultApiBaseUrl
                reqDelOne = buildRevokeSessionByIdRequest defaultApiBaseUrl csrf sidPhone
                reqRevokeOthers = buildRevokeOtherSessionsRequest defaultApiBaseUrl csrf
                reqDelAccount = buildDeleteAccountRequest defaultApiBaseUrl csrf (DeleteAccountRequest delPw)
            (reqList.method, reqList.url) `shouldBe` (MethodGet, "/api/auth/sessions")
            (reqDelOne.method, reqDelOne.url) `shouldBe` (MethodDelete, "/api/auth/sessions/sess-phone-2")
            (reqRevokeOthers.method, reqRevokeOthers.url) `shouldBe` (MethodPost, "/api/auth/sessions/revoke-others")
            (reqDelAccount.method, reqDelAccount.url) `shouldBe` (MethodPost, "/api/me/delete")

            qMaxDocs2000 <- expectRight (mkPositiveInt 2000)
            qMaxStorage100M <- expectRight (mkPositiveInt64 104857600)
            qMaxRevs1000 <- expectRight (mkPositiveInt 1000)
            let sessCur :: ActiveSessionInfo
                sessCur = ActiveSessionInfo
                    { sessionId        = sidCur
                    , createdAt        = sampleUtcTime
                    , lastAccessedAt   = sampleLaterUtcTime
                    , expiresAt        = addUTCTime (7 * 86400) sampleLaterUtcTime
                    , userAgentSummary = Just "Chrome on macOS"
                    , createdIp        = Just "203.0.113.10"
                    , lastSeenIp       = Just "203.0.113.10"
                    , isCurrent        = True
                    }
                sessPhone :: ActiveSessionInfo
                sessPhone = ActiveSessionInfo
                    { sessionId        = sidPhone
                    , createdAt        = sampleUtcTime
                    , lastAccessedAt   = sampleUtcTime
                    , expiresAt        = addUTCTime (7 * 86400) sampleUtcTime
                    , userAgentSummary = Just "Safari on iPhone"
                    , createdIp        = Just "198.51.100.5"
                    , lastSeenIp       = Just "198.51.100.6"
                    , isCurrent        = False
                    }
                sessTablet :: ActiveSessionInfo
                sessTablet = ActiveSessionInfo
                    { sessionId        = sidTablet
                    , createdAt        = sampleUtcTime
                    , lastAccessedAt   = sampleUtcTime
                    , expiresAt        = addUTCTime (7 * 86400) sampleUtcTime
                    , userAgentSummary = Just "Firefox on Linux"
                    , createdIp        = Nothing
                    , lastSeenIp       = Nothing
                    , isCurrent        = False
                    }
                usageOk :: StorageUsageResponse
                usageOk = StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt 2
                    , trashedDocuments            = zeroNonNegativeInt
                    , maxDocumentsPerUser         = qMaxDocs2000
                    , activeBytes                 = clampNonNegativeInt64 1024
                    , trashedBytes                = zeroNonNegativeInt64
                    , preferencesBytes            = clampNonNegativeInt64 64
                    , totalBytes                  = clampNonNegativeInt64 1088
                    , maxTotalStorageBytesPerUser = qMaxStorage100M
                    , maxRevisionsPerDocument     = qMaxRevs1000
                    , trashRetentionDays          = Nothing
                    }

            clearedOfflineRef <- newIORef (0 :: Int)
            (env0, reqRef, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/me/storage-usage") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict usageOk)))
                    (MethodGet, "/api/auth/sessions") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (ActiveSessionListResponse [sessCur, sessPhone, sessTablet]))))
                    (MethodDelete, "/api/auth/sessions/sess-phone-2") ->
                        pure (Right (mkHttpResponse 204 ""))
                    (MethodPost, "/api/auth/sessions/revoke-others") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (RevokeSessionsResponse (clampNonNegativeInt 1)))))
                    (MethodPost, "/api/me/delete") ->
                        case req.body of
                            Just b | BS.isInfixOf "wrong-delete-pw" b ->
                                pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "bad pw" (Just "current_password")))))
                            _ ->
                                pure (Right (mkHttpResponse 204 ""))
                    _ -> pure (Left ("unexpected: " <> req.url))
            let mockLocal :: LocalCacheUsage
                mockLocal = LocalCacheUsage
                    { cachedDocCount    = 2
                    , cachedBytes       = 4096
                    , draftCount        = 1
                    , pendingSaveCount  = 0
                    , conflictCount     = 0
                    , browserUsageBytes = Nothing
                    , browserQuotaBytes = Nothing
                    }
                env :: ClientEnv
                env = env0
                    { offlineStore = env0.offlineStore
                        { readLocalCacheUsage  = \ _ -> pure (Right mockLocal)
                        , clearUserOfflineData = \ _ -> modifyIORef' clearedOfflineRef (+ 1)
                        }
                    }

            -- 2. Opening Account Settings fetches active sessions and renders JA & EN device cards
            (stOpen, _) <- runActionQueue env [AccountSettingsAct ToggleAccountSettings] authBase
            wsOpen <- expectWorkspace stOpen
            wsOpen.account.accountSettings.activeSessions `shouldSatisfy` hasAsyncLoadedOnce
            fmap length (asyncReadyMaybe wsOpen.account.accountSettings.activeSessions) `shouldBe` Just 3
            let openHtmlJa :: Text
                openHtmlJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpen (viewClient jaMessages stOpen)))
                openHtmlEn :: Text
                openHtmlEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpen (viewClient enMessages stOpen)))
            openHtmlJa `shouldSatisfy` Txt.isInfixOf "Chrome on macOS"
            openHtmlJa `shouldSatisfy` Txt.isInfixOf "Safari on iPhone"
            openHtmlJa `shouldSatisfy` Txt.isInfixOf "現在の端末"
            openHtmlJa `shouldSatisfy` Txt.isInfixOf "現在の端末以外をすべてサインアウト"
            openHtmlJa `shouldSatisfy` Txt.isInfixOf "アカウントの削除（退会）"
            openHtmlEn `shouldSatisfy` Txt.isInfixOf "This device"
            openHtmlEn `shouldSatisfy` Txt.isInfixOf "Sign out all other devices"
            openHtmlEn `shouldSatisfy` Txt.isInfixOf "Delete Account"

            -- 3. Single session revoke removes only sessPhone, keeping sessCur & sessTablet; stale ActiveSessionsLoaded is ignored!
            let staleFetchSeq :: ReqSeq SessionsFetchTag
                staleFetchSeq = wsOpen.account.accountSettings.sessionsFetchSeq
            (stAfterOne, _) <- runActionQueue env [AccountSettingsAct (RevokeActiveSession sidPhone)] stOpen
            wsAfterOne <- expectWorkspace stAfterOne
            fmap (map (.sessionId)) (asyncReadyMaybe wsAfterOne.account.accountSettings.activeSessions) `shouldBe` Just [sidCur, sidTablet]
            statusNoticeMessage stAfterOne `shouldBe` Just jaMessages.accountStorageUi.noticeSessionRevoked
            (stAfterStale, _) <- runActionQueue env
                [AccountSettingsAct (ActiveSessionsLoaded stAfterOne.device.authSessionSeq staleFetchSeq (Right (ActiveSessionListResponse [sessCur, sessPhone, sessTablet])))]
                stAfterOne
            wsAfterStale <- expectWorkspace stAfterStale
            fmap (map (.sessionId)) (asyncReadyMaybe wsAfterStale.account.accountSettings.activeSessions) `shouldBe` Just [sidCur, sidTablet]

            -- 4. Revoke other sessions keeps current device signed in, enforces mutual exclusion of confirm prompts, and clears remaining other sessions
            (stRevokeOthersPrompt, _) <- runActionQueue env [AccountSettingsAct RequestRevokeAllSessions, AccountSettingsAct RequestRevokeOtherSessions] stAfterStale
            wsRevokeOthersPrompt <- expectWorkspace stRevokeOthersPrompt
            wsRevokeOthersPrompt.account.accountSettings.confirmRevokeOthers `shouldBe` True
            wsRevokeOthersPrompt.account.accountSettings.confirmRevokeAll `shouldBe` False
            (stAfterOthers, _) <- runActionQueue env [AccountSettingsAct ConfirmRevokeOtherSessions] stRevokeOthersPrompt
            wsAfterOthers <- expectWorkspace stAfterOthers
            fmap (map (.sessionId)) (asyncReadyMaybe wsAfterOthers.account.accountSettings.activeSessions) `shouldBe` Just [sidCur]
            currentAuthSession stAfterOthers `shouldSatisfy` isJust
            statusNoticeMessage stAfterOthers `shouldBe` Just (formatOtherSessionsRevokedNotice jaMessages 1)

            -- 5. Offline cached user can open Account Settings in read-only mode (0 HTTP calls, reads local cache, blocks mutations);
            -- isLoggingOut blocks opening Account Settings
            (stBlockedLogout, _) <- runActionQueue env [AccountSettingsAct ToggleAccountSettings] (withWs (\ ws -> ws { ui = ws.ui { isLoggingOut = True } }) authBase)
            settingsModalTabMaybe stBlockedLogout `shouldBe` Nothing
            writeIORef reqRef []
            let offlineCachedSt :: ClientState
                offlineCachedSt = withDev (\ d -> d { networkStatus = NetworkOffline })
                    (modifyWorkspaceMode (ModeOffline . authModeUserProfile) authBase)
            (stOfflineOpen, _) <- runActionQueue env
                [ AccountSettingsAct ToggleAccountSettings
                , AccountSettingsAct (InputAccountDisplayName "OfflineEdit")
                , AccountSettingsAct SubmitAccountProfile
                , AccountSettingsAct RequestRevokeOtherSessions
                , AccountSettingsAct RequestRevokeAllSessions
                , AccountSettingsAct (InputDeleteAccountPassword "valid-delete-pass-1")
                , AccountSettingsAct RequestDeleteAccount
                ]
                offlineCachedSt
            wsOfflineOpen <- expectWorkspace stOfflineOpen
            settingsModalTabMaybe stOfflineOpen `shouldBe` Just SettingsTabAccount
            asyncReadyMaybe wsOfflineOpen.account.accountSettings.localCacheUsage `shouldBe` Just mockLocal
            wsOfflineOpen.account.accountSettings.confirmRevokeOthers `shouldBe` False
            wsOfflineOpen.account.accountSettings.confirmRevokeAll `shouldBe` False
            wsOfflineOpen.account.accountSettings.confirmDeleteAccount `shouldBe` False
            readIORef reqRef >>= (`shouldBe` [])
            let offlineModalJa :: Text
                offlineModalJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOfflineOpen (viewClient jaMessages stOfflineOpen)))
                offlineModalEn :: Text
                offlineModalEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOfflineOpen (viewClient enMessages stOfflineOpen)))
            offlineModalJa `shouldSatisfy` Txt.isInfixOf "tt-account-offline-banner"
            offlineModalJa `shouldSatisfy` Txt.isInfixOf "キャッシュ済み: 2 件"
            offlineModalEn `shouldSatisfy` Txt.isInfixOf "Viewing in offline mode."

            -- 6. Self-service account deletion: Show redacts password, empty password rejected inline, wrong password 401 renders inline error & keeps session, valid 204 wipes offline store & logs out
            (stDelEmpty, _) <- runActionQueue env [AccountSettingsAct RequestDeleteAccount] stAfterOthers
            wsDelEmpty <- expectWorkspace stDelEmpty
            wsDelEmpty.account.accountSettings.confirmDeleteAccount `shouldBe` False
            wsDelEmpty.account.accountSettings.deleteAccountError `shouldSatisfy` isJust

            (stDelTyped, _) <- runActionQueue env
                [ AccountSettingsAct (InputDeleteAccountPassword "wrong-delete-pw")
                , AccountSettingsAct ToggleDeleteAccountPasswordVisibility
                ]
                stAfterOthers
            wsDelTyped <- expectWorkspace stDelTyped
            wsDelTyped.account.accountSettings.showDeleteAccountPassword `shouldBe` True
            Txt.pack (show wsDelTyped.account.accountSettings) `shouldSatisfy` (not . Txt.isInfixOf "wrong-delete-pw")

            (stDelWrong, _) <- runActionQueue env [AccountSettingsAct RequestDeleteAccount, AccountSettingsAct ConfirmDeleteAccount] stDelTyped
            wsDelWrong <- expectWorkspace stDelWrong
            currentAuthSession stDelWrong `shouldSatisfy` isJust
            wsDelWrong.account.accountSettings.deleteAccountPasswordInput `shouldBe` ""
            wsDelWrong.account.accountSettings.showDeleteAccountPassword `shouldBe` False
            wsDelWrong.account.accountSettings.deleteAccountError `shouldBe` Just jaMessages.errCurrentPasswordIncorrect
            let delErrHtml :: Text
                delErrHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDelWrong (viewClient jaMessages stDelWrong)))
            delErrHtml `shouldSatisfy` Txt.isInfixOf "tt-account-delete-error"
            delErrHtml `shouldSatisfy` Txt.isInfixOf jaMessages.errCurrentPasswordIncorrect

            (stDeleted, _) <- runActionQueue env
                [ AccountSettingsAct (InputDeleteAccountPassword "valid-delete-pass-1")
                , AccountSettingsAct RequestDeleteAccount
                , AccountSettingsAct ConfirmDeleteAccount
                ]
                stDelWrong
            case stDeleted.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after account delete, got: " <> show other)
            readIORef clearedOfflineRef >>= (`shouldBe` 1)
            statusNoticeMessage stDeleted `shouldBe` Just jaMessages.accountStorageUi.noticeAccountDeleted


    describe "M71 Phase 3 read-only public share link management and public viewer" $ do
        it "parses/formats /shared/<token> routes, derives subdirectory AppBasePath, and builds share API requests" $ do
            tok <- expectRight (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd")
            docId <- expectRight (mkDocumentId "doc-share-api-1")
            csrf <- mkSampleCsrfToken
            pc <- expectRight (mkSharePasscode "pass-2026")
            let subBase :: AppBasePath
                subBase = resolveAppBasePath "/editor" "" "/editor/"

            deriveAppBaseFromPathname ("/shared/" <> toText tok) `shouldBe` defaultAppBasePath
            deriveAppBaseFromPathname ("/editor/shared/" <> toText tok) `shouldBe` subBase
            parseAppRoute defaultAppBasePath ("/shared/" <> toText tok) `shouldBe` ParsedRoute (RouteShared tok)
            parseAppRoute subBase ("/editor/shared/" <> toText tok) `shouldBe` ParsedRoute (RouteShared tok)
            parseAppRoute defaultAppBasePath "/shared/too-short" `shouldBe` InvalidSharedRoute "too-short"
            formatAppRoute defaultAppBasePath (RouteShared tok) `shouldBe` ("/shared/" <> toText tok)
            formatAppRoute subBase (RouteShared tok) `shouldBe` ("/editor/shared/" <> toText tok)
            buildShareAbsoluteUrl "https://example.com/" subBase tok
                `shouldBe` ("https://example.com/editor/shared/" <> toText tok)

            let rGet :: HttpRequest
                rGet = buildGetDocumentShareRequest defaultApiBaseUrl docId
                rUpsert :: HttpRequest
                rUpsert = buildUpsertDocumentShareRequest defaultApiBaseUrl csrf docId
                    UpsertDocumentShareRequest
                        { expiresAt      = Just sampleLaterUtcTime
                        , passcodeUpdate = SetPasscode pc
                        , rotateToken    = True
                        }
                rDel :: HttpRequest
                rDel = buildDeleteDocumentShareRequest defaultApiBaseUrl csrf docId
                rPub :: HttpRequest
                rPub = buildGetPublicSharedDocumentRequest defaultApiBaseUrl tok
                rUnlock :: HttpRequest
                rUnlock = buildUnlockPublicSharedDocumentRequest defaultApiBaseUrl tok (UnlockSharedDocumentRequest pc)
            rGet.method `shouldBe` MethodGet
            rGet.url `shouldBe` "/api/documents/doc-share-api-1/share"
            rUpsert.method `shouldBe` MethodPut
            rUpsert.url `shouldBe` "/api/documents/doc-share-api-1/share"
            lookup csrfHeaderName rUpsert.headers `shouldBe` Just (toText csrf)
            rDel.method `shouldBe` MethodDelete
            rDel.url `shouldBe` "/api/documents/doc-share-api-1/share"
            lookup csrfHeaderName rDel.headers `shouldBe` Just (toText csrf)
            rPub.method `shouldBe` MethodGet
            rPub.url `shouldBe` ("/api/public/shared/" <> toText tok)
            rUnlock.method `shouldBe` MethodPost
            rUnlock.url `shouldBe` ("/api/public/shared/" <> toText tok <> "/unlock")

        it "manages document share modal lifecycle (guards, create/passcode/rotate/stop, copy, Show redaction, JA/EN views)" $ do
            doc <- mkSampleDocument "doc-share-ui-1" "共有リンク文書"
            tok1 <- expectRight (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-1111")
            tok2 <- expectRight (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-2222")
            copiedRef <- newIORef ([] :: [Text])
            let share1 :: DocumentShareInfo
                share1 = DocumentShareInfo
                    { token       = tok1
                    , expiresAt   = Just (addUTCTime (7 * 86400) sampleLaterUtcTime)
                    , hasPasscode = True
                    , isExpired   = False
                    , createdAt   = sampleLaterUtcTime
                    , updatedAt   = sampleLaterUtcTime
                    }
                share2 :: DocumentShareInfo
                share2 = DocumentShareInfo
                    { token       = tok2
                    , expiresAt   = share1.expiresAt
                    , hasPasscode = share1.hasPasscode
                    , isExpired   = share1.isExpired
                    , createdAt   = share1.createdAt
                    , updatedAt   = share1.updatedAt
                    }
                statusNone :: DocumentShareStatusResponse
                statusNone = ShareNotShared
                status1 :: DocumentShareStatusResponse
                status1 = ShareActive share1
                status2 :: DocumentShareStatusResponse
                status2 = ShareActive share2

            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-share-ui-1/share") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict statusNone)))
                    (MethodPut, "/api/documents/doc-share-ui-1/share") ->
                        case Aeson.decodeStrict' =<< req.body :: Maybe UpsertDocumentShareRequest of
                            Just bodyReq | bodyReq.rotateToken ->
                                pure (Right (mkHttpResponse 200 (encodeStrict status2)))
                            _ ->
                                pure (Right (mkHttpResponse 200 (encodeStrict status1)))
                    (MethodDelete, "/api/documents/doc-share-ui-1/share") ->
                        pure (Right (mkHttpResponse 204 BS.empty))
                    _ ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { copyText = \ txt -> modifyIORef' copiedRef (\ xs -> xs <> [txt]) >> pure (Right ())
                        }
                    }
            authBase <- mkAuthenticatedState
            let stDoc :: ClientState
                stDoc = applyDocumentCreated jaMessages (Right doc) authBase

            -- Offline and trashed guards prevent opening share modal
            (stOfflineErr, _) <- runActionQueue env [ShareAct ShareOpenModal] (withDev (\ d -> d { networkStatus = NetworkOffline }) stDoc)
            isShareModalOpen stOfflineErr `shouldBe` False
            stOfflineErr.device.lastError `shouldBe` Just jaMessages.shareUi.errShareRequiresOnline
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
                stTrashed :: ClientState
                stTrashed = applyDocumentCreated jaMessages (Right trashedDoc) authBase
            (stTrashedErr, _) <- runActionQueue env [ShareAct ShareOpenModal] stTrashed
            isShareModalOpen stTrashedErr `shouldBe` False
            stTrashedErr.device.lastError `shouldBe` Just jaMessages.shareUi.errShareTrashedDocument

            -- Open share modal online -> loads unshared status
            (stOpen, _) <- runActionQueue env [ShareAct ShareOpenModal] stDoc
            wsOpen <- expectWorkspace stOpen
            isShareModalOpen stOpen `shouldBe` True
            wsOpen.transfer.shareModal.loading `shouldBe` False
            wsOpen.transfer.shareModal.status `shouldBe` Just statusNone

            -- Short passcode rejected inline without HTTP request; Show redacts passcode input and ShareAction
            writeIORef reqRef []
            (stShortPc, _) <- runActionQueue env
                [ ShareAct (ShareInputPasscode "abc")
                , ShareAct ShareSubmit
                ]
                stOpen
            wsShortPc <- expectWorkspace stShortPc
            wsShortPc.transfer.shareModal.modalError `shouldSatisfy` isJust
            readIORef reqRef >>= (`shouldBe` [])
            Txt.pack (show wsShortPc.transfer.shareModal) `shouldSatisfy` (not . Txt.isInfixOf "abc")
            Txt.pack (show (ShareAct (ShareInputPasscode "secret-share-pw")))
                `shouldSatisfy` (not . Txt.isInfixOf "secret-share-pw")

            -- Valid passcode + 7d expiry creates share, clears passcode input, renders JA & EN modal views
            (stCreated, _) <- runActionQueue env
                [ ShareAct (ShareSelectExpiry ShareExpiry7d)
                , ShareAct (ShareInputPasscode "share-secret-2026")
                , ShareAct ShareSubmit
                ]
                stShortPc
            wsCreated <- expectWorkspace stCreated
            wsCreated.transfer.shareModal.status `shouldBe` Just status1
            wsCreated.transfer.shareModal.passcodeInput `shouldBe` ""
            statusNoticeMessage stCreated `shouldBe` Just jaMessages.shareUi.noticeShareCreated
            let modalJa :: Text
                modalJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCreated (viewClient jaMessages stCreated)))
                modalEn :: Text
                modalEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCreated (viewClient enMessages stCreated)))
            modalJa `shouldSatisfy` Txt.isInfixOf "tt-share-modal"
            modalJa `shouldSatisfy` Txt.isInfixOf "data-modal-close=\"true\""
            modalJa `shouldSatisfy` Txt.isInfixOf (toText tok1)
            modalJa `shouldSatisfy` Txt.isInfixOf jaMessages.shareUi.statusActive
            modalEn `shouldSatisfy` Txt.isInfixOf enMessages.shareUi.statusActive

            -- Copy URL calls clipboard with formatted route
            (stCopied, _) <- runActionQueue env [ShareAct ShareCopyUrl] stCreated
            wsCopied <- expectWorkspace stCopied
            wsCopied.transfer.shareModal.copiedNotice `shouldBe` True
            readIORef copiedRef >>= (`shouldBe` ["/shared/" <> toText tok1])

            -- Rotate & stop confirmations are mutually exclusive; rotate updates token; stop clears share
            (stRotPrompt, _) <- runActionQueue env [ShareAct ShareRequestStop, ShareAct ShareRequestRotate] stCopied
            wsRotPrompt <- expectWorkspace stRotPrompt
            wsRotPrompt.transfer.shareModal.confirmRotate `shouldBe` True
            wsRotPrompt.transfer.shareModal.confirmStop `shouldBe` False
            (stRotated, _) <- runActionQueue env [ShareAct ShareConfirmRotate] stRotPrompt
            wsRotated <- expectWorkspace stRotated
            fmap (.token) (wsRotated.transfer.shareModal.status >>= (.share)) `shouldBe` Just tok2
            statusNoticeMessage stRotated `shouldBe` Just jaMessages.shareUi.noticeShareRotated

            (stStopped, _) <- runActionQueue env [ShareAct ShareRequestStop, ShareAct ShareConfirmStop] stRotated
            wsStopped <- expectWorkspace stStopped
            wsStopped.transfer.shareModal.status `shouldBe` Just statusNone
            statusNoticeMessage stStopped `shouldBe` Just jaMessages.shareUi.noticeShareStopped

        it "boots directly into unauthenticated read-only public viewer on /shared/<token>, unlocks passcode, toggles writing direction, and exits cleanly" $ do
            tok <- expectRight (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-pub1")
            pubTitle <- expectRight (mkDocumentTitle "公開小説の冒頭")
            pubBody <- expectRight (mkDocumentBody "# 第一章\n\nこれは｜漢字《かんじ》の本文です。")
            let pubDoc :: PublicSharedDocument
                pubDoc = PublicSharedDocument
                    { title     = pubTitle
                    , body      = pubBody
                    , format    = FormatMarkdown
                    , updatedAt = sampleLaterUtcTime
                    , expiresAt = Nothing
                    }
                lockedResp :: PublicSharedDocumentResponse
                lockedResp = ShareLocked Nothing
                unlockedResp :: PublicSharedDocumentResponse
                unlockedResp = ShareUnlocked pubDoc

            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodGet, u) | u == "/api/public/shared/" <> toText tok ->
                        pure (Right (mkHttpResponse 200 (encodeStrict lockedResp)))
                    (MethodPost, u) | u == "/api/public/shared/" <> toText tok <> "/unlock" ->
                        case Aeson.decodeStrict' =<< req.body :: Maybe UnlockSharedDocumentRequest of
                            Just (UnlockSharedDocumentRequest pc) -> do
                                expectedPc <- expectRight (mkSharePasscode "open-2026")
                                if pc == expectedPc
                                    then pure (Right (mkHttpResponse 200 (encodeStrict unlockedResp)))
                                    else pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "wrong passcode" (Just "passcode")))))
                            Nothing ->
                                pure (Right (mkHttpResponse 400 (encodeStrict (mkApiError ErrValidation "bad json" Nothing))))
                    (MethodGet, "/api/health") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                    (MethodGet, "/api/me") ->
                        pure (Right (mkHttpResponse 401 (encodeStrict (mkApiError ErrUnauthorized "unauthenticated" Nothing))))
                    _ ->
                        pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            -- 1. Boot on /shared/<tok> opens passcode gate without loading private workspace
            let stInit :: ClientState
                stInit = initialClientState bundledExtensions
            (stBoot, _) <- runActionQueue baseEnv [LifecycleAct (InitialRouteLoaded ("/shared/" <> toText tok))] stInit
            case publicShareViewMaybe stBoot of
                Nothing -> expectationFailure "Expected SessionPublicShare after /shared/<token>"
                Just pv -> do
                    pv.token `shouldBe` Just tok
                    case pv.phase of
                        PublicSharePasscodeLocked _ -> pure ()
                        other -> expectationFailure ("Expected PublicSharePasscodeLocked, got: " <> show other)
                    publicShareDocumentMaybe pv `shouldBe` Nothing
            -- OfflineAuthProfileLoaded must NOT leak into authenticated workspace while viewing public share
            offlineSess <- mkSampleAuthSession "user-pub-iso" "pubiso" Nothing
            let cachedProf :: CachedAuthProfile
                cachedProf = CachedAuthProfile
                    { user             = offlineSess.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Nothing
                    }
            (stAfterOfflineEvt, _) <- runActionQueue baseEnv
                [AuthAct (OfflineAuthProfileLoaded stBoot.device.authSessionSeq sampleLaterUtcTime (Right (Just cachedProf)))]
                stBoot
            publicShareViewMaybe stAfterOfflineEvt `shouldSatisfy` isJust
            let gateJa :: Text
                gateJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stAfterOfflineEvt (viewClient jaMessages stAfterOfflineEvt)))
                gateEn :: Text
                gateEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stAfterOfflineEvt (viewClient enMessages stAfterOfflineEvt)))
            gateJa `shouldSatisfy` Txt.isInfixOf "tt-public-passcode-card"
            gateJa `shouldSatisfy` Txt.isInfixOf "tt-header-brand-icon"
            gateJa `shouldSatisfy` Txt.isInfixOf "src=\"/icons/icon-64.png\""
            gateJa `shouldSatisfy` Txt.isInfixOf jaMessages.shareUi.publicPasscodeTitle
            gateEn `shouldSatisfy` Txt.isInfixOf enMessages.shareUi.publicPasscodeTitle

            -- 2. Wrong passcode returns 401 -> inline error, input cleared, Show redacts passcode
            (stWrongPc, _) <- runActionQueue baseEnv
                [ ShareAct (SharePublicInputPasscode "wrong-pc")
                , ShareAct SharePublicTogglePasscodeVisibility
                ]
                stAfterOfflineEvt
            Txt.pack (show (publicShareViewMaybe stWrongPc)) `shouldSatisfy` (not . Txt.isInfixOf "wrong-pc")
            (stWrongResp, _) <- runActionQueue baseEnv [ShareAct SharePublicSubmitUnlock] stWrongPc
            case fmap (.phase) (publicShareViewMaybe stWrongResp) of
                Just (PublicSharePasscodeLocked gate) -> do
                    gate.unlockError `shouldBe` Just jaMessages.shareUi.publicInvalidPasscode
                    gate.passcodeInput `shouldBe` ""
                other -> expectationFailure ("Expected PublicSharePasscodeLocked with error, got: " <> show other)

            -- 3. Correct passcode unlocks read-only view, updates browser title, toggles vertical writing
            (stUnlocked, _) <- runActionQueue baseEnv
                [ ShareAct (SharePublicInputPasscode "open-2026")
                , ShareAct SharePublicSubmitUnlock
                ]
                stWrongResp
            fmap (.phase) (publicShareViewMaybe stUnlocked) `shouldBe` Just (PublicShareReady pubDoc)
            (publicShareViewMaybe stUnlocked >>= publicShareDocumentMaybe) `shouldBe` Just pubDoc
            computeBrowserTitle jaMessages stUnlocked `shouldBe` "公開小説の冒頭 - TamaTsuzura"
            let docHtml :: Text
                docHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stUnlocked (viewClient jaMessages stUnlocked)))
            docHtml `shouldSatisfy` Txt.isInfixOf "tt-public-share-article"
            docHtml `shouldSatisfy` Txt.isInfixOf "公開小説の冒頭"
            docHtml `shouldSatisfy` Txt.isInfixOf "<ruby class=\"tt-md-ruby\">漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby>"
            docHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-editor-pane")
            docHtml `shouldSatisfy` (not . Txt.isInfixOf "<textarea")

            (stVert, _) <- runActionQueue baseEnv [ShareAct SharePublicToggleWritingDirection] stUnlocked
            fmap (.writingDirection) (publicShareViewMaybe stVert) `shouldBe` Just WritingVertical
            let vertHtml :: Text
                vertHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stVert (viewClient jaMessages stVert)))
            vertHtml `shouldSatisfy` Txt.isInfixOf "tt-public-share-article-vertical"
            vertHtml `shouldSatisfy` Txt.isInfixOf "tt-public-share-preview-vertical"
            vertHtml `shouldSatisfy` Txt.isInfixOf "tt-md-preview-vertical"

            -- 3b. Public display settings modal shows reader-only settings (no version-info / auth sync tabs or buttons) and blocks OpenVersionInfoModal
            (stPubDisp, _) <- runActionQueue baseEnv [DisplayAct ToggleDisplaySettings, VersionInfoAct OpenVersionInfoModal] stVert
            settingsModalTabMaybe stPubDisp `shouldBe` Just SettingsTabDisplay
            let pubDispHtml :: Text
                pubDispHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPubDisp (viewClient jaMessages stPubDisp)))
            pubDispHtml `shouldSatisfy` Txt.isInfixOf "tt-settings-display-public"
            pubDispHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-version-trigger-btn")
            pubDispHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-settings-sync-shortcut")
            pubDispHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-sync-display-on")

            -- 3c. PopState from an authenticated dirty document to /shared/<invalid> prompts confirmation instead of entering immediately,
            --     and entering /shared/<tok> clears selectedDocument and blocks workspace shortcuts/palette
            authDoc <- mkSampleDocument "doc-pop-dirty" "未保存文書"
            authBase <- mkAuthenticatedState
            (stDirtyAuthed, _) <- runActionQueue baseEnv
                [DocumentsAct (UpdateDraftTitle "編集中タイトル")]
                (applyDocumentCreated jaMessages (Right authDoc) authBase)
            (stPromptBad, _) <- runActionQueue baseEnv [LifecycleAct (BrowserPopState "/shared/bad")] stDirtyAuthed
            publicShareViewMaybe stPromptBad `shouldBe` Nothing
            pendingNavigationMaybe stPromptBad `shouldBe` Just (NavPopStateInvalidShared "/shared/bad")
            (stEnteredFromClean, _) <- runActionQueue baseEnv [LifecycleAct (BrowserPopState ("/shared/" <> toText tok)), PaletteAct ToggleCommandPalette] (applyDocumentCreated jaMessages (Right authDoc) authBase)
            publicShareViewMaybe stEnteredFromClean `shouldSatisfy` isJust
            selectedDocumentMaybe stEnteredFromClean `shouldBe` Nothing
            isCommandPaletteOpen stEnteredFromClean `shouldBe` False

            -- 4. Invalid /shared/<short> renders not-found view (JA & EN) without API call
            writeIORef reqRef []
            (stNotFound, _) <- runActionQueue baseEnv [LifecycleAct (InitialRouteLoaded "/shared/bad")] stInit
            fmap (.phase) (publicShareViewMaybe stNotFound) `shouldBe` Just PublicShareNotFound
            readIORef reqRef >>= (`shouldBe` [])
            let nfJa :: Text
                nfJa = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stNotFound (viewClient jaMessages stNotFound)))
                nfEn :: Text
                nfEn = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stNotFound (viewClient enMessages stNotFound)))
            nfJa `shouldSatisfy` Txt.isInfixOf jaMessages.shareUi.publicNotFoundTitle
            nfEn `shouldSatisfy` Txt.isInfixOf enMessages.shareUi.publicNotFoundTitle

            -- 5. Exit public share view returns to normal app auth flow
            (stExited, _) <- runActionQueue baseEnv [ShareAct SharePublicExit] stVert
            publicShareViewMaybe stExited `shouldBe` Nothing
            case stExited.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after public share exit, got: " <> show other)

    describe "M80 Phase 1 (RF-API-05): TrashRetentionResponse in-place patch and conditional storage-usage refresh" $ do
        it "patches storageUsage.trashRetentionDays in-place with zero extra requests when purgedCount == 0, and refreshes GET /api/me/storage-usage when purgedCount > 0" $ do
            authBase <- mkAuthenticatedState
            qMaxDocs100 <- expectRight (mkPositiveInt 100)
            qMaxStorage1M <- expectRight (mkPositiveInt64 1000000)
            qMaxRevs1000 <- expectRight (mkPositiveInt 1000)
            qRet30 <- expectRight (mkTrashRetentionDays 30)
            qRet7 <- expectRight (mkTrashRetentionDays 7)
            let initialUsage :: StorageUsageResponse
                initialUsage = StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt 10
                    , trashedDocuments            = clampNonNegativeInt 4
                    , maxDocumentsPerUser         = qMaxDocs100
                    , activeBytes                 = clampNonNegativeInt64 10000
                    , trashedBytes                = clampNonNegativeInt64 4000
                    , preferencesBytes            = clampNonNegativeInt64 500
                    , totalBytes                  = clampNonNegativeInt64 14500
                    , maxTotalStorageBytesPerUser = qMaxStorage1M
                    , maxRevisionsPerDocument     = qMaxRevs1000
                    , trashRetentionDays          = Nothing
                    }
                refreshedUsage :: StorageUsageResponse
                refreshedUsage = initialUsage
                    { trashedDocuments   = clampNonNegativeInt 1
                    , trashedBytes       = clampNonNegativeInt64 1000
                    , totalBytes         = clampNonNegativeInt64 11500
                    , trashRetentionDays = Just qRet7
                    }
            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me/storage-usage") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict refreshedUsage)))
                _ ->
                    pure (Left ("unexpected: " <> req.url))
            let stOpen :: ClientState
                stOpen = withWs
                    (\ ws -> ws
                        { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                        , account = ws.account
                            { accountSettings = ws.account.accountSettings
                            { storageUsage           = AsyncReady initialUsage
                            , isSavingTrashRetention = True
                            }
                            }
                        }
                    )
                    authBase
                seqNo :: SessionSeq
                seqNo = stOpen.device.authSessionSeq

            -- 1. purgedCount == 0 patches storageUsage.trashRetentionDays in-place without calling GET /api/me/storage-usage
            writeIORef reqRef []
            let noPurgeResp :: TrashRetentionResponse
                noPurgeResp = TrashRetentionResponse
                    { trashRetentionDays = Just qRet30
                    , purgedCount        = zeroNonNegativeInt
                    }
            (stNoPurge, _) <- runActionQueue env
                [ AccountSettingsAct (TrashRetentionSaved seqNo sampleLaterUtcTime (Right noPurgeResp)) ]
                stOpen
            wsNoPurge <- expectWorkspace stNoPurge
            wsNoPurge.account.trashRetentionDays `shouldBe` Just 30
            wsNoPurge.account.accountSettings.trashRetentionDraft `shouldBe` Just 30
            wsNoPurge.account.accountSettings.isSavingTrashRetention `shouldBe` False
            wsNoPurge.account.accountSettings.panelError `shouldBe` Nothing
            asyncReadyMaybe wsNoPurge.account.accountSettings.storageUsage
                `shouldBe` Just (initialUsage { activeDocuments = initialUsage.activeDocuments, trashRetentionDays = Just qRet30 })
            readIORef reqRef >>= (`shouldBe` [])

            -- 2. purgedCount > 0 triggers background GET /api/me/storage-usage and updates counts via StorageUsageLoaded
            writeIORef reqRef []
            let purgedResp :: TrashRetentionResponse
                purgedResp = TrashRetentionResponse
                    { trashRetentionDays = Just qRet7
                    , purgedCount        = clampNonNegativeInt 3
                    }
            (stPurged, _) <- runActionQueue env
                [ AccountSettingsAct (TrashRetentionSaved seqNo sampleLaterUtcTime (Right purgedResp)) ]
                stNoPurge
            wsPurged <- expectWorkspace stPurged
            wsPurged.account.trashRetentionDays `shouldBe` Just 7
            wsPurged.account.accountSettings.trashRetentionDraft `shouldBe` Just 7
            wsPurged.account.accountSettings.isSavingTrashRetention `shouldBe` False
            asyncReadyMaybe wsPurged.account.accountSettings.storageUsage `shouldBe` Just refreshedUsage
            reqsAfterPurge <- readIORef reqRef
            map (\ r -> (r.method, r.url)) reqsAfterPurge `shouldBe` [(MethodGet, "/api/me/storage-usage")]

        it "skips redundant GET /api/me on short TabBecameHidden -> TabBecameVisible (< 60s) and checks after >= 60s (M85 P-SYNC-02)" $ do
            aliceSession <- mkSampleAuthSession "user-m85-cool" "alice_cool" (Just "Alice")
            nowRef <- newIORef sampleUtcTime
            meCallsRef <- newIORef (0 :: Int)
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me") -> do
                    modifyIORef' meCallsRef (+ 1)
                    pure (Right (mkHttpResponse 200 (encodeStrict aliceSession)))
                _ ->
                    pure (Right (mkHttpResponse 200 "{}"))
            let env :: ClientEnv
                env = baseEnv { getCurrentUtcTime = readIORef nowRef }
                stAuthed :: ClientState
                stAuthed = applyAuthSessionChecked jaMessages (mkSessionSeq 0) (Right aliceSession) (initialClientState [])

            -- Encode keepalive option only when True (backward-compatible default)
            let metaNoKa :: Text
                metaNoKa = encodeFetchMetaJsonWithOptions "PUT" [("Accept", "application/json")] 30000 False
                metaKa :: Text
                metaKa = encodeFetchMetaJsonWithOptions "PUT" [("Accept", "application/json")] 30000 True
            metaNoKa `shouldBe` encodeFetchMetaJson "PUT" [("Accept", "application/json")] 30000
            Txt.isInfixOf "\"keepalive\":true" metaNoKa `shouldBe` False
            Txt.isInfixOf "\"keepalive\":true" metaKa `shouldBe` True

            -- 1. Hide at t=0, resume at t=15s (< 60s cooldown): zero GET /api/me calls
            (stHidden1, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stAuthed
            wsHidden1 <- expectWorkspace stHidden1
            wsHidden1.ui.lastHiddenAt `shouldBe` Just sampleUtcTime
            writeIORef reqRef []
            writeIORef nowRef (addUTCTime 15 sampleUtcTime)
            (stVisShort, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stHidden1
            wsVisShort <- expectWorkspace stVisShort
            wsVisShort.ui.isCheckingVisibilityAuth `shouldBe` False
            wsVisShort.ui.lastHiddenAt `shouldBe` Nothing
            readIORef meCallsRef >>= (`shouldBe` 0)
            readIORef reqRef >>= (`shouldBe` [])

            -- 2. Hide at t=15s, resume at t=80s (elapsed 65s >= 60s): triggers GET /api/me and prefs/cursor sync
            (stHidden2, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stVisShort
            writeIORef reqRef []
            writeIORef nowRef (addUTCTime 80 sampleUtcTime)
            (stVisLong, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stHidden2
            wsVisLong <- expectWorkspace stVisLong
            wsVisLong.ui.isCheckingVisibilityAuth `shouldBe` False
            readIORef meCallsRef >>= (`shouldBe` 1)
            seenUrls <- map (.url) <$> readIORef reqRef
            seenUrls `shouldSatisfy` elem "/api/me"

            -- 3. Degraded ConnError bypasses < 60s cooldown on resume and restores ConnOnline
            let stDegraded :: ClientState
                stDegraded = withDev (\ d -> d { connectionStatus = ConnError "degraded" }) stVisLong
            (stHidden3, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stDegraded
            writeIORef reqRef []
            writeIORef nowRef (addUTCTime 85 sampleUtcTime)
            (stVisRecovered, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stHidden3
            stVisRecovered.device.connectionStatus `shouldBe` ConnOnline
            readIORef meCallsRef >>= (`shouldBe` 2)

            -- 4. ModeOffline workspace probes isBrowserOnline on TabBecameVisible and revalidates immediately when online
            let stModeOff :: ClientState
                stModeOff = resetWorkspaceForOfflineCached aliceSession.user Nothing (initialClientState [])
                envOnline :: ClientEnv
                envOnline = env { offlineStore = env.offlineStore { isBrowserOnline = pure True } }
            (stModeOffResumed, _) <- runActionQueue envOnline [LifecycleAct TabBecameVisible] stModeOff
            workspaceModeMaybe stModeOffResumed `shouldBe` Just (ModeOnline aliceSession)
            readIORef meCallsRef >>= (`shouldBe` 3)

        it "performs 1-shot short Doze retry on transient GET /api/me network error when navigator.onLine is True (M85 P-SYNC-03)" $ do
            session <- mkSampleAuthSession "user-m85-doze" "alice_doze" (Just "Alice")
            let cachedProf :: CachedAuthProfile
                cachedProf = CachedAuthProfile session.user sampleUtcTime (Just (addUTCTime 3600 sampleUtcTime))
            meAttemptRef <- newIORef (0 :: Int)
            delaysRef <- newIORef ([] :: [Int])
            onlineRef <- newIORef True
            (baseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me") -> do
                    attempt <- (+ 1) <$> readIORef meAttemptRef
                    writeIORef meAttemptRef attempt
                    if attempt == 1
                        then pure (Left "ERR_NETWORK_CHANGED (Doze wake)")
                        else pure (Right (mkHttpResponse 200 (encodeStrict session)))
                _ ->
                    pure (Right (mkHttpResponse 200 "{}"))
            let env :: ClientEnv
                env = baseEnv
                    { delayMs      = \ ms -> modifyIORef' delaysRef (<> [ms])
                    , offlineStore = baseEnv.offlineStore
                        { isBrowserOnline       = readIORef onlineRef
                        , loadCachedAuthProfile = pure (Right (Just cachedProf))
                        }
                    }

            -- 1. Boot GET /api/me recovers on 2nd attempt after 900ms delay without falling back to ModeOffline toast
            (stBoot, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState [])
            workspaceModeMaybe stBoot `shouldBe` Just (ModeOnline session)
            statusNoticeMessage stBoot `shouldBe` Nothing
            readIORef meAttemptRef >>= (`shouldBe` 2)
            readIORef delaysRef >>= (`shouldSatisfy` elem 900)

            -- 2. Offline revalidation recovers on 2nd attempt when navigator.onLine is True
            writeIORef meAttemptRef 0
            writeIORef delaysRef []
            let stOffline :: ClientState
                stOffline = resetWorkspaceForOfflineCached session.user Nothing (initialClientState [])
            (stReval, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline)] stOffline
            workspaceModeMaybe stReval `shouldBe` Just (ModeOnline session)
            readIORef meAttemptRef >>= (`shouldBe` 2)
            readIORef delaysRef >>= (`shouldBe` [900])

            -- 3. Genuinely offline (isBrowserOnline == False) skips 900ms Doze retry delay and falls back immediately in 1 attempt
            writeIORef onlineRef False
            writeIORef meAttemptRef 0
            writeIORef delaysRef []
            (stTrueOff, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState [])
            workspaceModeMaybe stTrueOff `shouldBe` Just (ModeOffline session.user)
            readIORef meAttemptRef >>= (`shouldBe` 1)
            readIORef delaysRef >>= (`shouldSatisfy` notElem 900)

            -- 4. 30-second client timeout is excluded from Doze retry even when isBrowserOnline == True (no 60.9s double wait)
            timeoutAttemptRef <- newIORef (0 :: Int)
            timeoutDelaysRef <- newIORef ([] :: [Int])
            (timeoutBaseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me") -> do
                    modifyIORef' timeoutAttemptRef (+ 1)
                    pure (Left "Request timed out after 30000ms")
                _ ->
                    pure (Right (mkHttpResponse 200 "{}"))
            let timeoutEnv :: ClientEnv
                timeoutEnv = timeoutBaseEnv
                    { delayMs      = \ ms -> modifyIORef' timeoutDelaysRef (<> [ms])
                    , offlineStore = timeoutBaseEnv.offlineStore
                        { isBrowserOnline       = pure True
                        , loadCachedAuthProfile = pure (Right (Just cachedProf))
                        }
                    }
            (stTimeoutOff, _) <- runActionQueue timeoutEnv [LifecycleAct Initialize] (initialClientState [])
            workspaceModeMaybe stTimeoutOff `shouldBe` Just (ModeOffline session.user)
            readIORef timeoutAttemptRef >>= (`shouldBe` 1)
            readIORef timeoutDelaysRef >>= (`shouldSatisfy` notElem 900)

    describe "M92 Phase 2: on-demand per-document storage usage UI, pagination, filtering, and document jump" $ do
        it "builds per-document storage usage requests, formats JA/EN labels, never auto-fetches when collapsed, and loads/filters/paginates/jumps on demand" $ do
            -- 1. Pure request builder & JA/EN formatters
            lim20 <- expectRight (mkListLimit 20)
            off40 <- expectRight (mkListOffset 40)
            let builtReq :: HttpRequest
                builtReq = buildGetDocumentStorageUsageRequest defaultApiBaseUrl StatusTrashed lim20 off40
            builtReq.method `shouldBe` MethodGet
            builtReq.url `shouldBe` "/api/me/storage-usage/documents?status=trashed&limit=20&offset=40"

            formatDocStorageSummary jaMessages 20 45 1048576
                `shouldBe` "上位 20 / 45 件を表示中（合計 1.0 MiB）"
            formatDocStorageSummary jaMessages 3 3 2048
                `shouldBe` "全 3 件（合計 2.0 KiB）"
            formatDocStorageSummary enMessages 20 45 1048576
                `shouldBe` "Showing top 20 of 45 documents (Total 1.0 MiB)"
            formatDocStorageSummary enMessages 1 1 512
                `shouldBe` "1 document (Total 512 B)"
            formatDocStorageItemBreakdown jaMessages 1024 65536 12
                `shouldBe` "現在: 1.0 KiB / 過去リビジョン等: 64.0 KiB・12 リビジョン"
            formatDocStorageItemBreakdown enMessages 1024 65536 1
                `shouldBe` "Current: 1.0 KiB / History etc.: 64.0 KiB · 1 revision"
            formatDocStorageItemBreakdown enMessages 1024 65536 12
                `shouldBe` "Current: 1.0 KiB / History etc.: 64.0 KiB · 12 revisions"

            -- 2. Prepare mock server responses
            authBase <- mkAuthenticatedState
            docId1 <- expectRight (mkDocumentId "m92-doc-heavy")
            docId2 <- expectRight (mkDocumentId "m92-doc-trash")
            title1 <- expectRight (mkDocumentTitle "Heavy Revisions Doc")
            title2 <- expectRight (mkDocumentTitle "Trashed Big Doc")
            rev5 <- expectRight (mkRevisionNumber 5)
            folderArchive <- expectRight (mkFolderPath "archive")
            qMaxDocs <- expectRight (mkPositiveInt 5000)
            qMaxBytes <- expectRight (mkPositiveInt64 268435456)
            qMaxRevs <- expectRight (mkPositiveInt 5000)
            let summaryUsage :: StorageUsageResponse
                summaryUsage = StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt 1
                    , trashedDocuments            = clampNonNegativeInt 1
                    , maxDocumentsPerUser         = qMaxDocs
                    , activeBytes                 = clampNonNegativeInt64 80000
                    , trashedBytes                = clampNonNegativeInt64 20000
                    , preferencesBytes            = clampNonNegativeInt64 512
                    , totalBytes                  = clampNonNegativeInt64 100512
                    , maxTotalStorageBytesPerUser = qMaxBytes
                    , maxRevisionsPerDocument     = qMaxRevs
                    , trashRetentionDays          = Nothing
                    }
                item1 :: DocumentStorageUsageItem
                item1 = DocumentStorageUsageItem
                    { id           = docId1
                    , title        = title1
                    , format       = FormatMarkdown
                    , folder       = Just folderArchive
                    , deletedAt    = Nothing
                    , revision     = rev5
                    , updatedAt    = sampleUtcTime
                    , storageBytes = clampNonNegativeInt64 80000
                    , currentBytes = clampNonNegativeInt64 2000
                    , historyBytes = clampNonNegativeInt64 78000
                    }
                item2 :: DocumentStorageUsageItem
                item2 = DocumentStorageUsageItem
                    { id           = docId2
                    , title        = title2
                    , format       = FormatPlainText
                    , folder       = Nothing
                    , deletedAt    = Just sampleUtcTime
                    , revision     = initialRevisionNumber
                    , updatedAt    = sampleUtcTime
                    , storageBytes = clampNonNegativeInt64 20000
                    , currentBytes = clampNonNegativeInt64 19000
                    , historyBytes = clampNonNegativeInt64 1000
                    }
                page1Items :: [DocumentStorageUsageItem]
                page1Items =
                    item1
                        : [ DocumentStorageUsageItem
                                { id           = fromRight docId1 (mkDocumentId ("m92-doc-pad-" <> Txt.pack (show idx)))
                                , title        = title1
                                , format       = FormatMarkdown
                                , folder       = Nothing
                                , deletedAt    = Nothing
                                , revision     = initialRevisionNumber
                                , updatedAt    = sampleUtcTime
                                , storageBytes = clampNonNegativeInt64 1000
                                , currentBytes = clampNonNegativeInt64 500
                                , historyBytes = clampNonNegativeInt64 500
                                }
                          | idx <- [1 .. 19 :: Int]
                          ]
                page1Res :: DocumentStorageUsageListResponse
                page1Res = DocumentStorageUsageListResponse
                    { documents         = page1Items
                    , total             = clampNonNegativeInt 22
                    , totalStorageBytes = clampNonNegativeInt64 120000
                    }
                -- Simulate concurrent insert shifting a duplicate onto the final short page (2 items < 20, total=22 -> 21 unique):
                -- docStorageUsageHasMore MUST become False so Load More cannot loop forever.
                page2Res :: DocumentStorageUsageListResponse
                page2Res = DocumentStorageUsageListResponse
                    { documents         = [item1, item2]
                    , total             = clampNonNegativeInt 22
                    , totalStorageBytes = clampNonNegativeInt64 120000
                    }
                trashedRes :: DocumentStorageUsageListResponse
                trashedRes = DocumentStorageUsageListResponse
                    { documents         = [item2]
                    , total             = clampNonNegativeInt 1
                    , totalStorageBytes = clampNonNegativeInt64 20000
                    }
                sampleDoc1 :: Document
                sampleDoc1 = Document
                    { summary = DocumentSummary
                        { id        = docId1
                        , title     = title1
                        , format    = FormatMarkdown
                        , folder    = Just folderArchive
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = rev5
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "current body"
                    }

            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/me/storage-usage") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict summaryUsage)))
                (MethodGet, "/api/auth/sessions") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (ActiveSessionListResponse []))))
                (MethodGet, "/api/me/storage-usage/documents?status=all&limit=20&offset=0") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict page1Res)))
                (MethodGet, "/api/me/storage-usage/documents?status=all&limit=20&offset=20") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict page2Res)))
                (MethodGet, "/api/me/storage-usage/documents?status=trashed&limit=20&offset=0") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict trashedRes)))
                (MethodGet, "/api/documents/m92-doc-heavy") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict sampleDoc1)))
                _ ->
                    pure (Left ("unexpected: " <> req.url))

            -- 3. Opening Settings > Account tab MUST NOT call /api/me/storage-usage/documents
            writeIORef reqRef []
            (stTabOpen, _) <- runActionQueue env [DisplayAct (OpenSettingsModal SettingsTabAccount)] authBase
            reqsOnOpen <- readIORef reqRef
            map (.url) reqsOnOpen `shouldSatisfy` (not . any (Txt.isInfixOf "/storage-usage/documents"))
            wsTabOpen <- expectWorkspace stTabOpen
            wsTabOpen.account.accountSettings.docStorageUsageOpen `shouldBe` False
            wsTabOpen.account.accountSettings.docStorageUsage `shouldBe` AsyncIdle

            -- Clicking RefreshStorageUsage while collapsed MUST NOT call /api/me/storage-usage/documents
            writeIORef reqRef []
            (stRefreshedClosed, _) <- runActionQueue env [AccountSettingsAct RefreshStorageUsage] stTabOpen
            reqsOnClosedRefresh <- readIORef reqRef
            map (.url) reqsOnClosedRefresh `shouldSatisfy` (not . any (Txt.isInfixOf "/storage-usage/documents"))

            -- 4. Expanding on-demand triggers fetch and renders ranked items + Load More
            writeIORef reqRef []
            (stExpanded, _) <- runActionQueue env [AccountSettingsAct ToggleDocumentStorageUsage] stRefreshedClosed
            reqsOnExpand <- readIORef reqRef
            map (.url) reqsOnExpand `shouldBe` ["/api/me/storage-usage/documents?status=all&limit=20&offset=0"]
            wsExpanded <- expectWorkspace stExpanded
            wsExpanded.account.accountSettings.docStorageUsageOpen `shouldBe` True
            wsExpanded.account.accountSettings.docStorageUsageHasMore `shouldBe` True
            wsExpanded.account.accountSettings.docStorageUsageNextOffset `shouldBe` 20
            asyncReadyMaybe wsExpanded.account.accountSettings.docStorageUsage `shouldBe` Just page1Res
            let renderedHtml :: Text
                renderedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpanded (viewClient jaMessages stExpanded)))
            renderedHtml `shouldSatisfy` Txt.isInfixOf "Heavy Revisions Doc"
            renderedHtml `shouldSatisfy` Txt.isInfixOf "さらに読み込む"

            -- 5. Load more uses server-consumed offset=20, deduplicates item1, and terminates hasMore on final short page
            writeIORef reqRef []
            (stLoadedMore, _) <- runActionQueue env [AccountSettingsAct LoadMoreDocumentStorageUsage] stExpanded
            reqsOnMore <- readIORef reqRef
            map (.url) reqsOnMore `shouldBe` ["/api/me/storage-usage/documents?status=all&limit=20&offset=20"]
            wsLoadedMore <- expectWorkspace stLoadedMore
            wsLoadedMore.account.accountSettings.docStorageUsageHasMore `shouldBe` False
            wsLoadedMore.account.accountSettings.docStorageUsageNextOffset `shouldBe` 22
            fmap (length . (.documents)) (asyncReadyMaybe wsLoadedMore.account.accountSettings.docStorageUsage) `shouldBe` Just 21
            (asyncReadyMaybe wsLoadedMore.account.accountSettings.docStorageUsage >>= listToMaybe . reverse . map (.id) . (.documents)) `shouldBe` Just docId2

            -- Extra LoadMore click after hasMore=False is a no-op (prevents infinite loop on deduplicated final page)
            writeIORef reqRef []
            (_, _) <- runActionQueue env [AccountSettingsAct LoadMoreDocumentStorageUsage] stLoadedMore
            readIORef reqRef >>= (`shouldBe` [])

            -- 6. RefreshStorageUsage while expanded refreshes both summary and per-document breakdown
            writeIORef reqRef []
            (stRefreshedOpen, _) <- runActionQueue env [AccountSettingsAct RefreshStorageUsage] stLoadedMore
            reqsOnOpenRefresh <- readIORef reqRef
            map (.url) reqsOnOpenRefresh `shouldSatisfy` elem "/api/me/storage-usage/documents?status=all&limit=20&offset=0"
            wsRefreshedOpen <- expectWorkspace stRefreshedOpen
            wsRefreshedOpen.account.accountSettings.docStorageUsageNextOffset `shouldBe` 20

            -- 7. Collapsing during in-flight AsyncLoading settles AsyncLoading and discards stale ReqSeq responses
            let stInFlight :: ClientState
                stInFlight = withWs
                    (\ ws -> ws
                        { account = ws.account
                            { accountSettings = ws.account.accountSettings
                            { docStorageUsage = AsyncLoading Nothing
                            }
                            }
                        }
                    )
                    stRefreshedOpen
                staleSeq :: ReqSeq DocStorageUsageTag
                staleSeq = wsRefreshedOpen.account.accountSettings.docStorageUsageFetchSeq
            (stCollapsed, _) <- runActionQueue env [AccountSettingsAct ToggleDocumentStorageUsage] stInFlight
            wsCollapsed <- expectWorkspace stCollapsed
            wsCollapsed.account.accountSettings.docStorageUsageOpen `shouldBe` False
            wsCollapsed.account.accountSettings.docStorageUsage `shouldBe` AsyncIdle
            (stAfterStale, _) <- runActionQueue env
                [ AccountSettingsAct (DocumentStorageUsageLoaded stCollapsed.device.authSessionSeq staleSeq False (Right trashedRes)) ]
                stCollapsed
            wsAfterStale <- expectWorkspace stAfterStale
            wsAfterStale.account.accountSettings.docStorageUsage `shouldBe` AsyncIdle

            -- 8. Offline expansion issues zero API requests and renders offline hint cleanly
            writeIORef reqRef []
            let stOfflineAcc :: ClientState
                stOfflineAcc = stCollapsed { device = stCollapsed.device { networkStatus = NetworkOffline } }
            (stOfflineExp, _) <- runActionQueue env [AccountSettingsAct ToggleDocumentStorageUsage] stOfflineAcc
            readIORef reqRef >>= (`shouldBe` [])
            let offlineHtml :: Text
                offlineHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOfflineExp (viewClient jaMessages stOfflineExp)))
            offlineHtml `shouldSatisfy` Txt.isInfixOf "オフライン中のため、過去リビジョンを含むサーバ側の文書別容量は取得できません。"

            -- 9. Switching status filter to Trashed fetches status=trashed
            writeIORef reqRef []
            (stTrashed, _) <- runActionQueue env [AccountSettingsAct (SelectDocumentStorageUsageStatus StatusTrashed)] stLoadedMore
            reqsOnTrash <- readIORef reqRef
            map (.url) reqsOnTrash `shouldBe` ["/api/me/storage-usage/documents?status=trashed&limit=20&offset=0"]
            wsTrashed <- expectWorkspace stTrashed
            wsTrashed.account.accountSettings.docStorageUsageStatus `shouldBe` StatusTrashed
            asyncReadyMaybe wsTrashed.account.accountSettings.docStorageUsage `shouldBe` Just trashedRes

            -- 10. Clicking a document with an unsaved dirty document closes Settings modal and opens DlgPendingNav guard
            let dirtyBaseDoc :: Document
                dirtyBaseDoc = Document
                    { summary = DocumentSummary
                        { id        = docId2
                        , title     = title2
                        , format    = FormatPlainText
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody "dirty body"
                    }
                stDirty :: ClientState
                stDirty = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { activeEditor = Just ((mkCleanActiveEditor dirtyBaseDoc) { bodyDirty = True })
                            }
                        }
                    )
                    stTrashed
            (stDirtyJump, _) <- runActionQueue env [AccountSettingsAct (OpenDocumentFromStorageUsage docId1)] stDirty
            wsDirtyJump <- expectWorkspace stDirtyJump
            wsDirtyJump.ui.activeModal `shouldBe` Nothing
            wsDirtyJump.ui.activeConfirm `shouldBe` Just (DlgPendingNav (NavOpenDocument docId1))

            -- 11. Clicking a document when clean closes Settings modal and opens the document directly
            writeIORef reqRef []
            (stJumped, _) <- runActionQueue env [AccountSettingsAct (OpenDocumentFromStorageUsage docId1)] stTrashed
            wsJumped <- expectWorkspace stJumped
            wsJumped.ui.activeModal `shouldBe` Nothing
            selectedDocId stJumped `shouldBe` Just docId1


