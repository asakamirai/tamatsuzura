{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.App
    ( -- * サーバアプリケーション構築設定・ビルダー
      StorageBackend(..)
    , ServerAppOptions(..)
    , defaultServerAppOptions
    , mkServerApplication
    , mkServerApplicationIO
    , mkCgiApplication
    , configErrorApplication
      -- * ミドルウェア・設定・定数 (re-export)
    , maxRawRequestBodyBytes
    , maxJsonNestingDepth
    , validateJsonNestingDepth
    , catchUncaughtExceptionsMiddleware
    , warpBadRequestResponse
    , warpExceptionResponse
    , normalizeCgiRequest
    , ServerPort
    , mkServerPort
    , serverPortValue
    , defaultServerPort
    , parsePortArgs
    , WarpConfig(..)
    , CgiConfig(..)
    ) where

import           Data.Text                                    (Text)
import qualified Network.HTTP.Types                           as Http
import qualified Network.Wai                                  as Wai
import           Servant                                      (Context(..), Server, (:<|>)(..))
import qualified Servant
import           System.OsPath                                (OsPath)
import           TamaTsuzura.Common.Api                       (SystemVersionInfo, emptySystemVersionInfo)
import           TamaTsuzura.Server.Api
    ( FullServerApi
    , TamaTsuzuraApi
    , TransitionalLegacyApi
    , apiErrorFormatters
    , fullServerApiProxy
    , isApiPathSegments
    , normalizedRequestPathSegments
    )
import           TamaTsuzura.Server.Config
    ( AuthSessionConfig
    , CgiConfig(..)
    , HttpSecurityConfig(..)
    , ServerPort
    , WarpConfig(..)
    , defaultAuthSessionConfig
    , defaultHttpSecurityConfig
    , defaultServerPort
    , mkServerPort
    , parsePortArgs
    , serverPortValue
    )
import           TamaTsuzura.Server.Handler.Auth
    ( authHandlers
    , legacyAuthHandlers
    , meHandlers
    )
import           TamaTsuzura.Server.Handler.Document          (documentsHandlers)
import           TamaTsuzura.Server.Handler.Health            (handleHealth, handleSystemVersion)
import           TamaTsuzura.Server.Handler.Organize
    ( foldersHandlers
    , legacyTagsHandlers
    , tagsHandlers
    )
import           TamaTsuzura.Server.Handler.PublicShare       (publicHandlers)
import           TamaTsuzura.Server.Handler.Share             (legacyDocumentShareHandler)
import           TamaTsuzura.Server.Handler.Template          (templatesHandlers)
import           TamaTsuzura.Server.Handler.Workspace         (workspaceHandlers)
import           TamaTsuzura.Server.Logging                   (structuredAccessLogMiddleware, writeLogLineStderr)
import           TamaTsuzura.Server.Middleware.AuthContext
    ( authContextMiddleware
    , csrfSessionAuthHandlerFromVault
    , normalizeCookieHeadersMiddleware
    , sessionAuthHandlerFromVault
    )
import           TamaTsuzura.Server.Middleware.BodyLimit
    ( limitRequestBodyMiddleware
    , maxAuthRequestBodyBytes
    , maxJsonNestingDepth
    , maxRawRequestBodyBytes
    , validateJsonNestingDepth
    )
import           TamaTsuzura.Server.Middleware.Cgi            (cgiRequestMiddleware, normalizeCgiRequest)
import           TamaTsuzura.Server.Middleware.ErrorNormalize
    ( catchUncaughtExceptionsMiddleware
    , internalServerError
    , jsonErrorResponse
    , normalizeErrorResponseMiddleware
    , warpBadRequestResponse
    , warpExceptionResponse
    )
import           TamaTsuzura.Server.Middleware.Security
    ( apiSecurityHeadersMiddlewareWith
    , noStoreCacheMiddleware
    , normalizeRequestSecurityMiddlewareWith
    , originCheckMiddlewareWith
    , publicRobotsHeaderMiddleware
    , securityHeadersMiddlewareWith
    )
import           TamaTsuzura.Server.Static                    (mkStaticFilesMiddleware, staticFilesMiddleware)
import           TamaTsuzura.Server.Storage
    ( StorageConfig
    , StoragePool
    , StorageRunner
    , withPooledRequestStorage
    , withRequestStorage
    )

-- | HTTP リクエスト単位の SQLite ストレージ実行方式。
data StorageBackend
    = StoragePerRequest !StorageConfig
      -- ^ 1 リクエストごとに遅延 open/close する完全ステートレス方式 (CGI・軽量テスト向け)
    | StoragePooled !StoragePool
      -- ^ 常駐接続プールから DB 参照時のみ借用する方式 (Warp 常駐サーバ向け)

-- | WAI / Servant アプリケーション構築用の統一オプションレコード (M77 RF-SRV-02)。
data ServerAppOptions = ServerAppOptions
    { appStorage          :: !StorageBackend
      -- ^ ストレージ実行方式 (リクエスト単位 or 接続プール)
    , appAuth             :: !AuthSessionConfig
      -- ^ ユーザー認証・セッション・Cookie・登録ポリシー設定
    , appHttpSecurity     :: !HttpSecurityConfig
      -- ^ リバースプロキシ・公開オリジン・HSTS 設定
    , appVersionInfo      :: !SystemVersionInfo
      -- ^ @GET /api/system/version@ で返却するビルド・デプロイメタ情報
    , appStaticDir        :: !(Maybe OsPath)
      -- ^ 非 API パス向けの静的アセット配信ルート (省略時は API のみ提供)
    , appAccessLogEnabled :: !Bool
      -- ^ 構造化 JSONL アクセスログを stderr へ出力するか (既定 'False')
    , appCgiRemoteAddr    :: !(Maybe Text)
      -- ^ CGI 環境変数 @REMOTE_ADDR@ 由来の直接ピア IP アドレス
    }

-- | 指定した 'StorageConfig' に対する安全側既定の 'ServerAppOptions'。
defaultServerAppOptions :: StorageConfig -> ServerAppOptions
defaultServerAppOptions storageCfg = ServerAppOptions
    { appStorage          = StoragePerRequest storageCfg
    , appAuth             = defaultAuthSessionConfig
    , appHttpSecurity     = defaultHttpSecurityConfig
    , appVersionInfo      = emptySystemVersionInfo
    , appStaticDir        = Nothing
    , appAccessLogEnabled = False
    , appCgiRemoteAddr    = Nothing
    }

-- | 'ServerAppOptions' から完全ステートレスな WAI / Servant アプリケーションを純粋に構築する。
-- 静的アセット配信ディレクトリが指定されている場合はリクエストごとのパス解決を使用する。
mkServerApplication :: ServerAppOptions -> Wai.Application
mkServerApplication opts =
    assembleServerApplication opts (fmap staticFilesMiddleware opts.appStaticDir)

-- | 'ServerAppOptions' から WAI / Servant アプリケーションを構築する。
-- 静的アセット配信ディレクトリが指定されている場合は起動時にルートパス正規化を 1 回キャッシュする。
mkServerApplicationIO :: ServerAppOptions -> IO Wai.Application
mkServerApplicationIO opts = do
    mStaticMw <- traverse mkStaticFilesMiddleware opts.appStaticDir
    pure (assembleServerApplication opts mStaticMw)

-- | CGI 環境 (@SCRIPT_NAME@ による @/api@ マウント差分および @HTTPS@ / @REMOTE_ADDR@ 環境変数の吸収を含む) 向けの
-- WAI アプリケーションを構築する。
mkCgiApplication :: CgiConfig -> Wai.Application
mkCgiApplication cgiCfg =
    let opts :: ServerAppOptions
        opts = ServerAppOptions
            { appStorage          = StoragePerRequest cgiCfg.storage
            , appAuth             = cgiCfg.auth
            , appHttpSecurity     = cgiCfg.httpSecurity
            , appVersionInfo      = cgiCfg.versionInfo
            , appStaticDir        = Nothing
            , appAccessLogEnabled = False
            , appCgiRemoteAddr    = cgiCfg.remoteAddr
            }
    in  cgiRequestMiddleware cgiCfg.scriptName cgiCfg.isHttps (mkServerApplication opts)

-- | CGI 起動時の設定エラー発生時に、クライアントへ内部詳細を漏らさず
-- 構造化 JSON の HTTP 500 レスポンスを返すフォールバックアプリケーション。
configErrorApplication :: Wai.Application
configErrorApplication =
    noStoreCacheMiddleware . apiSecurityHeadersMiddlewareWith False $ \ _ respond ->
        respond (jsonErrorResponse Http.status500 internalServerError)

assembleServerApplication :: ServerAppOptions -> Maybe Wai.Middleware -> Wai.Application
assembleServerApplication opts mStaticMw =
    let httpSec :: HttpSecurityConfig
        httpSec = opts.appHttpSecurity

        apiAppCore :: Wai.Application
        apiAppCore = mkApiApplicationCore opts

        accessLogMw :: Wai.Middleware
        accessLogMw =
            if opts.appAccessLogEnabled
                then structuredAccessLogMiddleware writeLogLineStderr
                else id
    in  normalizeRequestSecurityMiddlewareWith httpSec.trustProxyHeaders httpSec.trustedProxies opts.appCgiRemoteAddr
            . accessLogMw
            $ case mStaticMw of
                Nothing -> apiAppCore
                Just staticMw ->
                    let staticApp :: Wai.Application
                        staticApp = securityHeadersMiddlewareWith httpSec.hstsIncludeSubDomains (staticMw apiAppCore)
                    in  \ req respond ->
                            if isApiPathSegments (normalizedRequestPathSegments req)
                                then apiAppCore req respond
                                else staticApp req respond

mkApiApplicationCore :: ServerAppOptions -> Wai.Application
mkApiApplicationCore opts =
    let httpSec :: HttpSecurityConfig
        httpSec = opts.appHttpSecurity

        withReqStorage :: forall b. (StorageRunner -> IO b) -> IO b
        withReqStorage = case opts.appStorage of
            StoragePerRequest cfg -> withRequestStorage cfg
            StoragePooled pool    -> withPooledRequestStorage pool
    in  apiSecurityHeadersMiddlewareWith httpSec.hstsIncludeSubDomains
            . noStoreCacheMiddleware
            . publicRobotsHeaderMiddleware
            . catchUncaughtExceptionsMiddleware
            . limitRequestBodyMiddleware maxRawRequestBodyBytes maxAuthRequestBodyBytes maxJsonNestingDepth
            . normalizeErrorResponseMiddleware
            . normalizeCookieHeadersMiddleware
            . originCheckMiddlewareWith httpSec.trustProxyHeaders httpSec.trustedProxies httpSec.publicOrigin opts.appCgiRemoteAddr
            $ \ req respond ->
                withReqStorage $ \ storageRunner ->
                    let servantApp :: Wai.Application
                        servantApp = Servant.serveWithContext
                            fullServerApiProxy
                            ( apiErrorFormatters
                                :. sessionAuthHandlerFromVault
                                :. csrfSessionAuthHandlerFromVault
                                :. EmptyContext
                            )
                            (fullServerHandlers opts.appVersionInfo opts.appAuth storageRunner)
                    in  authContextMiddleware opts.appAuth storageRunner servantApp req respond

fullServerHandlers :: SystemVersionInfo -> AuthSessionConfig -> StorageRunner -> Server FullServerApi
fullServerHandlers versionInfo authCfg storageRunner =
    serverHandlers versionInfo authCfg storageRunner
        :<|> legacyServerHandlers authCfg storageRunner

serverHandlers :: SystemVersionInfo -> AuthSessionConfig -> StorageRunner -> Server TamaTsuzuraApi
serverHandlers versionInfo authCfg storageRunner =
    handleHealth authCfg storageRunner
        :<|> handleSystemVersion versionInfo
        :<|> workspaceHandlers storageRunner
        :<|> authHandlers authCfg storageRunner
        :<|> meHandlers authCfg storageRunner
        :<|> documentsHandlers authCfg storageRunner
        :<|> tagsHandlers storageRunner
        :<|> foldersHandlers storageRunner
        :<|> templatesHandlers storageRunner
        :<|> publicHandlers authCfg storageRunner

legacyServerHandlers :: AuthSessionConfig -> StorageRunner -> Server TransitionalLegacyApi
legacyServerHandlers authCfg storageRunner =
    legacyAuthHandlers authCfg storageRunner
        :<|> legacyDocumentShareHandler authCfg storageRunner
        :<|> legacyTagsHandlers storageRunner
