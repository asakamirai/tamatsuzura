{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Auth
    ( -- * 認証・自ユーザー・過渡期エイリアス API ハンドラ群
      authHandlers
    , meHandlers
    , legacyAuthHandlers
    , handleRegister
    , handleLogin
    , handleLogout
    , handleMe
    ) where

import           Control.Exception                            (evaluate)
import           Control.Monad.IO.Class                       (liftIO)
import           Data.Maybe                                   (fromMaybe)
import           Data.Text                                    (Text)
import qualified Data.Text                                    as Txt
import qualified Data.Vault.Lazy                              as Vault
import           Servant                                      (Handler, Header, Headers, IsSecure(..), NoContent(..), Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , ApiErrorReason(..)
    , mkApiErrorWithReason
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawLoginRequest
    , RawRegisterRequest
    , validateRawLoginRequest
    , validateRawRegisterRequest
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , LoginRequest(..)
    , UserProfile(..)
    , ValidatedRegisterRequest(..)
    )
import           TamaTsuzura.Common.Text                      (ToText(..))
import           TamaTsuzura.Server.Api
    ( AuthApi
    , CsrfVerifiedSession(..)
    , LegacyAuthApi
    , MeApi
    , RawCookieHeader
    , RawUserAgentHeader
    , SessionAuthContext(..)
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( RegistrationPolicy(..)
    , buildClearSessionCookieHeaderWithPath
    , buildSessionCookieHeaderWithPath
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionTokenHash
    , hashPassword
    , hashPasswordWithSalt
    , passwordHashToText
    , verifyPassword
    )
import           TamaTsuzura.Server.Config                    (AuthSessionConfig(..))
import           TamaTsuzura.Server.Handler.Account
    ( handleChangePassword
    , handleDeleteAccount
    , handleGetDocumentStorageUsage
    , handleGetStorageUsage
    , handleListActiveSessions
    , handleRevokeAllSessions
    , handleRevokeOtherSessions
    , handleRevokeSessionById
    , handleUpdateProfile
    , handleUpdateTrashRetention
    , handleUpdateTrashRetentionLegacy
    )
import           TamaTsuzura.Server.Handler.Common
    ( AuthRateLimitPlan(..)
    , argon2IpBurstSpec
    , argon2UserBurstSpec
    , buildSessionClientMeta
    , dummyTimingSalt
    , extractPreviousSessionHash
    , invalidCredentialsError
    , logStderrText
    , loginUserFailureThreshold
    , runStorage
    , validateRawOrThrow
    , withAuthRateLimit
    )
import           TamaTsuzura.Server.Handler.Preferences
    ( authPreferencesHandlers
    , handleGetUserPreferences
    , handleListUserCursorPositions
    , handleUpsertUserCursorPositions
    , handleUpsertUserPreferences
    )
import           TamaTsuzura.Server.Logging                   (lookupClientIpFromVault)
import           TamaTsuzura.Server.Middleware.ErrorNormalize (internalServerError)
import           TamaTsuzura.Server.Storage                   (StorageError(..), StorageRunner, storageErrorToApiError)
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , BackoffLimitKey(..)
    , SessionClientMeta
    , StoredSession(..)
    , StoredUser(..)
    , getUserByUsername
    , logoutSession
    , rateLimitIpBucket
    , registerUserWithSessionWithMeta
    , rotateLoginSessionWithMeta
    )

-- | @/api/auth/*@ 配下の正規認証・セッション管理エンドポイントを束ねる Servant サーバー定義 (M80 RF-API-05)。
authHandlers :: AuthSessionConfig -> StorageRunner -> Server AuthApi
authHandlers authCfg storageRunner =
    handleRegister authCfg storageRunner
        :<|> handleLogin authCfg storageRunner
        :<|> handleLogout authCfg storageRunner
        :<|> handleListActiveSessions storageRunner
        :<|> handleRevokeOtherSessions storageRunner
        :<|> handleRevokeAllSessions authCfg storageRunner
        :<|> handleRevokeSessionById storageRunner

-- | @/api/me/*@ 配下の正規ユーザー属性・設定・カーソル同期エンドポイントを束ねる Servant サーバー定義 (M80 RF-API-05)。
meHandlers :: AuthSessionConfig -> StorageRunner -> Server MeApi
meHandlers authCfg storageRunner =
    handleMe
        :<|> handleUpdateProfile storageRunner
        :<|> handleChangePassword authCfg storageRunner
        :<|> handleDeleteAccount authCfg storageRunner
        :<|> handleGetStorageUsage storageRunner
        :<|> handleGetDocumentStorageUsage storageRunner
        :<|> handleUpdateTrashRetention storageRunner
        :<|> handleGetUserPreferences storageRunner
        :<|> handleUpsertUserPreferences storageRunner
        :<|> handleListUserCursorPositions storageRunner
        :<|> handleUpsertUserCursorPositions storageRunner

-- | 旧 @/api/auth/*@ ユーザー属性・設定系エンドポイントの 1 リリース過渡期エイリアス (M80 RF-API-05)。
legacyAuthHandlers :: AuthSessionConfig -> StorageRunner -> Server LegacyAuthApi
legacyAuthHandlers authCfg storageRunner =
    handleMe
        :<|> handleUpdateProfile storageRunner
        :<|> handleChangePassword authCfg storageRunner
        :<|> handleDeleteAccount authCfg storageRunner
        :<|> handleGetStorageUsage storageRunner
        :<|> handleUpdateTrashRetentionLegacy storageRunner
        :<|> authPreferencesHandlers storageRunner

-- | @POST /api/auth/register@ — 新規ユーザー登録および初回セッション発行。
handleRegister ::
       AuthSessionConfig
    -> StorageRunner
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Vault.Vault
    -> Maybe RawUserAgentHeader
    -> RawRegisterRequest
    -> Handler (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
handleRegister authCfg storageRunner isSec mCookieHdr reqVault mUserAgentHdr rawReq = do
    case authCfg.registrationPolicy of
        RegistrationClosed ->
            Servant.throwError $ apiErrorToServerError $
                mkApiErrorWithReason ErrForbidden ReasonRegistrationClosed "User registration is currently disabled" Nothing
        RegistrationOpen -> pure ()

    let mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault reqVault

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        registerPlan :: AuthRateLimitPlan
        registerPlan = AuthRateLimitPlan
            { backoffLimits   = [(RegisterIpOnly ipBucket, 5)]
            , burstLimits     = [argon2IpBurstSpec ipBucket]
            , ipOnlyKey       = Nothing
            , releaseKeysOnOk = []
            }

    validatedReq <- validateRawOrThrow validateRawRegisterRequest rawReq

    pwHash <- withAuthRateLimit storageRunner registerPlan $ do
        mExisting <- runStorage storageRunner (`getUserByUsername` validatedReq.username)
        case mExisting of
            Just _ ->
                Servant.throwError (apiErrorToServerError (storageErrorToApiError (UsernameAlreadyExists validatedReq.username)))
            Nothing -> pure ()

        ePwHash <- liftIO (hashPassword authCfg.passwordHashParams validatedReq.password)
        case ePwHash of
            Right h -> pure h
            Left cryptoErr -> do
                logStderrText ("Password hashing failed: " <> toText cryptoErr)
                Servant.throwError (apiErrorToServerError internalServerError)

    let mOldSessionHash :: Maybe SessionTokenHash
        mOldSessionHash = extractPreviousSessionHash authCfg.cookieName mCookieHdr

        clientMeta :: SessionClientMeta
        clientMeta = buildSessionClientMeta mUserAgentHdr mClientIp

    (storedUser, rawToken, storedSession) <- runStorage storageRunner $ \ handle ->
        registerUserWithSessionWithMeta
            handle
            validatedReq.username
            validatedReq.displayName
            pwHash
            authCfg.sessionTtl
            authCfg.maxSessionsPerUser
            mOldSessionHash
            clientMeta

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure
        $ Servant.addHeader cookieHeader
        $ Servant.addHeader (toText storedUser.profile.id)
        AuthSessionResponse
            { user             = storedUser.profile
            , csrfToken        = storedSession.csrfToken
            , sessionExpiresAt = Just storedSession.expiresAt
            }

-- | @POST /api/auth/login@ — パスワード検証およびセッション発行。
handleLogin ::
       AuthSessionConfig
    -> StorageRunner
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Vault.Vault
    -> Maybe RawUserAgentHeader
    -> RawLoginRequest
    -> Handler (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
handleLogin authCfg storageRunner isSec mCookieHdr reqVault mUserAgentHdr rawReq = do
    req <- validateRawOrThrow validateRawLoginRequest rawReq
    let mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault reqVault

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText req.username

        userIpKey :: BackoffLimitKey
        userIpKey = LoginUserIp unameText ipBucket

        ipOnlyKey :: BackoffLimitKey
        ipOnlyKey = LoginIpOnly ipBucket

        userOnlyKey :: BackoffLimitKey
        userOnlyKey = LoginUserOnly unameText

        loginPlan :: AuthRateLimitPlan
        loginPlan = AuthRateLimitPlan
            { backoffLimits   = [(userIpKey, 5), (ipOnlyKey, 20), (userOnlyKey, loginUserFailureThreshold)]
            , burstLimits     = [argon2UserBurstSpec unameText, argon2IpBurstSpec ipBucket]
            , ipOnlyKey       = Just ipOnlyKey
            , releaseKeysOnOk = [userIpKey, userOnlyKey]
            }

    storedUser <- withAuthRateLimit storageRunner loginPlan $ do
        mStoredUser <- runStorage storageRunner (`getUserByUsername` req.username)
        case mStoredUser of
            Nothing -> do
                let dummyHashResult = hashPasswordWithSalt authCfg.passwordHashParams dummyTimingSalt req.password
                _ <- liftIO $ evaluate $ case dummyHashResult of
                    Right h  -> Txt.length (passwordHashToText h)
                    Left err -> Txt.length (toText err)
                Servant.throwError (apiErrorToServerError invalidCredentialsError)
            Just userRec ->
                if verifyPassword req.password userRec.passwordHash
                    then pure userRec
                    else Servant.throwError (apiErrorToServerError invalidCredentialsError)

    let mOldSessionHash :: Maybe SessionTokenHash
        mOldSessionHash = extractPreviousSessionHash authCfg.cookieName mCookieHdr

        clientMeta :: SessionClientMeta
        clientMeta = buildSessionClientMeta mUserAgentHdr mClientIp

    (rawToken, storedSession) <- runStorage storageRunner $ \ handle ->
        rotateLoginSessionWithMeta
            handle
            storedUser.profile.id
            authCfg.sessionTtl
            authCfg.maxSessionsPerUser
            mOldSessionHash
            clientMeta

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure
        $ Servant.addHeader cookieHeader
        $ Servant.addHeader (toText storedUser.profile.id)
        AuthSessionResponse
            { user             = storedUser.profile
            , csrfToken        = storedSession.csrfToken
            , sessionExpiresAt = Just storedSession.expiresAt
            }

-- | @POST /api/auth/logout@ — 現在セッションを破棄し Cookie を消去する。
handleLogout ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleLogout authCfg storageRunner csrfSession isSec = do
    () <- runStorage storageRunner (`logoutSession` csrfSession.authenticated.session.tokenHash)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

-- | @GET /api/me@ (過渡期エイリアス @GET /api/auth/me@) — 現在の認証済みユーザー情報および CSRF トークンを返す。
handleMe ::
       SessionAuthContext
    -> Handler AuthSessionResponse
handleMe sessionCtx =
    pure AuthSessionResponse
        { user             = sessionCtx.authenticated.user
        , csrfToken        = sessionCtx.authenticated.session.csrfToken
        , sessionExpiresAt = Just sessionCtx.authenticated.session.expiresAt
        }
