{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Share
    ( -- * 文書共有設定管理ハンドラ
      documentShareHandlers
    , handleGetDocumentShare
    , handleUpsertDocumentShare
    , handleDeleteDocumentShare
    ) where

import           Control.Monad.IO.Class                       (liftIO)
import           Data.Maybe                                   (fromMaybe)
import           Data.Text                                    (Text)
import           Data.Time.Clock                              (getCurrentTime)
import qualified Data.Vault.Lazy                              as Vault
import           Servant                                      (Handler, NoContent(..), Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api                       (validationErrorToApiError)
import           TamaTsuzura.Common.Auth                      (UserId, UserProfile(..))
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse
    , UpsertDocumentShareRequest
    , ValidatedUpsertDocumentShareRequest(..)
    , validateUpsertDocumentShareRequest
    )
import           TamaTsuzura.Common.Text                      (ToText(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentShareApi
    , SessionAuthContext(..)
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Auth.Crypto               (generateShareToken, hashSharePasscode)
import           TamaTsuzura.Server.Config                    (AuthSessionConfig(..))
import           TamaTsuzura.Server.Handler.Common
    ( AuthRateLimitPlan(..)
    , argon2IpBurstSpec
    , argon2UserBurstSpec
    , logStderrText
    , parseIdOrThrow
    , runStorage
    , withAuthRateLimit
    )
import           TamaTsuzura.Server.Logging                   (lookupClientIpFromVault)
import           TamaTsuzura.Server.Middleware.ErrorNormalize (internalServerError)
import           TamaTsuzura.Server.Storage                   (StorageRunner)
import           TamaTsuzura.Server.Storage.Auth              (AuthenticatedSession(..), rateLimitIpBucket)
import           TamaTsuzura.Server.Storage.Share
    ( SharePasscodeUpdate(..)
    , deleteDocumentShare
    , getDocumentShareStatus
    , upsertDocumentShareAt
    )

-- | @/api/documents/:id/share@ の Servant サーバー定義。
documentShareHandlers :: AuthSessionConfig -> StorageRunner -> Text -> Server DocumentShareApi
documentShareHandlers authCfg storageRunner rawId =
    handleGetDocumentShare storageRunner rawId
        :<|> handleUpsertDocumentShare authCfg storageRunner rawId
        :<|> handleDeleteDocumentShare storageRunner rawId

-- | @GET /api/documents/:id/share@ — 文書の共有設定状態を取得する。
handleGetDocumentShare ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Handler DocumentShareStatusResponse
handleGetDocumentShare storageRunner rawId sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> getDocumentShareStatus handle ownerId docId)

-- | @PUT /api/documents/:id/share@ — 文書の公開共有リンクを作成または更新する。
handleUpsertDocumentShare ::
       AuthSessionConfig
    -> StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Vault.Vault
    -> UpsertDocumentShareRequest
    -> Handler DocumentShareStatusResponse
handleUpsertDocumentShare authCfg storageRunner rawId csrfSession reqVault rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    now <- liftIO getCurrentTime
    req <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpsertDocumentShareRequest now rawReq)
    passcodeUpdate <- case req.passcodeUpdate of
        SetPasscode pc -> do
            let mClientIp :: Maybe Text
                mClientIp = lookupClientIpFromVault reqVault

                ipBucket :: Text
                ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

                unameText :: Text
                unameText = toText csrfSession.authenticated.user.username

                shareHashPlan :: AuthRateLimitPlan
                shareHashPlan = AuthRateLimitPlan
                    { backoffLimits   = []
                    , burstLimits     = [argon2UserBurstSpec unameText, argon2IpBurstSpec ipBucket]
                    , ipOnlyKey       = Nothing
                    , releaseKeysOnOk = []
                    }
            withAuthRateLimit storageRunner shareHashPlan $ do
                eHashed <- liftIO (hashSharePasscode authCfg.passwordHashParams pc)
                case eHashed of
                    Right ph -> pure (SetPasscode ph)
                    Left cryptoErr -> do
                        logStderrText ("Share passcode hashing failed: " <> toText cryptoErr)
                        Servant.throwError (apiErrorToServerError internalServerError)
        ClearPasscode -> pure ClearPasscode
        KeepPasscode  -> pure KeepPasscode
    eFreshToken <- liftIO generateShareToken
    freshToken <- case eFreshToken of
        Right tok -> pure tok
        Left cryptoErr -> do
            logStderrText ("Share token generation failed: " <> toText cryptoErr)
            Servant.throwError (apiErrorToServerError internalServerError)
    runStorage storageRunner $ \ handle ->
        upsertDocumentShareAt
            handle
            ownerId
            docId
            freshToken
            req.expiresAt
            passcodeUpdate
            req.rotateToken
            now

-- | @DELETE /api/documents/:id/share@ — 文書の公開共有リンクを無効化する。
handleDeleteDocumentShare ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handleDeleteDocumentShare storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    () <- runStorage storageRunner (\ handle -> deleteDocumentShare handle ownerId docId)
    pure NoContent
