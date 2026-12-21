{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Share
    ( -- * 文書共有設定管理ハンドラ
      documentShareHandlers
    , legacyDocumentShareHandler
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
import           TamaTsuzura.Common.Api.Raw
    ( RawUpsertDocumentShareRequest
    , validateRawUpsertDocumentShareRequest
    )
import           TamaTsuzura.Common.Auth                      (UserId, UserProfile(..))
import           TamaTsuzura.Common.Document                  (DocumentId)
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse
    , ValidatedUpsertDocumentShareRequest(..)
    )
import           TamaTsuzura.Common.Text                      (ToText(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentIdParam(..)
    , DocumentShareApi
    , LegacyDocumentShareApi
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
    , runStorage
    , validateRawOrThrow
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
documentShareHandlers :: AuthSessionConfig -> StorageRunner -> DocumentId -> Server DocumentShareApi
documentShareHandlers authCfg storageRunner docId =
    handleGetDocumentShare storageRunner docId
        :<|> handleUpsertDocumentShare authCfg storageRunner docId
        :<|> handleDeleteDocumentShare storageRunner docId

-- | @POST /api/documents/:id/share@ (過渡期エイリアス) の Servant サーバー定義 (M80 RF-API-05)。
legacyDocumentShareHandler :: AuthSessionConfig -> StorageRunner -> DocumentIdParam -> Server LegacyDocumentShareApi
legacyDocumentShareHandler authCfg storageRunner (DocumentIdParam docId) =
    handleUpsertDocumentShare authCfg storageRunner docId

-- | @GET /api/documents/:id/share@ — 文書の共有設定状態を取得する。
handleGetDocumentShare ::
       StorageRunner
    -> DocumentId
    -> SessionAuthContext
    -> Handler DocumentShareStatusResponse
handleGetDocumentShare storageRunner docId sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    runStorage storageRunner (\ handle -> getDocumentShareStatus handle ownerId docId)

-- | @PUT /api/documents/:id/share@ (過渡期エイリアス @POST@) — 文書の公開共有リンクを作成または更新する。
handleUpsertDocumentShare ::
       AuthSessionConfig
    -> StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> Vault.Vault
    -> RawUpsertDocumentShareRequest
    -> Handler DocumentShareStatusResponse
handleUpsertDocumentShare authCfg storageRunner docId csrfSession reqVault rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    now <- liftIO getCurrentTime
    req <- validateRawOrThrow (validateRawUpsertDocumentShareRequest now) rawReq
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
    -> DocumentId
    -> CsrfVerifiedSession
    -> Handler NoContent
handleDeleteDocumentShare storageRunner docId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    () <- runStorage storageRunner (\ handle -> deleteDocumentShare handle ownerId docId)
    pure NoContent
