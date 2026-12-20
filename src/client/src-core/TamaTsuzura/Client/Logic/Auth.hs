{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 認証状態確認・ログイン／新規登録・セッション失効・ヘルスチェック応答の純粋状態遷移。
module TamaTsuzura.Client.Logic.Auth
    ( applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , applyHealthResult
    ) where

import Data.Maybe                       (isJust)
import Data.Text                        (Text)
import TamaTsuzura.Client.Api
    ( ApiClientError
    , isUnauthorizedError
    )
import TamaTsuzura.Client.I18n
    ( UiMessages(..)
    , formatApiClientError
    , formatLoginApiError
    , formatRegisterApiError
    )
import TamaTsuzura.Client.Ids           (SessionSeq)
import TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , isNetworkError
    )
import TamaTsuzura.Client.State
    ( AuthFormMode(..)
    , AuthFormState(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , NoticePersistence(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , emptyAuthFormState
    , modifyDevice
    )
import TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForAuthenticated
    , resetWorkspaceForUnauthenticated
    )
import TamaTsuzura.Common.Api           (HealthStatus(..))
import TamaTsuzura.Common.Auth          (AuthSessionResponse)

-- | 起動時・再読込時の @GET /api/auth/me@ 応答を状態へ純粋に反映する。
-- 通常の未ログイン状態 (HTTP 401) ではエラーバナーを出さずにログイン画面へ遷移する。
applyAuthSessionChecked ::
       UiMessages
    -> SessionSeq
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSessionChecked msgs seqNo result state
    | seqNo /= state.device.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                (resetWorkspaceForAuthenticated session Nothing state)
        Left err
            | isUnauthorizedError err ->
                modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                    (resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing state)
            | otherwise ->
                resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    (Just (formatApiClientError msgs err))
                    Nothing
                    state

-- | ログインまたは新規登録 API 応答を状態へ純粋に反映する。
applyAuthSubmitted ::
       UiMessages
    -> SessionSeq
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSubmitted msgs seqNo submittedMode result state
    | seqNo /= state.device.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            let noticeText :: Text
                noticeText = case submittedMode of
                    AuthModeLogin    -> msgs.noticeLoggedIn
                    AuthModeRegister -> msgs.noticeRegistered
            in  modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                    (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, noticeText)) state)
        Left err ->
            let errText :: Text
                errText = case submittedMode of
                    AuthModeLogin    -> formatLoginApiError msgs err
                    AuthModeRegister -> formatRegisterApiError msgs err
            in  case state.session of
                    SessionUnauthenticated form mTab menuOpen ->
                        let forceLogin :: Bool
                            forceLogin = not state.device.registrationEnabled && form.mode == AuthModeRegister

                            nextForm :: AuthFormState
                            nextForm = form
                                { mode                 = if forceLogin then AuthModeLogin else form.mode
                                , passwordConfirmInput = if forceLogin then "" else form.passwordConfirmInput
                                , showPassword         = False
                                , showPasswordConfirm  = False
                                , isSubmitting         = False
                                , formError            = Just errText
                                }
                        in  state { session = SessionUnauthenticated nextForm mTab menuOpen }
                    _ ->
                        let nextForm :: AuthFormState
                            nextForm = emptyAuthFormState
                                { mode      = submittedMode
                                , formError = Just errText
                                }
                        in  state { session = SessionUnauthenticated nextForm Nothing False }

-- | 認証済みセッションの失効 (HTTP 401) を状態へ純粋に反映する。
-- すでに未認証状態へ遷移済みの場合はログインフォームの入力内容を保護するため何もしない。
applySessionExpired :: UiMessages -> ClientState -> ClientState
applySessionExpired msgs state = case state.session of
    SessionWorkspace{} ->
        resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just msgs.errSessionExpired)
            Nothing
            state
    _ -> state

-- | ヘルスチェック応答をクライアント状態へ純粋に反映する。
applyHealthResult ::
       UiMessages
    -> Either ApiClientError HealthStatus
    -> ClientState
    -> ClientState
applyHealthResult _ (Right health) state =
    let nextSession :: SessionState
        nextSession = case state.session of
            SessionUnauthenticated form mTab menuOpen
                | not form.isSubmitting
                    && not health.registrationEnabled
                    && form.mode == AuthModeRegister ->
                    SessionUnauthenticated
                        form
                            { mode                 = AuthModeLogin
                            , passwordConfirmInput = ""
                            , showPassword         = False
                            , showPasswordConfirm  = False
                            , formError            = Nothing
                            }
                        mTab
                        menuOpen
            other -> other
    in  ClientState
            { device = state.device
                { connectionStatus    = ConnOnline
                , networkStatus       = NetworkOnline
                , registrationEnabled = health.registrationEnabled
                }
            , session = nextSession
            }
applyHealthResult msgs (Left err) state =
    let formatted :: Text
        formatted = formatApiClientError msgs err

        suppressErrorBanner :: Bool
        suppressErrorBanner = case state.session of
            SessionWorkspace ModeOffline{} _                         -> True
            SessionWorkspace ModeSwrPending{} _                      -> True
            SessionUnauthenticated{} | isJust state.device.lastError -> True
            _                                                        -> state.device.networkStatus == NetworkOffline && isNetworkError err
    in  modifyDevice
            (\ d -> d
                { connectionStatus = ConnError formatted
                , lastError        = if suppressErrorBanner then d.lastError else Just formatted
                }
            )
            state
