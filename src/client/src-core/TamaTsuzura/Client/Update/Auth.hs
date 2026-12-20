{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Auth
    ( handleAccountSettingsAction
    , handleInitialize
    , handleInitialRouteLoaded
    , handleBrowserPopState
    , handleRefreshAll
    , handleHealthChecked
    , handleAuthSessionChecked
    , handleOfflineAuthProfileLoaded
    , handleAuthSessionRevalidated
    , handleSwitchAuthMode
    , handleUpdateAuthUsername
    , handleUpdateAuthDisplayName
    , handleUpdateAuthPassword
    , handleUpdateAuthPasswordConfirm
    , handleToggleAuthPasswordVisibility
    , handleToggleAuthPasswordConfirmVisibility
    , handleSubmitAuthForm
    , handleAuthSubmitted
    , handleRequestLogout
    , handleLogoutProtectedDataChecked
    , handleLoggedOut
    , handleToggleAccountSettings
    , handleInputAccountDisplayName
    , handleSubmitAccountProfile
    , handleAccountProfileUpdated
    , handleInputCurrentPassword
    , handleInputNewPassword
    , handleInputNewPasswordConfirm
    , handleToggleCurrentPasswordVisibility
    , handleToggleNewPasswordVisibility
    , handleToggleNewPasswordConfirmVisibility
    , handleSubmitChangePassword
    , handlePasswordChanged
    , handleRequestRevokeAllSessions
    , handleCancelRevokeAllSessions
    , handleConfirmRevokeAllSessions
    , handleAllSessionsRevoked
    , handleRefreshStorageUsage
    , handleStorageUsageLoaded
    , handleLocalCacheUsageLoaded
    , handleRequestClearLocalCache
    , handleCancelClearLocalCache
    , handleConfirmClearLocalCache
    , handleLocalCacheCleared
    , handleSelectTrashRetentionDays
    , handleSubmitTrashRetention
    , handleTrashRetentionSaved
    , handleRefreshActiveSessions
    , handleActiveSessionsLoaded
    , handleRevokeActiveSession
    , handleActiveSessionRevoked
    , handleRequestRevokeOtherSessions
    , handleCancelRevokeOtherSessions
    , handleConfirmRevokeOtherSessions
    , handleOtherSessionsRevoked
    , handleInputDeleteAccountPassword
    , handleToggleDeleteAccountPasswordVisibility
    , handleRequestDeleteAccount
    , handleCancelDeleteAccount
    , handleConfirmDeleteAccount
    , handleAccountDeleted
    , handleTabBecameVisible
    , handleVisibilityAuthChecked
    , handleTabBecameHidden
    , handleBootCachedAuthScrubChecked
    , handlePwaStandaloneDetected
    , handlePwaRestoreTargetLoaded
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , changeUserPassword
    , clearApiClientEtagCache
    , deleteAccount
    , fetchActiveSessions
    , fetchStorageUsage
    , getCurrentUser
    , isAuthMismatchError
    , isUnauthorizedError
    , loginUser
    , registerUser
    , revokeAllSessions
    , revokeOtherSessions
    , revokeSessionById
    , updateTrashRetention
    , updateUserProfile
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    )
import           TamaTsuzura.Client.Ffi          (discardBootPrefetch)
import           TamaTsuzura.Client.I18n
    ( AccountStorageUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatOtherSessionsRevokedNotice
    , formatTrashRetentionSavedNotice
    , formatValidationError
    , parseBrowserLocale
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , LocalCacheUsage(..)
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , TabSyncEvent(..)
    , hasAnyProtectedLocalCount
    , isCachedAuthProfileExpired
    , isNetworkError
    , resetSyncedDisplayToBaseline
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , parseAppRoute
    )
import           TamaTsuzura.Client.Shortcuts
    ( shortcutPlatformFromBool
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , DocumentStatusFilter(..)
    , HealthStatus(..)
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , DeleteAccountRequest(..)
    , RevokeSessionsResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest(..)
    , UserId
    , UserProfile(..)
    , mkPassword
    , validateNewPassword
    , validateTrashRetentionDays
    , validatedNewPassword
    )
import           TamaTsuzura.Common.Quantity
    ( nonNegativeIntValue
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Document
    ( DocumentId
    )
import           TamaTsuzura.Common.Text         (ToText(..))

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , AccountSettingsAction(..)
    )
import           TamaTsuzura.Client.Logic
    ( applyAuthSessionChecked
    , applyAuthSubmitted
    , applyHealthResult
    )
import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ClientEnv(..)
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , VersionInfoModalState(..)
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , FilterState(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , PrefsSyncStatus(..)
    , PublicShareViewState(..)
    , ClientState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , resetWorkspaceLoadForSession
    )
import           TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForUnauthenticated
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForAuthenticated
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , isCurrentDocumentDirty
    , isSwrAuthUnconfirmed
    , isSwrPending
    , setAutoDismissNotice
    , clearSelectedDocumentState
    )
import           TamaTsuzura.Client.Update.Core
    ( enterInvalidPublicShareRoute
    , enterPublicShareRoute
    , syncBrowserUrl
    , currentAppRoute
    , cacheAuthProfileLocally
    , triggerRevalidateOfflineAuth
    , syncDisplaySettingsToDomAndEditor
    , resetEditorForDocumentLeave
    , syncEditorShortcuts
    , triggerRefreshWorkspace
    , refreshSelectedDocumentIfClean
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , handleSessionExpired
    , handleAuthUserMismatch
    , abortAllTransferHandles
    , withAuthedApi
    , guardAuthResponse
    , closeVersionInfoIfIdle
    , closeBackupZipIfIdle
    , finalizeLocalLogout
    , loadUserTemplatesFromServer
    , executeLogout
    , releaseSyncLockIfHeld
    , triggerSyncNext
    , ensureSidebarWorkspaceLoaded
    , ensureFullOfflineStoreLoaded
    , ensureHealthFetchedForUnauth
    , checkProtectedLocalDataWithFallback
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( triggerPreferencesAndCursorsSync
    , pushUserPreferencesToServer
    , flushDirtyCursorsToServer
    , flushSelectedCursorPosition
    )
import           TamaTsuzura.Client.Update.Nav
    ( triggerSessionBootstrap
    , bootstrapAuthenticatedWorkspace
    , bootstrapOfflineWorkspace
    , reconcileFailedDeepLinkRoute
    , openDocumentWithMode
    , maybeOpenInitialDocument
    , loadAuthenticatedWorkspace
    )
import           TamaTsuzura.Client.Update.Swr
    ( demoteSwrToOfflineCached
    , promoteSwrToAuthenticated
    , teardownSwrOnAuthFailure
    , triggerSwrBootProbe
    )

-- | 'Initialize' アクションを処理する: マウント時の初回ヘルスチェック・認証セッション確認 (@GET /api/auth/me@) トリガ
handleInitialize :: ClientEnv -> Effect () () ClientState ClientAction
handleInitialize env = do
    modify $ \ s -> s
        { routing       = s.routing { initialRoutePending = True, appBasePath = env.router.appBasePath }
        , workspaceLoad = s.workspaceLoad
            { viewportNarrowResolved  = False
            , displaySettingsResolved = False
            }
        }
    io $
        ClientPreferencesLoaded
            <$> env.offlineStore.getTimezoneOffsetMinutes
            <*> env.offlineStore.loadDisplaySettings
    io (GuestDisplaySettingsLoaded <$> env.offlineStore.loadGuestDisplaySettings)
    io (ViewportNarrowChanged <$> env.offlineStore.isViewportNarrow)
    io (ViewportCompactChanged <$> env.offlineStore.isViewportCompact)
    io (CoarsePointerChanged <$> env.offlineStore.isCoarsePointer)
    io (PlatformDetected . shortcutPlatformFromBool <$> env.offlineStore.isMacPlatform)
    io (BrowserLocaleDetected . parseBrowserLocale <$> env.offlineStore.readBrowserLocale)
    io (PwaStandaloneDetected <$> env.offlineStore.isPwaStandalone)
    io (InitialRouteLoaded <$> env.router.readPathname)
    triggerSessionBootstrap env
    triggerSwrBootProbe env

-- | 'PwaStandaloneDetected' アクションを処理する: PWA スタンドアロンモード判定結果を反映する (M73 Phase 2)。
handlePwaStandaloneDetected :: Bool -> Effect () () ClientState ClientAction
handlePwaStandaloneDetected isStandalone =
    modify (\ s -> s { workspaceLoad = s.workspaceLoad { pwaStandaloneMode = isStandalone } })

-- | 'PwaRestoreTargetLoaded' アクションを処理する: オフライン起動時の PWA 最終閲覧文書 ID 読込結果 (M73 Phase 2)。
handlePwaRestoreTargetLoaded :: ClientEnv -> Int -> Maybe DocumentId -> Effect () () ClientState ClientAction
handlePwaRestoreTargetLoaded env seqNo mPwaDoc = do
    st <- get
    when (seqNo == st.authSessionSeq) $ do
        when (st.workspaceLoad.pwaStandaloneMode
                && isNothing st.routing.pendingDeepLinkDocId
                && not st.routing.suppressInitialDraftAutoOpen) $
            modify (\ s -> s { workspaceLoad = s.workspaceLoad { pwaRestoreDocId = mPwaDoc } })
        stAfter <- get
        case stAfter.authState of
            AuthOfflineCached{} | isNothing stAfter.publicShareView ->
                bootstrapOfflineWorkspace env
            _ -> pure ()

-- | 'InitialRouteLoaded' アクションを処理する: 起動時に読み取ったブラウザ初期パス (@window.location.pathname@)
handleInitialRouteLoaded :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleInitialRouteLoaded env rawPath = do
    modify (\ s -> s { routing = s.routing { initialRoutePending = False } })
    stAfterPending <- get
    when (stAfterPending.workspaceLoad.swrStatus == SwrInactive) $
        case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> do
                modify $ \ s -> s
                    { routing = s.routing
                        { pendingDeepLinkDocId         = Nothing
                        , suppressInitialDraftAutoOpen = True
                        , pendingRouteError            =
                        if s.authState == AuthChecking
                            then Just env.messages.errInvalidDocumentUrl
                            else Nothing
                        }
                    , workspaceLoad = s.workspaceLoad { pwaRestoreDocId = Nothing }
                    , lastError     = Just env.messages.errInvalidDocumentUrl
                    }
                syncBrowserUrl env HistoryReplace RouteHome
                stNow <- get
                when (not stNow.workspaceLoad.bootAuthScrubPending
                        && not stNow.workspaceLoad.workspaceBootstrapped
                        && not stNow.offlineStoreLoading
                        && not stNow.draftsLoading
                        && not stNow.cursorPositionsLoading
                        && not stNow.docViewModesLoading
                        && isNothing stNow.openingDocumentId
                        && isNothing stNow.selectedDocument) $
                    case stNow.authState of
                        AuthAuthenticated{} -> bootstrapAuthenticatedWorkspace env
                        AuthOfflineCached{} -> bootstrapOfflineWorkspace env
                        _                   -> pure ()
            InvalidSharedRoute{} ->
                enterInvalidPublicShareRoute
            ParsedRoute (RouteShared tok) ->
                enterPublicShareRoute env tok
            ParsedRoute (RouteDocument docId) -> do
                modify $ \ s -> s
                    { routing    = s.routing { pendingDeepLinkDocId = Just docId, suppressInitialDraftAutoOpen = False }
                    , mobilePane = PaneEditor
                    }
                stNow <- get
                if isJust (currentUserProfile stNow)
                    && not stNow.workspaceLoad.bootAuthScrubPending
                    && not stNow.workspaceLoad.workspaceBootstrapped
                    && not stNow.offlineStoreLoading
                    && not stNow.draftsLoading
                    && not stNow.cursorPositionsLoading
                    && not stNow.docViewModesLoading
                    && isNothing stNow.openingDocumentId
                    && isNothing stNow.selectedDocument
                    then case stNow.authState of
                        AuthAuthenticated{} -> bootstrapAuthenticatedWorkspace env
                        AuthOfflineCached{} -> bootstrapOfflineWorkspace env
                        _                   -> pure ()
                    else when (isJust (currentUserProfile stNow)
                            && not stNow.workspaceLoad.bootAuthScrubPending
                            && not stNow.offlineStoreLoading
                            && not stNow.draftsLoading
                            && not stNow.cursorPositionsLoading
                            && not stNow.docViewModesLoading) $
                        maybeOpenInitialDocument env stNow.authSessionSeq
            ParsedRoute RouteHome -> do
                modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing, suppressInitialDraftAutoOpen = False } })
                stNow <- get
                if isJust (currentUserProfile stNow)
                    && not stNow.workspaceLoad.bootAuthScrubPending
                    && not stNow.workspaceLoad.workspaceBootstrapped
                    && not stNow.offlineStoreLoading
                    && not stNow.draftsLoading
                    && not stNow.cursorPositionsLoading
                    && not stNow.docViewModesLoading
                    && isNothing stNow.openingDocumentId
                    && isNothing stNow.selectedDocument
                    then case stNow.authState of
                        AuthAuthenticated{} -> bootstrapAuthenticatedWorkspace env
                        AuthOfflineCached{} -> bootstrapOfflineWorkspace env
                        _                   -> pure ()
                    else when (isJust (currentUserProfile stNow)
                            && not stNow.workspaceLoad.bootAuthScrubPending
                            && not stNow.offlineStoreLoading
                            && not stNow.draftsLoading
                            && not stNow.cursorPositionsLoading
                            && not stNow.docViewModesLoading) $
                        maybeOpenInitialDocument env stNow.authSessionSeq

-- | 'BrowserPopState' アクションを処理する: ブラウザの戻る／進む (@popstate@) イベントで通知された遷移先パス
handleBrowserPopState :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleBrowserPopState env rawPath = do
    st <- get
    case parseAppRoute env.router.appBasePath rawPath of
        InvalidDocumentRoute{} -> do
            modify $ \ s -> s
                { publicShareView      = Nothing
                , routing = s.routing
                    { pendingDeepLinkDocId = Nothing
                    , pendingRouteError    =
                    if s.authState == AuthChecking
                        then Just env.messages.errInvalidDocumentUrl
                        else Nothing
                    }
                , lastError            = Just env.messages.errInvalidDocumentUrl
                }
            reconcileFailedDeepLinkRoute env
        InvalidSharedRoute{} ->
            if isJust (currentUserProfile st) && isNothing st.publicShareView && isCurrentDocumentDirty st
                then do
                    syncBrowserUrl env HistoryReplace (currentAppRoute st)
                    modify $ \ s -> s
                        { pendingNavigation  = Just (NavPopStateInvalidShared rawPath)
                        , shortcutsModalOpen = False
                        , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                        , backupZip          = closeBackupZipIfIdle s.backupZip
                        }
                else do
                    when (isJust (currentUserProfile st) && isNothing st.publicShareView) $ do
                        flushSelectedCursorPosition env
                        resetEditorForDocumentLeave env
                    enterInvalidPublicShareRoute
        ParsedRoute (RouteShared tok) ->
            if (st.publicShareView >>= (.pubShareToken)) == Just tok
                then pure ()
                else if isJust (currentUserProfile st) && isNothing st.publicShareView && isCurrentDocumentDirty st
                    then do
                        syncBrowserUrl env HistoryReplace (currentAppRoute st)
                        modify $ \ s -> s
                            { pendingNavigation  = Just (NavPopStateRoute (RouteShared tok))
                            , shortcutsModalOpen = False
                            , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                            , backupZip          = closeBackupZipIfIdle s.backupZip
                            }
                    else do
                        when (isJust (currentUserProfile st) && isNothing st.publicShareView) $ do
                            flushSelectedCursorPosition env
                            resetEditorForDocumentLeave env
                        enterPublicShareRoute env tok
        ParsedRoute targetRoute | isJust st.publicShareView -> do
            let mTargetDoc :: Maybe DocumentId
                mTargetDoc = case targetRoute of
                    RouteDocument docId -> Just docId
                    _                   -> Nothing
            modify $ \ s -> s
                { publicShareView              = Nothing
                , displaySettingsOpen          = False
                , routing = s.routing
                    { pendingDeepLinkDocId         = mTargetDoc
                    , suppressInitialDraftAutoOpen = False
                    }
                , workspaceLoad                = resetWorkspaceLoadForSession s.workspaceLoad
                , lastError                    = Nothing
                }
            case st.authState of
                AuthAuthenticated{} -> bootstrapAuthenticatedWorkspace env
                AuthOfflineCached{} -> bootstrapOfflineWorkspace env
                AuthChecking        -> triggerSessionBootstrap env
                AuthUnauthenticated{} -> pure ()
        ParsedRoute targetRoute -> case currentUserProfile st of
            Nothing ->
                case targetRoute of
                    RouteDocument docId ->
                        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Just docId } })
                    _ ->
                        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
            Just _ -> do
                let sameRoute :: Bool
                    sameRoute = case targetRoute of
                        RouteDocument docId -> fmap (.id) st.selectedDocument == Just docId
                        RouteHome           -> isNothing st.selectedDocument && st.mobilePane == PaneList
                if sameRoute
                    then do
                        let staleInFlightOpen :: Bool
                            staleInFlightOpen = case (targetRoute, st.openingDocumentId) of
                                (RouteDocument docId, Just openId) -> openId /= docId
                                (RouteHome,           Just _)      -> True
                                _                                  -> False
                        when staleInFlightOpen $
                            modify $ \ s -> s
                                { openingDocumentId   = Nothing
                                , autoOpeningDraftId  = Nothing
                                , routing = s.routing
                                    { openingHistoryMode  = Nothing
                                    , openingFromDeepLink = False
                                    }
                                }
                        case targetRoute of
                            RouteDocument _ | st.mobilePane == PaneList -> do
                                modify (\ s -> s { mobilePane = PaneEditor, routing = s.routing { pendingDeepLinkDocId = Nothing } })
                                refreshSelectedDocumentIfClean env
                            _ ->
                                -- 同一文書上でのページ内 #heading TOC アンカー遷移による popstate では
                                -- 未保存確認や URL 上書きを行わず、ハッシュ付き URL を保護する。
                                pure ()
                    else if isCurrentDocumentDirty st
                        then do
                            -- popstate 時点でアドレスバーは既に遷移先へ移動済みのため、確認モーダル表示中は
                            -- 現在編集中の文書 URL へ戻し、キャンセル時・リロード時の整合性を保つ。
                            syncBrowserUrl env HistoryReplace (currentAppRoute st)
                            modify $ \ s -> s
                                { pendingNavigation  = Just (NavPopStateRoute targetRoute)
                                , shortcutsModalOpen = False
                                , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                                , backupZip          = closeBackupZipIfIdle s.backupZip
                                }
                        else do
                            modify $ \ s -> s
                                { routing = s.routing { pendingDeepLinkDocId = Nothing }
                                , shortcutsModalOpen   = False
                                , versionInfo          = closeVersionInfoIfIdle s.versionInfo
                                , backupZip            = closeBackupZipIfIdle s.backupZip
                                }
                            case targetRoute of
                                RouteHome -> do
                                    flushSelectedCursorPosition env
                                    for_ (currentUserId st) $ \ uid ->
                                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) (Just uid) Nothing)
                                    modify $ \ s -> (clearSelectedDocumentState s)
                                        { openingDocumentId   = Nothing
                                        , autoOpeningDraftId  = Nothing
                                        , routing = (clearSelectedDocumentState s).routing
                                            { openingHistoryMode  = Nothing
                                            , openingFromDeepLink = False
                                            }
                                        , mobilePane          = PaneList
                                        }
                                    resetEditorForDocumentLeave env
                                    ensureSidebarWorkspaceLoaded env
                                RouteDocument docId ->
                                    openDocumentWithMode env Nothing True docId

-- | 'RefreshAll' アクションを処理する: 認証済み時は一覧・タグ・フォルダ再取得、未認証時は接続・セッション再確認
handleRefreshAll :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshAll env = do
    st <- get
    case st.authState of
        AuthAuthenticated{}
            | not st.isLoggingOut -> triggerRefreshWorkspace env
            | otherwise           -> pure ()
        AuthOfflineCached{}
            | not st.isLoggingOut && not (isSwrPending st) -> triggerRevalidateOfflineAuth env True
            | otherwise                                    -> pure ()
        AuthChecking ->
            pure ()
        AuthUnauthenticated form
            | form.isSubmitting -> pure ()
            | otherwise         -> triggerSessionBootstrap env

-- | 'HealthChecked' アクションを処理する: @GET /api/health@ の結果受信
handleHealthChecked ::
       ClientEnv
    -> Either ApiClientError HealthStatus
    -> Effect () () ClientState ClientAction
handleHealthChecked env eHealth = do
    modify $ \ s ->
        let base :: ClientState
            base = applyHealthResult env.messages eHealth s
        in  case eHealth of
                Right _ -> base
                    { syncSkippedDocIds = Set.empty
                    , syncRetryAttempt  = 0
                    , syncRetrySeq      = base.syncRetrySeq + 1
                    , workspaceLoad     = base.workspaceLoad { healthFetched = True }
                    }
                Left _ -> base
    case eHealth of
        Right _ -> do
            st <- get
            case st.authState of
                AuthAuthenticated{} -> do
                    unless (Map.null st.pendingSaves) (triggerSyncNext env)
                    when (st.prefsSync.prefsDirty || not (Set.null st.dirtyCursorDocIds)) $
                        triggerPreferencesAndCursorsSync env
                AuthOfflineCached{}
                    | not (isSwrPending st) -> triggerRevalidateOfflineAuth env False
                    | otherwise             -> pure ()
                _ -> pure ()
        Left _ -> pure ()

-- | 'AuthSessionChecked' アクションを処理する: @GET /api/auth/me@ の結果受信 (認証セッション世代番号, 結果)
handleAuthSessionChecked ::
       ClientEnv
    -> Int
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSessionChecked env seqNo eSession = do
    stBefore <- get
    when (seqNo == stBefore.authSessionSeq) $ case stBefore.workspaceLoad.swrStatus of
        SwrActive swrUser swrDocId -> case eSession of
            Right session
                | session.user.id == swrUser.id ->
                    promoteSwrToAuthenticated env seqNo session swrDocId
                | otherwise -> do
                    -- 別ユーザー切替検知: SWR 表示データを即座に M33 多層防御リセットしてから新セッションへ切替
                    teardownSwrOnAuthFailure env swrUser False Nothing
                    runStandardAuthenticatedSession env seqNo session
            Left err
                | isUnauthorizedError err || isAuthMismatchError err ->
                    teardownSwrOnAuthFailure env swrUser True Nothing
                | isNetworkError err ->
                    io $ do
                        now <- env.getCurrentUtcTime
                        OfflineAuthProfileLoaded seqNo now <$> env.offlineStore.loadCachedAuthProfile
                | otherwise ->
                    teardownSwrOnAuthFailure env swrUser True (Just (formatApiClientError env.messages err))
        SwrInactive -> case eSession of
            Right session ->
                runStandardAuthenticatedSession env seqNo session
            Left err
                | isUnauthorizedError err -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    stAfterUnauth <- get
                    let nextAuthSeq :: Int
                        nextAuthSeq = stAfterUnauth.authSessionSeq

                        appBase :: Text
                        appBase = toText stAfterUnauth.routing.appBasePath
                    io $ do
                        discardBootPrefetch
                        clearApiClientEtagCache env.apiClient
                        env.offlineStore.clearPwaLastOpenedDoc appBase Nothing Nothing
                        eCached <- env.offlineStore.loadCachedAuthProfile
                        env.offlineStore.deleteCachedAuthProfile
                        case eCached of
                            Right (Just cap) -> do
                                env.offlineStore.clearUserCachedDocs cap.user.id
                                pure (BootCachedAuthScrubChecked nextAuthSeq (Just cap.user.id) Nothing)
                            _ ->
                                pure (BootCachedAuthScrubChecked nextAuthSeq Nothing Nothing)
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts env
                    ensureHealthFetchedForUnauth env
                | isNetworkError err ->
                    io $ do
                        now <- env.getCurrentUtcTime
                        OfflineAuthProfileLoaded seqNo now <$> env.offlineStore.loadCachedAuthProfile
                | otherwise -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    io_ (discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts env
                    ensureHealthFetchedForUnauth env
  where
    runStandardAuthenticatedSession ::
           ClientEnv
        -> Int
        -> AuthSessionResponse
        -> Effect () () ClientState ClientAction
    runStandardAuthenticatedSession clientEnv authSeq session = do
        modify $ \ s ->
            let authed :: ClientState
                authed = applyAuthSessionChecked clientEnv.messages authSeq (Right session) s
            in  authed { workspaceLoad = authed.workspaceLoad { bootAuthScrubPending = True } }
        stAfterAuth <- get
        let nextAuthSeq :: Int
            nextAuthSeq = stAfterAuth.authSessionSeq

            appBase :: Text
            appBase = toText stAfterAuth.routing.appBasePath
        io $ do
            ePrevCached <- clientEnv.offlineStore.loadCachedAuthProfile
            now <- clientEnv.getCurrentUtcTime
            clientEnv.offlineStore.putCachedAuthProfile CachedAuthProfile
                { user             = session.user
                , cachedAt         = now
                , sessionExpiresAt = session.sessionExpiresAt
                }
            standalone <- clientEnv.offlineStore.isPwaStandalone
            case ePrevCached of
                Right (Just prevCap) | prevCap.user.id /= session.user.id -> do
                    discardBootPrefetch
                    clearApiClientEtagCache clientEnv.apiClient
                    clientEnv.offlineStore.clearPwaLastOpenedDoc appBase Nothing Nothing
                    clientEnv.offlineStore.clearUserCachedDocs prevCap.user.id
                    pure (BootCachedAuthScrubChecked nextAuthSeq (Just prevCap.user.id) Nothing)
                _ -> do
                    mPwaDoc <-
                        if standalone
                            then clientEnv.offlineStore.loadPwaLastOpenedDoc appBase session.user.id
                            else pure Nothing
                    pure (BootCachedAuthScrubChecked nextAuthSeq Nothing mPwaDoc)

-- | 'OfflineAuthProfileLoaded' アクションを処理する: オフライン起動時の IndexedDB キャッシュ済み認証プロフィール読み込み結果 (世代番号, 検証時刻, 結果)
handleOfflineAuthProfileLoaded ::
       ClientEnv
    -> Int
    -> UTCTime
    -> Either Text (Maybe CachedAuthProfile)
    -> Effect () () ClientState ClientAction
handleOfflineAuthProfileLoaded env seqNo now eCachedProfile = do
    stBefore <- get
    let isBootOrSwr :: Bool
        isBootOrSwr = stBefore.authState == AuthChecking || stBefore.workspaceLoad.swrStatus /= SwrInactive
    when (seqNo == stBefore.authSessionSeq && isBootOrSwr && isNothing stBefore.publicShareView) $
        case stBefore.workspaceLoad.swrStatus of
            SwrActive swrUser _ -> case eCachedProfile of
                Right (Just cached)
                    | not (isCachedAuthProfileExpired now cached) && cached.user.id == swrUser.id ->
                        demoteSwrToOfflineCached env cached.user
                    | isCachedAuthProfileExpired now cached ->
                        teardownSwrOnAuthFailure env swrUser True (Just env.messages.errOfflineAuthExpired)
                _ ->
                    teardownSwrOnAuthFailure env swrUser True (Just (formatApiClientError env.messages (ClientNetworkError "offline")))
            SwrInactive -> case eCachedProfile of
                Right (Just cached)
                    | isCachedAuthProfileExpired now cached -> do
                        modify $ \ s ->
                            (resetWorkspaceForUnauthenticated
                                emptyAuthFormState
                                (Just env.messages.errOfflineAuthExpired)
                                Nothing
                                s)
                                { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings
                                }
                        io_ $ do
                            discardBootPrefetch
                            clearApiClientEtagCache env.apiClient
                            env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.routing.appBasePath) Nothing Nothing
                            env.offlineStore.deleteCachedAuthProfile
                            env.offlineStore.clearUserCachedDocs cached.user.id
                            env.sendEditorCmd CmdResetEditor
                            env.sendEditorCmd (CmdSetShortcutRecording False)
                        syncDisplaySettingsToDomAndEditor env
                        syncEditorShortcuts env
                    | otherwise -> do
                        modify (resetWorkspaceForOfflineCached cached.user (Just (NoticeSticky, env.messages.noticeOfflineAuthRestored)))
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                        syncEditorShortcuts env
                        stNow <- get
                        if stNow.workspaceLoad.pwaStandaloneMode
                            && isNothing stNow.routing.pendingDeepLinkDocId
                            && isNothing stNow.workspaceLoad.pwaRestoreDocId
                            && not stNow.routing.suppressInitialDraftAutoOpen
                            then io (PwaRestoreTargetLoaded stNow.authSessionSeq <$> env.offlineStore.loadPwaLastOpenedDoc (toText stNow.routing.appBasePath) cached.user.id)
                            else bootstrapOfflineWorkspace env
                _ -> do
                    modify $ resetWorkspaceForUnauthenticated
                        emptyAuthFormState
                        (Just (formatApiClientError env.messages (ClientNetworkError "offline")))
                        Nothing
                    io_ (discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts env

-- | 'AuthSessionRevalidated' アクションを処理する: オフラインキャッシュ認証状態からのオンライン復帰時 @GET /api/auth/me@ 再認証結果 (世代番号, 手動再読込由来か, 結果)
handleAuthSessionRevalidated ::
       ClientEnv
    -> Int
    -> Bool
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSessionRevalidated env seqNo isManual eSession = do
    stBefore <- get
    case stBefore.authState of
        AuthOfflineCached cachedUser | seqNo == stBefore.authSessionSeq -> case stBefore.workspaceLoad.swrStatus of
            SwrActive swrUser swrDocId -> case eSession of
                Right session
                    | session.user.id == swrUser.id -> do
                        modify (\ s -> s { isRevalidatingAuth = False })
                        promoteSwrToAuthenticated env seqNo session swrDocId
                    | otherwise -> do
                        teardownSwrOnAuthFailure env swrUser False Nothing
                        modify $ \ s ->
                            let resetSt :: ClientState
                                resetSt = resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s
                            in  resetSt
                                    { connectionStatus = ConnOnline
                                    , networkStatus    = NetworkOnline
                                    , routing          = resetSt.routing { pendingDeepLinkDocId = Nothing }
                                    }
                        cacheAuthProfileLocally env session.user session.sessionExpiresAt
                        io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                        syncDisplaySettingsToDomAndEditor env
                        syncEditorShortcuts env
                        syncBrowserUrl env HistoryReplace RouteHome
                        loadAuthenticatedWorkspace env
                Left err
                    | isUnauthorizedError err ->
                        teardownSwrOnAuthFailure env swrUser True Nothing
                    | otherwise ->
                        modify $ \ s -> s
                            { isRevalidatingAuth = False
                            , lastError          =
                                if isManual
                                    then Just (formatApiClientError env.messages err)
                                    else s.lastError
                            }
            SwrInactive -> case eSession of
                Right session
                    | session.user.id == cachedUser.id -> do
                        modify $ \ s -> setAutoDismissNotice env.messages.noticeOfflineAuthRevalidated s
                            { authState          = AuthAuthenticated session
                            , isRevalidatingAuth = False
                            , connectionStatus   = ConnOnline
                            , networkStatus      = NetworkOnline
                            , syncRetryAttempt   = if Map.null s.pendingSaves then 0 else s.syncRetryAttempt
                            , syncRetrySeq       = if Map.null s.pendingSaves then s.syncRetrySeq + 1 else s.syncRetrySeq
                            , lastError          = Nothing
                            }
                        cacheAuthProfileLocally env session.user session.sessionExpiresAt
                        stAfter <- get
                        if not (Map.null stAfter.pendingSaves)
                            then triggerSyncNext env
                            else do
                                reloadDocumentsForCurrentFilter env
                                reloadTagsAndFolders env
                                refreshSelectedDocumentIfClean env
                        triggerPreferencesAndCursorsSync env
                        loadUserTemplatesFromServer env
                    | otherwise -> do
                        flushSelectedCursorPosition env
                        io_ (env.draftStorage.setActiveDraftContext Nothing)
                        io_ (env.offlineStore.setActiveCursorContext Nothing)
                        stCur <- get
                        abortAllTransferHandles env stCur
                        releaseSyncLockIfHeld env
                        io_ $ do
                            discardBootPrefetch
                            clearApiClientEtagCache env.apiClient
                            env.offlineStore.clearPwaLastOpenedDoc (toText stCur.routing.appBasePath) Nothing Nothing
                            env.offlineStore.clearUserCachedDocs cachedUser.id
                        modify $ \ s ->
                            (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s)
                                { connectionStatus     = ConnOnline
                                , networkStatus        = NetworkOnline
                                , routing = (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s).routing { pendingDeepLinkDocId = Nothing }
                                }
                        cacheAuthProfileLocally env session.user session.sessionExpiresAt
                        io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                        io_ (env.sendEditorCmd CmdResetEditor)
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                        syncDisplaySettingsToDomAndEditor env
                        syncEditorShortcuts env
                        syncBrowserUrl env HistoryReplace RouteHome
                        loadAuthenticatedWorkspace env
                Left err
                    | isUnauthorizedError err ->
                        handleSessionExpired env
                    | otherwise ->
                        modify $ \ s -> s
                            { isRevalidatingAuth = False
                            , lastError          =
                                if isManual
                                    then Just (formatApiClientError env.messages err)
                                    else s.lastError
                            }
        _ -> pure ()

-- | 'SwitchAuthMode' アクションを処理する: ログイン / 新規登録タブの切替
handleSwitchAuthMode :: AuthFormMode -> Effect () () ClientState ClientAction
handleSwitchAuthMode nextMode =
    modify $ \ st -> case st.authState of
        AuthUnauthenticated form
            | not form.isSubmitting
                && (nextMode /= AuthModeRegister || st.registrationEnabled) ->
                st
                    { authState = AuthUnauthenticated form
                        { mode                 = nextMode
                        , passwordConfirmInput = ""
                        , showPassword         = False
                        , showPasswordConfirm  = False
                        , formError            = Nothing
                        }
                    }
        _ -> st

-- | 'UpdateAuthUsername' アクションを処理する: 認証フォームのユーザー名入力変更
handleUpdateAuthUsername :: Text -> Effect () () ClientState ClientAction
handleUpdateAuthUsername txt =
    updateAuthFormField (\ form -> form { usernameInput = txt, formError = Nothing })

-- | 'UpdateAuthDisplayName' アクションを処理する: 認証フォームの表示名入力変更
handleUpdateAuthDisplayName :: Text -> Effect () () ClientState ClientAction
handleUpdateAuthDisplayName txt =
    updateAuthFormField (\ form -> form { displayNameInput = txt, formError = Nothing })

-- | 'UpdateAuthPassword' アクションを処理する: 認証フォームのパスワード入力変更
handleUpdateAuthPassword :: Text -> Effect () () ClientState ClientAction
handleUpdateAuthPassword txt =
    updateAuthFormField (\ form -> form { passwordInput = txt, formError = Nothing })

-- | 'UpdateAuthPasswordConfirm' アクションを処理する: 認証フォームの確認用パスワード入力変更
handleUpdateAuthPasswordConfirm :: Text -> Effect () () ClientState ClientAction
handleUpdateAuthPasswordConfirm txt =
    updateAuthFormField (\ form -> form { passwordConfirmInput = txt, formError = Nothing })

-- | 'ToggleAuthPasswordVisibility' アクションを処理する: 認証フォームのパスワード表示/非表示切替
handleToggleAuthPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleAuthPasswordVisibility =
    updateAuthFormField $ \ form ->
        if form.isSubmitting
            then form
            else form { showPassword = not form.showPassword }

-- | 'ToggleAuthPasswordConfirmVisibility' アクションを処理する: 認証フォームの確認用パスワード表示/非表示切替
handleToggleAuthPasswordConfirmVisibility :: Effect () () ClientState ClientAction
handleToggleAuthPasswordConfirmVisibility =
    updateAuthFormField $ \ form ->
        if form.isSubmitting || form.mode /= AuthModeRegister
            then form
            else form { showPasswordConfirm = not form.showPasswordConfirm }

-- | 'SubmitAuthForm' アクションを処理する: ログインまたは新規登録フォームの送信
handleSubmitAuthForm :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitAuthForm env = do
    st <- get
    case st.authState of
        AuthUnauthenticated form
            | not form.isSubmitting -> case form.mode of
                AuthModeLogin ->
                    case validateLoginForm env.messages form of
                        Left errMsg ->
                            updateAuthFormField (\ f -> f { formError = Just errMsg })
                        Right loginReq -> do
                            let seqNo :: Int
                                seqNo = st.authSessionSeq
                            modify $ \ s -> s
                                { authState    = AuthUnauthenticated form
                                    { showPassword        = False
                                    , showPasswordConfirm = False
                                    , isSubmitting        = True
                                    , formError           = Nothing
                                    }
                                , lastError    = Nothing
                                , statusNotice = Nothing
                                }
                            io (AuthSubmitted seqNo AuthModeLogin <$> loginUser env.apiClient loginReq)
                AuthModeRegister
                    | not st.registrationEnabled ->
                        updateAuthFormField $ \ f -> f
                            { mode                 = AuthModeLogin
                            , passwordConfirmInput = ""
                            , showPassword         = False
                            , showPasswordConfirm  = False
                            , formError            = Nothing
                            }
                    | otherwise ->
                        case validateRegisterForm env.messages form of
                        Left errMsg ->
                            updateAuthFormField (\ f -> f { formError = Just errMsg })
                        Right regReq -> do
                            let seqNo :: Int
                                seqNo = st.authSessionSeq
                            modify $ \ s -> s
                                { authState    = AuthUnauthenticated form
                                    { showPassword        = False
                                    , showPasswordConfirm = False
                                    , isSubmitting        = True
                                    , formError           = Nothing
                                    }
                                , lastError    = Nothing
                                , statusNotice = Nothing
                                }
                            io (AuthSubmitted seqNo AuthModeRegister <$> registerUser env.apiClient regReq)
        _ -> pure ()

-- | 'AuthSubmitted' アクションを処理する: @POST /api/auth/login@ または @POST /api/auth/register@ の結果受信
handleAuthSubmitted ::
       ClientEnv
    -> Int
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSubmitted env seqNo submittedMode eSession = do
    stBefore <- get
    when (seqNo == stBefore.authSessionSeq) $ do
        modify (applyAuthSubmitted env.messages seqNo submittedMode eSession)
        case eSession of
            Right session -> do
                io_ (discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                when (submittedMode == AuthModeRegister) $ do
                    -- 新規登録直後のユーザーは既存文書を所有しないため、未ログイン時に保持していた
                    -- ディープリンク URL を破棄してルートへ戻し、不要な 404 エラーを防ぐ。
                    modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                    syncBrowserUrl env HistoryReplace RouteHome
                cacheAuthProfileLocally env session.user session.sessionExpiresAt
                io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                bootstrapAuthenticatedWorkspace env
            Left _  -> pure ()

-- | 'RequestLogout' アクションを処理する: ログアウト要求 (未保存変更があれば確認ダイアログ)
-- 全オフラインストア未読込状態でメモリ上のブロッカーが空の場合は、他文書の未保存ドラフト・未同期キュー・競合を
-- 警告なしに消失させないよう、軽量 IDB カウント確認 ('checkProtectedLocalDataWithFallback') を経てから実行する (M73 Phase 1)。
handleRequestLogout :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestLogout env = do
    st <- get
    unless (isSwrAuthUnconfirmed st) $ case st.authState of
        AuthAuthenticated{}
            | not st.isLoggingOut && not st.workspaceLoad.pendingLogoutAfterCheck ->
                if st.networkStatus == NetworkOffline
                    then modify (\ s -> s { pendingNavigation = Just NavLogout })
                    else
                        let hasLogoutBlockers :: Bool
                            hasLogoutBlockers =
                                isCurrentDocumentDirty st
                                    || not (Map.null st.pendingSaves)
                                    || not (Map.null st.syncConflicts)
                                    || not (Map.null st.storedDrafts)
                                    || not (Map.null st.orphanedDrafts)
                        in  if hasLogoutBlockers
                                then modify (\ s -> s { pendingNavigation = Just NavLogout })
                                else if not st.workspaceLoad.isDocumentFirstBoot || st.workspaceLoad.fullOfflineStoreLoaded
                                    then executeLogout env
                                    else for_ (currentUserId st) $ \ uid -> do
                                        let seqNo :: Int
                                            seqNo = st.authSessionSeq
                                        modify (\ s -> s { workspaceLoad = s.workspaceLoad { pendingLogoutAfterCheck = True } })
                                        io (LogoutProtectedDataChecked seqNo <$> checkProtectedLocalDataWithFallback env uid)
        AuthOfflineCached{}
            | not st.isLoggingOut ->
                modify (\ s -> s { pendingNavigation = Just NavLogout })
        _ -> pure ()

-- | 'LogoutProtectedDataChecked' アクションを処理する: 未読込ログアウト前の軽量保護データ件数確認結果 (M73 Phase 1)。
-- 保護対象データが 1 件以上存在する、または IDB 確認に失敗した場合はフェイルセーフで確認ダイアログを出し、
-- 確実に 0 件かつ現在文書もクリーンな場合のみログアウトを実行する。
handleLogoutProtectedDataChecked ::
       ClientEnv
    -> Int
    -> Either Text LocalProtectedDataSummary
    -> Effect () () ClientState ClientAction
handleLogoutProtectedDataChecked env seqNo eSummary = do
    st <- get
    when (seqNo == st.authSessionSeq && st.workspaceLoad.pendingLogoutAfterCheck) $ do
        modify (\ s -> s { workspaceLoad = s.workspaceLoad { pendingLogoutAfterCheck = False } })
        case st.authState of
            AuthAuthenticated{}
                | not st.isLoggingOut ->
                    let hasMemBlockers :: Bool
                        hasMemBlockers =
                            st.networkStatus == NetworkOffline
                                || isCurrentDocumentDirty st
                                || not (Map.null st.pendingSaves)
                                || not (Map.null st.syncConflicts)
                                || not (Map.null st.storedDrafts)
                                || not (Map.null st.orphanedDrafts)
                    in  case eSummary of
                            Right summary
                                | not hasMemBlockers && not (hasAnyProtectedLocalCount summary) ->
                                    executeLogout env
                            _ -> do
                                let needsProtectedWarn :: Bool
                                    needsProtectedWarn = case eSummary of
                                        Left _        -> True
                                        Right summary -> hasAnyProtectedLocalCount summary
                                modify $ \ s -> s
                                    { pendingNavigation = Just NavLogout
                                    , workspaceLoad     = s.workspaceLoad { logoutProtectedWarning = needsProtectedWarn }
                                    }
                                ensureFullOfflineStoreLoaded env
            _ -> pure ()

-- | 'LoggedOut' アクションを処理する: @POST /api/auth/logout@ の結果受信 (認証セッション世代番号, 結果)
handleLoggedOut :: ClientEnv -> Int -> Either ApiClientError () -> Effect () () ClientState ClientAction
handleLoggedOut env seqNo eUnit = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eUnit of
        Right () ->
            finalizeLocalLogout env (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
        Left err
            | isUnauthorizedError err || isAuthMismatchError err ->
                finalizeLocalLogout env (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
            | otherwise ->
                modify $ \ s -> s
                    { isLoggingOut = False
                    , lastError    = Just (formatApiClientError env.messages err)
                    }

-- | 'ToggleAccountSettings' アクションを処理する: アカウント設定モーダルの開閉
-- オフライン時 (キャッシュ認証含む) もプロフィール・ローカル表示同期・ローカルキャッシュ閲覧のため開けるようにする。
handleToggleAccountSettings :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleAccountSettings env = do
    st <- get
    if st.accountSettings.accountModalOpen
        then
            unless (isAccountSettingsBusy st.accountSettings) $
                modify $ \ s -> s
                    { accountSettings = emptyAccountSettingsState
                        { sessionsFetchSeq = s.accountSettings.sessionsFetchSeq + 1
                        }
                    }
        else case currentUserProfile st of
            Just userProf
                | not st.isLoggingOut && not st.versionInfo.isRebuildingCache && not (isSwrPending st) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextFetchSeq :: Int
                    nextFetchSeq = st.accountSettings.sessionsFetchSeq + 1

                    uid :: UserId
                    uid = userProf.id

                    canFetchOnline :: Bool
                    canFetchOnline = isJust (currentAuthSession st) && st.networkStatus == NetworkOnline
                modify $ \ s -> s
                    { accountSettings = emptyAccountSettingsState
                        { accountModalOpen        = True
                        , accountDisplayNameInput = maybe "" toText userProf.displayName
                        , isLoadingStorageUsage   = canFetchOnline
                        , isLoadingSessions       = canFetchOnline
                        , sessionsFetchSeq        = nextFetchSeq
                        , isLoadingLocalCache     = True
                        , trashRetentionDraft     = s.trashRetentionDays
                        }
                    , shortcutsModalOpen = False
                    , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                    }
                when canFetchOnline $ do
                    withAuthedApi env $ \ api -> do
                        now <- env.getCurrentUtcTime
                        AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
                    withAuthedApi env (fmap (AccountSettingsAct . ActiveSessionsLoaded seqNo nextFetchSeq) . fetchActiveSessions)
                io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
            _ -> pure ()

-- | 'InputAccountDisplayName' アクションを処理する: アカウント設定の表示名入力変更
handleInputAccountDisplayName :: Text -> Effect () () ClientState ClientAction
handleInputAccountDisplayName raw =
    modify (\ s -> s { accountSettings = s.accountSettings { accountDisplayNameInput = raw, panelError = Nothing } })

-- | 'SubmitAccountProfile' アクションを処理する: @PUT /api/auth/profile@ の送信
handleSubmitAccountProfile :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitAccountProfile env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.networkStatus == NetworkOnline && not (isAccountSettingsBusy st.accountSettings) && not (isSwrPending st) ->
                case parseDisplayNameInput st.accountSettings.accountDisplayNameInput of
                    Left vErr ->
                        modify (\ s -> s { accountSettings = s.accountSettings { panelError = Just (formatValidationError env.messages vErr) } })
                    Right mDisp -> do
                        let seqNo :: Int
                            seqNo = st.authSessionSeq

                            req :: UpdateProfileRequest
                            req = UpdateProfileRequest { displayName = mDisp }
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isSavingProfile = True
                                , panelError      = Nothing
                                }
                            }
                        withAuthedApi env (\ api -> AccountSettingsAct . AccountProfileUpdated seqNo <$> updateUserProfile api session.csrfToken req)
        _ -> pure ()

-- | 'AccountProfileUpdated' アクションを処理する: @PUT /api/auth/profile@ の応答受信 (認証世代, 結果)
handleAccountProfileUpdated ::
       ClientEnv
    -> Int
    -> Either ApiClientError UserProfile
    -> Effect () () ClientState ClientAction
handleAccountProfileUpdated env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isSavingProfile = False
                        , panelError      = Just (formatApiClientError env.messages err)
                        }
                    }
            Right updatedProfile -> do
                modify $ \ s ->
                    let nextAuth :: AuthState
                        nextAuth = case s.authState of
                            AuthAuthenticated sess ->
                                AuthAuthenticated AuthSessionResponse
                                    { user             = updatedProfile
                                    , csrfToken        = sess.csrfToken
                                    , sessionExpiresAt = sess.sessionExpiresAt
                                    }
                            other -> other
                    in  s
                            { authState       = nextAuth
                            , accountSettings = s.accountSettings
                                { isSavingProfile         = False
                                , accountDisplayNameInput = maybe "" toText updatedProfile.displayName
                                , panelError              = Nothing
                                }
                            }
                            & setAutoDismissNotice env.messages.noticeProfileUpdated
                stAfterProfile <- get
                cacheAuthProfileLocally env updatedProfile (currentAuthSession stAfterProfile >>= (.sessionExpiresAt))

-- | 'InputCurrentPassword' アクションを処理する: 現在のパスワード入力変更
handleInputCurrentPassword :: Text -> Effect () () ClientState ClientAction
handleInputCurrentPassword raw =
    modify (\ s -> s { accountSettings = s.accountSettings { currentPasswordInput = raw, panelError = Nothing } })

-- | 'InputNewPassword' アクションを処理する: 新しいパスワード入力変更
handleInputNewPassword :: Text -> Effect () () ClientState ClientAction
handleInputNewPassword raw =
    modify (\ s -> s { accountSettings = s.accountSettings { newPasswordInput = raw, panelError = Nothing } })

-- | 'InputNewPasswordConfirm' アクションを処理する: 新しいパスワード確認入力変更
handleInputNewPasswordConfirm :: Text -> Effect () () ClientState ClientAction
handleInputNewPasswordConfirm raw =
    modify (\ s -> s { accountSettings = s.accountSettings { newPasswordConfirmInput = raw, panelError = Nothing } })

-- | 'ToggleCurrentPasswordVisibility' アクションを処理する: 現在のパスワード表示/非表示切替
handleToggleCurrentPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleCurrentPasswordVisibility =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
            then s { accountSettings = s.accountSettings { showCurrentPassword = not s.accountSettings.showCurrentPassword } }
            else s

-- | 'ToggleNewPasswordVisibility' アクションを処理する: 新しいパスワード表示/非表示切替
handleToggleNewPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleNewPasswordVisibility =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
            then s { accountSettings = s.accountSettings { showNewPassword = not s.accountSettings.showNewPassword } }
            else s

-- | 'ToggleNewPasswordConfirmVisibility' アクションを処理する: 新しいパスワード確認表示/非表示切替
handleToggleNewPasswordConfirmVisibility :: Effect () () ClientState ClientAction
handleToggleNewPasswordConfirmVisibility =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
            then s { accountSettings = s.accountSettings { showNewPasswordConfirm = not s.accountSettings.showNewPasswordConfirm } }
            else s

-- | 'SubmitChangePassword' アクションを処理する: @PUT /api/auth/password@ の送信
handleSubmitChangePassword :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitChangePassword env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.networkStatus == NetworkOnline && not (isAccountSettingsBusy st.accountSettings) && not (isSwrPending st) ->
                let acc :: AccountSettingsState
                    acc = st.accountSettings
                in  if acc.newPasswordInput /= acc.newPasswordConfirmInput
                        then modify (\ s -> s { accountSettings = acc { panelError = Just env.messages.valPasswordMismatch } })
                        else case mkPassword acc.currentPasswordInput of
                            Left vErr ->
                                modify (\ s -> s { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } })
                            Right curPw -> case mkPassword acc.newPasswordInput >>= validateNewPassword of
                                Left vErr ->
                                    modify (\ s -> s { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } })
                                Right newPw -> do
                                    let seqNo :: Int
                                        seqNo = st.authSessionSeq

                                        req :: ChangePasswordRequest
                                        req = ChangePasswordRequest
                                            { currentPassword = curPw
                                            , newPassword     = validatedNewPassword newPw
                                            }
                                    modify $ \ s -> s
                                        { accountSettings = acc
                                            { showCurrentPassword    = False
                                            , showNewPassword        = False
                                            , showNewPasswordConfirm = False
                                            , isChangingPassword     = True
                                            , panelError             = Nothing
                                            }
                                        }
                                    withAuthedApi env (\ api -> AccountSettingsAct . PasswordChanged seqNo <$> changeUserPassword api session.csrfToken req)
        _ -> pure ()

-- | 'PasswordChanged' アクションを処理する: @PUT /api/auth/password@ の応答受信 (認証世代, 結果)
handlePasswordChanged ::
       ClientEnv
    -> Int
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handlePasswordChanged env seqNo eRes =
    case eRes of
        Left (ClientApiError 401 apiErr)
            | apiErr.field == Just "current_password" -> do
                st <- get
                when (seqNo == st.authSessionSeq) $
                    modify $ \ s -> s
                        { accountSettings = s.accountSettings
                            { isChangingPassword     = False
                            , currentPasswordInput   = ""
                            , showCurrentPassword    = False
                            , showNewPassword        = False
                            , showNewPasswordConfirm = False
                            , panelError             = Just env.messages.errCurrentPasswordIncorrect
                            }
                        }
        _ ->
            guardAuthResponse env seqNo eRes $
                case eRes of
                    Left err ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isChangingPassword     = False
                                , showCurrentPassword    = False
                                , showNewPassword        = False
                                , showNewPasswordConfirm = False
                                , panelError             = Just (formatApiClientError env.messages err)
                                }
                            }
                    Right newSession -> do
                        modify $ \ s -> s
                            { authState       = AuthAuthenticated newSession
                            , accountSettings = s.accountSettings
                                { isChangingPassword      = False
                                , currentPasswordInput    = ""
                                , newPasswordInput        = ""
                                , newPasswordConfirmInput = ""
                                , showCurrentPassword     = False
                                , showNewPassword         = False
                                , showNewPasswordConfirm  = False
                                , panelError              = Nothing
                                , isLoadingSessions       = s.accountSettings.accountModalOpen && s.networkStatus == NetworkOnline
                                , sessionsFetchSeq        = s.accountSettings.sessionsFetchSeq + 1
                                , sessionsError           = Nothing
                                }
                            }
                            & setAutoDismissNotice env.messages.noticePasswordChanged
                        cacheAuthProfileLocally env newSession.user newSession.sessionExpiresAt
                        stAfterPw <- get
                        when (stAfterPw.accountSettings.accountModalOpen && stAfterPw.networkStatus == NetworkOnline) $
                            withAuthedApi
                                env
                                (fmap (AccountSettingsAct . ActiveSessionsLoaded stAfterPw.authSessionSeq stAfterPw.accountSettings.sessionsFetchSeq) . fetchActiveSessions)

-- | 'RequestRevokeAllSessions' アクションを処理する: 全端末セッション失効の確認ステップを開く
handleRequestRevokeAllSessions :: Effect () () ClientState ClientAction
handleRequestRevokeAllSessions =
    modify $ \ s ->
        if isAccountSettingsBusy s.accountSettings || isSwrPending s || isNothing (currentAuthSession s) || s.networkStatus == NetworkOffline
            then s
            else s
                { accountSettings = s.accountSettings
                    { confirmRevokeAll       = True
                    , confirmRevokeOthers    = False
                    , confirmDeleteAccount   = False
                    , confirmClearLocalCache = False
                    , panelError             = Nothing
                    }
                }

-- | 'CancelRevokeAllSessions' アクションを処理する: 全端末セッション失効の確認ステップを閉じる
handleCancelRevokeAllSessions :: Effect () () ClientState ClientAction
handleCancelRevokeAllSessions =
    modify (\ s -> s { accountSettings = s.accountSettings { confirmRevokeAll = False } })

-- | 'ConfirmRevokeAllSessions' アクションを処理する: @POST /api/auth/sessions/revoke-all@ を実行する
handleConfirmRevokeAllSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRevokeAllSessions env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.networkStatus == NetworkOnline && not (isAccountSettingsBusy st.accountSettings) && not (isSwrPending st) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingSessions = True
                        , confirmRevokeAll   = False
                        , panelError         = Nothing
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . AllSessionsRevoked seqNo <$> revokeAllSessions api session.csrfToken)
        _ -> pure ()

-- | 'AllSessionsRevoked' アクションを処理する: @POST /api/auth/sessions/revoke-all@ の応答受信 (認証世代, 結果)
handleAllSessionsRevoked ::
       ClientEnv
    -> Int
    -> Either ApiClientError RevokeSessionsResponse
    -> Effect () () ClientState ClientAction
handleAllSessionsRevoked env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingSessions = False
                        , panelError         = Just (formatApiClientError env.messages err)
                        }
                    }
            Right _ -> do
                stCur <- get
                finalizeLocalLogout env (currentUserId stCur) NoticeAutoDismiss env.messages.noticeAllSessionsRevoked

-- | 'RefreshStorageUsage' アクションを処理する: ストレージ使用量および IndexedDB ローカルキャッシュ使用量の再取得
handleRefreshStorageUsage :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshStorageUsage env = do
    st <- get
    case currentUserProfile st of
        Just userProf | st.accountSettings.accountModalOpen -> do
            let seqNo :: Int
                seqNo = st.authSessionSeq

                uid :: UserId
                uid = userProf.id

                canFetchOnline :: Bool
                canFetchOnline = isJust (currentAuthSession st) && st.networkStatus == NetworkOnline
            modify $ \ s -> s
                { accountSettings = s.accountSettings
                    { isLoadingStorageUsage = canFetchOnline
                    , storageUsageError     = Nothing
                    , isLoadingLocalCache   = True
                    , localCacheError       = Nothing
                    }
                }
            when canFetchOnline $
                withAuthedApi env $ \ api -> do
                    now <- env.getCurrentUtcTime
                    AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
            io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
        _ -> pure ()

-- | 'StorageUsageLoaded' アクションを処理する: @GET /api/auth/storage-usage@ の応答受信 (認証世代, 取得時刻 UTC, 結果)
handleStorageUsageLoaded ::
       ClientEnv
    -> Int
    -> UTCTime
    -> Either ApiClientError StorageUsageResponse
    -> Effect () () ClientState ClientAction
handleStorageUsageLoaded env seqNo nowUtc eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s ->
                    if s.accountSettings.accountModalOpen
                        then s
                            { accountSettings = s.accountSettings
                                { isLoadingStorageUsage = False
                                , storageUsageError     = Just (formatApiClientError env.messages err)
                                }
                            }
                        else s
            Right usage ->
                modify $ \ s ->
                    let acc :: AccountSettingsState
                        acc = s.accountSettings

                        shouldSyncDraft :: Bool
                        shouldSyncDraft =
                            not acc.isSavingTrashRetention
                                && (acc.trashRetentionDraft == s.trashRetentionDays || isNothing acc.storageUsage)

                        retentionDaysInt :: Maybe Int
                        retentionDaysInt = fmap trashRetentionDaysValue usage.trashRetentionDays

                        nextAcc :: AccountSettingsState
                        nextAcc
                            | acc.accountModalOpen = acc
                                { isLoadingStorageUsage = False
                                , storageUsage          = Just usage
                                , storageUsageError     = Nothing
                                , trashRetentionDraft   =
                                    if shouldSyncDraft
                                        then retentionDaysInt
                                        else acc.trashRetentionDraft
                                }
                            | otherwise = acc
                    in  s
                            { trashRetentionDays = retentionDaysInt
                            , trashNowUtc        = Just nowUtc
                            , accountSettings    = nextAcc
                            }

-- | 'LocalCacheUsageLoaded' アクションを処理する: IndexedDB ローカルキャッシュ使用量集計の応答受信
handleLocalCacheUsageLoaded ::
       Int
    -> Either Text LocalCacheUsage
    -> Effect () () ClientState ClientAction
handleLocalCacheUsageLoaded seqNo eLocal = do
    st <- get
    when (seqNo == st.authSessionSeq && st.accountSettings.accountModalOpen) $
        modify $ \ s -> case eLocal of
            Left err -> s
                { accountSettings = s.accountSettings
                    { isLoadingLocalCache = False
                    , localCacheError     = Just err
                    }
                }
            Right localUsage -> s
                { accountSettings = s.accountSettings
                    { isLoadingLocalCache = False
                    , localCacheUsage     = Just localUsage
                    , localCacheError     = Nothing
                    }
                }

-- | 'RequestClearLocalCache' アクションを処理する: ローカルキャッシュ手動クリアの二段階確認を開く
handleRequestClearLocalCache :: Effect () () ClientState ClientAction
handleRequestClearLocalCache =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen
            && not (isAccountSettingsBusy s.accountSettings)
            && not (isSwrPending s)
            && isJust (currentAuthSession s)
            && s.networkStatus == NetworkOnline
            then s
                { accountSettings = s.accountSettings
                    { confirmClearLocalCache = True
                    , confirmRevokeAll       = False
                    , confirmRevokeOthers    = False
                    , confirmDeleteAccount   = False
                    , localCacheError        = Nothing
                    }
                }
            else s

-- | 'CancelClearLocalCache' アクションを処理する: ローカルキャッシュ手動クリアの二段階確認を閉じる
handleCancelClearLocalCache :: Effect () () ClientState ClientAction
handleCancelClearLocalCache =
    modify (\ s -> s { accountSettings = s.accountSettings { confirmClearLocalCache = False } })

-- | 'ConfirmClearLocalCache' アクションを処理する: IndexedDB のオフライン文書キャッシュ (@cached_docs@) のみを安全にクリアする
handleConfirmClearLocalCache :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmClearLocalCache env = do
    st <- get
    case currentUserId st of
        Just uid
            | st.accountSettings.accountModalOpen
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st)
                && st.networkStatus == NetworkOnline -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isClearingLocalCache   = True
                        , confirmClearLocalCache = False
                        , localCacheError        = Nothing
                        }
                    }
                io (AccountSettingsAct . LocalCacheCleared seqNo <$> env.offlineStore.clearUserCachedDocsChecked uid)
        _ -> pure ()

-- | 'LocalCacheCleared' アクションを処理する: ローカル文書キャッシュクリア結果の反映 (ドラフト・未同期保存キュー・競合退避は完全保護)
handleLocalCacheCleared ::
       ClientEnv
    -> Int
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleLocalCacheCleared env seqNo eRes = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eRes of
        Left err ->
            modify $ \ s -> s
                { accountSettings = s.accountSettings
                    { isClearingLocalCache = False
                    , localCacheError      = Just err
                    }
                }
        Right () -> do
            modify $ \ s -> s
                { cachedDocuments      = Map.empty
                , cachedDocSummaries   = Map.empty
                , cacheAccessOrder     = Map.empty
                , accountSettings      = s.accountSettings
                    { isClearingLocalCache = False
                    , localCacheError      = Nothing
                    , isLoadingLocalCache  = s.accountSettings.accountModalOpen
                    }
                }
                & setAutoDismissNotice env.messages.accountStorageUi.noticeLocalCacheCleared
            case currentUserId st of
                Just uid | st.accountSettings.accountModalOpen ->
                    io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
                _ -> pure ()

-- | 'SelectTrashRetentionDays' アクションを処理する: ゴミ箱自動期限削除の保持期間プリセット選択変更
handleSelectTrashRetentionDays :: Maybe Int -> Effect () () ClientState ClientAction
handleSelectTrashRetentionDays mDays =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
            then s
                { accountSettings = s.accountSettings
                    { trashRetentionDraft = mDays
                    , panelError          = Nothing
                    }
                }
            else s

-- | 'SubmitTrashRetention' アクションを処理する: @PUT /api/auth/trash-retention@ を送信する
handleSubmitTrashRetention :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitTrashRetention env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.accountSettings.accountModalOpen
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st)
                && st.networkStatus == NetworkOnline ->
                case validateTrashRetentionDays st.accountSettings.trashRetentionDraft of
                    Left vErr ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { panelError = Just (formatValidationError env.messages vErr)
                                }
                            }
                    Right validDays -> do
                        let seqNo :: Int
                            seqNo = st.authSessionSeq

                            req :: UpdateTrashRetentionRequest
                            req = UpdateTrashRetentionRequest
                                { trashRetentionDays = fmap trashRetentionDaysValue validDays
                                }
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isSavingTrashRetention = True
                                , panelError             = Nothing
                                }
                            }
                        withAuthedApi env $ \ api -> do
                            now <- env.getCurrentUtcTime
                            AccountSettingsAct . TrashRetentionSaved seqNo now <$> updateTrashRetention api session.csrfToken req
        _ -> pure ()

-- | 'TrashRetentionSaved' アクションを処理する: @PUT /api/auth/trash-retention@ の応答受信
handleTrashRetentionSaved ::
       ClientEnv
    -> Int
    -> UTCTime
    -> Either ApiClientError StorageUsageResponse
    -> Effect () () ClientState ClientAction
handleTrashRetentionSaved env seqNo nowUtc eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isSavingTrashRetention = False
                        , panelError             = Just (formatApiClientError env.messages err)
                        }
                    }
            Right usage -> do
                let retentionDaysInt :: Maybe Int
                    retentionDaysInt = fmap trashRetentionDaysValue usage.trashRetentionDays
                modify $ \ s -> s
                    { trashRetentionDays = retentionDaysInt
                    , trashNowUtc        = Just nowUtc
                    , accountSettings    = s.accountSettings
                        { isSavingTrashRetention = False
                        , storageUsage           = Just usage
                        , storageUsageError      = Nothing
                        , trashRetentionDraft    = retentionDaysInt
                        , panelError             = Nothing
                        }
                    }
                    & setAutoDismissNotice (formatTrashRetentionSavedNotice env.messages retentionDaysInt)
                stAfter <- get
                when (stAfter.filterState.status == StatusTrashed || stAfter.filterState.status == StatusAll) $ do
                    reloadDocumentsForCurrentFilter env
                    when (stAfter.networkStatus == NetworkOnline && isJust (currentAuthSession stAfter)) $
                        reloadTagsAndFolders env

-- | 'RefreshActiveSessions' アクションを処理する: アクティブセッション一覧 (@GET /api/auth/sessions@) の再取得
handleRefreshActiveSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshActiveSessions env = do
    st <- get
    case currentAuthSession st of
        Just _
            | st.accountSettings.accountModalOpen
                && st.networkStatus == NetworkOnline
                && not st.accountSettings.isLoadingSessions -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextFetchSeq :: Int
                    nextFetchSeq = st.accountSettings.sessionsFetchSeq + 1
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isLoadingSessions = True
                        , sessionsFetchSeq  = nextFetchSeq
                        , sessionsError     = Nothing
                        }
                    }
                withAuthedApi env (fmap (AccountSettingsAct . ActiveSessionsLoaded seqNo nextFetchSeq) . fetchActiveSessions)
        _ -> pure ()

-- | 'ActiveSessionsLoaded' アクションを処理する: @GET /api/auth/sessions@ の応答受信 (認証世代, セッション取得世代, 結果)
handleActiveSessionsLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Either ApiClientError ActiveSessionListResponse
    -> Effect () () ClientState ClientAction
handleActiveSessionsLoaded env seqNo fetchSeq eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s ->
                    if s.accountSettings.accountModalOpen && s.accountSettings.sessionsFetchSeq == fetchSeq
                        then s
                            { accountSettings = s.accountSettings
                                { isLoadingSessions = False
                                , sessionsError     = Just (formatApiClientError env.messages err)
                                }
                            }
                        else s
            Right res ->
                modify $ \ s ->
                    if s.accountSettings.accountModalOpen && s.accountSettings.sessionsFetchSeq == fetchSeq
                        then s
                            { accountSettings = s.accountSettings
                                { isLoadingSessions = False
                                , activeSessions    = res.sessions
                                , sessionsLoaded    = True
                                , sessionsError     = Nothing
                                }
                            }
                        else s

-- | 'RevokeActiveSession' アクションを処理する: 指定セッションを個別失効 (@DELETE /api/auth/sessions/{sessionId}@) する
handleRevokeActiveSession :: ClientEnv -> SessionId -> Effect () () ClientState ClientAction
handleRevokeActiveSession env sid = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.accountSettings.accountModalOpen
                && st.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { revokingSessionId = Just sid
                        , sessionsError     = Nothing
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . ActiveSessionRevoked seqNo sid <$> revokeSessionById api session.csrfToken sid)
        _ -> pure ()

-- | 'ActiveSessionRevoked' アクションを処理する: @DELETE /api/auth/sessions/{sessionId}@ の応答受信
handleActiveSessionRevoked ::
       ClientEnv
    -> Int
    -> SessionId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleActiveSessionRevoked env seqNo sid eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { revokingSessionId = Nothing
                        , sessionsError     = Just (formatApiClientError env.messages err)
                        }
                    }
            Right () ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { revokingSessionId = Nothing
                        , isLoadingSessions = False
                        , sessionsFetchSeq  = s.accountSettings.sessionsFetchSeq + 1
                        , sessionsError     = Nothing
                        , activeSessions    = filter (\ info -> info.sessionId /= sid) s.accountSettings.activeSessions
                        }
                    }
                    & setAutoDismissNotice env.messages.accountStorageUi.noticeSessionRevoked

-- | 'RequestRevokeOtherSessions' アクションを処理する: 「現在の端末以外をすべてサインアウト」の確認ステップを開く
handleRequestRevokeOtherSessions :: Effect () () ClientState ClientAction
handleRequestRevokeOtherSessions =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen
            && not (isAccountSettingsBusy s.accountSettings)
            && not (isSwrPending s)
            && isJust (currentAuthSession s)
            && s.networkStatus == NetworkOnline
            then s
                { accountSettings = s.accountSettings
                    { confirmRevokeOthers    = True
                    , confirmRevokeAll       = False
                    , confirmDeleteAccount   = False
                    , confirmClearLocalCache = False
                    , sessionsError          = Nothing
                    }
                }
            else s

-- | 'CancelRevokeOtherSessions' アクションを処理する: 「現在の端末以外をすべてサインアウト」の確認ステップを閉じる
handleCancelRevokeOtherSessions :: Effect () () ClientState ClientAction
handleCancelRevokeOtherSessions =
    modify (\ s -> s { accountSettings = s.accountSettings { confirmRevokeOthers = False } })

-- | 'ConfirmRevokeOtherSessions' アクションを処理する: @POST /api/auth/sessions/revoke-others@ を実行する
handleConfirmRevokeOtherSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRevokeOtherSessions env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.accountSettings.accountModalOpen
                && st.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingOtherSessions = True
                        , confirmRevokeOthers     = False
                        , sessionsError           = Nothing
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . OtherSessionsRevoked seqNo <$> revokeOtherSessions api session.csrfToken)
        _ -> pure ()

-- | 'OtherSessionsRevoked' アクションを処理する: @POST /api/auth/sessions/revoke-others@ の応答受信
handleOtherSessionsRevoked ::
       ClientEnv
    -> Int
    -> Either ApiClientError RevokeSessionsResponse
    -> Effect () () ClientState ClientAction
handleOtherSessionsRevoked env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingOtherSessions = False
                        , sessionsError           = Just (formatApiClientError env.messages err)
                        }
                    }
            Right res ->
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingOtherSessions = False
                        , isLoadingSessions       = False
                        , sessionsFetchSeq        = s.accountSettings.sessionsFetchSeq + 1
                        , sessionsError           = Nothing
                        , activeSessions          = filter (.isCurrent) s.accountSettings.activeSessions
                        }
                    }
                    & setAutoDismissNotice (formatOtherSessionsRevokedNotice env.messages (nonNegativeIntValue res.revokedCount))

-- | 'InputDeleteAccountPassword' アクションを処理する: アカウント削除確認用の現在パスワード入力変更
handleInputDeleteAccountPassword :: Text -> Effect () () ClientState ClientAction
handleInputDeleteAccountPassword raw =
    modify $ \ s -> s
        { accountSettings = s.accountSettings
            { deleteAccountPasswordInput = raw
            , confirmDeleteAccount       = False
            , deleteAccountError         = Nothing
            }
        }

-- | 'ToggleDeleteAccountPasswordVisibility' アクションを処理する: アカウント削除確認用パスワード表示/非表示切替
handleToggleDeleteAccountPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleDeleteAccountPasswordVisibility =
    modify $ \ s ->
        if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
            then s { accountSettings = s.accountSettings { showDeleteAccountPassword = not s.accountSettings.showDeleteAccountPassword } }
            else s

-- | 'RequestDeleteAccount' アクションを処理する: パスワード入力検証後にアカウント削除最終確認ステップを開く
handleRequestDeleteAccount :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestDeleteAccount env = do
    st <- get
    case currentAuthSession st of
        Just _
            | st.accountSettings.accountModalOpen
                && st.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st) ->
                case mkPassword st.accountSettings.deleteAccountPasswordInput of
                    Left vErr ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { confirmDeleteAccount = False
                                , deleteAccountError   = Just (formatValidationError env.messages vErr)
                                }
                            }
                    Right _ ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { confirmDeleteAccount      = True
                                , confirmRevokeAll          = False
                                , confirmRevokeOthers       = False
                                , confirmClearLocalCache    = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Nothing
                                }
                            }
        _ -> pure ()

-- | 'CancelDeleteAccount' アクションを処理する: アカウント削除最終確認ステップを閉じる
handleCancelDeleteAccount :: Effect () () ClientState ClientAction
handleCancelDeleteAccount =
    modify (\ s -> s { accountSettings = s.accountSettings { confirmDeleteAccount = False, deleteAccountError = Nothing } })

-- | 'ConfirmDeleteAccount' アクションを処理する: @DELETE /api/auth/account@ を確定送信する
handleConfirmDeleteAccount :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmDeleteAccount env = do
    st <- get
    case currentAuthSession st of
        Just session
            | st.accountSettings.accountModalOpen
                && st.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy st.accountSettings)
                && not (isSwrPending st) ->
                case mkPassword st.accountSettings.deleteAccountPasswordInput of
                    Left vErr ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { confirmDeleteAccount = False
                                , deleteAccountError   = Just (formatValidationError env.messages vErr)
                                }
                            }
                    Right curPw -> do
                        let seqNo :: Int
                            seqNo = st.authSessionSeq

                            req :: DeleteAccountRequest
                            req = DeleteAccountRequest
                                { currentPassword = curPw
                                }
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isDeletingAccount         = True
                                , confirmDeleteAccount      = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Nothing
                                }
                            }
                        withAuthedApi env (\ api -> AccountSettingsAct . AccountDeleted seqNo <$> deleteAccount api session.csrfToken req)
        _ -> pure ()

-- | 'AccountDeleted' アクションを処理する: @DELETE /api/auth/account@ の応答受信
handleAccountDeleted ::
       ClientEnv
    -> Int
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleAccountDeleted env seqNo eRes =
    case eRes of
        Left (ClientApiError 401 apiErr)
            | apiErr.field == Just "current_password" -> do
                st <- get
                when (seqNo == st.authSessionSeq) $
                    modify $ \ s -> s
                        { accountSettings = s.accountSettings
                            { isDeletingAccount          = False
                            , deleteAccountPasswordInput = ""
                            , showDeleteAccountPassword  = False
                            , confirmDeleteAccount       = False
                            , deleteAccountError         = Just env.messages.errCurrentPasswordIncorrect
                            }
                        }
        _ ->
            guardAuthResponse env seqNo eRes $
                case eRes of
                    Left err ->
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isDeletingAccount         = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Just (formatApiClientError env.messages err)
                                }
                            }
                    Right () -> do
                        stCur <- get
                        finalizeLocalLogout env (currentUserId stCur) NoticeSticky env.messages.accountStorageUi.noticeAccountDeleted

-- | 'TabBecameVisible' アクションを処理する: ブラウザタブがフォアグラウンドへ復帰した (@visibilitychange: visible@)
handleTabBecameVisible :: ClientEnv -> Effect () () ClientState ClientAction
handleTabBecameVisible env = do
    st <- get
    case st.authState of
        AuthAuthenticated{}
            | st.networkStatus == NetworkOnline
                && not st.isLoggingOut
                && not st.isCheckingVisibilityAuth -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify (\ s -> s { isCheckingVisibilityAuth = True })
                withAuthedApi env (fmap (VisibilityAuthChecked seqNo) . getCurrentUser)
        _ -> pure ()

-- | 'VisibilityAuthChecked' アクションを処理する: タブ復帰時の軽量 @GET /api/auth/me@ 認証整合チェック結果 (認証世代, 結果)
handleVisibilityAuthChecked ::
       ClientEnv
    -> Int
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleVisibilityAuthChecked env seqNo eSession = do
    stBefore <- get
    when (seqNo == stBefore.authSessionSeq) $ do
        modify (\ s -> s { isCheckingVisibilityAuth = False })
        case stBefore.authState of
            AuthAuthenticated curSession -> case eSession of
                Right serverSession
                    | serverSession.user.id /= curSession.user.id ->
                        handleAuthUserMismatch env
                    | otherwise -> do
                        modify (\ s -> s { authState = AuthAuthenticated serverSession })
                        cacheAuthProfileLocally env serverSession.user serverSession.sessionExpiresAt
                        when (stBefore.networkStatus == NetworkOnline) $
                            triggerPreferencesAndCursorsSync env
                Left err
                    | isUnauthorizedError err -> handleSessionExpired env
                    | isAuthMismatchError err -> handleAuthUserMismatch env
                    | otherwise               -> pure ()
            _ -> pure ()

-- | 'TabBecameHidden' アクションを処理する: ブラウザタブが非表示または離脱 (@visibilitychange: hidden@ / @pagehide@) になった (カーソルバッチ同期トリガ)
handleTabBecameHidden :: ClientEnv -> Effect () () ClientState ClientAction
handleTabBecameHidden env = do
    flushDirtyCursorsToServer env
    stNow <- get
    let isErrorStatus :: Bool
        isErrorStatus = case stNow.prefsSync.prefsSyncStatus of
            PrefsSyncError{} -> True
            _                -> False
    when (stNow.prefsSync.prefsDirty
            && not isErrorStatus
            && not stNow.prefsSync.prefsPushInFlight
            && stNow.prefsSync.prefsLocalLoaded
            && stNow.prefsSync.prefsServerLoaded
            && stNow.networkStatus == NetworkOnline
            && isJust (currentAuthSession stNow)) $
        pushUserPreferencesToServer env

-- | 'BootCachedAuthScrubChecked' アクションを処理する: 起動時 401 または別ユーザー認証時にキャッシュ済み前回ユーザーを検知し、
-- 残留表示設定をゲスト基準へ戻すとともに PWA スタンドアロン復元対象文書 ID を引き継ぐ (認証世代, 前回キャッシュ所有者, PWA 復元対象文書 ID)
handleBootCachedAuthScrubChecked ::
       ClientEnv
    -> Int
    -> Maybe UserId
    -> Maybe DocumentId
    -> Effect () () ClientState ClientAction
handleBootCachedAuthScrubChecked env seqNo mPrevUid mPwaDoc = do
    st <- get
    when (seqNo == st.authSessionSeq) $ do
        modify (\ s -> s { workspaceLoad = s.workspaceLoad { bootAuthScrubPending = False } })
        stCleared <- get
        case (stCleared.authState, mPrevUid) of
            (AuthUnauthenticated{}, Just _) -> do
                modify (\ s -> s { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings })
                syncDisplaySettingsToDomAndEditor env
            (AuthAuthenticated session, Just prevUid) -> do
                when (prevUid /= session.user.id && not stCleared.prefsSync.prefsUserDisplayLoadedOrEdited) $ do
                    modify (\ s -> s { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings })
                    syncDisplaySettingsToDomAndEditor env
                when (isNothing stCleared.publicShareView) (bootstrapAuthenticatedWorkspace env)
            (AuthAuthenticated{}, Nothing) -> do
                for_ mPwaDoc $ \ pwaDocId ->
                    when (stCleared.workspaceLoad.pwaStandaloneMode
                            && isNothing stCleared.routing.pendingDeepLinkDocId
                            && not stCleared.routing.suppressInitialDraftAutoOpen) $
                        modify (\ s -> s { workspaceLoad = s.workspaceLoad { pwaRestoreDocId = Just pwaDocId } })
                when (isNothing stCleared.publicShareView) (bootstrapAuthenticatedWorkspace env)
            _ -> pure ()

updateAuthFormField :: (AuthFormState -> AuthFormState) -> Effect () () ClientState ClientAction
updateAuthFormField fn =
    modify $ \ st -> case st.authState of
        AuthUnauthenticated form -> st { authState = AuthUnauthenticated (fn form) }
        _                        -> st

-- | アカウント設定モーダル（プロフィール・パスワード・ストレージ・ゴミ箱保持・セッション・退会）のサブアクションを処理する。
handleAccountSettingsAction :: ClientEnv -> AccountSettingsAction -> Effect () () ClientState ClientAction
handleAccountSettingsAction env action = case action of
    ToggleAccountSettings ->
        handleToggleAccountSettings env
    InputAccountDisplayName a1 ->
        handleInputAccountDisplayName a1
    SubmitAccountProfile ->
        handleSubmitAccountProfile env
    AccountProfileUpdated a1 a2 ->
        handleAccountProfileUpdated env a1 a2
    InputCurrentPassword a1 ->
        handleInputCurrentPassword a1
    InputNewPassword a1 ->
        handleInputNewPassword a1
    InputNewPasswordConfirm a1 ->
        handleInputNewPasswordConfirm a1
    ToggleCurrentPasswordVisibility ->
        handleToggleCurrentPasswordVisibility
    ToggleNewPasswordVisibility ->
        handleToggleNewPasswordVisibility
    ToggleNewPasswordConfirmVisibility ->
        handleToggleNewPasswordConfirmVisibility
    SubmitChangePassword ->
        handleSubmitChangePassword env
    PasswordChanged a1 a2 ->
        handlePasswordChanged env a1 a2
    RequestRevokeAllSessions ->
        handleRequestRevokeAllSessions
    CancelRevokeAllSessions ->
        handleCancelRevokeAllSessions
    ConfirmRevokeAllSessions ->
        handleConfirmRevokeAllSessions env
    AllSessionsRevoked a1 a2 ->
        handleAllSessionsRevoked env a1 a2
    RefreshStorageUsage ->
        handleRefreshStorageUsage env
    StorageUsageLoaded a1 a2 a3 ->
        handleStorageUsageLoaded env a1 a2 a3
    LocalCacheUsageLoaded a1 a2 ->
        handleLocalCacheUsageLoaded a1 a2
    RequestClearLocalCache ->
        handleRequestClearLocalCache
    CancelClearLocalCache ->
        handleCancelClearLocalCache
    ConfirmClearLocalCache ->
        handleConfirmClearLocalCache env
    LocalCacheCleared a1 a2 ->
        handleLocalCacheCleared env a1 a2
    SelectTrashRetentionDays a1 ->
        handleSelectTrashRetentionDays a1
    SubmitTrashRetention ->
        handleSubmitTrashRetention env
    TrashRetentionSaved a1 a2 a3 ->
        handleTrashRetentionSaved env a1 a2 a3
    RefreshActiveSessions ->
        handleRefreshActiveSessions env
    ActiveSessionsLoaded a1 a2 a3 ->
        handleActiveSessionsLoaded env a1 a2 a3
    RevokeActiveSession a1 ->
        handleRevokeActiveSession env a1
    ActiveSessionRevoked a1 a2 a3 ->
        handleActiveSessionRevoked env a1 a2 a3
    RequestRevokeOtherSessions ->
        handleRequestRevokeOtherSessions
    CancelRevokeOtherSessions ->
        handleCancelRevokeOtherSessions
    ConfirmRevokeOtherSessions ->
        handleConfirmRevokeOtherSessions env
    OtherSessionsRevoked a1 a2 ->
        handleOtherSessionsRevoked env a1 a2
    InputDeleteAccountPassword a1 ->
        handleInputDeleteAccountPassword a1
    ToggleDeleteAccountPasswordVisibility ->
        handleToggleDeleteAccountPasswordVisibility
    RequestDeleteAccount ->
        handleRequestDeleteAccount env
    CancelDeleteAccount ->
        handleCancelDeleteAccount
    ConfirmDeleteAccount ->
        handleConfirmDeleteAccount env
    AccountDeleted a1 a2 ->
        handleAccountDeleted env a1 a2
