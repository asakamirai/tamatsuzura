{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Auth
    ( handleAuthAction
    , handleAccountSettingsAction
    , handleInitialize
    , handleBootDeviceSnapshotLoaded
    , handleInitialRouteLoaded
    , handleBrowserPopState
    , handleLaunchQueueRouteReceived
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
    , handleToggleDocumentStorageUsage
    , handleSelectDocumentStorageUsageStatus
    , handleLoadMoreDocumentStorageUsage
    , handleDocumentStorageUsageLoaded
    , handleOpenDocumentFromStorageUsage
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
    , shortVisibilityCooldownSeconds
    , handleTabBecameVisible
    , handleTabHiddenTimestamped
    , handleVisibilityCheckSkippedOnCooldown
    , handleVisibilityAuthChecked
    , handleTabBecameHidden
    , handlePageBecameFrozen
    , handleSelectedDocumentNotModified
    , handlePersistentStorageIdleTimerFired
    , handlePersistentStorageChecked
    , handleBootCachedAuthScrubChecked
    , handlePwaStandaloneDetected
    , handlePwaRestoreTargetLoaded
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Either                     (fromRight)
import           Data.Foldable                   (for_)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import           Data.Time.Clock                 (NominalDiffTime, UTCTime, diffUTCTime)
import           Miso                            (Effect, io, io_, modify, withSink)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , changeUserPassword
    , clearApiClientEtagCache
    , deleteAccount
    , fetchActiveSessions
    , fetchDocumentStorageUsage
    , fetchStorageUsage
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
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.I18n
    ( AccountStorageUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatOtherSessionsRevokedNotice
    , formatTrashRetentionSavedNotice
    , formatValidationError
    , parseBrowserLocale
    )
import           TamaTsuzura.Client.Ids
    ( DocRefreshTag
    , DocStorageUsageTag
    , ReqSeq
    , SessionSeq
    , SessionsFetchTag
    , initialReqSeq
    , nextReqSeq
    )
import           TamaTsuzura.Client.OfflineSync
    ( BootDeviceSnapshot(..)
    , CachedAuthProfile(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , LocalCacheUsage(..)
    , LocalProtectedDataSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , SyncedDisplaySettings(..)
    , TabSyncEvent(..)
    , applySyncedDisplaySettings
    , extractSyncedDisplaySettings
    , hasAnyProtectedLocalCount
    , isCachedAuthProfileExpired
    , isNetworkError
    , resetSyncedDisplayToBaseline
    )
import qualified TamaTsuzura.Client.OfflineSync           as OS
    ( SessionUiSnapshot(..)
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , PwaShortcutAction(..)
    , RouteParseResult(..)
    , parseAppRoute
    , parsePwaShortcutAction
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutPlatform
    , sanitizeCustomShortcuts
    , shortcutPlatformFromBool
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , DocumentStatusFilter(..)
    , HealthStatus(..)
    , ListLimit
    , ListOffset
    , defaultListLimitValue
    , defaultListOffsetValue
    , listLimitValue
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , DeleteAccountRequest(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , RevokeSessionsResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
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
import           TamaTsuzura.ExtensionApi        (CommandId, ExtensionId)

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , AccountSettingsAction(..)
    , AuthAction(..)
    , DocumentsAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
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
    , ActiveEditor(..)
    , ActiveMenu(..)
    , AsyncData(..)
    , ConfirmDialog(..)
    , EditorViewMode(..)
    , LruCache(..)
    , SecretText(..)
    , ShortcutEditorState(..)
    , StatusNotice(..)
    , asyncReadyMaybe
    , selectedDocId
    , selectedDocumentMaybe
    , withWorkspaceOr
    , clearAsyncError
    , emptyLruCache
    , failAsyncLoad
    , finishAsyncMutation
    , isAsyncLoading
    , mapAsyncReady
    , startAsyncLoad
    , isAccountSettingsBusy
    , SettingsTab(..)
    , VersionInfoModalState(..)
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsEditorState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsListState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , workspaceMaybe
    , workspaceWithMode
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceMode
    , modifyWorkspaceWithDevice
    , isBootingSession
    , isPublicShareSession
    , isWorkspaceSession
    , advanceResetCountersFrom
    , currentAuthSession
    , currentUserId
    , FilterState(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , PrefsSyncStatus(..)
    , PublicShareViewState(..)
    , ClientState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , WorkspaceLoadState(..)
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
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , isSettingsTabOpen
    , setAutoDismissNotice
    , resolveStateMessages
    , shouldRenderListPane
    , syncWritingStatsCache
    , clearSelectedDocumentState
    )
import           TamaTsuzura.Client.Update.Core
    ( enterInvalidPublicShareRoute
    , enterPublicShareRoute
    , knownExtensionCommandKeys
    , syncBrowserUrl
    , currentAppRoute
    , getCurrentUserWithDozeRetry
    , cacheAuthProfileLocally
    , triggerRevalidateOfflineAuth
    , syncDisplaySettingsToDomAndEditor
    , syncMemoryLimitsForDevice
    , releaseBackgroundMemory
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
    , closeBackupZipModalIfIdle
    , toggleSettingsTab
    , finalizeLocalLogout
    , loadUserTemplatesFromServer
    , executeLogout
    , releaseSyncLockIfHeld
    , triggerSyncNext
    , ensureSidebarWorkspaceLoaded
    , ensureFullOfflineStoreLoaded
    , ensureHealthFetchedForUnauth
    , requestPersistentStorageIfEligible
    , checkProtectedLocalDataWithFallback
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( triggerPreferencesAndCursorsSync
    , pushUserPreferencesToServerWithKeepalive
    , flushDirtyCursorsToServerWithKeepalive
    , flushSelectedCursorPosition
    )
import           TamaTsuzura.Client.Update.Nav
    ( triggerSessionBootstrap
    , triggerSessionBootstrapWithNetworkCheck
    , bootstrapAuthenticatedWorkspace
    , bootstrapOfflineWorkspace
    , reconcileFailedDeepLinkRoute
    , openDocumentWithMode
    , maybeOpenInitialDocument
    , loadAuthenticatedWorkspace
    , executeWorkspaceShortcutAction
    )
import           TamaTsuzura.Client.Update.Swr
    ( demoteSwrToOfflineCached
    , handleSyncBootInitialize
    , promoteSwrToAuthenticated
    , teardownSwrOnAuthFailure
    , triggerSwrBootProbe
    )

-- | 'Initialize' アクションを処理する: @hs_start@ で同期ブートストラップ済みの場合は状態を維持したまま
-- 初期 Effect と @GET /api/me@ 検証を接続し、未解決時は同期端末スナップショット一括読込・
-- 認証セッション確認・SWR キャッシュ先行表示プローブを並列発火する (M83 P-BOOT-03 / M88 Phase 1)。
handleInitialize :: ClientEnv -> Effect () () ClientState ClientAction
handleInitialize env = do
    st0 <- get
    case st0.session of
        SessionWorkspace (ModeSwrPending swrUser docId) ws
            | Just pending <- ws.account.workspaceLoad.syncBootPendingEffects ->
                handleSyncBootInitialize env swrUser docId pending
        _ ->
            runAsyncInitialize
  where
    runAsyncInitialize :: Effect () () ClientState ClientAction
    runAsyncInitialize = do
        modifyDeviceM $ \ d -> d
            { routing                 = d.routing { initialRoutePending = True, appBasePath = env.router.appBasePath }
            , viewportNarrowResolved  = False
            , displaySettingsResolved = False
            }
        io $ do
            mSnap <- env.offlineStore.readBootDeviceSnapshot
            snap  <- maybe (assembleBootDeviceSnapshot env) pure mSnap
            pure (LifecycleAct (BootDeviceSnapshotLoaded snap))
        triggerSessionBootstrapWithNetworkCheck env False
        triggerSwrBootProbe env

    assembleBootDeviceSnapshot :: ClientEnv -> IO BootDeviceSnapshot
    assembleBootDeviceSnapshot clientEnv = do
        tzOff      <- clientEnv.offlineStore.getTimezoneOffsetMinutes
        ds         <- clientEnv.offlineStore.loadDisplaySettings
        guestDs    <- clientEnv.offlineStore.loadGuestDisplaySettings
        isNarrow   <- clientEnv.offlineStore.isViewportNarrow
        isCompact  <- clientEnv.offlineStore.isViewportCompact
        isCoarse   <- clientEnv.offlineStore.isCoarsePointer
        isMac      <- clientEnv.offlineStore.isMacPlatform
        rawLocale  <- clientEnv.offlineStore.readBrowserLocale
        standalone <- clientEnv.offlineStore.isPwaStandalone
        discarded  <- clientEnv.offlineStore.wasPageDiscarded
        online     <- clientEnv.offlineStore.isBrowserOnline
        pathname   <- clientEnv.router.readPathname
        sessionUi  <- clientEnv.offlineStore.loadSessionUiSnapshot (toText clientEnv.router.appBasePath) Nothing
        pure BootDeviceSnapshot
            { snapTzOffsetMinutes      = tzOff
            , snapDisplaySettings      = ds
            , snapGuestDisplaySettings = guestDs
            , snapIsViewportNarrow     = isNarrow
            , snapIsViewportCompact    = isCompact
            , snapIsCoarsePointer      = isCoarse
            , snapIsMacPlatform        = isMac
            , snapBrowserLocale        = rawLocale
            , snapIsPwaStandalone      = standalone
            , snapWasPageDiscarded     = discarded
            , snapIsBrowserOnline      = online
            , snapInitialPathname      = pathname
            , snapSessionUiState       = sessionUi
            }

-- | 'BootDeviceSnapshotLoaded' アクションを処理する: 起動時に一括取得した端末・表示設定・ビューポート・
-- ロケール・PWA・オンライン状態・初期パスを単一の MVU サイクルへ統合反映する (M83 P-BOOT-03)。
handleBootDeviceSnapshotLoaded :: ClientEnv -> BootDeviceSnapshot -> Effect () () ClientState ClientAction
handleBootDeviceSnapshotLoaded env snap = do
    stBefore <- get
    let effNarrow :: Bool
        effNarrow = snap.snapIsViewportNarrow || snap.snapIsViewportCompact

        isCompact :: Bool
        isCompact = snap.snapIsViewportCompact

        platform :: ShortcutPlatform
        platform = shortcutPlatformFromBool snap.snapIsMacPlatform

        nextNetwork :: NetworkStatus
        nextNetwork = if snap.snapIsBrowserOnline then NetworkOnline else NetworkOffline
    modify $ \ st ->
        let hasUserPrefs :: Bool
            hasUserPrefs = withWorkspaceOr False
                (\ ws -> ws.account.prefsSync.prefsLocalLoaded || ws.account.prefsSync.prefsServerLoaded || ws.account.prefsSync.userPrefsMutationSeq > initialReqSeq)
                st

            effectiveDs :: DisplaySettings
            effectiveDs =
                if hasUserPrefs
                    then applySyncedDisplaySettings (extractSyncedDisplaySettings st.device.displaySettings) snap.snapDisplaySettings
                    else snap.snapDisplaySettings

            knownCmdKeys :: Set (ExtensionId, CommandId)
            knownCmdKeys = knownExtensionCommandKeys st

            resolvedBootSessionUi :: Maybe OS.SessionUiSnapshot
            resolvedBootSessionUi = case currentUserId st of
                Just curUid -> case snap.snapSessionUiState of
                    Just s | s.ownerId == curUid -> Just s
                    _                            -> Nothing
                Nothing -> snap.snapSessionUiState

            nextDev :: DeviceState
            nextDev = st.device
                { tzOffsetMinutes         = snap.snapTzOffsetMinutes
                , displaySettings         = effectiveDs
                , exportOptions           = effectiveDs.device.lastExportOptions
                , displaySettingsResolved = True
                , guestDisplaySettings    = snap.snapGuestDisplaySettings
                , isNarrowViewport        = effNarrow
                , isCompactViewport       = isCompact
                , viewportNarrowResolved  = True
                , hasCoarsePointer        = snap.snapIsCoarsePointer
                , shortcutPlatform        = platform
                , browserLocale           = parseBrowserLocale snap.snapBrowserLocale
                , pwaStandaloneMode       = snap.snapIsPwaStandalone
                , wasPageDiscarded        = snap.snapWasPageDiscarded
                , bootSessionUi           = resolvedBootSessionUi
                , networkStatus           = nextNetwork
                }

            nextSession :: SessionState
            nextSession = case st.session of
                SessionWorkspace mode ws ->
                    let (nextMode, nextSplitSuppressed)
                            | effNarrow && ws.editor.editorViewMode == ModeSplit =
                                (ModeEdit, True)
                            | not effNarrow
                                && ws.editor.splitFallbackSuppressed
                                && ws.editor.editorViewMode == ModeEdit
                                && isJust ws.editor.activeEditor =
                                (ModeSplit, False)
                            | not effNarrow =
                                (ws.editor.editorViewMode, False)
                            | otherwise =
                                (ws.editor.editorViewMode, ws.editor.splitFallbackSuppressed)
                    in  SessionWorkspace mode ws
                        { editor = ws.editor
                            { editorViewMode          = nextMode
                            , splitFallbackSuppressed = nextSplitSuppressed
                            }
                        , sync   = ws.sync
                            { syncRetryAttempt  = 0
                            , syncRetrySeq      = nextReqSeq ws.sync.syncRetrySeq
                            , syncSkippedDocIds = if snap.snapIsBrowserOnline then Set.empty else ws.sync.syncSkippedDocIds
                            }
                        , ui     = ws.ui
                            { activeMenu = case ws.ui.activeMenu of
                                Just MenuHeader        | effNarrow -> Just MenuHeader
                                Just MenuListBottom    | effNarrow -> Just MenuListBottom
                                Just MenuEditorToolbar | effNarrow -> Just MenuEditorToolbar
                                Just MenuWritingStats              -> Just MenuWritingStats
                                _                                  -> Nothing
                            }
                        , tools  = ws.tools
                            { customShortcuts = sanitizeCustomShortcuts platform knownCmdKeys ws.tools.customShortcuts
                            , shortcutEditor  = ws.tools.shortcutEditor { pendingConflict = Nothing }
                            }
                        }
                SessionUnauthenticated form mTab menuOpen ->
                    SessionUnauthenticated form mTab (effNarrow && menuOpen)
                other -> other
        in  syncWritingStatsCache ClientState { device = nextDev, session = nextSession }
    stAfterDev <- get
    let effDs :: DisplaySettings
        effDs = stAfterDev.device.displaySettings

        resolvedEnv :: ClientEnv
        resolvedEnv = env { messages = resolveStateMessages stAfterDev }
    unless snap.snapIsBrowserOnline (releaseSyncLockIfHeld resolvedEnv)
    when snap.snapIsBrowserOnline $ case stBefore.session of
        SessionWorkspace ModeOffline{} _ -> triggerRevalidateOfflineAuth resolvedEnv False
        _                                -> pure ()
    io_ $ do
        resolvedEnv.sendEditorCmd (CmdSetShowInvisibles effDs.synced.showInvisibles)
        resolvedEnv.sendEditorCmd (CmdSetEditorOptions effDs.synced.showLineNumbers effDs.synced.lineWrapping effDs.synced.typewriterScroll)
    syncMemoryLimitsForDevice resolvedEnv
    syncEditorShortcuts resolvedEnv
    handleInitialRouteLoaded resolvedEnv snap.snapInitialPathname
    stAfterRoute <- get
    for_ (workspaceMaybe stAfterRoute) $ \ wsAfter -> do
        let needSidebarFromDisplay :: Bool
            needSidebarFromDisplay =
                isJust (selectedDocumentMaybe stAfterRoute) && shouldRenderListPane stAfterRoute

            needSidebarFromViewport :: Bool
            needSidebarFromViewport =
                not effNarrow
                    && not stAfterRoute.device.routing.initialRoutePending
                    && isNothing stAfterRoute.device.routing.pendingDeepLinkDocId
                    && (isJust wsAfter.editor.activeEditor || isNothing wsAfter.editor.openingDocumentId)
                    && shouldRenderListPane stAfterRoute
        when (needSidebarFromDisplay || needSidebarFromViewport) $
            ensureSidebarWorkspaceLoaded resolvedEnv

-- | 'PwaStandaloneDetected' アクションを処理する: PWA スタンドアロンモード判定結果を反映する (M73 Phase 2)。
handlePwaStandaloneDetected :: Bool -> Effect () () ClientState ClientAction
handlePwaStandaloneDetected isStandalone =
    modifyDeviceM (\ d -> d { pwaStandaloneMode = isStandalone })

-- | 'PwaRestoreTargetLoaded' アクションを処理する: オフライン起動時の PWA 最終閲覧文書 ID 読込結果 (M73 Phase 2)。
handlePwaRestoreTargetLoaded :: ClientEnv -> SessionSeq -> Maybe DocumentId -> Effect () () ClientState ClientAction
handlePwaRestoreTargetLoaded env seqNo mPwaDoc = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $ do
        when (st.device.pwaStandaloneMode
                && isNothing st.device.routing.pendingDeepLinkDocId
                && isNothing st.device.routing.pendingShortcutAction
                && not st.device.routing.suppressInitialDraftAutoOpen) $
            modifyDeviceM (\ d -> d { pwaRestoreDocId = mPwaDoc })
        stAfter <- get
        case stAfter.session of
            SessionWorkspace ModeOffline{} _ ->
                bootstrapOfflineWorkspace env
            _ -> pure ()

-- | 'InitialRouteLoaded' アクションを処理する: 起動時に読み取ったブラウザ初期パス (@window.location.pathname@)
handleInitialRouteLoaded :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleInitialRouteLoaded env rawPath = do
    modifyDeviceM (\ d -> d { routing = d.routing { initialRoutePending = False } })
    stAfterPending <- get
    unless (isSwrPending stAfterPending) $
        case parsePwaShortcutAction env.router.appBasePath rawPath of
            Just scAct -> do
                modify $ \ s ->
                    let withPane :: ClientState
                        withPane = case scAct of
                            ShortcutOpenList  -> modifyWorkspace (\ w -> w { editor = w.editor { mobilePane = PaneList } }) s
                            ShortcutCreateNew -> s
                    in  modifyDevice
                            (\ d -> d
                                { routing = d.routing
                                    { pendingDeepLinkDocId         = Nothing
                                    , pendingShortcutAction        = Just scAct
                                    , suppressInitialDraftAutoOpen = True
                                    }
                                , pwaRestoreDocId = Nothing
                                , bootSessionUi   = case scAct of
                                    ShortcutCreateNew -> Nothing
                                    ShortcutOpenList  -> d.bootSessionUi
                                }
                            )
                            withPane
                syncBrowserUrl env HistoryReplace RouteHome
                stNow <- get
                case stNow.session of
                    SessionWorkspace mode ws
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.account.workspaceLoad.workspaceBootstrapped
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading
                            && isNothing ws.editor.openingDocumentId
                            && isNothing ws.editor.activeEditor ->
                            if isJust (authModeSession mode)
                                then bootstrapAuthenticatedWorkspace env
                                else bootstrapOfflineWorkspace env
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && ws.account.workspaceLoad.workspaceBootstrapped -> do
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingShortcutAction = Nothing } })
                            executeWorkspaceShortcutAction env scAct
                    _ -> pure ()
            Nothing ->
                handleInitialStandardRoute
  where
    handleInitialStandardRoute :: Effect () () ClientState ClientAction
    handleInitialStandardRoute =
        case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> do
                modify $ \ s ->
                    modifyDevice
                        (\ d -> d
                            { routing = d.routing
                                { pendingDeepLinkDocId         = Nothing
                                , suppressInitialDraftAutoOpen = True
                                , pendingRouteError            =
                                    if isBootingSession s
                                        then Just env.messages.errInvalidDocumentUrl
                                        else Nothing
                                }
                            , pwaRestoreDocId = Nothing
                            , lastError       = Just env.messages.errInvalidDocumentUrl
                            }
                        )
                        s
                syncBrowserUrl env HistoryReplace RouteHome
                stNow <- get
                case stNow.session of
                    SessionWorkspace mode ws
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.account.workspaceLoad.workspaceBootstrapped
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading
                            && isNothing ws.editor.openingDocumentId
                            && isNothing ws.editor.activeEditor ->
                            if isJust (authModeSession mode)
                                then bootstrapAuthenticatedWorkspace env
                                else bootstrapOfflineWorkspace env
                    _ -> pure ()
            InvalidSharedRoute{} ->
                enterInvalidPublicShareRoute env
            ParsedRoute (RouteShared tok) ->
                enterPublicShareRoute env tok
            ParsedRoute (RouteDocument docId) -> do
                modify $ \ s ->
                    if isJust s.device.routing.pendingShortcutAction
                        then s
                        else modifyWorkspace (\ w -> w { editor = w.editor { mobilePane = PaneEditor } })
                            $ modifyDevice
                                (\ d -> d
                                    { routing = d.routing
                                        { pendingDeepLinkDocId         = Just docId
                                        , suppressInitialDraftAutoOpen = False
                                        }
                                    }
                                )
                                s
                stNow <- get
                case stNow.session of
                    SessionWorkspace mode ws
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.account.workspaceLoad.workspaceBootstrapped
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading
                            && isNothing ws.editor.openingDocumentId
                            && isNothing ws.editor.activeEditor ->
                            if isJust (authModeSession mode)
                                then bootstrapAuthenticatedWorkspace env
                                else bootstrapOfflineWorkspace env
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading ->
                            maybeOpenInitialDocument env stNow.device.authSessionSeq
                    _ -> pure ()
            ParsedRoute RouteHome -> do
                modifyDeviceM $ \ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId         = Nothing
                        , suppressInitialDraftAutoOpen =
                            d.routing.suppressInitialDraftAutoOpen
                                || isJust d.routing.pendingShortcutAction
                        }
                    }
                stNow <- get
                case stNow.session of
                    SessionWorkspace mode ws
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.account.workspaceLoad.workspaceBootstrapped
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading
                            && isNothing ws.editor.openingDocumentId
                            && isNothing ws.editor.activeEditor ->
                            if isJust (authModeSession mode)
                                then bootstrapAuthenticatedWorkspace env
                                else bootstrapOfflineWorkspace env
                        | not ws.account.workspaceLoad.bootAuthScrubPending
                            && not ws.cache.offlineStoreLoading
                            && not ws.drafts.draftsLoading
                            && not ws.cursorState.cursorPositionsLoading
                            && not ws.cache.docViewModesLoading ->
                            maybeOpenInitialDocument env stNow.device.authSessionSeq
                    _ -> pure ()

-- | 'BrowserPopState' アクションを処理する: ブラウザの戻る／進む (@popstate@) イベントで通知された遷移先パス
handleBrowserPopState :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleBrowserPopState env rawPath = do
    st <- get
    if isSettingsModalBusy st
        then syncBrowserUrl env HistoryReplace (currentAppRoute st)
        else case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> case st.session of
                SessionPublicShare _ prior _ -> do
                    exitPublicShareToPrior env prior Nothing (Just env.messages.errInvalidDocumentUrl)
                    reconcileFailedDeepLinkRoute env
                _ -> do
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { routing = d.routing
                                    { pendingDeepLinkDocId = Nothing
                                    , pendingRouteError    =
                                        if isBootingSession s
                                            then Just env.messages.errInvalidDocumentUrl
                                            else Nothing
                                    }
                                , lastError = Just env.messages.errInvalidDocumentUrl
                                }
                            )
                            s
                    reconcileFailedDeepLinkRoute env
            InvalidSharedRoute{} -> case st.session of
                SessionWorkspace{} | isCurrentDocumentDirty st -> do
                    syncBrowserUrl env HistoryReplace (currentAppRoute st)
                    modify $ \ s ->
                        modifyWorkspace
                            (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavPopStateInvalidShared rawPath)) } })
                            (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                SessionWorkspace{} -> do
                    flushSelectedCursorPosition env
                    resetEditorForDocumentLeave env
                    enterInvalidPublicShareRoute env
                _ ->
                    enterInvalidPublicShareRoute env
            ParsedRoute (RouteShared tok) -> case st.session of
                SessionPublicShare pv _ _ | pv.token == Just tok ->
                    pure ()
                SessionWorkspace{} | isCurrentDocumentDirty st -> do
                    syncBrowserUrl env HistoryReplace (currentAppRoute st)
                    modify $ \ s ->
                        modifyWorkspace
                            (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavPopStateRoute (RouteShared tok))) } })
                            (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                SessionWorkspace{} -> do
                    flushSelectedCursorPosition env
                    resetEditorForDocumentLeave env
                    enterPublicShareRoute env tok
                _ ->
                    enterPublicShareRoute env tok
            ParsedRoute targetRoute -> case st.session of
                SessionPublicShare _ prior _ ->
                    let mTargetDoc :: Maybe DocumentId
                        mTargetDoc = case targetRoute of
                            RouteDocument docId -> Just docId
                            _                   -> Nothing
                    in  exitPublicShareToPrior env prior mTargetDoc Nothing
                SessionWorkspace mode ws -> do
                    let sameRoute :: Bool
                        sameRoute = case targetRoute of
                            RouteDocument docId -> selectedDocId st == Just docId
                            RouteHome           -> isNothing ws.editor.activeEditor && ws.editor.mobilePane == PaneList
                    if sameRoute
                        then do
                            let staleInFlightOpen :: Bool
                                staleInFlightOpen = case (targetRoute, ws.editor.openingDocumentId) of
                                    (RouteDocument docId, Just openId) -> openId /= docId
                                    (RouteHome,           Just _)      -> True
                                    _                                  -> False
                            when staleInFlightOpen $
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d
                                        { routing = d.routing
                                            { openingHistoryMode  = Nothing
                                            , openingFromDeepLink = False
                                            }
                                        }
                                    , w
                                        { editor = w.editor
                                            { openingDocumentId  = Nothing
                                            , autoOpeningDraftId = Nothing
                                            }
                                        }
                                    )
                            case targetRoute of
                                RouteDocument _ | ws.editor.mobilePane == PaneList -> do
                                    modifyWorkspaceWithDeviceM $ \ d w ->
                                        ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                        , w { editor = w.editor { mobilePane = PaneEditor } }
                                        )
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
                                modify $ \ s ->
                                    modifyWorkspace
                                        (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavPopStateRoute targetRoute)) } })
                                        (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                            else do
                                modify $ \ s ->
                                    modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                                        (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                                case targetRoute of
                                    RouteHome -> do
                                        flushSelectedCursorPosition env
                                        io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                                        modify $ \ s ->
                                            modifyWorkspaceWithDevice
                                                (\ d w ->
                                                    ( d
                                                        { routing = d.routing
                                                            { openingHistoryMode  = Nothing
                                                            , openingFromDeepLink = False
                                                            }
                                                        }
                                                    , w
                                                        { editor = w.editor
                                                            { openingDocumentId  = Nothing
                                                            , autoOpeningDraftId = Nothing
                                                            , mobilePane         = PaneList
                                                            }
                                                        }
                                                    )
                                                )
                                                (clearSelectedDocumentState s)
                                        resetEditorForDocumentLeave env
                                        ensureSidebarWorkspaceLoaded env
                                    RouteDocument docId ->
                                        openDocumentWithMode env Nothing True docId
                _ ->
                    case targetRoute of
                        RouteDocument docId ->
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Just docId } })
                        _ ->
                            modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })

-- | 'LaunchQueueRouteReceived' アクションを処理する: Web App Launch Handler (@window.launchQueue@) により
-- 生存中の既存 PWA クライアントへ外部リンク等から配信された遷移先パスを、フルリロードせず
-- 'PendingNavigation' 未保存変更保護付きの SPA ルーティングへ接続する (M85 P-PWA-01)。
handleLaunchQueueRouteReceived :: ClientEnv -> Text -> Effect () () ClientState ClientAction
handleLaunchQueueRouteReceived env rawPath = do
    st <- get
    unless (isSettingsModalBusy st) $
        case parsePwaShortcutAction env.router.appBasePath rawPath of
            Just scAct -> case st.session of
                SessionPublicShare _ prior _ -> do
                    syncBrowserUrl env HistoryPush RouteHome
                    exitPublicShareToPriorWithTarget env prior Nothing (Just scAct) Nothing
                SessionWorkspace{} ->
                    if isSwrPending st
                        then modifyDeviceM (\ d -> d { routing = d.routing { pendingShortcutAction = Just scAct } })
                        else executeWorkspaceShortcutAction env scAct
                _ -> do
                    modifyDeviceM $ \ d -> d
                        { routing = d.routing
                            { pendingDeepLinkDocId         = Nothing
                            , pendingShortcutAction        = Just scAct
                            , suppressInitialDraftAutoOpen = True
                            }
                        , pwaRestoreDocId = Nothing
                        , bootSessionUi   = case scAct of
                            ShortcutCreateNew -> Nothing
                            ShortcutOpenList  -> d.bootSessionUi
                        }
                    syncBrowserUrl env HistoryReplace RouteHome
            Nothing ->
                handleStandardLaunchQueueRoute st
  where
    handleStandardLaunchQueueRoute :: ClientState -> Effect () () ClientState ClientAction
    handleStandardLaunchQueueRoute st =
        case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> case st.session of
                SessionWorkspace{} | isCurrentDocumentDirty st ->
                    modifyDeviceM (\ d -> d { lastError = Just env.messages.errInvalidDocumentUrl })
                SessionPublicShare _ prior _ -> do
                    exitPublicShareToPrior env prior Nothing (Just env.messages.errInvalidDocumentUrl)
                    reconcileFailedDeepLinkRoute env
                _ -> do
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { routing = d.routing
                                    { pendingDeepLinkDocId = Nothing
                                    , pendingRouteError    =
                                        if isBootingSession s
                                            then Just env.messages.errInvalidDocumentUrl
                                            else Nothing
                                    }
                                , lastError = Just env.messages.errInvalidDocumentUrl
                                }
                            )
                            s
                    reconcileFailedDeepLinkRoute env
            InvalidSharedRoute{} -> case st.session of
                SessionWorkspace{} | isCurrentDocumentDirty st ->
                    modify $ \ s ->
                        modifyWorkspace
                            (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavLaunchQueueInvalidShared rawPath)) } })
                            (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                SessionWorkspace{} -> do
                    flushSelectedCursorPosition env
                    resetEditorForDocumentLeave env
                    enterInvalidPublicShareRoute env
                    io_ (env.router.updateBrowserPath HistoryPush rawPath)
                _ -> do
                    enterInvalidPublicShareRoute env
                    io_ (env.router.updateBrowserPath HistoryPush rawPath)
            ParsedRoute (RouteShared tok) -> case st.session of
                SessionPublicShare pv _ _ | pv.token == Just tok ->
                    pure ()
                SessionWorkspace{} | isCurrentDocumentDirty st ->
                    modify $ \ s ->
                        modifyWorkspace
                            (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavLaunchQueueRoute (RouteShared tok))) } })
                            (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                SessionWorkspace{} -> do
                    flushSelectedCursorPosition env
                    resetEditorForDocumentLeave env
                    enterPublicShareRoute env tok
                    syncBrowserUrl env HistoryPush (RouteShared tok)
                _ -> do
                    enterPublicShareRoute env tok
                    syncBrowserUrl env HistoryPush (RouteShared tok)
            ParsedRoute targetRoute -> case st.session of
                SessionPublicShare _ prior _ ->
                    let mTargetDoc :: Maybe DocumentId
                        mTargetDoc = case targetRoute of
                            RouteDocument docId -> Just docId
                            _                   -> Nothing
                    in  exitPublicShareToPrior env prior mTargetDoc Nothing
                SessionWorkspace mode ws -> case targetRoute of
                    RouteDocument docId
                        | selectedDocId st == Just docId -> do
                            when (ws.editor.mobilePane == PaneList) $ do
                                modifyWorkspaceWithDeviceM $ \ d w ->
                                    ( d { routing = d.routing { pendingDeepLinkDocId = Nothing } }
                                    , w { editor = w.editor { mobilePane = PaneEditor } }
                                    )
                                syncBrowserUrl env HistoryPush (RouteDocument docId)
                            refreshSelectedDocumentIfClean env
                        | isCurrentDocumentDirty st ->
                            modify $ \ s ->
                                modifyWorkspace
                                    (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavOpenDocument docId)) } })
                                    (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                        | otherwise -> do
                            modify $ \ s ->
                                modifyDevice (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                                    (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                            openDocumentWithMode env (Just HistoryPush) True docId
                    RouteHome
                        | isNothing ws.editor.activeEditor && ws.editor.mobilePane == PaneList ->
                            pure ()
                        | isCurrentDocumentDirty st ->
                            modify $ \ s ->
                                modifyWorkspace
                                    (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav (NavLaunchQueueRoute RouteHome)) } })
                                    (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s))
                        | otherwise -> do
                            flushSelectedCursorPosition env
                            io_ (env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) (Just (authModeUserId mode)) Nothing)
                            modify $ \ s ->
                                modifyWorkspaceWithDevice
                                    (\ d w ->
                                        ( d
                                            { routing = d.routing
                                                { pendingDeepLinkDocId = Nothing
                                                , openingHistoryMode   = Nothing
                                                , openingFromDeepLink  = False
                                                }
                                            }
                                        , w
                                            { editor = w.editor
                                                { openingDocumentId  = Nothing
                                                , autoOpeningDraftId = Nothing
                                                , mobilePane         = PaneList
                                                }
                                            }
                                        )
                                    )
                                    (clearSelectedDocumentState (closeBackupZipModalIfIdle (closeSettingsModalStateIfIdle s)))
                            resetEditorForDocumentLeave env
                            syncBrowserUrl env HistoryPush RouteHome
                            ensureSidebarWorkspaceLoaded env
                _ -> case targetRoute of
                    RouteDocument docId -> do
                        modifyDeviceM $ \ d -> d
                            { routing = d.routing
                                { pendingDeepLinkDocId         = Just docId
                                , suppressInitialDraftAutoOpen = False
                                }
                            }
                        syncBrowserUrl env HistoryPush (RouteDocument docId)
                    _ -> do
                        modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
                        syncBrowserUrl env HistoryPush RouteHome

exitPublicShareToPrior ::
       ClientEnv
    -> PriorSessionAuth
    -> Maybe DocumentId
    -> Maybe Text
    -> Effect () () ClientState ClientAction
exitPublicShareToPrior clientEnv prior mTargetDoc =
    exitPublicShareToPriorWithTarget clientEnv prior mTargetDoc Nothing

exitPublicShareToPriorWithTarget ::
       ClientEnv
    -> PriorSessionAuth
    -> Maybe DocumentId
    -> Maybe PwaShortcutAction
    -> Maybe Text
    -> Effect () () ClientState ClientAction
exitPublicShareToPriorWithTarget clientEnv prior mTargetDoc mShortcut mErr = case prior of
    PriorOnline session -> do
        modify $ \ s ->
            modifyDevice
                (\ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId         = mTargetDoc
                        , pendingShortcutAction        = mShortcut
                        , suppressInitialDraftAutoOpen = isJust mShortcut
                        }
                    , pwaRestoreDocId = if isJust mShortcut then Nothing else d.pwaRestoreDocId
                    , lastError       = mErr
                    }
                )
                (resetWorkspaceForAuthenticated session Nothing s)
        bootstrapAuthenticatedWorkspace clientEnv
    PriorOffline profile -> do
        modify $ \ s ->
            modifyDevice
                (\ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId         = mTargetDoc
                        , pendingShortcutAction        = mShortcut
                        , suppressInitialDraftAutoOpen = isJust mShortcut
                        }
                    , pwaRestoreDocId = if isJust mShortcut then Nothing else d.pwaRestoreDocId
                    , lastError       = mErr
                    }
                )
                (resetWorkspaceForOfflineCached profile Nothing s)
        bootstrapOfflineWorkspace clientEnv
    PriorBooting -> do
        modify $ \ s -> ClientState
            { device = s.device
                { routing = s.device.routing
                    { pendingDeepLinkDocId         = mTargetDoc
                    , pendingShortcutAction        = mShortcut
                    , suppressInitialDraftAutoOpen = isJust mShortcut
                    , pendingRouteError            = mErr
                    }
                , pwaRestoreDocId = if isJust mShortcut then Nothing else s.device.pwaRestoreDocId
                , lastError       = mErr
                , resetCounters   = advanceResetCountersFrom s
                }
            , session = SessionBooting
            }
        triggerSessionBootstrap clientEnv
    PriorUnauthenticated form ->
        modify $ \ s -> ClientState
            { device = s.device
                { routing = s.device.routing
                    { pendingDeepLinkDocId         = mTargetDoc
                    , pendingShortcutAction        = mShortcut
                    , suppressInitialDraftAutoOpen = isJust mShortcut
                    }
                , pwaRestoreDocId = if isJust mShortcut then Nothing else s.device.pwaRestoreDocId
                , lastError       = mErr
                , resetCounters   = advanceResetCountersFrom s
                }
            , session = SessionUnauthenticated form Nothing False
            }

-- | 'RefreshAll' アクションを処理する: 認証済み時は一覧・タグ・フォルダ再取得、未認証時は接続・セッション再確認
handleRefreshAll :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshAll env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | isJust (authModeSession mode) && not ws.ui.isLoggingOut ->
                triggerRefreshWorkspace env
            | ModeOffline{} <- mode, not ws.ui.isLoggingOut ->
                triggerRevalidateOfflineAuth env True
            | otherwise -> pure ()
        SessionUnauthenticated form _ _
            | not form.isSubmitting -> triggerSessionBootstrap env
        _ -> pure ()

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
                Right _ ->
                    modifyDevice (\ d -> d { healthFetched = True })
                        $ modifyWorkspace
                            (\ w -> w
                                { sync = w.sync
                                    { syncSkippedDocIds = Set.empty
                                    , syncRetryAttempt  = 0
                                    , syncRetrySeq      = nextReqSeq w.sync.syncRetrySeq
                                    }
                                }
                            )
                            base
                Left _ -> base
    case eHealth of
        Right _ -> do
            st <- get
            case st.session of
                SessionWorkspace mode ws
                    | isJust (authModeSession mode) -> do
                        unless (Map.null ws.sync.pendingSaves) (triggerSyncNext env)
                        when (ws.account.prefsSync.prefsDirty || not (Set.null ws.cursorState.dirtyCursorDocIds)) $
                            triggerPreferencesAndCursorsSync env
                    | ModeOffline{} <- mode ->
                        triggerRevalidateOfflineAuth env False
                _ -> pure ()
        Left _ -> pure ()

-- | 'AuthSessionChecked' アクションを処理する: @GET /api/me@ の結果受信 (認証セッション世代番号, 結果)
handleAuthSessionChecked ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSessionChecked env seqNo eSession = do
    stBefore <- get
    when (seqNo == stBefore.device.authSessionSeq) $ case stBefore.session of
        SessionWorkspace (ModeSwrPending swrUser swrDocId) _ -> case eSession of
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
                        AuthAct . OfflineAuthProfileLoaded seqNo now <$> env.offlineStore.loadCachedAuthProfile
                | otherwise ->
                    teardownSwrOnAuthFailure env swrUser True (Just (formatApiClientError env.messages err))
        SessionPublicShare{} ->
            pure ()
        _ -> case eSession of
            Right session ->
                runStandardAuthenticatedSession env seqNo session
            Left err
                | isUnauthorizedError err -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    stAfterUnauth <- get
                    let nextAuthSeq :: SessionSeq
                        nextAuthSeq = stAfterUnauth.device.authSessionSeq

                        appBase :: Text
                        appBase = toText stAfterUnauth.device.routing.appBasePath
                    io $ do
                        env.discardBootPrefetch
                        clearApiClientEtagCache env.apiClient
                        env.offlineStore.clearPwaLastOpenedDoc appBase Nothing Nothing
                        env.offlineStore.clearSessionUiState appBase Nothing
                        eCached <- env.offlineStore.loadCachedAuthProfile
                        env.offlineStore.deleteCachedAuthProfile
                        case eCached of
                            Right (Just cap) -> do
                                env.offlineStore.clearUserCachedDocs cap.user.id
                                pure (LifecycleAct (BootCachedAuthScrubChecked nextAuthSeq (Just cap.user.id) Nothing))
                            _ ->
                                pure (LifecycleAct (BootCachedAuthScrubChecked nextAuthSeq Nothing Nothing))
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts env
                    ensureHealthFetchedForUnauth env
                | isNetworkError err ->
                    io $ do
                        now <- env.getCurrentUtcTime
                        AuthAct . OfflineAuthProfileLoaded seqNo now <$> env.offlineStore.loadCachedAuthProfile
                | otherwise -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    io_ (env.discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts env
                    ensureHealthFetchedForUnauth env
  where
    runStandardAuthenticatedSession ::
           ClientEnv
        -> SessionSeq
        -> AuthSessionResponse
        -> Effect () () ClientState ClientAction
    runStandardAuthenticatedSession clientEnv authSeq session = do
        modify $ \ s ->
            let authed :: ClientState
                authed = applyAuthSessionChecked clientEnv.messages authSeq (Right session) s
            in  modifyWorkspace (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { bootAuthScrubPending = True } } }) authed
        stAfterAuth <- get
        let nextAuthSeq :: SessionSeq
            nextAuthSeq = stAfterAuth.device.authSessionSeq

            appBase :: Text
            appBase = toText stAfterAuth.device.routing.appBasePath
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
                    clientEnv.discardBootPrefetch
                    clearApiClientEtagCache clientEnv.apiClient
                    clientEnv.offlineStore.clearPwaLastOpenedDoc appBase Nothing Nothing
                    clientEnv.offlineStore.clearSessionUiState appBase Nothing
                    clientEnv.offlineStore.clearUserCachedDocs prevCap.user.id
                    pure (LifecycleAct (BootCachedAuthScrubChecked nextAuthSeq (Just prevCap.user.id) Nothing))
                _ -> do
                    mPwaDoc <-
                        if standalone
                            then clientEnv.offlineStore.loadPwaLastOpenedDoc appBase session.user.id
                            else pure Nothing
                    pure (LifecycleAct (BootCachedAuthScrubChecked nextAuthSeq Nothing mPwaDoc))

-- | 'OfflineAuthProfileLoaded' アクションを処理する: オフライン起動時の IndexedDB キャッシュ済み認証プロフィール読み込み結果 (世代番号, 検証時刻, 結果)
handleOfflineAuthProfileLoaded ::
       ClientEnv
    -> SessionSeq
    -> UTCTime
    -> Either Text (Maybe CachedAuthProfile)
    -> Effect () () ClientState ClientAction
handleOfflineAuthProfileLoaded env seqNo now eCachedProfile = do
    stBefore <- get
    when (seqNo == stBefore.device.authSessionSeq) $ case stBefore.session of
        SessionWorkspace (ModeSwrPending swrUser _) _ -> case eCachedProfile of
            Right (Just cached)
                | not (isCachedAuthProfileExpired now cached) && cached.user.id == swrUser.id ->
                    demoteSwrToOfflineCached env cached.user
                | isCachedAuthProfileExpired now cached ->
                    teardownSwrOnAuthFailure env swrUser True (Just env.messages.errOfflineAuthExpired)
            _ ->
                teardownSwrOnAuthFailure env swrUser True (Just (formatApiClientError env.messages (ClientNetworkError "offline")))
        SessionPublicShare{} ->
            pure ()
        SessionBooting -> case eCachedProfile of
            Right (Just cached)
                | isCachedAuthProfileExpired now cached -> do
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d { displaySettings = resetSyncedDisplayToBaseline s.device.guestDisplaySettings d.displaySettings })
                            (resetWorkspaceForUnauthenticated emptyAuthFormState (Just env.messages.errOfflineAuthExpired) Nothing s)
                    io_ $ do
                        env.discardBootPrefetch
                        clearApiClientEtagCache env.apiClient
                        env.offlineStore.clearPwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) Nothing Nothing
                        env.offlineStore.clearSessionUiState (toText stBefore.device.routing.appBasePath) Nothing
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
                    if stNow.device.pwaStandaloneMode
                        && isNothing stNow.device.routing.pendingDeepLinkDocId
                        && isNothing stNow.device.routing.pendingShortcutAction
                        && isNothing stNow.device.pwaRestoreDocId
                        && not stNow.device.routing.suppressInitialDraftAutoOpen
                        then io (LifecycleAct . PwaRestoreTargetLoaded stNow.device.authSessionSeq <$> env.offlineStore.loadPwaLastOpenedDoc (toText stNow.device.routing.appBasePath) cached.user.id)
                        else bootstrapOfflineWorkspace env
            _ -> do
                modify $ resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    (Just (formatApiClientError env.messages (ClientNetworkError "offline")))
                    Nothing
                io_ (env.discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                syncEditorShortcuts env
        _ -> pure ()

-- | 'AuthSessionRevalidated' アクションを処理する: オフラインキャッシュ認証状態からのオンライン復帰時 @GET /api/me@ 再認証結果 (世代番号, 手動再読込由来か, 結果)
handleAuthSessionRevalidated ::
       ClientEnv
    -> SessionSeq
    -> Bool
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSessionRevalidated env seqNo isManual eSession = do
    stBefore <- get
    when (seqNo == stBefore.device.authSessionSeq) $ case stBefore.session of
        SessionWorkspace (ModeSwrPending swrUser swrDocId) _ -> case eSession of
            Right session
                | session.user.id == swrUser.id -> do
                    modifyWorkspaceM (\ w -> w { ui = w.ui { isRevalidatingAuth = False } })
                    promoteSwrToAuthenticated env seqNo session swrDocId
                | otherwise -> do
                    teardownSwrOnAuthFailure env swrUser False Nothing
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { connectionStatus = ConnOnline
                                , networkStatus    = NetworkOnline
                                , routing          = d.routing
                                    { pendingDeepLinkDocId  = Nothing
                                    , pendingShortcutAction = Nothing
                                    }
                                }
                            )
                            (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s)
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
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = if isManual then Just (formatApiClientError env.messages err) else d.lastError }
                        , w { ui = w.ui { isRevalidatingAuth = False } }
                        )
        SessionWorkspace (ModeOffline cachedUser) _ -> case eSession of
            Right session
                | session.user.id == cachedUser.id -> do
                    modify $ \ s ->
                        setAutoDismissNotice env.messages.noticeOfflineAuthRevalidated
                            $ modifyWorkspaceMode (const (ModeOnline session))
                            $ modifyWorkspaceWithDevice
                                (\ d w ->
                                    ( d
                                        { connectionStatus = ConnOnline
                                        , networkStatus    = NetworkOnline
                                        , lastError        = Nothing
                                        }
                                    , w
                                        { sync = w.sync
                                            { syncRetryAttempt = if Map.null w.sync.pendingSaves then 0 else w.sync.syncRetryAttempt
                                            , syncRetrySeq     = if Map.null w.sync.pendingSaves then nextReqSeq w.sync.syncRetrySeq else w.sync.syncRetrySeq
                                            }
                                        , ui   = w.ui { isRevalidatingAuth = False }
                                        }
                                    )
                                )
                                s
                    cacheAuthProfileLocally env session.user session.sessionExpiresAt
                    stAfter <- get
                    case workspaceMaybe stAfter of
                        Just wsAfter | not (Map.null wsAfter.sync.pendingSaves) ->
                            triggerSyncNext env
                        _ -> do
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
                        env.discardBootPrefetch
                        clearApiClientEtagCache env.apiClient
                        env.offlineStore.clearPwaLastOpenedDoc (toText stCur.device.routing.appBasePath) Nothing Nothing
                        env.offlineStore.clearSessionUiState (toText stCur.device.routing.appBasePath) Nothing
                        env.offlineStore.clearUserCachedDocs cachedUser.id
                        env.sendEditorCmd CmdResetEditor
                        env.sendEditorCmd (CmdSetShortcutRecording False)
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { connectionStatus = ConnOnline
                                , networkStatus    = NetworkOnline
                                , routing          = d.routing
                                    { pendingDeepLinkDocId  = Nothing
                                    , pendingShortcutAction = Nothing
                                    }
                                }
                            )
                            (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s)
                    cacheAuthProfileLocally env session.user session.sessionExpiresAt
                    io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                    syncDisplaySettingsToDomAndEditor env
                    syncEditorShortcuts env
                    syncBrowserUrl env HistoryReplace RouteHome
                    loadAuthenticatedWorkspace env
            Left err
                | isUnauthorizedError err ->
                    handleSessionExpired env
                | otherwise ->
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d { lastError = if isManual then Just (formatApiClientError env.messages err) else d.lastError }
                        , w { ui = w.ui { isRevalidatingAuth = False } }
                        )
        _ -> pure ()

-- | 'SwitchAuthMode' アクションを処理する: ログイン / 新規登録タブの切替
handleSwitchAuthMode :: AuthFormMode -> Effect () () ClientState ClientAction
handleSwitchAuthMode nextMode =
    modify $ \ st -> case st.session of
        SessionUnauthenticated form mTab menuOpen
            | not form.isSubmitting
                && (nextMode /= AuthModeRegister || st.device.registrationEnabled) ->
                st
                    { session = SessionUnauthenticated
                        form
                            { mode                 = nextMode
                            , passwordConfirmInput = ""
                            , showPassword         = False
                            , showPasswordConfirm  = False
                            , formError            = Nothing
                            }
                        mTab
                        menuOpen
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
handleUpdateAuthPassword :: SecretText -> Effect () () ClientState ClientAction
handleUpdateAuthPassword txt =
    updateAuthFormField (\ form -> form { passwordInput = txt, formError = Nothing })

-- | 'UpdateAuthPasswordConfirm' アクションを処理する: 認証フォームの確認用パスワード入力変更
handleUpdateAuthPasswordConfirm :: SecretText -> Effect () () ClientState ClientAction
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
    case st.session of
        SessionUnauthenticated form mTab menuOpen
            | not form.isSubmitting -> case form.mode of
                AuthModeLogin ->
                    case validateLoginForm env.messages form of
                        Left errMsg ->
                            updateAuthFormField (\ f -> f { formError = Just errMsg })
                        Right loginReq -> do
                            let seqNo :: SessionSeq
                                seqNo = st.device.authSessionSeq
                            modify $ \ s -> ClientState
                                { device = s.device
                                    { lastError    = Nothing
                                    , statusNotice = Nothing
                                    }
                                , session = SessionUnauthenticated
                                    form
                                        { showPassword        = False
                                        , showPasswordConfirm = False
                                        , isSubmitting        = True
                                        , formError           = Nothing
                                        }
                                    mTab
                                    menuOpen
                                }
                            io (AuthAct . AuthSubmitted seqNo AuthModeLogin <$> loginUser env.apiClient loginReq)
                AuthModeRegister
                    | not st.device.registrationEnabled ->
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
                                let seqNo :: SessionSeq
                                    seqNo = st.device.authSessionSeq
                                modify $ \ s -> ClientState
                                    { device = s.device
                                        { lastError    = Nothing
                                        , statusNotice = Nothing
                                        }
                                    , session = SessionUnauthenticated
                                        form
                                            { showPassword        = False
                                            , showPasswordConfirm = False
                                            , isSubmitting        = True
                                            , formError           = Nothing
                                            }
                                        mTab
                                        menuOpen
                                    }
                                io (AuthAct . AuthSubmitted seqNo AuthModeRegister <$> registerUser env.apiClient regReq)
        _ -> pure ()

-- | 'AuthSubmitted' アクションを処理する: @POST /api/auth/login@ または @POST /api/auth/register@ の結果受信
handleAuthSubmitted ::
       ClientEnv
    -> SessionSeq
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleAuthSubmitted env seqNo submittedMode eSession = do
    stBefore <- get
    when (seqNo == stBefore.device.authSessionSeq && not (isPublicShareSession stBefore)) $ do
        modify (applyAuthSubmitted env.messages seqNo submittedMode eSession)
        case eSession of
            Right session -> do
                io_ (env.discardBootPrefetch >> clearApiClientEtagCache env.apiClient)
                when (submittedMode == AuthModeRegister) $ do
                    -- 新規登録直後のユーザーは既存文書を所有しないため、未ログイン時に保持していた
                    -- ディープリンク URL を破棄してルートへ戻し、不要な 404 エラーを防ぐ。
                    modifyDeviceM (\ d -> d { routing = d.routing { pendingDeepLinkDocId = Nothing } })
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
    unless (isSwrAuthUnconfirmed st) $ case st.session of
        SessionWorkspace mode ws -> case authModeSession mode of
            Just _
                | not ws.ui.isLoggingOut && not ws.account.workspaceLoad.pendingLogoutAfterCheck ->
                    if st.device.networkStatus == NetworkOffline
                        then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
                        else
                            let hasLogoutBlockers :: Bool
                                hasLogoutBlockers =
                                    isCurrentDocumentDirty st
                                        || not (Map.null ws.sync.pendingSaves)
                                        || not (Map.null ws.sync.syncConflicts)
                                        || not (Map.null ws.drafts.storedDrafts)
                                        || not (Map.null ws.drafts.orphanedDrafts)
                            in  if hasLogoutBlockers
                                    then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
                                    else if not ws.account.workspaceLoad.isDocumentFirstBoot || ws.account.workspaceLoad.fullOfflineStoreLoaded
                                        then executeLogout env
                                        else do
                                            let seqNo :: SessionSeq
                                                seqNo = st.device.authSessionSeq

                                                uid :: UserId
                                                uid = authModeUserId mode
                                            modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { pendingLogoutAfterCheck = True } } })
                                            io (LifecycleAct . LogoutProtectedDataChecked seqNo <$> checkProtectedLocalDataWithFallback env uid)
            Nothing
                | not ws.ui.isLoggingOut ->
                    modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
            _ -> pure ()
        _ -> pure ()

-- | 'LogoutProtectedDataChecked' アクションを処理する: 未読込ログアウト前の軽量保護データ件数確認結果 (M73 Phase 1)。
-- 保護対象データが 1 件以上存在する、または IDB 確認に失敗した場合はフェイルセーフで確認ダイアログを出し、
-- 確実に 0 件かつ現在文書もクリーンな場合のみログアウトを実行する。
handleLogoutProtectedDataChecked ::
       ClientEnv
    -> SessionSeq
    -> Either Text LocalProtectedDataSummary
    -> Effect () () ClientState ClientAction
handleLogoutProtectedDataChecked env seqNo eSummary = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | seqNo == st.device.authSessionSeq && ws.account.workspaceLoad.pendingLogoutAfterCheck -> do
                modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { pendingLogoutAfterCheck = False } } })
                when (isJust (authModeSession mode) && not ws.ui.isLoggingOut) $
                    let hasMemBlockers :: Bool
                        hasMemBlockers =
                            st.device.networkStatus == NetworkOffline
                                || isCurrentDocumentDirty st
                                || not (Map.null ws.sync.pendingSaves)
                                || not (Map.null ws.sync.syncConflicts)
                                || not (Map.null ws.drafts.storedDrafts)
                                || not (Map.null ws.drafts.orphanedDrafts)
                    in  case eSummary of
                            Right summary
                                | not hasMemBlockers && not (hasAnyProtectedLocalCount summary) ->
                                    executeLogout env
                            _ -> do
                                let needsProtectedWarn :: Bool
                                    needsProtectedWarn = case eSummary of
                                        Left _        -> True
                                        Right summary -> hasAnyProtectedLocalCount summary
                                modifyWorkspaceM $ \ w -> w
                                    { ui      = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) }
                                    , account = w.account { workspaceLoad = w.account.workspaceLoad { logoutProtectedWarning = needsProtectedWarn } }
                                    }
                                ensureFullOfflineStoreLoaded env
        _ -> pure ()

-- | 'LoggedOut' アクションを処理する: @POST /api/auth/logout@ の結果受信 (認証セッション世代番号, 結果)
handleLoggedOut :: ClientEnv -> SessionSeq -> Either ApiClientError () -> Effect () () ClientState ClientAction
handleLoggedOut env seqNo eUnit = do
    st <- get
    when (seqNo == st.device.authSessionSeq && isWorkspaceSession st) $ case eUnit of
        Right () ->
            finalizeLocalLogout env (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
        Left err
            | isUnauthorizedError err || isAuthMismatchError err ->
                finalizeLocalLogout env (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
            | otherwise ->
                modifyWorkspaceWithDeviceM $ \ d w ->
                    ( d { lastError = Just (formatApiClientError env.messages err) }
                    , w { ui = w.ui { isLoggingOut = False } }
                    )

-- | 'ToggleAccountSettings' アクションを処理する: 統合設定モーダル（アカウント・同期タブ）を開閉する
-- オフライン時 (キャッシュ認証含む) もプロフィール・ローカル表示同期・ローカルキャッシュ閲覧のため開けるようにする。
handleToggleAccountSettings :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleAccountSettings env = toggleSettingsTab env SettingsTabAccount

-- | 'InputAccountDisplayName' アクションを処理する: アカウント設定の表示名入力変更
handleInputAccountDisplayName :: Text -> Effect () () ClientState ClientAction
handleInputAccountDisplayName raw =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { accountDisplayNameInput = raw, panelError = Nothing } } })

-- | 'SubmitAccountProfile' アクションを処理する: @PUT /api/me/profile@ の送信
handleSubmitAccountProfile :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitAccountProfile env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline && not (isAccountSettingsBusy ws.account.accountSettings) && not (isSwrPending st) ->
                case parseDisplayNameInput ws.account.accountSettings.accountDisplayNameInput of
                    Left vErr ->
                        modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { panelError = Just (formatValidationError env.messages vErr) } } })
                    Right mDisp -> do
                        let seqNo :: SessionSeq
                            seqNo = st.device.authSessionSeq

                            req :: UpdateProfileRequest
                            req = UpdateProfileRequest { displayName = mDisp }
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { isSavingProfile = True
                                , panelError      = Nothing
                                }
                                }
                            }
                        withAuthedApi env (\ api -> AccountSettingsAct . AccountProfileUpdated seqNo <$> updateUserProfile api session.csrfToken req)
        _ -> pure ()

-- | 'AccountProfileUpdated' アクションを処理する: @PUT /api/me/profile@ の応答受信 (認証世代, 結果)
handleAccountProfileUpdated ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError UserProfile
    -> Effect () () ClientState ClientAction
handleAccountProfileUpdated env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isSavingProfile = False
                        , panelError      = Just (formatApiClientError env.messages err)
                        }
                        }
                    }
            Right updatedProfile -> do
                modify $ \ s ->
                    setAutoDismissNotice env.messages.noticeProfileUpdated
                        $ modifyWorkspaceMode (updateProfileInMode updatedProfile)
                        $ modifyWorkspace
                            (\ w -> w
                                { account = w.account
                                    { accountSettings = w.account.accountSettings
                                    { isSavingProfile         = False
                                    , accountDisplayNameInput = maybe "" toText updatedProfile.displayName
                                    , panelError              = Nothing
                                    }
                                    }
                                }
                            )
                            s
                stAfterProfile <- get
                cacheAuthProfileLocally env updatedProfile (currentAuthSession stAfterProfile >>= (.sessionExpiresAt))
  where
    updateProfileInMode :: UserProfile -> WorkspaceAuthMode -> WorkspaceAuthMode
    updateProfileInMode prof mode = case mode of
        ModeOnline sess -> ModeOnline AuthSessionResponse
            { user             = prof
            , csrfToken        = sess.csrfToken
            , sessionExpiresAt = sess.sessionExpiresAt
            }
        ModeOnlineRevalidating sess docId -> ModeOnlineRevalidating
            AuthSessionResponse
                { user             = prof
                , csrfToken        = sess.csrfToken
                , sessionExpiresAt = sess.sessionExpiresAt
                }
            docId
        other -> other

-- | 'InputCurrentPassword' アクションを処理する: 現在のパスワード入力変更
handleInputCurrentPassword :: SecretText -> Effect () () ClientState ClientAction
handleInputCurrentPassword raw =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { currentPasswordInput = raw, panelError = Nothing } } })

-- | 'InputNewPassword' アクションを処理する: 新しいパスワード入力変更
handleInputNewPassword :: SecretText -> Effect () () ClientState ClientAction
handleInputNewPassword raw =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { newPasswordInput = raw, panelError = Nothing } } })

-- | 'InputNewPasswordConfirm' アクションを処理する: 新しいパスワード確認入力変更
handleInputNewPasswordConfirm :: SecretText -> Effect () () ClientState ClientAction
handleInputNewPasswordConfirm raw =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { newPasswordConfirmInput = raw, panelError = Nothing } } })

-- | 'ToggleCurrentPasswordVisibility' アクションを処理する: 現在のパスワード表示/非表示切替
handleToggleCurrentPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleCurrentPasswordVisibility =
    modify $ \ s ->
        if isSettingsTabOpen SettingsTabAccount s
            then modifyWorkspace
                (\ w ->
                    if isAccountSettingsBusy w.account.accountSettings
                        then w
                        else w { account = w.account { accountSettings = w.account.accountSettings { showCurrentPassword = not w.account.accountSettings.showCurrentPassword } } }
                )
                s
            else s

-- | 'ToggleNewPasswordVisibility' アクションを処理する: 新しいパスワード表示/非表示切替
handleToggleNewPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleNewPasswordVisibility =
    modify $ \ s ->
        if isSettingsTabOpen SettingsTabAccount s
            then modifyWorkspace
                (\ w ->
                    if isAccountSettingsBusy w.account.accountSettings
                        then w
                        else w { account = w.account { accountSettings = w.account.accountSettings { showNewPassword = not w.account.accountSettings.showNewPassword } } }
                )
                s
            else s

-- | 'ToggleNewPasswordConfirmVisibility' アクションを処理する: 新しいパスワード確認表示/非表示切替
handleToggleNewPasswordConfirmVisibility :: Effect () () ClientState ClientAction
handleToggleNewPasswordConfirmVisibility =
    modify $ \ s ->
        if isSettingsTabOpen SettingsTabAccount s
            then modifyWorkspace
                (\ w ->
                    if isAccountSettingsBusy w.account.accountSettings
                        then w
                        else w { account = w.account { accountSettings = w.account.accountSettings { showNewPasswordConfirm = not w.account.accountSettings.showNewPasswordConfirm } } }
                )
                s
            else s

-- | 'SubmitChangePassword' アクションを処理する: @PUT /api/me/password@ の送信
handleSubmitChangePassword :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitChangePassword env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline && not (isAccountSettingsBusy ws.account.accountSettings) && not (isSwrPending st) ->
                let acc :: AccountSettingsState
                    acc = ws.account.accountSettings
                in  if acc.newPasswordInput /= acc.newPasswordConfirmInput
                        then modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = acc { panelError = Just env.messages.valPasswordMismatch } } })
                        else case mkPassword acc.currentPasswordInput.unWrap of
                            Left vErr ->
                                modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } } })
                            Right curPw -> case mkPassword acc.newPasswordInput.unWrap >>= validateNewPassword of
                                Left vErr ->
                                    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } } })
                                Right newPw -> do
                                    let seqNo :: SessionSeq
                                        seqNo = st.device.authSessionSeq

                                        req :: ChangePasswordRequest
                                        req = ChangePasswordRequest
                                            { currentPassword = curPw
                                            , newPassword     = validatedNewPassword newPw
                                            }
                                    modifyWorkspaceM $ \ w -> w
                                        { account = w.account
                                            { accountSettings = acc
                                            { showCurrentPassword    = False
                                            , showNewPassword        = False
                                            , showNewPasswordConfirm = False
                                            , isChangingPassword     = True
                                            , panelError             = Nothing
                                            }
                                            }
                                        }
                                    withAuthedApi env (\ api -> AccountSettingsAct . PasswordChanged seqNo <$> changeUserPassword api session.csrfToken req)
        _ -> pure ()

-- | 'PasswordChanged' アクションを処理する: @PUT /api/me/password@ の応答受信 (認証世代, 結果)
handlePasswordChanged ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handlePasswordChanged env seqNo eRes =
    case eRes of
        Left (ClientApiError 401 apiErr)
            | apiErr.field == Just "current_password" -> do
                st <- get
                when (seqNo == st.device.authSessionSeq) $
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { isChangingPassword     = False
                            , currentPasswordInput   = ""
                            , showCurrentPassword    = False
                            , showNewPassword        = False
                            , showNewPasswordConfirm = False
                            , panelError             = Just env.messages.errCurrentPasswordIncorrect
                            }
                            }
                        }
        _ ->
            guardAuthResponse env seqNo eRes $
                case eRes of
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { isChangingPassword     = False
                                , showCurrentPassword    = False
                                , showNewPassword        = False
                                , showNewPasswordConfirm = False
                                , panelError             = Just (formatApiClientError env.messages err)
                                }
                                }
                            }
                    Right newSession -> do
                        modify $ \ s ->
                            let reloadSessions :: Bool
                                reloadSessions = isSettingsTabOpen SettingsTabAccount s && s.device.networkStatus == NetworkOnline
                            in  setAutoDismissNotice env.messages.noticePasswordChanged
                                    $ modifyWorkspaceMode (replaceOnlineSession newSession)
                                    $ modifyWorkspace
                                        (\ w -> w
                                            { account = w.account
                                                { accountSettings = w.account.accountSettings
                                                { isChangingPassword      = False
                                                , currentPasswordInput    = ""
                                                , newPasswordInput        = ""
                                                , newPasswordConfirmInput = ""
                                                , showCurrentPassword     = False
                                                , showNewPassword         = False
                                                , showNewPasswordConfirm  = False
                                                , panelError              = Nothing
                                                , activeSessions          =
                                                    if reloadSessions
                                                        then startAsyncLoad w.account.accountSettings.activeSessions
                                                        else clearAsyncError w.account.accountSettings.activeSessions
                                                , sessionsFetchSeq        = nextReqSeq w.account.accountSettings.sessionsFetchSeq
                                                }
                                                }
                                            }
                                        )
                                        s
                        cacheAuthProfileLocally env newSession.user newSession.sessionExpiresAt
                        stAfterPw <- get
                        for_ (workspaceMaybe stAfterPw) $ \ wsAfterPw ->
                            when (isSettingsTabOpen SettingsTabAccount stAfterPw && stAfterPw.device.networkStatus == NetworkOnline) $
                                withAuthedApi
                                    env
                                    (fmap (AccountSettingsAct . ActiveSessionsLoaded stAfterPw.device.authSessionSeq wsAfterPw.account.accountSettings.sessionsFetchSeq) . fetchActiveSessions)
  where
    replaceOnlineSession :: AuthSessionResponse -> WorkspaceAuthMode -> WorkspaceAuthMode
    replaceOnlineSession newSess (ModeOnlineRevalidating _ docId) = ModeOnlineRevalidating newSess docId
    replaceOnlineSession newSess _                                = ModeOnline newSess

-- | 'RequestRevokeAllSessions' アクションを処理する: 全端末セッション失効の確認ステップを開く
handleRequestRevokeAllSessions :: Effect () () ClientState ClientAction
handleRequestRevokeAllSessions =
    modify $ \ s -> case workspaceWithMode s of
        Just (mode, ws)
            | not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending s)
                && isJust (authModeSession mode)
                && s.device.networkStatus /= NetworkOffline ->
                modifyWorkspace
                    (\ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { confirmRevokeAll       = True
                            , confirmRevokeOthers    = False
                            , confirmDeleteAccount   = False
                            , confirmClearLocalCache = False
                            , panelError             = Nothing
                            }
                            }
                        }
                    )
                    s
        _ -> s

-- | 'CancelRevokeAllSessions' アクションを処理する: 全端末セッション失効の確認ステップを閉じる
handleCancelRevokeAllSessions :: Effect () () ClientState ClientAction
handleCancelRevokeAllSessions =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { confirmRevokeAll = False } } })

-- | 'ConfirmRevokeAllSessions' アクションを処理する: @POST /api/auth/sessions/revoke-all@ を実行する
handleConfirmRevokeAllSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRevokeAllSessions env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline && not (isAccountSettingsBusy ws.account.accountSettings) && not (isSwrPending st) -> do
                let seqNo :: SessionSeq
                    seqNo = st.device.authSessionSeq
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isRevokingSessions = True
                        , confirmRevokeAll   = False
                        , panelError         = Nothing
                        }
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . AllSessionsRevoked seqNo <$> revokeAllSessions api session.csrfToken)
        _ -> pure ()

-- | 'AllSessionsRevoked' アクションを処理する: @POST /api/auth/sessions/revoke-all@ の応答受信 (認証世代, 結果)
handleAllSessionsRevoked ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError RevokeSessionsResponse
    -> Effect () () ClientState ClientAction
handleAllSessionsRevoked env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isRevokingSessions = False
                        , panelError         = Just (formatApiClientError env.messages err)
                        }
                        }
                    }
            Right _ -> do
                stCur <- get
                finalizeLocalLogout env (currentUserId stCur) NoticeAutoDismiss env.messages.noticeAllSessionsRevoked

-- | 'RefreshStorageUsage' アクションを処理する: ストレージ使用量および IndexedDB ローカルキャッシュ使用量の再取得
handleRefreshStorageUsage :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshStorageUsage env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isSettingsTabOpen SettingsTabAccount st -> do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq

                uid :: UserId
                uid = authModeUserId mode

                canFetchOnline :: Bool
                canFetchOnline = isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline

                acc :: AccountSettingsState
                acc = ws.account.accountSettings

                refreshDocsBreakdown :: Bool
                refreshDocsBreakdown = canFetchOnline && acc.docStorageUsageOpen

                nextDocSeq :: ReqSeq DocStorageUsageTag
                nextDocSeq =
                    if refreshDocsBreakdown
                        then nextReqSeq acc.docStorageUsageFetchSeq
                        else acc.docStorageUsageFetchSeq
            modifyWorkspaceM $ \ w -> w
                { account = w.account
                    { accountSettings = w.account.accountSettings
                    { storageUsage               =
                        if canFetchOnline
                            then startAsyncLoad w.account.accountSettings.storageUsage
                            else clearAsyncError w.account.accountSettings.storageUsage
                    , docStorageUsageFetchSeq    = nextDocSeq
                    , docStorageUsage            =
                        if refreshDocsBreakdown
                            then startAsyncLoad w.account.accountSettings.docStorageUsage
                            else w.account.accountSettings.docStorageUsage
                    , docStorageUsageNextOffset  =
                        if refreshDocsBreakdown
                            then 0
                            else w.account.accountSettings.docStorageUsageNextOffset
                    , docStorageUsageHasMore     =
                        not refreshDocsBreakdown && w.account.accountSettings.docStorageUsageHasMore
                    , docStorageUsageLoadingMore = False
                    , localCacheUsage            = startAsyncLoad w.account.accountSettings.localCacheUsage
                    }
                    }
                }
            when canFetchOnline $
                withAuthedApi env $ \ api -> do
                    now <- env.getCurrentUtcTime
                    AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
            when refreshDocsBreakdown $
                withAuthedApi env $ \ api ->
                    AccountSettingsAct . DocumentStorageUsageLoaded seqNo nextDocSeq False
                        <$> fetchDocumentStorageUsage api acc.docStorageUsageStatus docStorageUsagePageLimit defaultListOffsetValue
            io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
        _ -> pure ()

-- | 文書別ストレージ使用量ランキングの 1 ページあたり取得件数 (20 件)。
docStorageUsagePageLimit :: ListLimit
docStorageUsagePageLimit =
    fromRight defaultListLimitValue (mkListLimit 20)

-- | 'ToggleDocumentStorageUsage' アクションを処理する: オンデマンド文書別ストレージ使用量内訳の展開／折りたたみ切替 (M92)
handleToggleDocumentStorageUsage :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleDocumentStorageUsage env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isSettingsTabOpen SettingsTabAccount st -> do
            let acc :: AccountSettingsState
                acc = ws.account.accountSettings
            if acc.docStorageUsageOpen
                then
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { docStorageUsageOpen        = False
                            , docStorageUsageFetchSeq    = nextReqSeq w.account.accountSettings.docStorageUsageFetchSeq
                            , docStorageUsage            = settleLoadingOnCancel w.account.accountSettings.docStorageUsage
                            , docStorageUsageLoadingMore = False
                            }
                            }
                        }
                else do
                    let seqNo :: SessionSeq
                        seqNo = st.device.authSessionSeq

                        canFetchOnline :: Bool
                        canFetchOnline = isJust (authModeSession mode) && st.device.networkStatus == NetworkOnline

                        nextDocSeq :: ReqSeq DocStorageUsageTag
                        nextDocSeq = nextReqSeq acc.docStorageUsageFetchSeq

                        statusFilter :: DocumentStatusFilter
                        statusFilter = acc.docStorageUsageStatus
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { docStorageUsageOpen        = True
                            , docStorageUsageFetchSeq    = nextDocSeq
                            , docStorageUsage            =
                                if canFetchOnline
                                    then startAsyncLoad w.account.accountSettings.docStorageUsage
                                    else clearAsyncError (settleLoadingOnCancel w.account.accountSettings.docStorageUsage)
                            , docStorageUsageNextOffset  = if canFetchOnline then 0 else w.account.accountSettings.docStorageUsageNextOffset
                            , docStorageUsageHasMore     = not canFetchOnline && w.account.accountSettings.docStorageUsageHasMore
                            , docStorageUsageLoadingMore = False
                            }
                            }
                        }
                    when canFetchOnline $
                        withAuthedApi env $ \ api ->
                            AccountSettingsAct . DocumentStorageUsageLoaded seqNo nextDocSeq False
                                <$> fetchDocumentStorageUsage api statusFilter docStorageUsagePageLimit defaultListOffsetValue
        _ -> pure ()
  where
    settleLoadingOnCancel :: AsyncData e a -> AsyncData e a
    settleLoadingOnCancel (AsyncLoading (Just prev)) = AsyncReady prev
    settleLoadingOnCancel (AsyncLoading Nothing)     = AsyncIdle
    settleLoadingOnCancel other                      = other

-- | 'SelectDocumentStorageUsageStatus' アクションを処理する: 文書別ストレージ使用量内訳の対象ステータス切替 (M92)
handleSelectDocumentStorageUsageStatus :: ClientEnv -> DocumentStatusFilter -> Effect () () ClientState ClientAction
handleSelectDocumentStorageUsageStatus env nextStatus = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isSettingsTabOpen SettingsTabAccount st -> do
            let acc :: AccountSettingsState
                acc = ws.account.accountSettings

                seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq

                canFetchOnline :: Bool
                canFetchOnline =
                    acc.docStorageUsageOpen
                        && isJust (authModeSession mode)
                        && st.device.networkStatus == NetworkOnline

                nextDocSeq :: ReqSeq DocStorageUsageTag
                nextDocSeq = nextReqSeq acc.docStorageUsageFetchSeq
            modifyWorkspaceM $ \ w -> w
                { account = w.account
                    { accountSettings = w.account.accountSettings
                    { docStorageUsageStatus      = nextStatus
                    , docStorageUsageFetchSeq    = nextDocSeq
                    , docStorageUsage            = if canFetchOnline then AsyncLoading Nothing else AsyncIdle
                    , docStorageUsageNextOffset  = 0
                    , docStorageUsageHasMore     = False
                    , docStorageUsageLoadingMore = False
                    }
                    }
                }
            when canFetchOnline $
                withAuthedApi env $ \ api ->
                    AccountSettingsAct . DocumentStorageUsageLoaded seqNo nextDocSeq False
                        <$> fetchDocumentStorageUsage api nextStatus docStorageUsagePageLimit defaultListOffsetValue
        _ -> pure ()

-- | 'LoadMoreDocumentStorageUsage' アクションを処理する: 文書別ストレージ使用量内訳の次ページ追加取得 (M92)
handleLoadMoreDocumentStorageUsage :: ClientEnv -> Effect () () ClientState ClientAction
handleLoadMoreDocumentStorageUsage env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) | isSettingsTabOpen SettingsTabAccount st -> do
            let acc :: AccountSettingsState
                acc = ws.account.accountSettings

                canFetchOnline :: Bool
                canFetchOnline =
                    acc.docStorageUsageOpen
                        && acc.docStorageUsageHasMore
                        && not acc.docStorageUsageLoadingMore
                        && not (isAsyncLoading acc.docStorageUsage)
                        && isJust (authModeSession mode)
                        && st.device.networkStatus == NetworkOnline
            case asyncReadyMaybe acc.docStorageUsage of
                Just currentRes
                    | canFetchOnline && acc.docStorageUsageNextOffset < nonNegativeIntValue currentRes.total -> do
                        let seqNo :: SessionSeq
                            seqNo = st.device.authSessionSeq

                            nextDocSeq :: ReqSeq DocStorageUsageTag
                            nextDocSeq = nextReqSeq acc.docStorageUsageFetchSeq

                            nextOffset :: ListOffset
                            nextOffset = fromRight defaultListOffsetValue (mkListOffset acc.docStorageUsageNextOffset)
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { docStorageUsageFetchSeq    = nextDocSeq
                                , docStorageUsageLoadingMore = True
                                }
                                }
                            }
                        withAuthedApi env $ \ api ->
                            AccountSettingsAct . DocumentStorageUsageLoaded seqNo nextDocSeq True
                                <$> fetchDocumentStorageUsage api acc.docStorageUsageStatus docStorageUsagePageLimit nextOffset
                _ -> pure ()
        _ -> pure ()

-- | 'DocumentStorageUsageLoaded' アクションを処理する: @GET /api/me/storage-usage/documents@ の応答受信 (M92)
handleDocumentStorageUsageLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocStorageUsageTag
    -> Bool
    -> Either ApiClientError DocumentStorageUsageListResponse
    -> Effect () () ClientState ClientAction
handleDocumentStorageUsageLoaded env seqNo fetchSeq isAppend eRes =
    guardAuthResponse env seqNo eRes $
        modify $ \ s ->
            case workspaceMaybe s of
                Just ws
                    | isSettingsTabOpen SettingsTabAccount s
                        && ws.account.accountSettings.docStorageUsageOpen
                        && ws.account.accountSettings.docStorageUsageFetchSeq == fetchSeq ->
                        let acc :: AccountSettingsState
                            acc = ws.account.accountSettings

                            pageLim :: Int
                            pageLim = listLimitValue docStorageUsagePageLimit

                            (nextAsync, nextOffsetVal, nextHasMoreVal) = case eRes of
                                Left err ->
                                    ( failAsyncLoad (formatApiClientError env.messages err) acc.docStorageUsage
                                    , acc.docStorageUsageNextOffset
                                    , acc.docStorageUsageHasMore
                                    )
                                Right incoming ->
                                    let fetchedCnt :: Int
                                        fetchedCnt = length incoming.documents

                                        totalCnt :: Int
                                        totalCnt = nonNegativeIntValue incoming.total
                                    in  case (isAppend, asyncReadyMaybe acc.docStorageUsage) of
                                            (True, Just prev) ->
                                                let (merged, addedCnt) = mergeDocStorageUsagePages prev incoming
                                                    consumedOffset :: Int
                                                    consumedOffset = acc.docStorageUsageNextOffset + fetchedCnt
                                                    morePages :: Bool
                                                    morePages =
                                                        fetchedCnt >= pageLim
                                                            && addedCnt > 0
                                                            && consumedOffset < totalCnt
                                                in  (AsyncReady merged, consumedOffset, morePages)
                                            _ ->
                                                let morePages :: Bool
                                                    morePages =
                                                        fetchedCnt >= pageLim
                                                            && fetchedCnt < totalCnt
                                                in  (AsyncReady incoming, fetchedCnt, morePages)
                        in  modifyWorkspace
                                (\ w -> w
                                    { account = w.account
                                        { accountSettings = w.account.accountSettings
                                        { docStorageUsage            = nextAsync
                                        , docStorageUsageNextOffset  = nextOffsetVal
                                        , docStorageUsageHasMore     = nextHasMoreVal
                                        , docStorageUsageLoadingMore = False
                                        }
                                        }
                                    }
                                )
                                s
                _ -> s
  where
    mergeDocStorageUsagePages ::
           DocumentStorageUsageListResponse
        -> DocumentStorageUsageListResponse
        -> (DocumentStorageUsageListResponse, Int)
    mergeDocStorageUsagePages prev incoming =
        let seenIds :: Set DocumentId
            seenIds = Set.fromList (map (.id) prev.documents)

            freshItems :: [DocumentStorageUsageItem]
            freshItems = filter (\ item -> not (Set.member item.id seenIds)) incoming.documents
        in  ( DocumentStorageUsageListResponse
                { documents         = prev.documents <> freshItems
                , total             = incoming.total
                , totalStorageBytes = incoming.totalStorageBytes
                }
            , length freshItems
            )

-- | 'OpenDocumentFromStorageUsage' アクションを処理する: 設定モーダルを閉じて対象文書を開く (M92)
handleOpenDocumentFromStorageUsage :: DocumentId -> Effect () () ClientState ClientAction
handleOpenDocumentFromStorageUsage docId = do
    st <- get
    when (isSettingsTabOpen SettingsTabAccount st && not (isSettingsModalBusy st)) $ do
        modify closeSettingsModalStateIfIdle
        io (pure (DocumentsAct (RequestOpenDocument docId)))

-- | 'StorageUsageLoaded' アクションを処理する: @GET /api/me/storage-usage@ の応答受信 (認証世代, 取得時刻 UTC, 結果)
handleStorageUsageLoaded ::
       ClientEnv
    -> SessionSeq
    -> UTCTime
    -> Either ApiClientError StorageUsageResponse
    -> Effect () () ClientState ClientAction
handleStorageUsageLoaded env seqNo nowUtc eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s ->
                    if isSettingsTabOpen SettingsTabAccount s
                        then modifyWorkspace
                            (\ w -> w
                                { account = w.account
                                    { accountSettings = w.account.accountSettings
                                    { storageUsage = failAsyncLoad (formatApiClientError env.messages err) w.account.accountSettings.storageUsage
                                    }
                                    }
                                }
                            )
                            s
                        else s
            Right usage ->
                modify $ \ s ->
                    let accountOpen :: Bool
                        accountOpen = isSettingsTabOpen SettingsTabAccount s
                    in  modifyWorkspace
                            (\ w ->
                                let acc :: AccountSettingsState
                                    acc = w.account.accountSettings

                                    shouldSyncDraft :: Bool
                                    shouldSyncDraft =
                                        not acc.isSavingTrashRetention
                                            && (acc.trashRetentionDraft == w.account.trashRetentionDays || isNothing (asyncReadyMaybe acc.storageUsage))

                                    retentionDaysInt :: Maybe Int
                                    retentionDaysInt = fmap trashRetentionDaysValue usage.trashRetentionDays

                                    nextAcc :: AccountSettingsState
                                    nextAcc
                                        | accountOpen = acc
                                            { storageUsage        = AsyncReady usage
                                            , trashRetentionDraft =
                                                if shouldSyncDraft
                                                    then retentionDaysInt
                                                    else acc.trashRetentionDraft
                                            }
                                        | otherwise = acc
                                in  w
                                    { account = w.account
                                        { trashRetentionDays = retentionDaysInt
                                        , trashNowUtc        = Just nowUtc
                                        , accountSettings    = nextAcc
                                        }
                                    }
                            )
                            s

-- | 'LocalCacheUsageLoaded' アクションを処理する: IndexedDB ローカルキャッシュ使用量集計の応答受信
handleLocalCacheUsageLoaded ::
       SessionSeq
    -> Either Text LocalCacheUsage
    -> Effect () () ClientState ClientAction
handleLocalCacheUsageLoaded seqNo eLocal = do
    st <- get
    when (seqNo == st.device.authSessionSeq && isSettingsTabOpen SettingsTabAccount st) $
        modifyWorkspaceM $ \ w -> case eLocal of
            Left err -> w
                { account = w.account
                    { accountSettings = w.account.accountSettings
                    { localCacheUsage = failAsyncLoad err w.account.accountSettings.localCacheUsage
                    }
                    }
                }
            Right localUsage -> w
                { account = w.account
                    { accountSettings = w.account.accountSettings
                    { localCacheUsage = AsyncReady localUsage
                    }
                    }
                }

-- | 'RequestClearLocalCache' アクションを処理する: ローカルキャッシュ手動クリアの二段階確認を開く
handleRequestClearLocalCache :: Effect () () ClientState ClientAction
handleRequestClearLocalCache =
    modify $ \ s -> case workspaceWithMode s of
        Just (mode, ws)
            | isSettingsTabOpen SettingsTabAccount s
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending s)
                && isJust (authModeSession mode)
                && s.device.networkStatus == NetworkOnline ->
                modifyWorkspace
                    (\ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { confirmClearLocalCache = True
                            , confirmRevokeAll       = False
                            , confirmRevokeOthers    = False
                            , confirmDeleteAccount   = False
                            , localCacheUsage        = clearAsyncError w.account.accountSettings.localCacheUsage
                            }
                            }
                        }
                    )
                    s
        _ -> s

-- | 'CancelClearLocalCache' アクションを処理する: ローカルキャッシュ手動クリアの二段階確認を閉じる
handleCancelClearLocalCache :: Effect () () ClientState ClientAction
handleCancelClearLocalCache =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { confirmClearLocalCache = False } } })

-- | 'ConfirmClearLocalCache' アクションを処理する: IndexedDB のオフライン文書キャッシュ (@cached_docs@) のみを安全にクリアする
handleConfirmClearLocalCache :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmClearLocalCache env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | isSettingsTabOpen SettingsTabAccount st
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st)
                && st.device.networkStatus == NetworkOnline -> do
                let seqNo :: SessionSeq
                    seqNo = st.device.authSessionSeq

                    uid :: UserId
                    uid = authModeUserId mode
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isClearingLocalCache   = True
                        , confirmClearLocalCache = False
                        , localCacheUsage        = clearAsyncError w.account.accountSettings.localCacheUsage
                        }
                        }
                    }
                io (AccountSettingsAct . LocalCacheCleared seqNo <$> env.offlineStore.clearUserCachedDocsChecked uid)
        _ -> pure ()

-- | 'LocalCacheCleared' アクションを処理する: ローカル文書キャッシュクリア結果の反映 (ドラフト・未同期保存キュー・競合退避は完全保護)
handleLocalCacheCleared ::
       ClientEnv
    -> SessionSeq
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleLocalCacheCleared env seqNo eRes = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $ case eRes of
        Left err ->
            modifyWorkspaceM $ \ w -> w
                { account = w.account
                    { accountSettings = w.account.accountSettings
                    { isClearingLocalCache = False
                    , localCacheUsage      = failAsyncLoad err w.account.accountSettings.localCacheUsage
                    }
                    }
                }
        Right () -> do
            modify $ \ s ->
                let accountOpen :: Bool
                    accountOpen = isSettingsTabOpen SettingsTabAccount s
                in  setAutoDismissNotice env.messages.accountStorageUi.noticeLocalCacheCleared
                        $ modifyWorkspace
                            (\ w -> w
                                { cache   = w.cache
                                    { cachedDocLru       = emptyLruCache w.cache.cachedDocLru.capacity
                                    , cachedDocSummaries = Map.empty
                                    }
                                , account = w.account
                                    { accountSettings = w.account.accountSettings
                                    { isClearingLocalCache = False
                                    , localCacheUsage      =
                                        if accountOpen
                                            then startAsyncLoad w.account.accountSettings.localCacheUsage
                                            else clearAsyncError w.account.accountSettings.localCacheUsage
                                    }
                                    }
                                }
                            )
                            s
            case currentUserId st of
                Just uid | isSettingsTabOpen SettingsTabAccount st ->
                    io (AccountSettingsAct . LocalCacheUsageLoaded seqNo <$> env.offlineStore.readLocalCacheUsage uid)
                _ -> pure ()

-- | 'SelectTrashRetentionDays' アクションを処理する: ゴミ箱自動期限削除の保持期間プリセット選択変更
handleSelectTrashRetentionDays :: Maybe Int -> Effect () () ClientState ClientAction
handleSelectTrashRetentionDays mDays =
    modify $ \ s ->
        if isSettingsTabOpen SettingsTabAccount s
            then modifyWorkspace
                (\ w ->
                    if isAccountSettingsBusy w.account.accountSettings
                        then w
                        else w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { trashRetentionDraft = mDays
                                , panelError          = Nothing
                                }
                                }
                            }
                )
                s
            else s

-- | 'SubmitTrashRetention' アクションを処理する: @PUT /api/me/trash-retention@ を送信する
handleSubmitTrashRetention :: ClientEnv -> Effect () () ClientState ClientAction
handleSubmitTrashRetention env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , isSettingsTabOpen SettingsTabAccount st
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st)
                && st.device.networkStatus == NetworkOnline ->
                case validateTrashRetentionDays ws.account.accountSettings.trashRetentionDraft of
                    Left vErr ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { panelError = Just (formatValidationError env.messages vErr)
                                }
                                }
                            }
                    Right validDays -> do
                        let seqNo :: SessionSeq
                            seqNo = st.device.authSessionSeq

                            req :: UpdateTrashRetentionRequest
                            req = UpdateTrashRetentionRequest
                                { trashRetentionDays = fmap trashRetentionDaysValue validDays
                                }
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { isSavingTrashRetention = True
                                , panelError             = Nothing
                                }
                                }
                            }
                        withAuthedApi env $ \ api -> do
                            now <- env.getCurrentUtcTime
                            AccountSettingsAct . TrashRetentionSaved seqNo now <$> updateTrashRetention api session.csrfToken req
        _ -> pure ()

-- | 'TrashRetentionSaved' アクションを処理する: @PUT /api/me/trash-retention@ の応答受信
handleTrashRetentionSaved ::
       ClientEnv
    -> SessionSeq
    -> UTCTime
    -> Either ApiClientError TrashRetentionResponse
    -> Effect () () ClientState ClientAction
handleTrashRetentionSaved env seqNo nowUtc eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isSavingTrashRetention = False
                        , panelError             = Just (formatApiClientError env.messages err)
                        }
                        }
                    }
            Right retRes -> do
                let retentionDaysInt :: Maybe Int
                    retentionDaysInt = fmap trashRetentionDaysValue retRes.trashRetentionDays
                modify $ \ s ->
                    setAutoDismissNotice (formatTrashRetentionSavedNotice env.messages retentionDaysInt)
                        $ modifyWorkspace
                            (\ w -> w
                                { account = w.account
                                    { trashRetentionDays = retentionDaysInt
                                    , trashNowUtc        = Just nowUtc
                                    , accountSettings    = w.account.accountSettings
                                    { isSavingTrashRetention = False
                                    , storageUsage           = mapAsyncReady (patchStorageRetention retRes) w.account.accountSettings.storageUsage
                                    , trashRetentionDraft    = retentionDaysInt
                                    , panelError             = Nothing
                                    }
                                    }
                                }
                            )
                            s
                stAfter <- get
                for_ (workspaceWithMode stAfter) $ \ (modeAfter, wsAfter) -> do
                    when (nonNegativeIntValue retRes.purgedCount > 0
                            && stAfter.device.networkStatus == NetworkOnline
                            && isJust (authModeSession modeAfter)) $
                        withAuthedApi env $ \ api -> do
                            now <- env.getCurrentUtcTime
                            AccountSettingsAct . StorageUsageLoaded seqNo now <$> fetchStorageUsage api
                    when (wsAfter.list.filterState.status == StatusTrashed || wsAfter.list.filterState.status == StatusAll) $ do
                        reloadDocumentsForCurrentFilter env
                        when (stAfter.device.networkStatus == NetworkOnline && isJust (authModeSession modeAfter)) $
                            reloadTagsAndFolders env
  where
    patchStorageRetention :: TrashRetentionResponse -> StorageUsageResponse -> StorageUsageResponse
    patchStorageRetention res u = u
        { activeDocuments    = u.activeDocuments
        , trashRetentionDays = res.trashRetentionDays
        }

-- | 'RefreshActiveSessions' アクションを処理する: アクティブセッション一覧 (@GET /api/auth/sessions@) の再取得
handleRefreshActiveSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshActiveSessions env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | isJust (authModeSession mode)
            , isSettingsTabOpen SettingsTabAccount st
                && st.device.networkStatus == NetworkOnline
                && not (isAsyncLoading ws.account.accountSettings.activeSessions) -> do
                let seqNo :: SessionSeq
                    seqNo = st.device.authSessionSeq

                    nextFetchSeq :: ReqSeq SessionsFetchTag
                    nextFetchSeq = nextReqSeq ws.account.accountSettings.sessionsFetchSeq
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { activeSessions   = startAsyncLoad w.account.accountSettings.activeSessions
                        , sessionsFetchSeq = nextFetchSeq
                        }
                        }
                    }
                withAuthedApi env (fmap (AccountSettingsAct . ActiveSessionsLoaded seqNo nextFetchSeq) . fetchActiveSessions)
        _ -> pure ()

-- | 'ActiveSessionsLoaded' アクションを処理する: @GET /api/auth/sessions@ の応答受信 (認証世代, セッション取得世代, 結果)
handleActiveSessionsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq SessionsFetchTag
    -> Either ApiClientError ActiveSessionListResponse
    -> Effect () () ClientState ClientAction
handleActiveSessionsLoaded env seqNo fetchSeq eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modify $ \ s ->
                    if isSettingsTabOpen SettingsTabAccount s
                        then modifyWorkspace
                            (\ w ->
                                if w.account.accountSettings.sessionsFetchSeq == fetchSeq
                                    then w
                                        { account = w.account
                                            { accountSettings = w.account.accountSettings
                                            { activeSessions = failAsyncLoad (formatApiClientError env.messages err) w.account.accountSettings.activeSessions
                                            }
                                            }
                                        }
                                    else w
                            )
                            s
                        else s
            Right res ->
                modify $ \ s ->
                    if isSettingsTabOpen SettingsTabAccount s
                        then modifyWorkspace
                            (\ w ->
                                if w.account.accountSettings.sessionsFetchSeq == fetchSeq
                                    then w
                                        { account = w.account
                                            { accountSettings = w.account.accountSettings
                                            { activeSessions = AsyncReady res.sessions
                                            }
                                            }
                                        }
                                    else w
                            )
                            s
                        else s

-- | 'RevokeActiveSession' アクションを処理する: 指定セッションを個別失効 (@DELETE /api/auth/sessions/{sessionId}@) する
handleRevokeActiveSession :: ClientEnv -> SessionId -> Effect () () ClientState ClientAction
handleRevokeActiveSession env sid = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , isSettingsTabOpen SettingsTabAccount st
                && st.device.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st) -> do
                let seqNo :: SessionSeq
                    seqNo = st.device.authSessionSeq
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { revokingSessionId = Just sid
                        , activeSessions    = clearAsyncError w.account.accountSettings.activeSessions
                        }
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . ActiveSessionRevoked seqNo sid <$> revokeSessionById api session.csrfToken sid)
        _ -> pure ()

-- | 'ActiveSessionRevoked' アクションを処理する: @DELETE /api/auth/sessions/{sessionId}@ の応答受信
handleActiveSessionRevoked ::
       ClientEnv
    -> SessionSeq
    -> SessionId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleActiveSessionRevoked env seqNo sid eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { revokingSessionId = Nothing
                        , activeSessions    = failAsyncLoad (formatApiClientError env.messages err) w.account.accountSettings.activeSessions
                        }
                        }
                    }
            Right () ->
                modify $ \ s ->
                    setAutoDismissNotice env.messages.accountStorageUi.noticeSessionRevoked
                        $ modifyWorkspace
                            (\ w -> w
                                { account = w.account
                                    { accountSettings = w.account.accountSettings
                                    { revokingSessionId = Nothing
                                    , sessionsFetchSeq  = nextReqSeq w.account.accountSettings.sessionsFetchSeq
                                    , activeSessions    = finishAsyncMutation [] (filter (\ info -> info.sessionId /= sid)) w.account.accountSettings.activeSessions
                                    }
                                    }
                                }
                            )
                            s

-- | 'RequestRevokeOtherSessions' アクションを処理する: 「現在の端末以外をすべてサインアウト」の確認ステップを開く
handleRequestRevokeOtherSessions :: Effect () () ClientState ClientAction
handleRequestRevokeOtherSessions =
    modify $ \ s -> case workspaceWithMode s of
        Just (mode, ws)
            | isSettingsTabOpen SettingsTabAccount s
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending s)
                && isJust (authModeSession mode)
                && s.device.networkStatus == NetworkOnline ->
                modifyWorkspace
                    (\ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { confirmRevokeOthers    = True
                            , confirmRevokeAll       = False
                            , confirmDeleteAccount   = False
                            , confirmClearLocalCache = False
                            , activeSessions         = clearAsyncError w.account.accountSettings.activeSessions
                            }
                            }
                        }
                    )
                    s
        _ -> s

-- | 'CancelRevokeOtherSessions' アクションを処理する: 「現在の端末以外をすべてサインアウト」の確認ステップを閉じる
handleCancelRevokeOtherSessions :: Effect () () ClientState ClientAction
handleCancelRevokeOtherSessions =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { confirmRevokeOthers = False } } })

-- | 'ConfirmRevokeOtherSessions' アクションを処理する: @POST /api/auth/sessions/revoke-others@ を実行する
handleConfirmRevokeOtherSessions :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRevokeOtherSessions env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , isSettingsTabOpen SettingsTabAccount st
                && st.device.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st) -> do
                let seqNo :: SessionSeq
                    seqNo = st.device.authSessionSeq
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isRevokingOtherSessions = True
                        , confirmRevokeOthers     = False
                        , activeSessions          = clearAsyncError w.account.accountSettings.activeSessions
                        }
                        }
                    }
                withAuthedApi env (\ api -> AccountSettingsAct . OtherSessionsRevoked seqNo <$> revokeOtherSessions api session.csrfToken)
        _ -> pure ()

-- | 'OtherSessionsRevoked' アクションを処理する: @POST /api/auth/sessions/revoke-others@ の応答受信
handleOtherSessionsRevoked ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError RevokeSessionsResponse
    -> Effect () () ClientState ClientAction
handleOtherSessionsRevoked env seqNo eRes =
    guardAuthResponse env seqNo eRes $
        case eRes of
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { accountSettings = w.account.accountSettings
                        { isRevokingOtherSessions = False
                        , activeSessions          = failAsyncLoad (formatApiClientError env.messages err) w.account.accountSettings.activeSessions
                        }
                        }
                    }
            Right res ->
                modify $ \ s ->
                    setAutoDismissNotice (formatOtherSessionsRevokedNotice env.messages (nonNegativeIntValue res.revokedCount))
                        $ modifyWorkspace
                            (\ w -> w
                                { account = w.account
                                    { accountSettings = w.account.accountSettings
                                    { isRevokingOtherSessions = False
                                    , sessionsFetchSeq        = nextReqSeq w.account.accountSettings.sessionsFetchSeq
                                    , activeSessions          = finishAsyncMutation [] (filter (.isCurrent)) w.account.accountSettings.activeSessions
                                    }
                                    }
                                }
                            )
                            s

-- | 'InputDeleteAccountPassword' アクションを処理する: アカウント削除確認用の現在パスワード入力変更
handleInputDeleteAccountPassword :: SecretText -> Effect () () ClientState ClientAction
handleInputDeleteAccountPassword raw =
    modifyWorkspaceM $ \ w -> w
        { account = w.account
            { accountSettings = w.account.accountSettings
            { deleteAccountPasswordInput = raw
            , confirmDeleteAccount       = False
            , deleteAccountError         = Nothing
            }
            }
        }

-- | 'ToggleDeleteAccountPasswordVisibility' アクションを処理する: アカウント削除確認用パスワード表示/非表示切替
handleToggleDeleteAccountPasswordVisibility :: Effect () () ClientState ClientAction
handleToggleDeleteAccountPasswordVisibility =
    modify $ \ s ->
        if isSettingsTabOpen SettingsTabAccount s
            then modifyWorkspace
                (\ w ->
                    if isAccountSettingsBusy w.account.accountSettings
                        then w
                        else w { account = w.account { accountSettings = w.account.accountSettings { showDeleteAccountPassword = not w.account.accountSettings.showDeleteAccountPassword } } }
                )
                s
            else s

-- | 'RequestDeleteAccount' アクションを処理する: パスワード入力検証後にアカウント削除最終確認ステップを開く
handleRequestDeleteAccount :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestDeleteAccount env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | isJust (authModeSession mode)
            , isSettingsTabOpen SettingsTabAccount st
                && st.device.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st) ->
                case mkPassword ws.account.accountSettings.deleteAccountPasswordInput.unWrap of
                    Left vErr ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { confirmDeleteAccount = False
                                , deleteAccountError   = Just (formatValidationError env.messages vErr)
                                }
                                }
                            }
                    Right _ ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { confirmDeleteAccount      = True
                                , confirmRevokeAll          = False
                                , confirmRevokeOthers       = False
                                , confirmClearLocalCache    = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Nothing
                                }
                                }
                            }
        _ -> pure ()

-- | 'CancelDeleteAccount' アクションを処理する: アカウント削除最終確認ステップを閉じる
handleCancelDeleteAccount :: Effect () () ClientState ClientAction
handleCancelDeleteAccount =
    modifyWorkspaceM (\ w -> w { account = w.account { accountSettings = w.account.accountSettings { confirmDeleteAccount = False, deleteAccountError = Nothing } } })

-- | 'ConfirmDeleteAccount' アクションを処理する: @POST /api/me/delete@ を確定送信する
handleConfirmDeleteAccount :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmDeleteAccount env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | Just session <- authModeSession mode
            , isSettingsTabOpen SettingsTabAccount st
                && st.device.networkStatus == NetworkOnline
                && not (isAccountSettingsBusy ws.account.accountSettings)
                && not (isSwrPending st) ->
                case mkPassword ws.account.accountSettings.deleteAccountPasswordInput.unWrap of
                    Left vErr ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { confirmDeleteAccount = False
                                , deleteAccountError   = Just (formatValidationError env.messages vErr)
                                }
                                }
                            }
                    Right curPw -> do
                        let seqNo :: SessionSeq
                            seqNo = st.device.authSessionSeq

                            req :: DeleteAccountRequest
                            req = DeleteAccountRequest
                                { currentPassword = curPw
                                }
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { isDeletingAccount         = True
                                , confirmDeleteAccount      = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Nothing
                                }
                                }
                            }
                        withAuthedApi env (\ api -> AccountSettingsAct . AccountDeleted seqNo <$> deleteAccount api session.csrfToken req)
        _ -> pure ()

-- | 'AccountDeleted' アクションを処理する: @POST /api/me/delete@ の応答受信
handleAccountDeleted ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleAccountDeleted env seqNo eRes =
    case eRes of
        Left (ClientApiError 401 apiErr)
            | apiErr.field == Just "current_password" -> do
                st <- get
                when (seqNo == st.device.authSessionSeq) $
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { accountSettings = w.account.accountSettings
                            { isDeletingAccount          = False
                            , deleteAccountPasswordInput = ""
                            , showDeleteAccountPassword  = False
                            , confirmDeleteAccount       = False
                            , deleteAccountError         = Just env.messages.errCurrentPasswordIncorrect
                            }
                            }
                        }
        _ ->
            guardAuthResponse env seqNo eRes $
                case eRes of
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { accountSettings = w.account.accountSettings
                                { isDeletingAccount         = False
                                , showDeleteAccountPassword = False
                                , deleteAccountError        = Just (formatApiClientError env.messages err)
                                }
                                }
                            }
                    Right () -> do
                        stCur <- get
                        finalizeLocalLogout env (currentUserId stCur) NoticeSticky env.messages.accountStorageUi.noticeAccountDeleted

-- | タブ非表示から復帰までの経過時間がこの秒数未満の場合は、短時間アプリ切替 (コピペ往復等) とみなして
-- 冗長な @GET /api/me@・設定／カーソル再同期・文書条件付き GET をクールダウン抑止する (M85 P-SYNC-02)。
shortVisibilityCooldownSeconds :: NominalDiffTime
shortVisibilityCooldownSeconds = 60

-- | 'TabBecameVisible' アクションを処理する: ブラウザタブがフォアグラウンドへ復帰した (@visibilitychange: visible@)
handleTabBecameVisible :: ClientEnv -> Effect () () ClientState ClientAction
handleTabBecameVisible env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | isJust (authModeSession mode)
            , not ws.ui.isLoggingOut ->
                if st.device.networkStatus == NetworkOffline
                    then do
                        modifyWorkspaceM $ \ w -> w
                            { ui = w.ui
                                { pendingHiddenTimestamp = False
                                , lastHiddenAt           = Nothing
                                }
                            }
                        probeOnlineRecovery
                    else unless ws.ui.isCheckingVisibilityAuth $ do
                        let isDegradedConn :: Bool
                            isDegradedConn = case st.device.connectionStatus of
                                ConnError{} -> True
                                _           -> False

                            needsImmediateRecovery :: Bool
                            needsImmediateRecovery =
                                isDegradedConn || not (Map.null ws.sync.pendingSaves)
                        if ws.ui.pendingHiddenTimestamp && not needsImmediateRecovery
                            then modifyWorkspaceM $ \ w -> w
                                { ui = w.ui
                                    { pendingHiddenTimestamp = False
                                    , lastHiddenAt           = Nothing
                                    }
                                }
                            else do
                                let seqNo :: SessionSeq
                                    seqNo = st.device.authSessionSeq

                                    mHiddenAt :: Maybe UTCTime
                                    mHiddenAt = ws.ui.lastHiddenAt
                                modifyWorkspaceM $ \ w -> w
                                    { ui = w.ui
                                        { isCheckingVisibilityAuth = True
                                        , pendingHiddenTimestamp   = False
                                        , lastHiddenAt             = Nothing
                                        }
                                    }
                                case mHiddenAt of
                                    Just hiddenAt | not needsImmediateRecovery ->
                                        withAuthedApi env $ \ api -> do
                                            now <- env.getCurrentUtcTime
                                            let elapsed :: NominalDiffTime
                                                elapsed = diffUTCTime now hiddenAt
                                            if elapsed >= 0 && elapsed < shortVisibilityCooldownSeconds
                                                then pure (LifecycleAct (VisibilityCheckSkippedOnCooldown seqNo))
                                                else AuthAct . VisibilityAuthChecked seqNo <$> getCurrentUserWithDozeRetry env api
                                    _ ->
                                        withAuthedApi env (fmap (AuthAct . VisibilityAuthChecked seqNo) . getCurrentUserWithDozeRetry env)
            | ModeOffline{} <- mode
            , not ws.ui.isLoggingOut && not ws.ui.isRevalidatingAuth -> do
                modifyWorkspaceM $ \ w -> w
                    { ui = w.ui
                        { pendingHiddenTimestamp = False
                        , lastHiddenAt           = Nothing
                        }
                    }
                probeOnlineRecovery
            | otherwise ->
                modifyWorkspaceM $ \ w -> w
                    { ui = w.ui
                        { pendingHiddenTimestamp = False
                        , lastHiddenAt           = Nothing
                        }
                    }
        _ -> pure ()
  where
    probeOnlineRecovery :: Effect () () ClientState ClientAction
    probeOnlineRecovery =
        withSink $ \ sink -> do
            browserOnline <- env.offlineStore.isBrowserOnline
            when browserOnline $
                sink (OfflineSyncAct (NetworkStatusChanged NetworkOnline))

-- | 'TabHiddenTimestamped' アクションを処理する: 非表示離脱時刻を記録する (派生キャッシュは再構築しない, M85 P-SYNC-02)。
handleTabHiddenTimestamped :: SessionSeq -> UTCTime -> Effect () () ClientState ClientAction
handleTabHiddenTimestamped seqNo hiddenAt = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $
        modifyWorkspaceM $ \ w -> w
            { ui = w.ui
                { lastHiddenAt           = if w.ui.pendingHiddenTimestamp then Just hiddenAt else w.ui.lastHiddenAt
                , pendingHiddenTimestamp = False
                }
            }

-- | 'VisibilityCheckSkippedOnCooldown' アクションを処理する: 短時間離脱クールダウンにより @GET /api/me@ を省略した後にフラグを戻す (M85 P-SYNC-02)。
handleVisibilityCheckSkippedOnCooldown :: SessionSeq -> Effect () () ClientState ClientAction
handleVisibilityCheckSkippedOnCooldown seqNo = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $
        modifyWorkspaceM (\ w -> w { ui = w.ui { isCheckingVisibilityAuth = False } })

-- | 'VisibilityAuthChecked' アクションを処理する: タブ復帰時の軽量 @GET /api/me@ 認証整合チェック結果 (認証世代, 結果)
handleVisibilityAuthChecked ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError AuthSessionResponse
    -> Effect () () ClientState ClientAction
handleVisibilityAuthChecked env seqNo eSession = do
    stBefore <- get
    when (seqNo == stBefore.device.authSessionSeq) $ do
        modifyWorkspaceM (\ w -> w { ui = w.ui { isCheckingVisibilityAuth = False } })
        case stBefore.session of
            SessionWorkspace mode _ | Just curSession <- authModeSession mode -> case eSession of
                Right serverSession
                    | serverSession.user.id /= curSession.user.id ->
                        handleAuthUserMismatch env
                    | otherwise -> do
                        let refreshOnlineMode :: WorkspaceAuthMode -> WorkspaceAuthMode
                            refreshOnlineMode (ModeOnlineRevalidating _ docId) = ModeOnlineRevalidating serverSession docId
                            refreshOnlineMode _                                = ModeOnline serverSession
                        modify (modifyDevice (\ d -> d { connectionStatus = ConnOnline }) . modifyWorkspaceMode refreshOnlineMode)
                        cacheAuthProfileLocally env serverSession.user serverSession.sessionExpiresAt
                        stAfter <- get
                        when (stAfter.device.networkStatus == NetworkOnline) $ do
                            for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                                unless (Map.null wsAfter.sync.pendingSaves) (triggerSyncNext env)
                            triggerPreferencesAndCursorsSync env
                            refreshSelectedDocumentIfClean env
                Left err
                    | isUnauthorizedError err -> handleSessionExpired env
                    | isAuthMismatchError err -> handleAuthUserMismatch env
                    | otherwise               -> pure ()
            _ -> pure ()

-- | 'TabBecameHidden' アクションを処理する: ブラウザタブが非表示または離脱 (@visibilitychange: hidden@ / @pagehide@) になった際に
-- 合算 64 KiB @keepalive@ 優先順 (カーソル先 → 設定後) でバッチ同期を試行し、その後再構築可能な派生キャッシュを解放する (M84 P-MEM-05 / M85 P-SYNC-02)。
handleTabBecameHidden :: ClientEnv -> Effect () () ClientState ClientAction
handleTabBecameHidden env = do
    stInit <- get
    for_ (workspaceMaybe stInit) $ \ _ -> do
        let seqNo :: SessionSeq
            seqNo = stInit.device.authSessionSeq
        modifyWorkspaceM (\ w -> w { ui = w.ui { pendingHiddenTimestamp = True } })
        io (LifecycleAct . TabHiddenTimestamped seqNo <$> env.getCurrentUtcTime)
    flushDirtyCursorsToServerWithKeepalive True env
    stNow <- get
    for_ (workspaceWithMode stNow) $ \ (modeNow, wsNow) -> do
        let isErrorStatus :: Bool
            isErrorStatus = case wsNow.account.prefsSync.prefsSyncStatus of
                PrefsSyncError{} -> True
                _                -> False
        when (wsNow.account.prefsSync.prefsDirty
                && not isErrorStatus
                && not wsNow.account.prefsSync.prefsPushInFlight
                && wsNow.account.prefsSync.prefsLocalLoaded
                && wsNow.account.prefsSync.prefsServerLoaded
                && stNow.device.networkStatus == NetworkOnline
                && isJust (authModeSession modeNow)) $
            pushUserPreferencesToServerWithKeepalive True env
    releaseBackgroundMemory env

-- | 'PageBecameFrozen' アクションを処理する: ブラウザ凍結 (@freeze@) 直前に再構築可能な派生キャッシュを即時解放する (M84 P-MEM-05)。
handlePageBecameFrozen :: ClientEnv -> Effect () () ClientState ClientAction
handlePageBecameFrozen = releaseBackgroundMemory

-- | 'SelectedDocumentNotModified' アクションを処理する: @If-None-Match@ → @304 Not Modified@ により
-- 選択中のクリーン文書が最新と確認された場合、接続状態を正常化しキャッシュ先行トーストを消去する (M85 P-SYNC-03)。
handleSelectedDocumentNotModified ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq DocRefreshTag
    -> DocumentId
    -> Effect () () ClientState ClientAction
handleSelectedDocumentNotModified env seqNo refreshSeq docId = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        when (seqNo == st.device.authSessionSeq
                && ws.editor.selectedRefreshSeq == refreshSeq
                && fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor == Just docId) $
            modifyDeviceM $ \ d -> d
                { connectionStatus = ConnOnline
                , networkStatus    = NetworkOnline
                , statusNotice     = case d.statusNotice of
                    Just n | n.message == env.messages.noticeOpenedFromCache -> Nothing
                    _                                                        -> d.statusNotice
                }

-- | 'PersistentStorageIdleTimerFired' アクションを処理する: 一覧ファースト起動後のアイドル猶予満了時に、
-- 認証世代が変わっていなければ静粛に永続ストレージ要求を発火する (M85 P-SYNC-05)。
handlePersistentStorageIdleTimerFired :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
handlePersistentStorageIdleTimerFired env seqNo = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $
        requestPersistentStorageIfEligible env

-- | 'PersistentStorageChecked' アクションを処理する: @navigator.storage.persist()@ の結果を世代検証付きで診断キャッシュへ静かに反映する (M85 P-SYNC-05)。
handlePersistentStorageChecked :: SessionSeq -> Maybe Bool -> Effect () () ClientState ClientAction
handlePersistentStorageChecked _     Nothing          = pure ()
handlePersistentStorageChecked seqNo (Just persisted) = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $
        modifyDeviceM $ \ d ->
            let curDiag :: Ffi.RuntimeDiagnostics
                curDiag = d.versionInfo.runtimeDiagnostics
            in  d
                    { versionInfo = d.versionInfo
                        { runtimeDiagnostics = curDiag { Ffi.storagePersisted = Just persisted }
                        }
                    }

-- | 'BootCachedAuthScrubChecked' アクションを処理する: 起動時 401 または別ユーザー認証時にキャッシュ済み前回ユーザーを検知し、
-- 残留表示設定をゲスト基準へ戻すとともに PWA スタンドアロン復元対象文書 ID を引き継ぐ (認証世代, 前回キャッシュ所有者, PWA 復元対象文書 ID)
handleBootCachedAuthScrubChecked ::
       ClientEnv
    -> SessionSeq
    -> Maybe UserId
    -> Maybe DocumentId
    -> Effect () () ClientState ClientAction
handleBootCachedAuthScrubChecked env seqNo mPrevUid mPwaDoc = do
    st <- get
    when (seqNo == st.device.authSessionSeq) $ do
        modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { bootAuthScrubPending = False } } })
        stCleared <- get
        case (stCleared.session, mPrevUid) of
            (SessionUnauthenticated{}, Just _) -> do
                modifyDeviceM (\ d -> d { displaySettings = resetSyncedDisplayToBaseline d.guestDisplaySettings d.displaySettings })
                syncDisplaySettingsToDomAndEditor env
            (SessionWorkspace mode ws, Just prevUid) | Just session <- authModeSession mode -> do
                when (prevUid /= session.user.id && not ws.account.prefsSync.prefsUserDisplayLoadedOrEdited) $ do
                    modifyDeviceM (\ d -> d { displaySettings = resetSyncedDisplayToBaseline d.guestDisplaySettings d.displaySettings })
                    syncDisplaySettingsToDomAndEditor env
                bootstrapAuthenticatedWorkspace env
            (SessionWorkspace mode _, Nothing) | isJust (authModeSession mode) -> do
                for_ mPwaDoc $ \ pwaDocId ->
                    when (stCleared.device.pwaStandaloneMode
                            && isNothing stCleared.device.routing.pendingDeepLinkDocId
                            && isNothing stCleared.device.routing.pendingShortcutAction
                            && not stCleared.device.routing.suppressInitialDraftAutoOpen) $
                        modifyDeviceM (\ d -> d { pwaRestoreDocId = Just pwaDocId })
                bootstrapAuthenticatedWorkspace env
            _ -> pure ()

updateAuthFormField :: (AuthFormState -> AuthFormState) -> Effect () () ClientState ClientAction
updateAuthFormField fn =
    modify $ \ st -> case st.session of
        SessionUnauthenticated form mTab menuOpen ->
            st { session = SessionUnauthenticated (fn form) mTab menuOpen }
        _ -> st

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
    ToggleDocumentStorageUsage ->
        handleToggleDocumentStorageUsage env
    SelectDocumentStorageUsageStatus a1 ->
        handleSelectDocumentStorageUsageStatus env a1
    LoadMoreDocumentStorageUsage ->
        handleLoadMoreDocumentStorageUsage env
    DocumentStorageUsageLoaded a1 a2 a3 a4 ->
        handleDocumentStorageUsageLoaded env a1 a2 a3 a4
    OpenDocumentFromStorageUsage a1 ->
        handleOpenDocumentFromStorageUsage a1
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

-- | ヘルスチェック・認証セッション確認・ログイン／登録フォーム・ログアウトのサブアクションを処理する。
handleAuthAction :: ClientEnv -> AuthAction -> Effect () () ClientState ClientAction
handleAuthAction env action = case action of
    RefreshAll ->
        handleRefreshAll env
    HealthChecked a1 ->
        handleHealthChecked env a1
    AuthSessionChecked a1 a2 ->
        handleAuthSessionChecked env a1 a2
    OfflineAuthProfileLoaded a1 a2 a3 ->
        handleOfflineAuthProfileLoaded env a1 a2 a3
    AuthSessionRevalidated a1 a2 a3 ->
        handleAuthSessionRevalidated env a1 a2 a3
    SwitchAuthMode a1 ->
        handleSwitchAuthMode a1
    UpdateAuthUsername a1 ->
        handleUpdateAuthUsername a1
    UpdateAuthDisplayName a1 ->
        handleUpdateAuthDisplayName a1
    UpdateAuthPassword a1 ->
        handleUpdateAuthPassword a1
    UpdateAuthPasswordConfirm a1 ->
        handleUpdateAuthPasswordConfirm a1
    ToggleAuthPasswordVisibility ->
        handleToggleAuthPasswordVisibility
    ToggleAuthPasswordConfirmVisibility ->
        handleToggleAuthPasswordConfirmVisibility
    SubmitAuthForm ->
        handleSubmitAuthForm env
    AuthSubmitted a1 a2 a3 ->
        handleAuthSubmitted env a1 a2 a3
    RequestLogout ->
        handleRequestLogout env
    LoggedOut a1 a2 ->
        handleLoggedOut env a1 a2
    VisibilityAuthChecked a1 a2 ->
        handleVisibilityAuthChecked env a1 a2
