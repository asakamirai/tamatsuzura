{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Account
    ( -- * プロフィール・パスワード・セッション・アカウント・容量管理ハンドラ
      handleUpdateProfile
    , handleChangePassword
    , handleListActiveSessions
    , handleRevokeOtherSessions
    , handleRevokeAllSessions
    , handleRevokeSessionById
    , handleDeleteAccount
    , handleGetStorageUsage
    , handleUpdateTrashRetention
    ) where

import           Control.Monad.IO.Class                      (liftIO)
import           Data.Maybe                                  (fromMaybe)
import           Data.Text                                   (Text)
import qualified Data.Vault.Lazy                             as Vault
import           Servant                                     (Handler, Header, Headers, IsSecure(..), NoContent(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest
    , DeleteAccountRequest(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest
    , UserId
    , UserProfile(..)
    , ValidatedChangePasswordRequest(..)
    , validateChangePasswordRequest
    , validateUpdateTrashRetentionRequest
    )
import           TamaTsuzura.Common.Quantity                 (clampNonNegativeInt)
import           TamaTsuzura.Common.Text                     (ToText(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , RawUserAgentHeader
    , SessionAuthContext(..)
    , apiErrorToServerError
    , parseSessionIdParam
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( buildClearSessionCookieHeaderWithPath
    , buildSessionCookieHeaderWithPath
    )
import           TamaTsuzura.Server.Auth.Crypto              (hashPassword, verifyPassword)
import           TamaTsuzura.Server.Config                   (AuthSessionConfig(..))
import           TamaTsuzura.Server.Handler.Common
    ( AuthRateLimitPlan(..)
    , argon2IpBurstSpec
    , argon2UserBurstSpec
    , buildSessionClientMeta
    , invalidCredentialsError
    , logStderrText
    , pwChangeUserFailureThreshold
    , runStorage
    , withAuthRateLimit
    )
import           TamaTsuzura.Server.Logging                  (lookupClientIpFromVault)
import           TamaTsuzura.Server.Middleware.ErrorNormalize (internalServerError)
import           TamaTsuzura.Server.Storage                  (StorageRunner)
import qualified TamaTsuzura.Server.Storage                  as Storage
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , BackoffLimitKey(..)
    , SessionClientMeta
    , StoredSession(..)
    , StoredUser(..)
    , changeUserPasswordAndRotateSessionWithMeta
    , deleteOtherUserSessions
    , deleteUserById
    , deleteUserSessionById
    , deleteUserSessions
    , getUserById
    , listUserActiveSessions
    , rateLimitIpBucket
    , updateUserDisplayName
    )

-- | @PUT /api/auth/profile@ — 表示名を更新する。
handleUpdateProfile ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateProfileRequest
    -> Handler UserProfile
handleUpdateProfile storageRunner csrfSession req =
    runStorage storageRunner (\ handle -> updateUserDisplayName handle csrfSession.authenticated.user.id req.displayName)

-- | @PUT /api/auth/password@ — 現在パスワード検証後にパスワード変更および全セッション再発行を行う。
handleChangePassword ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Vault.Vault
    -> Maybe RawUserAgentHeader
    -> ChangePasswordRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleChangePassword authCfg storageRunner csrfSession isSec reqVault mUserAgentHdr req = do
    let uid :: UserId
        uid = csrfSession.authenticated.user.id

        mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault reqVault

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText csrfSession.authenticated.user.username

        pwRateKey :: BackoffLimitKey
        pwRateKey = PwChangeUserIp unameText ipBucket

        pwUserKey :: BackoffLimitKey
        pwUserKey = PwChangeUserOnly unameText

        pwChangePlan :: AuthRateLimitPlan
        pwChangePlan = AuthRateLimitPlan
            { backoffLimits   = [(pwRateKey, 5), (pwUserKey, pwChangeUserFailureThreshold)]
            , burstLimits     = [argon2UserBurstSpec unameText, argon2IpBurstSpec ipBucket]
            , ipOnlyKey       = Nothing
            , releaseKeysOnOk = [pwRateKey, pwUserKey]
            }

    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateChangePasswordRequest req)

    withAuthRateLimit storageRunner pwChangePlan $ do
        mStoredUser <- runStorage storageRunner (`getUserById` uid)
        case mStoredUser of
            Nothing ->
                Servant.throwError (apiErrorToServerError invalidCredentialsError)
            Just userRec ->
                if verifyPassword validatedReq.currentPassword userRec.passwordHash
                    then pure ()
                    else
                        Servant.throwError $ apiErrorToServerError ApiError
                            { code    = ErrUnauthorized
                            , message = "Current password is incorrect"
                            , field   = Just "current_password"
                            }

    eNewHash <- liftIO (hashPassword authCfg.passwordHashParams validatedReq.newPassword)
    newHash <- case eNewHash of
        Right h -> pure h
        Left cryptoErr -> do
            logStderrText ("Password hashing failed: " <> toText cryptoErr)
            Servant.throwError (apiErrorToServerError internalServerError)

    let clientMeta :: SessionClientMeta
        clientMeta = buildSessionClientMeta mUserAgentHdr mClientIp

    (freshProfile, rawToken, newSession) <- runStorage storageRunner $ \ handle ->
        changeUserPasswordAndRotateSessionWithMeta handle uid newHash authCfg.sessionTtl clientMeta

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user             = freshProfile
        , csrfToken        = newSession.csrfToken
        , sessionExpiresAt = Just newSession.expiresAt
        }

-- | @GET /api/auth/sessions@ — ログイン中ユーザーのアクティブセッション一覧を返す。
handleListActiveSessions ::
       StorageRunner
    -> SessionAuthContext
    -> Handler ActiveSessionListResponse
handleListActiveSessions storageRunner authCtx = do
    activeSessions <- runStorage storageRunner $ \ handle ->
        listUserActiveSessions handle authCtx.authenticated.user.id authCtx.authenticated.session.tokenHash
    pure ActiveSessionListResponse
        { sessions = activeSessions
        }

-- | @POST /api/auth/sessions/revoke-others@ — 現在セッション以外の全セッションを失効する。
handleRevokeOtherSessions ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Handler RevokeSessionsResponse
handleRevokeOtherSessions storageRunner csrfSession = do
    count <- runStorage storageRunner $ \ handle ->
        deleteOtherUserSessions handle csrfSession.authenticated.user.id csrfSession.authenticated.session.tokenHash
    pure RevokeSessionsResponse
        { revokedCount = clampNonNegativeInt count
        }

-- | @POST /api/auth/sessions/revoke-all@ — 全セッションを失効し Cookie を消去する。
handleRevokeAllSessions ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] RevokeSessionsResponse)
handleRevokeAllSessions authCfg storageRunner csrfSession isSec = do
    count <- runStorage storageRunner (`deleteUserSessions` csrfSession.authenticated.user.id)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure $ Servant.addHeader clearHeader RevokeSessionsResponse
        { revokedCount = clampNonNegativeInt count
        }

-- | @DELETE /api/auth/sessions/:sessionId@ — 指定セッション ID を個別失効する。
handleRevokeSessionById ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handleRevokeSessionById storageRunner rawSessionId csrfSession = do
    targetSid <- either (Servant.throwError . apiErrorToServerError) pure (parseSessionIdParam rawSessionId)
    () <- runStorage storageRunner $ \ handle ->
        deleteUserSessionById
            handle
            csrfSession.authenticated.user.id
            csrfSession.authenticated.session.tokenHash
            targetSid
    pure NoContent

-- | @POST /api/auth/account/delete@ — 現在パスワード検証後にアカウントと全所有データを削除する。
handleDeleteAccount ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Vault.Vault
    -> DeleteAccountRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleDeleteAccount authCfg storageRunner csrfSession isSec reqVault req = do
    let uid :: UserId
        uid = csrfSession.authenticated.user.id

        mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault reqVault

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText csrfSession.authenticated.user.username

        delRateKey :: BackoffLimitKey
        delRateKey = DeleteAccountUserIp unameText ipBucket

        delUserKey :: BackoffLimitKey
        delUserKey = DeleteAccountUserOnly unameText

        delAccountPlan :: AuthRateLimitPlan
        delAccountPlan = AuthRateLimitPlan
            { backoffLimits   = [(delRateKey, 5), (delUserKey, pwChangeUserFailureThreshold)]
            , burstLimits     = [argon2UserBurstSpec unameText, argon2IpBurstSpec ipBucket]
            , ipOnlyKey       = Nothing
            , releaseKeysOnOk = [delRateKey, delUserKey]
            }

    withAuthRateLimit storageRunner delAccountPlan $ do
        mStoredUser <- runStorage storageRunner (`getUserById` uid)
        case mStoredUser of
            Nothing ->
                Servant.throwError (apiErrorToServerError invalidCredentialsError)
            Just userRec ->
                if verifyPassword req.currentPassword userRec.passwordHash
                    then pure ()
                    else
                        Servant.throwError $ apiErrorToServerError ApiError
                            { code    = ErrUnauthorized
                            , message = "Current password is incorrect"
                            , field   = Just "current_password"
                            }

    () <- runStorage storageRunner (`deleteUserById` uid)

    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

-- | @GET /api/auth/storage@ — ユーザーのストレージ使用量・クォータ上限・ゴミ箱保持設定を取得する。
handleGetStorageUsage ::
       StorageRunner
    -> SessionAuthContext
    -> Handler StorageUsageResponse
handleGetStorageUsage storageRunner authCtx =
    runStorage storageRunner (`Storage.getUserStorageUsageSummary` authCtx.authenticated.user.id)

-- | @PUT /api/auth/storage/trash-retention@ — ゴミ箱自動保持日数を更新する。
handleUpdateTrashRetention ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateTrashRetentionRequest
    -> Handler StorageUsageResponse
handleUpdateTrashRetention storageRunner csrfSession req = do
    validRetention <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateTrashRetentionRequest req)
    runStorage storageRunner $ \ handle ->
        Storage.updateUserTrashRetention
            handle
            csrfSession.authenticated.user.id
            validRetention
