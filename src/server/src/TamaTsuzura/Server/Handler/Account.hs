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
    , handleGetDocumentStorageUsage
    , handleUpdateTrashRetention
    , handleUpdateTrashRetentionLegacy
    ) where

import           Control.Monad.IO.Class                      (liftIO)
import           Data.Maybe                                  (fromMaybe)
import           Data.Text                                   (Text)
import qualified Data.Vault.Lazy                             as Vault
import           Servant                                     (Handler, Header, Headers, IsSecure(..), NoContent(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawChangePasswordRequest
    , RawDeleteAccountRequest
    , RawUpdateProfileRequest
    , validateRawChangePasswordRequest
    , validateRawDeleteAccountRequest
    , validateRawUpdateProfileRequest
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , DeleteAccountRequest(..)
    , DocumentStorageUsageListResponse
    , RevokeSessionsResponse(..)
    , StorageUsageResponse
    , TrashRetentionResponse
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest
    , UserId
    , UserProfile(..)
    , ValidatedChangePasswordRequest(..)
    , validateUpdateTrashRetentionRequest
    )
import           TamaTsuzura.Common.Quantity                 (clampNonNegativeInt)
import           TamaTsuzura.Common.Text                     (ToText(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentStorageUsageQuery(..)
    , RawUserAgentHeader
    , SessionAuthContext(..)
    , SessionIdParam(..)
    , apiErrorToServerError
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
    , validateRawOrThrow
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

-- | @PUT /api/me/profile@ (過渡期エイリアス @PUT /api/auth/profile@) — 表示名を更新する。
handleUpdateProfile ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawUpdateProfileRequest
    -> Handler UserProfile
handleUpdateProfile storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawUpdateProfileRequest rawReq
    runStorage storageRunner (\ handle -> updateUserDisplayName handle csrfSession.authenticated.user.id req.displayName)

-- | @PUT /api/me/password@ (過渡期エイリアス @PUT /api/auth/password@) — 現在パスワード検証後にパスワード変更および全セッション再発行を行う。
handleChangePassword ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Vault.Vault
    -> Maybe RawUserAgentHeader
    -> RawChangePasswordRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleChangePassword authCfg storageRunner csrfSession isSec reqVault mUserAgentHdr rawReq = do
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

    validatedReq <- validateRawOrThrow validateRawChangePasswordRequest rawReq

    withAuthRateLimit storageRunner pwChangePlan $ do
        mStoredUser <- runStorage storageRunner (`getUserById` uid)
        case mStoredUser of
            Nothing ->
                Servant.throwError (apiErrorToServerError invalidCredentialsError)
            Just userRec ->
                if verifyPassword validatedReq.currentPassword userRec.passwordHash
                    then pure ()
                    else
                        Servant.throwError $ apiErrorToServerError $
                            mkApiError ErrUnauthorized "Current password is incorrect" (Just "current_password")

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

-- | @DELETE /api/auth/sessions/{session_id}@ — 指定セッション ID を個別失効する。
handleRevokeSessionById ::
       StorageRunner
    -> SessionIdParam
    -> CsrfVerifiedSession
    -> Handler NoContent
handleRevokeSessionById storageRunner (SessionIdParam targetSid) csrfSession = do
    () <- runStorage storageRunner $ \ handle ->
        deleteUserSessionById
            handle
            csrfSession.authenticated.user.id
            csrfSession.authenticated.session.tokenHash
            targetSid
    pure NoContent

-- | @POST /api/me/delete@ (過渡期エイリアス @DELETE /api/auth/account@) — 現在パスワード検証後にアカウントと全所有データを削除する。
handleDeleteAccount ::
       AuthSessionConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Vault.Vault
    -> RawDeleteAccountRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleDeleteAccount authCfg storageRunner csrfSession isSec reqVault rawReq = do
    req <- validateRawOrThrow validateRawDeleteAccountRequest rawReq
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
                        Servant.throwError $ apiErrorToServerError $
                            mkApiError ErrUnauthorized "Current password is incorrect" (Just "current_password")

    () <- runStorage storageRunner (`deleteUserById` uid)

    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

-- | @GET /api/me/storage-usage@ (過渡期エイリアス @GET /api/auth/storage-usage@) — ユーザーのストレージ使用量・クォータ上限・ゴミ箱保持設定を取得する。
handleGetStorageUsage ::
       StorageRunner
    -> SessionAuthContext
    -> Handler StorageUsageResponse
handleGetStorageUsage storageRunner authCtx =
    runStorage storageRunner (`Storage.getUserStorageUsageSummary` authCtx.authenticated.user.id)

-- | @GET /api/me/storage-usage/documents@ — ユーザーの文書別ストレージ使用量 (過去リビジョン含む) を容量降順で取得する。
handleGetDocumentStorageUsage ::
       StorageRunner
    -> SessionAuthContext
    -> DocumentStorageUsageQuery
    -> Handler DocumentStorageUsageListResponse
handleGetDocumentStorageUsage storageRunner authCtx query =
    runStorage storageRunner $ \ handle ->
        Storage.listDocumentStorageUsage
            handle
            authCtx.authenticated.user.id
            query.status
            query.limit
            query.offset

-- | @PUT /api/me/trash-retention@ — ゴミ箱自動保持日数を更新し、更新後の設定値と即時削除件数を返す (M80 RF-API-05)。
handleUpdateTrashRetention ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateTrashRetentionRequest
    -> Handler TrashRetentionResponse
handleUpdateTrashRetention storageRunner csrfSession req = do
    validRetention <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateTrashRetentionRequest req)
    runStorage storageRunner $ \ handle ->
        Storage.updateUserTrashRetentionResult
            handle
            csrfSession.authenticated.user.id
            validRetention

-- | @PUT /api/auth/trash-retention@ (過渡期エイリアス) — ゴミ箱自動保持日数を更新し、旧互換 'StorageUsageResponse' を返す。
handleUpdateTrashRetentionLegacy ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateTrashRetentionRequest
    -> Handler StorageUsageResponse
handleUpdateTrashRetentionLegacy storageRunner csrfSession req = do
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
