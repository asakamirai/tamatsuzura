{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.PublicShare
    ( -- * 未認証公開共有閲覧ハンドラ
      publicHandlers
    , handleGetPublicSharedDocument
    , handleUnlockPublicSharedDocument
    ) where

import           Control.Exception                 (evaluate)
import           Control.Monad.IO.Class            (liftIO)
import           Data.Maybe                        (fromMaybe)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Vault.Lazy                   as Vault
import           Servant                           (Handler, Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api            (ApiErrorCode(..), mkApiError)
import           TamaTsuzura.Common.Api.Raw
    ( RawUnlockSharedDocumentRequest
    , validateRawUnlockSharedDocumentRequest
    )
import           TamaTsuzura.Common.Share
    ( PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , ShareToken
    , UnlockSharedDocumentRequest(..)
    )
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.Api            (PublicApi, ShareTokenParam(..), apiErrorToServerError)
import           TamaTsuzura.Server.Auth.Crypto
    ( hashSharePasscodeWithSalt
    , hashShareTokenForRateLimit
    , passwordHashToText
    , verifySharePasscode
    )
import           TamaTsuzura.Server.Config         (AuthSessionConfig(..))
import           TamaTsuzura.Server.Handler.Common
    ( AuthRateLimitPlan(..)
    , argon2IpBurstSpec
    , argon2ShareBurstSpec
    , dummyTimingSalt
    , runStorage
    , shareUnlockTokenFailureThreshold
    , validateRawOrThrow
    , withAuthRateLimit
    )
import           TamaTsuzura.Server.Logging        (lookupClientIpFromVault)
import           TamaTsuzura.Server.Storage        (StorageError(..), StorageRunner, storageErrorToApiError)
import           TamaTsuzura.Server.Storage.Auth   (BackoffLimitKey(..), rateLimitIpBucket)
import           TamaTsuzura.Server.Storage.Share  (PublicShareLookup(..), lookupPublicShareByToken)

-- | @/api/public/shared/:token@ の Servant サーバー定義。
publicHandlers :: AuthSessionConfig -> StorageRunner -> Server PublicApi
publicHandlers authCfg storageRunner (ShareTokenParam token) =
    handleGetPublicSharedDocument storageRunner token
        :<|> handleUnlockPublicSharedDocument authCfg storageRunner token

-- | @GET /api/public/shared/:token@ — 公開共有文書を取得する (パスコード保護時はロック応答)。
handleGetPublicSharedDocument ::
       StorageRunner
    -> ShareToken
    -> Handler PublicSharedDocumentResponse
handleGetPublicSharedDocument storageRunner token = do
    mLookup <- runStorage storageRunner (`lookupPublicShareByToken` token)
    case mLookup of
        Nothing ->
            Servant.throwError (apiErrorToServerError (storageErrorToApiError SharedDocumentNotFound))
        Just lookupRec -> case lookupRec.passcodeHash of
            Just _  -> pure (ShareLocked lookupRec.document.expiresAt)
            Nothing -> pure (ShareUnlocked lookupRec.document)

-- | @POST /api/public/shared/:token/unlock@ — パスコード検証後に公開共有文書を返却する。
handleUnlockPublicSharedDocument ::
       AuthSessionConfig
    -> StorageRunner
    -> ShareToken
    -> Vault.Vault
    -> RawUnlockSharedDocumentRequest
    -> Handler PublicSharedDocumentResponse
handleUnlockPublicSharedDocument authCfg storageRunner token reqVault rawReq = do
    req <- validateRawOrThrow validateRawUnlockSharedDocumentRequest rawReq
    let mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault reqVault

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        tokHash :: Text
        tokHash = hashShareTokenForRateLimit token

        tokIpKey :: BackoffLimitKey
        tokIpKey = ShareUnlockTokenIp tokHash ipBucket

        ipOnlyKey :: BackoffLimitKey
        ipOnlyKey = ShareUnlockIpOnly ipBucket

        tokOnlyKey :: BackoffLimitKey
        tokOnlyKey = ShareUnlockTokenOnly tokHash

        unlockPlan :: AuthRateLimitPlan
        unlockPlan = AuthRateLimitPlan
            { backoffLimits   = [(tokIpKey, 5), (ipOnlyKey, 20), (tokOnlyKey, shareUnlockTokenFailureThreshold)]
            , burstLimits     = [argon2ShareBurstSpec tokHash, argon2IpBurstSpec ipBucket]
            , ipOnlyKey       = Just ipOnlyKey
            , releaseKeysOnOk = [tokIpKey, tokOnlyKey]
            }

    withAuthRateLimit storageRunner unlockPlan $ do
        mLookup <- runStorage storageRunner (`lookupPublicShareByToken` token)
        case mLookup of
            Just lookupRec | Just storedHash <- lookupRec.passcodeHash ->
                if verifySharePasscode req.passcode storedHash
                    then pure (ShareUnlocked lookupRec.document)
                    else
                        Servant.throwError $ apiErrorToServerError $
                            mkApiError ErrUnauthorized "Invalid passcode" (Just "passcode")
            _ -> do
                let dummyHashResult = hashSharePasscodeWithSalt authCfg.passwordHashParams dummyTimingSalt req.passcode
                _ <- liftIO $ evaluate $ case dummyHashResult of
                    Right h  -> Txt.length (passwordHashToText h)
                    Left err -> Txt.length (toText err)
                Servant.throwError (apiErrorToServerError (storageErrorToApiError SharedDocumentNotFound))
