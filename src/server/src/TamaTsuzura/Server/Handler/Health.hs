{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Health
    ( -- * ヘルスチェック・バージョン情報ハンドラ
      handleHealth
    , handleSystemVersion
    ) where

import           Servant                           (Handler)
import           TamaTsuzura.Common.Api
    ( HealthStatus(..)
    , SystemVersionInfo
    , healthOk
    )
import           TamaTsuzura.Server.Api            (SessionAuthContext)
import           TamaTsuzura.Server.Auth.Cookie    (RegistrationPolicy(..))
import           TamaTsuzura.Server.Config         (AuthSessionConfig(..))
import           TamaTsuzura.Server.Handler.Common (runStorage)
import           TamaTsuzura.Server.Storage        (StorageRunner, checkStorageHealth)

-- | @GET /api/health@ — SQLite ストレージ疎通確認および新規ユーザー登録可否フラグを返却する。
handleHealth :: AuthSessionConfig -> StorageRunner -> Handler HealthStatus
handleHealth authCfg storageRunner = do
    runStorage storageRunner checkStorageHealth
    pure HealthStatus
        { status              = healthOk.status
        , registrationEnabled = authCfg.registrationPolicy == RegistrationOpen
        }

-- | @GET /api/system/version@ — 認証済みクライアントへビルド・デプロイメタ情報を返却する。
handleSystemVersion :: SystemVersionInfo -> SessionAuthContext -> Handler SystemVersionInfo
handleSystemVersion versionInfo _authCtx = pure versionInfo
