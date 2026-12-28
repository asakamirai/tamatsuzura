{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 認証状態ガード・401 失効／ユーザー不一致ハンドリング・ログアウト・公開共有ルート遷移・未認証ヘルス確認。
module TamaTsuzura.Client.Update.Core.AuthGuard
    ( dozeAuthRetryDelayMs
    , isDozeRetryableNetworkError
    , getCurrentUserWithDozeRetry
    , cacheAuthProfileLocally
    , triggerRevalidateOfflineAuth
    , handleSessionExpired
    , handleAuthUserMismatch
    , withAuthedApi
    , guardAuthResponse
    , guardProfileAuthResponse
    , isOfflineLogoutContext
    , finalizeLocalLogout
    , executeLogout
    , enterPublicShareRoute
    , enterInvalidPublicShareRoute
    , ensureHealthFetchedForUnauth
    ) where

import           Control.Monad                        (when)
import           Control.Monad.State.Class            (get)
import           Data.Foldable                        (for_)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isJust, isNothing)
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Data.Time.Clock                      (UTCTime)
import           Miso                                 (Effect, io, io_, modify)
import           TamaTsuzura.Client.Action
    ( AuthAction(..)
    , ClientAction(..)
    , ShareAction(..)
    )
import           TamaTsuzura.Client.Api
    ( ApiClient
    , ApiClientError(..)
    , clearApiClientEtagCache
    , fetchHealth
    , fetchPublicSharedDocument
    , getCurrentUser
    , isAuthMismatchError
    , isUnauthorizedError
    , logoutUser
    , withExpectedUserId
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorStats(..)
    , PendingEditorBody(..)
    )
import           TamaTsuzura.Client.I18n              (UiMessages(..))
import           TamaTsuzura.Client.Ids
    ( PublicShareFetchTag
    , ReqSeq
    , SessionSeq
    , nextReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.Logic             (applySessionExpired)
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PreviewWritingDirection
    , SyncedDisplaySettings(..)
    , TabSyncEvent(..)
    , clampCursorOffsetToBody
    , clampLocalCursorContinuityToBody
    , emptyLocalCursorContinuity
    , normalizeScrollTop
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , DeviceState(..)
    , EditorDraft(..)
    , NoticePersistence
    , PendingNavigation(..)
    , PriorSessionAuth
    , PublicShareViewState(..)
    , RoutingState(..)
    , SessionResetCounters(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , WsUiState(..)
    , WsCursorState(..)
    , WsEditorState(..)
    , WorkspaceState(..)
    , advanceResetCountersFrom
    , authModeSession
    , authModeUserId
    , currentUserId
    , emptyAuthFormState
    , initialPublicShareViewState
    , modifyDevice
    , notFoundPublicShareViewState
    , publicShareViewMaybe
    , toPriorSessionAuth
    )
import           TamaTsuzura.Client.State.Helpers
    ( isDraftDirty
    , resetWorkspaceForUnauthenticated
    , toStoredDraft
    )
import           TamaTsuzura.Client.Update.Core.Monad
    ( abortAllTransferHandles
    , closeVersionInfoIfIdle
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , releaseSyncLockIfHeld
    , syncBrowserUrl
    , syncDisplaySettingsToDomAndEditor
    , syncEditorShortcuts
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile
    )
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentBody(..)
    , isTrashed
    )
import           TamaTsuzura.Common.Share             (ShareToken)
import           TamaTsuzura.Common.Text              (ToText(..))

-- | Android Doze 復帰直後の一時的なソケット起床遅延 (@navigator.onLine === true@ 下の通信エラー) に備える
-- 1 回限りの短遅延リトライ待機時間 (ミリ秒, M85 P-SYNC-03)。
dozeAuthRetryDelayMs :: Int
dozeAuthRetryDelayMs = 900

-- | @GET /api/me@ の通信失敗が Doze 復帰直後の短遅延リトライ対象かを純粋に判定する (M85 P-SYNC-03)。
-- クライアント側の 30 秒タイムアウト (@"Request timed out after ..."@) はすでに無線起床猶予を大幅に超えており、
-- ブラックホール Lie-Fi 下で待ち時間を倍増 (60.9 秒) させないようリトライ対象から除外する。
isDozeRetryableNetworkError :: ApiClientError -> Bool
isDozeRetryableNetworkError (ClientNetworkError detail) =
    not ("Request timed out after " `Txt.isPrefixOf` detail)
isDozeRetryableNetworkError _ =
    False

-- | @GET /api/me@ が一時ネットワークエラーで失敗した際、タイムアウト以外かつブラウザがオンライン (@isBrowserOnline == True@) であれば
-- 'dozeAuthRetryDelayMs' 待機後に 1 回だけ再試行し、不要なオフライン降格／再認証トースト往復を防ぐ (M85 P-SYNC-03)。
getCurrentUserWithDozeRetry ::
       ClientEnv
    -> ApiClient
    -> IO (Either ApiClientError AuthSessionResponse)
getCurrentUserWithDozeRetry env client = do
    eFirst <- getCurrentUser client
    case eFirst of
        Left err | isDozeRetryableNetworkError err -> do
            browserOnline <- env.offlineStore.isBrowserOnline
            if browserOnline
                then do
                    env.delayMs dozeAuthRetryDelayMs
                    getCurrentUser client
                else pure (Left err)
        _ -> pure eFirst

-- | 認証済みユーザープロフィールとオフライン許容期限を IndexedDB へローカルキャッシュする。
cacheAuthProfileLocally :: ClientEnv -> UserProfile -> Maybe UTCTime -> Effect () () ClientState ClientAction
cacheAuthProfileLocally env profile mSessionExpiresAt =
    io_ $ do
        now <- env.getCurrentUtcTime
        env.offlineStore.putCachedAuthProfile CachedAuthProfile
            { user             = profile
            , cachedAt         = now
            , sessionExpiresAt = mSessionExpiresAt
            }

-- | オフラインキャッシュ認証状態からオンライン復帰時に @GET /api/auth/me@ でセッション再検証を発行する。
triggerRevalidateOfflineAuth :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
triggerRevalidateOfflineAuth env isManual = do
    st <- get
    case st.session of
        SessionWorkspace ModeOffline{} ws | not ws.ui.isRevalidatingAuth -> do
            let seqNo :: SessionSeq
                seqNo = st.device.authSessionSeq
            modifyWorkspaceM (\ w -> w { ui = w.ui { isRevalidatingAuth = True } })
            io (AuthAct . AuthSessionRevalidated seqNo isManual <$> getCurrentUserWithDozeRetry env env.apiClient)
        _ -> pure ()

-- | 401 セッション失効を検知した際に同期ロックを解放し、未認証状態へ安全にリセットする。
handleSessionExpired :: ClientEnv -> Effect () () ClientState ClientAction
handleSessionExpired env = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let expired :: ClientState
            expired = applySessionExpired env.messages s
        in  modifyDevice
                (\ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId  = Nothing
                        , pendingShortcutAction = Nothing
                        }
                    }
                )
                expired
    when (isNothing (publicShareViewMaybe st)) $
        syncBrowserUrl env HistoryReplace RouteHome
    case st.session of
        SessionWorkspace mode ws | Just ed <- ws.editor.activeEditor -> do
            let uid :: UserId
                uid = authModeUserId mode

                doc :: Document
                doc = ed.selectedDoc
            io_ $ do
                mPending <- if not (isTrashed doc) then env.consumePendingBody else pure Nothing
                let finalDraft :: EditorDraft
                    finalDraft = case mPending of
                        Just p
                            | p.docId == Just (toText doc.id)
                                && p.syncVersion == Just st.device.editorSyncVersion ->
                                EditorDraft
                                    { titleInput  = ed.draft.titleInput
                                    , body        = DocumentBody p.body
                                    , format      = ed.draft.format
                                    , folderInput = ed.draft.folderInput
                                    , tagsInput   = ed.draft.tagsInput
                                    }
                        _ -> ed.draft
                now <- env.getCurrentUtcTime
                let (fallbackOffset, fallbackScroll, fallbackCont) = case Map.lookup doc.id ws.cursorState.cursorPositions of
                        Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop, pos.continuity)
                        _                             -> (ed.editorStats.selectionEnd, 0, emptyLocalCursorContinuity)
                    clampedHead :: Int
                    clampedHead = clampCursorOffsetToBody (toText finalDraft.body) fallbackOffset
                env.offlineStore.flushCursorPosition DocumentCursorPosition
                    { ownerId      = uid
                    , docId        = doc.id
                    , cursorOffset = clampedHead
                    , scrollTop    = normalizeScrollTop fallbackScroll
                    , updatedAt    = now
                    , continuity   = clampLocalCursorContinuityToBody (toText finalDraft.body) clampedHead fallbackCont
                    }
                when (not (isTrashed doc) && isDraftDirty doc finalDraft) $
                    env.draftStorage.saveDraftImmediately (toStoredDraft uid doc finalDraft now)
                env.draftStorage.setActiveDraftContext Nothing
                env.offlineStore.setActiveCursorContext Nothing
                env.offlineStore.deleteCachedAuthProfile
                env.offlineStore.clearUserCachedDocs uid
                env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
                env.offlineStore.clearSessionUiState (toText st.device.routing.appBasePath) Nothing
                env.discardBootPrefetch
                clearApiClientEtagCache env.apiClient
                env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                env.sendEditorCmd CmdResetEditor
                env.sendEditorCmd (CmdSetShortcutRecording False)
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            ensureHealthFetchedForUnauth env
        _ -> do
            io_ $ do
                env.draftStorage.setActiveDraftContext Nothing
                env.offlineStore.setActiveCursorContext Nothing
                env.offlineStore.deleteCachedAuthProfile
                for_ (currentUserId st) env.offlineStore.clearUserCachedDocs
                env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
                env.offlineStore.clearSessionUiState (toText st.device.routing.appBasePath) Nothing
                env.discardBootPrefetch
                clearApiClientEtagCache env.apiClient
                env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                env.sendEditorCmd CmdResetEditor
                env.sendEditorCmd (CmdSetShortcutRecording False)
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            ensureHealthFetchedForUnauth env

-- | 他タブでのアカウント切替によるユーザー不一致を検知し、表示中データを即座に破棄して再認証を促す。
handleAuthUserMismatch :: ClientEnv -> Effect () () ClientState ClientAction
handleAuthUserMismatch env = do
    st <- get
    let mPrevUid :: Maybe UserId
        mPrevUid = currentUserId st
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let resetSt :: ClientState
            resetSt = resetWorkspaceForUnauthenticated
                emptyAuthFormState
                (Just env.messages.errSessionSwitchedOtherTab)
                Nothing
                s
        in  modifyDevice
                (\ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId  = Nothing
                        , pendingShortcutAction = Nothing
                        }
                    }
                )
                resetSt
    io_ $ do
        for_ mPrevUid env.offlineStore.cancelPendingLocalWrites
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
        env.offlineStore.clearSessionUiState (toText st.device.routing.appBasePath) Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing (publicShareViewMaybe stAfter)) $
        syncBrowserUrl env HistoryReplace RouteHome
    ensureHealthFetchedForUnauth env

authedApiClient :: ClientEnv -> ClientState -> ApiClient
authedApiClient env st = withExpectedUserId (currentUserId st) env.apiClient

-- | 現在の認証済みユーザー ID 検証を付与した 'ApiClient' で API 呼び出しを実行する。
withAuthedApi :: ClientEnv -> (ApiClient -> IO ClientAction) -> Effect () () ClientState ClientAction
withAuthedApi env runCall = do
    stCur <- get
    io (runCall (authedApiClient env stCur))

-- | API 応答のセッション世代一致・401 失効・ユーザー不一致を共通検査し、有効な応答のみ後続処理へ渡す。
guardAuthResponse ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError a
    -> Effect () () ClientState ClientAction
    -> Effect () () ClientState ClientAction
guardAuthResponse env seqNo eRes onAuthorized = do
    st <- get
    case st.session of
        SessionWorkspace mode _
            | isJust (authModeSession mode) && seqNo == st.device.authSessionSeq -> case eRes of
                Left err | isUnauthorizedError err -> handleSessionExpired env
                Left err | isAuthMismatchError err -> handleAuthUserMismatch env
                _                                  -> onAuthorized
        _ -> pure ()

-- | オンライン認証済み・オフラインキャッシュ認証の双方で受け取る応答のセッション世代一致・401 失効・ユーザー不一致を共通検査する。
guardProfileAuthResponse ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError a
    -> Effect () () ClientState ClientAction
    -> Effect () () ClientState ClientAction
guardProfileAuthResponse env seqNo eRes onAuthorized = do
    st <- get
    case st.session of
        SessionWorkspace mode _ | st.device.authSessionSeq == seqNo ->
            case eRes of
                Left err | isAuthMismatchError err                                  -> handleAuthUserMismatch env
                Left err | isUnauthorizedError err && isJust (authModeSession mode) -> handleSessionExpired env
                _                                                                   -> onAuthorized
        _ -> pure ()

-- | 現在のログアウト要求がオフライン状態またはオフラインキャッシュ認証下で行われたかを判定する。
isOfflineLogoutContext :: ClientState -> Bool
isOfflineLogoutContext st =
    st.device.networkStatus == NetworkOffline
        || case st.session of
            SessionWorkspace ModeOffline{} _    -> True
            SessionWorkspace ModeSwrPending{} _ -> True
            _                                   -> False

-- | ローカルのオフライン認証キャッシュと同期ロックを解放し、未認証画面へ遷移する。
finalizeLocalLogout :: ClientEnv -> Maybe UserId -> NoticePersistence -> Text -> Effect () () ClientState ClientAction
finalizeLocalLogout env mPrevUid persist noticeMsg = do
    stCur <- get
    abortAllTransferHandles env stCur
    releaseSyncLockIfHeld env
    modify $ \ s ->
        let resetSt :: ClientState
            resetSt = resetWorkspaceForUnauthenticated
                emptyAuthFormState
                Nothing
                (Just (persist, noticeMsg))
                s
        in  modifyDevice
                (\ d -> d
                    { routing = d.routing
                        { pendingDeepLinkDocId  = Nothing
                        , pendingShortcutAction = Nothing
                        }
                    }
                )
                resetSt
    io_ $ do
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        maybe
            env.offlineStore.deleteCachedAuthProfile
            env.offlineStore.clearUserOfflineData
            mPrevUid
        env.offlineStore.clearPwaLastOpenedDoc (toText stCur.device.routing.appBasePath) Nothing Nothing
        env.offlineStore.clearSessionUiState (toText stCur.device.routing.appBasePath) Nothing
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    syncDisplaySettingsToDomAndEditor env
    syncEditorShortcuts env
    stAfter <- get
    when (isNothing (publicShareViewMaybe stAfter)) $
        syncBrowserUrl env HistoryReplace RouteHome
    ensureHealthFetchedForUnauth env

-- | サーバへログアウト API を送信し（オフライン時は即時ローカル終了）、セッションを破棄する。
executeLogout :: ClientEnv -> Effect () () ClientState ClientAction
executeLogout env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | not ws.ui.isLoggingOut -> case authModeSession mode of
            Just session ->
                if st.device.networkStatus == NetworkOffline
                    then modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
                    else do
                        modifyWorkspaceWithDeviceM $ \ d w ->
                            ( d { lastError = Nothing, statusNotice = Nothing }
                            , w { ui = w.ui { isLoggingOut = True } }
                            )
                        withAuthedApi env (\ api -> AuthAct . LoggedOut st.device.authSessionSeq <$> logoutUser api session.csrfToken)
            Nothing ->
                modifyWorkspaceM (\ w -> w { ui = w.ui { activeConfirm = Just (DlgPendingNav NavLogout) } })
        _ -> pure ()

-- | 有効な @/shared/<token>@ ルートへ遷移し、未認証公開閲覧 API を取得開始する (M71 Phase 3)。
-- 'SessionPublicShare' へ遷移することでワークスペース状態を型レベルで破棄し、
-- 遷移前認証スナップショット ('PriorSessionAuth') のみを保持する。
enterPublicShareRoute :: ClientEnv -> ShareToken -> Effect () () ClientState ClientAction
enterPublicShareRoute env token = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = nextReqSeq (maybe st.device.resetCounters.rcPublicShareFetchSeq (.fetchSeq) (publicShareViewMaybe st))

        nextCounters :: SessionResetCounters
        nextCounters = (advanceResetCountersFrom st) { rcPublicShareFetchSeq = nextSeq }

        initDir :: PreviewWritingDirection
        initDir = maybe st.device.displaySettings.synced.previewWritingDirection (.writingDirection) (publicShareViewMaybe st)

        prior :: PriorSessionAuth
        prior = toPriorSessionAuth st.session
    modify $ \ s ->
        let dev :: DeviceState
            dev = s.device
        in  ClientState
                { device = dev
                    { routing = dev.routing
                        { openingHistoryMode           = Nothing
                        , openingFromDeepLink          = False
                        , pendingDeepLinkDocId         = Nothing
                        , pendingShortcutAction        = Nothing
                        , pendingRouteError            = Nothing
                        , suppressInitialDraftAutoOpen = True
                        }
                    , authSessionSeq    = nextSessionSeq dev.authSessionSeq
                    , editorSyncVersion = dev.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    , versionInfo       = closeVersionInfoIfIdle dev.versionInfo
                    , resetCounters     = nextCounters
                    }
                , session = SessionPublicShare (initialPublicShareViewState nextSeq initDir token) prior Nothing
                }
    io (ShareAct . SharePublicLoaded nextSeq token <$> fetchPublicSharedDocument env.apiClient token)

-- | 不正な @/shared/...@ ルートへ遷移し、未存在／無効リンク画面を表示する (M71 Phase 3)。
enterInvalidPublicShareRoute :: ClientEnv -> Effect () () ClientState ClientAction
enterInvalidPublicShareRoute env = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    let nextSeq :: ReqSeq PublicShareFetchTag
        nextSeq = nextReqSeq (maybe st.device.resetCounters.rcPublicShareFetchSeq (.fetchSeq) (publicShareViewMaybe st))

        nextCounters :: SessionResetCounters
        nextCounters = (advanceResetCountersFrom st) { rcPublicShareFetchSeq = nextSeq }

        initDir :: PreviewWritingDirection
        initDir = maybe st.device.displaySettings.synced.previewWritingDirection (.writingDirection) (publicShareViewMaybe st)

        prior :: PriorSessionAuth
        prior = toPriorSessionAuth st.session
    modify $ \ s ->
        let dev :: DeviceState
            dev = s.device
        in  ClientState
                { device = dev
                    { routing = dev.routing
                        { openingHistoryMode           = Nothing
                        , openingFromDeepLink          = False
                        , pendingDeepLinkDocId         = Nothing
                        , pendingShortcutAction        = Nothing
                        , pendingRouteError            = Nothing
                        , suppressInitialDraftAutoOpen = True
                        }
                    , authSessionSeq    = nextSessionSeq dev.authSessionSeq
                    , editorSyncVersion = dev.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    , versionInfo       = closeVersionInfoIfIdle dev.versionInfo
                    , resetCounters     = nextCounters
                    }
                , session = SessionPublicShare (notFoundPublicShareViewState nextSeq initDir) prior Nothing
                }

-- | 未認証画面遷移時に @GET /api/health@ が未取得であれば 1 回だけ遅延取得し、
-- @ALLOW_REGISTRATION=false@ 環境での @registrationEnabled@ 反映漏れを防ぐ (M73 Phase 1)。
ensureHealthFetchedForUnauth :: ClientEnv -> Effect () () ClientState ClientAction
ensureHealthFetchedForUnauth env = do
    st <- get
    when (not st.device.healthFetched && st.device.networkStatus == NetworkOnline) $
        io (AuthAct . HealthChecked <$> fetchHealth env.apiClient)
