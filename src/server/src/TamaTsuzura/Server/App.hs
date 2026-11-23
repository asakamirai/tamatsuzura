{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.App
    ( -- * WAI アプリケーション構築
      maxRawRequestBodyBytes
    , mkApplication
    , mkApplicationWithAuth
    , mkWarpApplication
    , mkWarpApplicationWithAuth
    , mkCgiApplication
    , configErrorApplication
    , normalizeCgiRequest
      -- re-export
    , ServerPort
    , mkServerPort
    , serverPortValue
    , defaultServerPort
    , parsePortArgs
    , WarpConfig(..)
    , CgiConfig(..)
    ) where

import           Control.Exception                (Exception, catch, evaluate, throwIO)
import           Control.Monad.IO.Class           (liftIO)
import qualified Data.Aeson                       as Aeson
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.IORef                       (IORef, atomicModifyIORef', newIORef)
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.IO                     as TxtIO
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import           Servant
    ( Context(..)
    , Handler
    , Header
    , Headers
    , IsSecure(..)
    , NoContent(..)
    , Server
    , (:<|>)(..)
    )
import qualified Servant
import qualified System.IO                        as Sys
import           System.OsPath                    (OsPath)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest
    , DocumentListResponse
    , FolderListResponse
    , HealthStatus(..)
    , TagListResponse
    , UpdateDocumentRequest
    , healthOk
    , validateCreateDocumentRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , LoginRequest(..)
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , UpdateProfileRequest(..)
    , UserId
    , UserProfile(..)
    , validateChangePasswordRequest
    , validateRegisterRequest
    )
import           TamaTsuzura.Common.Document      (Document, DocumentId, RevisionNumber)
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Api
    ( AuthApi
    , CsrfVerifiedSession(..)
    , DocumentByIdApi
    , DocumentRevisionByNumberApi
    , DocumentRevisionsApi
    , DocumentsApi
    , RawCookieHeader(..)
    , RawDocumentListQuery(..)
    , RawRevisionListQuery(..)
    , RevisionListQuery(..)
    , SessionAuthContext(..)
    , TamaTsuzuraApi
    , apiErrorFormatters
    , apiErrorToServerError
    , jsonContentType
    , parseCompareRevisionsQuery
    , parseDocumentIdParam
    , parseDocumentListQuery
    , parseRevisionListQuery
    , parseRevisionNumberParam
    , tamaTsuzuraApiProxy
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( AuthConfig(..)
    , CookieName
    , RegistrationPolicy(..)
    , buildClearSessionCookieHeaderWithPath
    , buildSessionCookieHeaderWithPath
    , defaultAuthConfig
    , extractSessionTokenFromCookieValueWith
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionTokenHash
    , hashPassword
    , hashPasswordWithSalt
    , hashSessionToken
    , mkSessionToken
    , verifyPassword
    )
import           TamaTsuzura.Server.Auth.Middleware
    ( csrfSessionAuthHandlerWith
    , maybeExtendSession
    , noStoreCacheMiddleware
    , normalizeCookieHeadersMiddleware
    , normalizeRequestSecurityMiddleware
    , originCheckMiddleware
    , securityHeadersMiddleware
    , securityHeadersMiddlewareWith
    , sessionAuthHandlerWith
    )
import           TamaTsuzura.Server.Config
    ( CgiConfig(..)
    , ServerPort
    , WarpConfig(..)
    , defaultServerPort
    , mkServerPort
    , parsePortArgs
    , serverPortValue
    )
import           TamaTsuzura.Server.Static        (staticFilesMiddleware)
import           TamaTsuzura.Server.Storage
    ( StorageConfig
    , StorageError(..)
    , StorageHandle
    , storageErrorToApiError
    )
import qualified TamaTsuzura.Server.Storage       as Storage
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , StoredSession(..)
    , StoredUser(..)
    , changeUserPasswordAndRotateSession
    , checkRateLimits
    , clearLoginRateLimit
    , deleteUserSessions
    , getUserById
    , getUserByUsername
    , logoutSession
    , recordLoginFailure
    , recordRateLimitFailureWithThreshold
    , registerUserWithSession
    , rotateLoginSession
    , updateUserDisplayName
    )

-- | 生の HTTP リクエストボディに対するハード上限 (16 MiB)。
-- 文書本文の上限 (5 MiB UTF-8) に JSON エスケープやメタデータの余裕を持たせつつ、
-- 過大なリクエストによるメモリ枯渇 (OOM) を JSON パース前に遮断する。
maxRawRequestBodyBytes :: Int
maxRawRequestBodyBytes = 16 * 1024 * 1024

-- | 認証系エンドポイント (@/api/auth/*@) に対するリクエストボディ上限 (16 KiB)。
-- 認証ペイロードに不要な巨大ボディを早期遮断し DoS 攻撃面を縮小する。
maxAuthRequestBodyBytes :: Int
maxAuthRequestBodyBytes = 16 * 1024

data RequestBodyTooLarge = RequestBodyTooLarge
    deriving (Show)

instance Exception RequestBodyTooLarge

-- | 既定の 'defaultAuthConfig' と指定した 'StorageConfig' を用いて
-- CGI と Warp の双方で共有される完全ステートレスな WAI / Servant アプリケーションを構築する。
mkApplication :: StorageConfig -> Wai.Application
mkApplication = mkApplicationWithAuth defaultAuthConfig

-- | 指定した 'AuthConfig' と 'StorageConfig' を用いて
-- CGI と Warp の双方で共有される完全ステートレスな WAI / Servant アプリケーションを構築する。
mkApplicationWithAuth :: AuthConfig -> StorageConfig -> Wai.Application
mkApplicationWithAuth authCfg storageCfg =
    normalizeRequestSecurityMiddleware authCfg.trustProxyHeaders
        . securityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
        . noStoreCacheMiddleware
        . limitRequestBodyMiddleware maxRawRequestBodyBytes maxAuthRequestBodyBytes
        . normalizeErrorResponseMiddleware
        . normalizeCookieHeadersMiddleware
        . originCheckMiddleware authCfg.trustProxyHeaders
        $ Servant.serveWithContext
            tamaTsuzuraApiProxy
            ( apiErrorFormatters
                :. sessionAuthHandlerWith authCfg.cookieName storageCfg
                :. csrfSessionAuthHandlerWith authCfg.cookieName storageCfg
                :. EmptyContext
            )
            (serverHandlers authCfg storageCfg)

-- | 既定の 'defaultAuthConfig' を用いた Warp 開発・スタンドアロン運用向け WAI アプリケーションを構築する。
-- @staticDir@ が指定された場合、@/api/...@ 以外へのリクエストを静的アセット配信へ振り分ける。
mkWarpApplication :: Maybe OsPath -> StorageConfig -> Wai.Application
mkWarpApplication mDir = mkWarpApplicationWithAuth mDir defaultAuthConfig

-- | 指定した 'AuthConfig' を用いた Warp 開発・スタンドアロン運用向け WAI アプリケーションを構築する。
mkWarpApplicationWithAuth :: Maybe OsPath -> AuthConfig -> StorageConfig -> Wai.Application
mkWarpApplicationWithAuth Nothing authCfg storageCfg =
    mkApplicationWithAuth authCfg storageCfg
mkWarpApplicationWithAuth (Just dir) authCfg storageCfg =
    normalizeRequestSecurityMiddleware authCfg.trustProxyHeaders
        . securityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
        $ staticFilesMiddleware dir (mkApplicationWithAuth authCfg storageCfg)

-- | CGI 環境 (@SCRIPT_NAME@ による @/api@ マウント差分および @HTTPS@ 環境変数の吸収を含む) 向けの
-- WAI アプリケーションを構築する。
mkCgiApplication :: CgiConfig -> Wai.Application
mkCgiApplication cgiCfg =
    cgiRequestMiddleware cgiCfg.scriptName cgiCfg.isHttps (mkApplicationWithAuth cgiCfg.auth cgiCfg.storage)

-- | CGI 起動時の設定エラー発生時に、クライアントへ内部詳細を漏らさず
-- 構造化 JSON の HTTP 500 レスポンスを返すフォールバックアプリケーション。
configErrorApplication :: Wai.Application
configErrorApplication =
    noStoreCacheMiddleware . securityHeadersMiddleware $ \ _ respond ->
        respond $ jsonErrorResponse Http.status500 ApiError
            { code    = ErrInternalServer
            , message = "Internal server error"
            , field   = Nothing
            }

-- | Apache の @ScriptAlias /api /path/to/tamatsuzura-cgi@ 等のように
-- @SCRIPT_NAME@ 側が @/api@ を消費し @PATH_INFO@ が @/documents@ となる配置でも
-- Servant ルーティング (@/api/...@) と一致するようリクエストパスを正規化する。
-- 一方で @SCRIPT_NAME=/cgi-bin/tamatsuzura.cgi, PATH_INFO=/api/documents@ のように
-- 既に @/api@ が @PATH_INFO@ に含まれる場合は一切変更しない。
normalizeCgiRequest :: Maybe Text -> Wai.Request -> Wai.Request
normalizeCgiRequest Nothing req = req
normalizeCgiRequest (Just scriptName) req
    | scriptEndsWithApi && not pathStartsWithApi =
        req
            { Wai.pathInfo    = "api" : Wai.pathInfo req
            , Wai.rawPathInfo = prependApiRawPath (Wai.rawPathInfo req)
            }
    | otherwise = req
  where
    trimmedScript :: Text
    trimmedScript = Txt.dropWhileEnd (== '/') scriptName

    scriptEndsWithApi :: Bool
    scriptEndsWithApi = trimmedScript == "/api" || Txt.isSuffixOf "/api" trimmedScript

    pathStartsWithApi :: Bool
    pathStartsWithApi = case Wai.pathInfo req of
        "api" : _ -> True
        _         -> False

    prependApiRawPath :: ByteString -> ByteString
    prependApiRawPath raw
        | BS.null raw             = "/api"
        | BS8.isPrefixOf "/" raw  = "/api" <> raw
        | otherwise               = "/api/" <> raw

cgiRequestMiddleware :: Maybe Text -> Bool -> Wai.Middleware
cgiRequestMiddleware mScriptName cgiHttps app req =
    let normalizedPath :: Wai.Request
        normalizedPath = normalizeCgiRequest mScriptName req

        normalizedReq :: Wai.Request
        normalizedReq = normalizedPath
            { Wai.isSecure = Wai.isSecure normalizedPath || cgiHttps
            }
    in  app normalizedReq

limitRequestBodyMiddleware :: Int -> Int -> Wai.Middleware
limitRequestBodyMiddleware defaultMaxBytes authMaxBytes app req respond =
    let maxBytes :: Int
        maxBytes = case Wai.pathInfo req of
            ("api" : "auth" : _) -> authMaxBytes
            _                    -> defaultMaxBytes
    in  case Wai.requestBodyLength req of
            Wai.KnownLength len
                | len > fromIntegral maxBytes ->
                    respond (payloadTooLargeResponse maxBytes)
            _ -> do
                bytesReadRef <- newIORef (0 :: Int)
                let guardedReq :: Wai.Request
                    guardedReq = Wai.setRequestBodyChunks (readLimitedChunk maxBytes bytesReadRef) req
                app guardedReq respond `catch` handleTooLarge maxBytes
  where
    readLimitedChunk :: Int -> IORef Int -> IO ByteString
    readLimitedChunk maxBytes bytesReadRef = do
        chunk <- Wai.getRequestBodyChunk req
        if BS.null chunk
            then pure chunk
            else do
                exceeded <- atomicModifyIORef' bytesReadRef $ \ acc ->
                    let next :: Int
                        next = acc + BS.length chunk
                    in  (next, next > maxBytes)
                if exceeded
                    then throwIO RequestBodyTooLarge
                    else pure chunk

    handleTooLarge :: Int -> RequestBodyTooLarge -> IO Wai.ResponseReceived
    handleTooLarge maxBytes RequestBodyTooLarge = respond (payloadTooLargeResponse maxBytes)

    payloadTooLargeResponse :: Int -> Wai.Response
    payloadTooLargeResponse maxBytes = jsonErrorResponse Http.status413 ApiError
        { code    = ErrPayloadTooLarge
        , message = "Request body exceeds maximum allowed size (" <> Txt.pack (show maxBytes) <> " bytes)"
        , field   = Nothing
        }

-- | Servant が空ボディやプレーンテキストで返すフレームワーク標準エラー (405 / 415 等) を
-- OpenAPI 仕様に準拠した JSON 'ApiError' レスポンスへ統一するミドルウェア。
normalizeErrorResponseMiddleware :: Wai.Middleware
normalizeErrorResponseMiddleware app req respond =
    app req $ \ res ->
        let status :: Http.Status
            status = Wai.responseStatus res

            headers :: Http.ResponseHeaders
            headers = Wai.responseHeaders res
        in  if Http.statusCode status >= 400 && not (hasJsonContentType headers)
                then respond (buildFallbackErrorResponse status headers)
                else respond res
  where
    hasJsonContentType :: Http.ResponseHeaders -> Bool
    hasJsonContentType headers = case lookup Http.hContentType headers of
        Nothing -> False
        Just ct -> BS8.isPrefixOf "application/json" (BS8.map toLowerAscii ct)

    toLowerAscii :: Char -> Char
    toLowerAscii ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

    buildFallbackErrorResponse :: Http.Status -> Http.ResponseHeaders -> Wai.Response
    buildFallbackErrorResponse status origHeaders =
        let apiErr :: ApiError
            apiErr = statusToFallbackApiError status

            preservedHeaders :: Http.ResponseHeaders
            preservedHeaders = filter (\ (name, _) -> name == "Allow") origHeaders
        in  Wai.responseLBS
                status
                ((Http.hContentType, jsonContentType) : preservedHeaders)
                (Aeson.encode apiErr)

    statusToFallbackApiError :: Http.Status -> ApiError
    statusToFallbackApiError status = case Http.statusCode status of
        401 -> ApiError { code = ErrUnauthorized,     message = "Authentication required",                             field = Nothing }
        403 -> ApiError { code = ErrForbidden,        message = "Forbidden",                                           field = Nothing }
        404 -> ApiError { code = ErrNotFound,         message = "Endpoint not found",                                  field = Nothing }
        405 -> ApiError { code = ErrMethodNotAllowed, message = "Method not allowed",                                  field = Nothing }
        406 -> ApiError { code = ErrValidation,       message = "Not acceptable (only application/json is supported)", field = Nothing }
        413 -> ApiError { code = ErrPayloadTooLarge,  message = "Request payload too large",                           field = Nothing }
        415 -> ApiError { code = ErrValidation,       message = "Unsupported media type (expected application/json)",  field = Nothing }
        code
            | code >= 500 -> ApiError { code = ErrInternalServer, message = "Internal server error", field = Nothing }
            | otherwise   -> ApiError { code = ErrValidation,     message = "Bad request",           field = Nothing }

jsonErrorResponse :: Http.Status -> ApiError -> Wai.Response
jsonErrorResponse status apiErr =
    Wai.responseLBS
        status
        [(Http.hContentType, jsonContentType)]
        (Aeson.encode apiErr)

serverHandlers :: AuthConfig -> StorageConfig -> Server TamaTsuzuraApi
serverHandlers authCfg storageCfg =
    handleHealth authCfg
        :<|> authHandlers authCfg storageCfg
        :<|> documentsHandlers storageCfg
        :<|> handleListTags storageCfg
        :<|> handleListFolders storageCfg

authHandlers :: AuthConfig -> StorageConfig -> Server AuthApi
authHandlers authCfg storageCfg =
    handleRegister authCfg storageCfg
        :<|> handleLogin authCfg storageCfg
        :<|> handleLogout authCfg storageCfg
        :<|> handleMe authCfg storageCfg
        :<|> handleUpdateProfile storageCfg
        :<|> handleChangePassword authCfg storageCfg
        :<|> handleRevokeAllSessions authCfg storageCfg

documentsHandlers :: StorageConfig -> Server DocumentsApi
documentsHandlers storageCfg =
    handleListDocuments storageCfg
        :<|> handleCreateDocument storageCfg
        :<|> documentByIdHandlers storageCfg

documentByIdHandlers :: StorageConfig -> Text -> Server DocumentByIdApi
documentByIdHandlers storageCfg rawId =
    handleGetDocument storageCfg rawId
        :<|> handleUpdateDocument storageCfg rawId
        :<|> handleSoftDeleteDocument storageCfg rawId
        :<|> handleRestoreDocument storageCfg rawId
        :<|> handlePermanentDeleteDocument storageCfg rawId
        :<|> documentRevisionsHandlers storageCfg rawId

documentRevisionsHandlers :: StorageConfig -> Text -> Server DocumentRevisionsApi
documentRevisionsHandlers storageCfg rawId =
    handleListDocumentRevisions storageCfg rawId
        :<|> handleCompareDocumentRevisions storageCfg rawId
        :<|> documentRevisionByNumberHandlers storageCfg rawId

documentRevisionByNumberHandlers :: StorageConfig -> Text -> Text -> Server DocumentRevisionByNumberApi
documentRevisionByNumberHandlers storageCfg rawId rawRev =
    handleGetDocumentRevision storageCfg rawId rawRev
        :<|> handleRestoreDocumentRevision storageCfg rawId rawRev

handleHealth :: AuthConfig -> Handler HealthStatus
handleHealth authCfg = pure HealthStatus
    { status              = healthOk.status
    , registrationEnabled = authCfg.registrationPolicy == RegistrationOpen
    }

handleRegister ::
       AuthConfig
    -> StorageConfig
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Maybe Text
    -> RegisterRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleRegister authCfg storageCfg isSec mCookieHdr mClientIp req = do
    case authCfg.registrationPolicy of
        RegistrationClosed ->
            Servant.throwError $ apiErrorToServerError ApiError
                { code    = ErrForbidden
                , message = "User registration is currently disabled"
                , field   = Nothing
                }
        RegistrationOpen -> pure ()

    let clientIp :: Text
        clientIp = fromMaybe "unknown" mClientIp

        registerIpKey :: Text
        registerIpKey = "register-ip:" <> clientIp
    enforceRateLimits storageCfg [registerIpKey]

    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateRegisterRequest req)

    -- 重複ユーザー名の場合は高コストな Argon2id 計算を省略して即時 409 を返す
    -- (レースコンディション時は createUser の BEGIN IMMEDIATE が原子的重複検査を保証する)
    mExisting <- runStorage storageCfg (`getUserByUsername` validatedReq.username)
    case mExisting of
        Just _ -> do
            _ <- runStorage storageCfg (\ h -> recordRateLimitFailureWithThreshold h 5 registerIpKey)
            Servant.throwError (apiErrorToServerError (storageErrorToApiError (UsernameAlreadyExists validatedReq.username)))
        Nothing -> pure ()

    -- 新規登録試行を記録し、同一 IP からの Argon2id CPU 枯渇や大量アカウント作成を抑止する
    _ <- runStorage storageCfg (\ h -> recordRateLimitFailureWithThreshold h 5 registerIpKey)

    -- Argon2id 計算中は SQLite 接続・トランザクションを一切保持しない
    ePwHash <- liftIO (hashPassword authCfg.passwordHashParams validatedReq.password)
    pwHash <- case ePwHash of
        Right h -> pure h
        Left cryptoErr -> do
            logStderrText ("Password hashing failed: " <> toText cryptoErr)
            Servant.throwError (apiErrorToServerError internalServerError)

    let mOldSessionHash :: Maybe SessionTokenHash
        mOldSessionHash = extractPreviousSessionHash authCfg.cookieName mCookieHdr

    (storedUser, rawToken, storedSession) <- runStorage storageCfg $ \ handle ->
        registerUserWithSession
            handle
            validatedReq.username
            validatedReq.displayName
            pwHash
            authCfg.sessionTtl
            mOldSessionHash

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user      = storedUser.profile
        , csrfToken = storedSession.csrfToken
        }

handleLogin ::
       AuthConfig
    -> StorageConfig
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Maybe Text
    -> LoginRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleLogin authCfg storageCfg isSec mCookieHdr mClientIp req = do
    let clientIp :: Text
        clientIp = fromMaybe "unknown" mClientIp

        userIpKey :: Text
        userIpKey = "login:" <> toText req.username <> ":" <> clientIp

        ipOnlyKey :: Text
        ipOnlyKey = "login-ip:" <> clientIp
    enforceRateLimits storageCfg [userIpKey, ipOnlyKey]

    mStoredUser <- runStorage storageCfg (`getUserByUsername` req.username)
    storedUser <- case mStoredUser of
        Nothing -> do
            -- 未登録ユーザーでも同一パラメータの Argon2id 計算を実行して応答時間の差によるユーザー列挙を抑制する
            _ <- liftIO (evaluate (hashPasswordWithSalt authCfg.passwordHashParams dummyTimingSalt req.password))
            _ <- runStorage storageCfg (`recordLoginFailure` userIpKey)
            _ <- runStorage storageCfg (\ h -> recordRateLimitFailureWithThreshold h 20 ipOnlyKey)
            Servant.throwError (apiErrorToServerError invalidCredentialsError)
        Just userRec ->
            if verifyPassword req.password userRec.passwordHash
                then pure userRec
                else do
                    _ <- runStorage storageCfg (`recordLoginFailure` userIpKey)
                    _ <- runStorage storageCfg (\ h -> recordRateLimitFailureWithThreshold h 20 ipOnlyKey)
                    Servant.throwError (apiErrorToServerError invalidCredentialsError)

    () <- runStorage storageCfg (`clearLoginRateLimit` userIpKey)

    let mOldSessionHash :: Maybe SessionTokenHash
        mOldSessionHash = extractPreviousSessionHash authCfg.cookieName mCookieHdr

    (rawToken, storedSession) <- runStorage storageCfg $ \ handle ->
        rotateLoginSession handle storedUser.profile.id authCfg.sessionTtl mOldSessionHash

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user      = storedUser.profile
        , csrfToken = storedSession.csrfToken
        }

handleLogout ::
       AuthConfig
    -> StorageConfig
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleLogout authCfg storageCfg csrfSession isSec = do
    () <- runStorage storageCfg (`logoutSession` csrfSession.authenticated.session.tokenHash)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

handleMe ::
       AuthConfig
    -> StorageConfig
    -> SessionAuthContext
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleMe authCfg storageCfg sessionCtx isSec mCookieHdr = do
    (authSess, wasExtended) <-
        liftIO (maybeExtendSession authCfg.sessionTtl storageCfg sessionCtx.authenticated)
    let body :: AuthSessionResponse
        body = AuthSessionResponse
            { user      = authSess.user
            , csrfToken = authSess.session.csrfToken
            }

        mRefreshedCookie :: Maybe Text
        mRefreshedCookie
            | not wasExtended = Nothing
            | otherwise = do
                cookieHdr <- mCookieHdr
                rawText   <- extractSessionTokenFromCookieValueWith authCfg.cookieName cookieHdr.unWrap
                rawToken  <- either (const Nothing) Just (mkSessionToken rawText)
                Just (buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken)
    pure $ case mRefreshedCookie of
        Just hdr -> Servant.addHeader hdr body
        Nothing  -> Servant.noHeader body

handleUpdateProfile ::
       StorageConfig
    -> CsrfVerifiedSession
    -> UpdateProfileRequest
    -> Handler UserProfile
handleUpdateProfile storageCfg csrfSession req =
    runStorage storageCfg (\ handle -> updateUserDisplayName handle csrfSession.authenticated.user.id req.displayName)

handleChangePassword ::
       AuthConfig
    -> StorageConfig
    -> CsrfVerifiedSession
    -> IsSecure
    -> Maybe Text
    -> ChangePasswordRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleChangePassword authCfg storageCfg csrfSession isSec mClientIp req = do
    let uid :: UserId
        uid = csrfSession.authenticated.user.id

        clientIp :: Text
        clientIp = fromMaybe "unknown" mClientIp

        pwRateKey :: Text
        pwRateKey = "pwchange:" <> toText csrfSession.authenticated.user.username <> ":" <> clientIp
    enforceRateLimits storageCfg [pwRateKey]

    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateChangePasswordRequest req)

    mStoredUser <- runStorage storageCfg (`getUserById` uid)
    case mStoredUser of
        Nothing ->
            Servant.throwError (apiErrorToServerError invalidCredentialsError)
        Just userRec ->
            if verifyPassword validatedReq.currentPassword userRec.passwordHash
                then pure ()
                else do
                    _ <- runStorage storageCfg (`recordLoginFailure` pwRateKey)
                    Servant.throwError $ apiErrorToServerError ApiError
                        { code    = ErrUnauthorized
                        , message = "Current password is incorrect"
                        , field   = Just "current_password"
                        }

    () <- runStorage storageCfg (`clearLoginRateLimit` pwRateKey)

    -- Argon2id ハッシュ計算は SQLite トランザクション外で実行する
    eNewHash <- liftIO (hashPassword authCfg.passwordHashParams validatedReq.newPassword)
    newHash <- case eNewHash of
        Right h -> pure h
        Left cryptoErr -> do
            logStderrText ("Password hashing failed: " <> toText cryptoErr)
            Servant.throwError (apiErrorToServerError internalServerError)

    (freshProfile, rawToken, newSession) <- runStorage storageCfg $ \ handle ->
        changeUserPasswordAndRotateSession handle uid newHash authCfg.sessionTtl

    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user      = freshProfile
        , csrfToken = newSession.csrfToken
        }

enforceRateLimits :: StorageConfig -> [Text] -> Handler ()
enforceRateLimits storageCfg keys = do
    mRetryAfter <- runStorage storageCfg (`checkRateLimits` keys)
    case mRetryAfter of
        Just retrySec ->
            let baseErr :: Servant.ServerError
                baseErr = apiErrorToServerError ApiError
                    { code    = ErrRateLimited
                    , message = "Too many attempts. Please retry later."
                    , field   = Nothing
                    }
            in  Servant.throwError baseErr
                    { Servant.errHeaders =
                        ("Retry-After", BS8.pack (show retrySec)) : Servant.errHeaders baseErr
                    }
        Nothing -> pure ()

handleRevokeAllSessions ::
       AuthConfig
    -> StorageConfig
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] RevokeSessionsResponse)
handleRevokeAllSessions authCfg storageCfg csrfSession isSec = do
    count <- runStorage storageCfg (`deleteUserSessions` csrfSession.authenticated.user.id)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure $ Servant.addHeader clearHeader RevokeSessionsResponse
        { revokedCount = count
        }

handleListDocuments ::
       StorageConfig
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler DocumentListResponse
handleListDocuments storageCfg sessionCtx mStatus mTag mFolder mIncludeSub mSearch mSort mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawDocumentListQuery
        rawQuery = RawDocumentListQuery
            { rawStatus            = mStatus
            , rawTag               = mTag
            , rawFolder            = mFolder
            , rawIncludeSubfolders = mIncludeSub
            , rawSearch            = mSearch
            , rawSort              = mSort
            , rawLimit             = mLimit
            , rawOffset            = mOffset
            }
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseDocumentListQuery rawQuery)
    runStorage storageCfg (\ handle -> Storage.listDocuments handle ownerId query)

handleCreateDocument ::
       StorageConfig
    -> CsrfVerifiedSession
    -> Maybe Text
    -> CreateDocumentRequest
    -> Handler Document
handleCreateDocument storageCfg csrfSession mRawIdempotencyKey req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    mIdempotencyKey <-
        either
            (Servant.throwError . apiErrorToServerError)
            pure
            (parseIdempotencyKeyHeader mRawIdempotencyKey)
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateCreateDocumentRequest req)
    runStorage storageCfg (\ handle -> Storage.createDocumentWithIdempotency handle ownerId mIdempotencyKey validatedReq)
  where
    parseIdempotencyKeyHeader :: Maybe Text -> Either ApiError (Maybe Text)
    parseIdempotencyKeyHeader Nothing = Right Nothing
    parseIdempotencyKeyHeader (Just rawKey) =
        let trimmed :: Text
            trimmed = Txt.strip rawKey
        in  if Txt.null trimmed
                then Right Nothing
                else if Txt.length trimmed <= 64 && Txt.all isKeyChar trimmed
                    then Right (Just trimmed)
                    else Left ApiError
                        { code    = ErrValidation
                        , message = "Idempotency-Key must be 1 to 64 ASCII alphanumeric, hyphen, or underscore characters"
                        , field   = Just "Idempotency-Key"
                        }

    isKeyChar :: Char -> Bool
    isKeyChar ch = (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

handleGetDocument ::
       StorageConfig
    -> Text
    -> SessionAuthContext
    -> Handler Document
handleGetDocument storageCfg rawId sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageCfg (\ handle -> Storage.getDocument handle ownerId docId)

handleUpdateDocument ::
       StorageConfig
    -> Text
    -> CsrfVerifiedSession
    -> UpdateDocumentRequest
    -> Handler Document
handleUpdateDocument storageCfg rawId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateDocumentRequest req)
    runStorage storageCfg (\ handle -> Storage.updateDocument handle ownerId docId validatedReq)

handleSoftDeleteDocument ::
       StorageConfig
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleSoftDeleteDocument storageCfg rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageCfg (\ handle -> Storage.softDeleteDocument handle ownerId docId)

handleRestoreDocument ::
       StorageConfig
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleRestoreDocument storageCfg rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageCfg (\ handle -> Storage.restoreDocument handle ownerId docId)

handlePermanentDeleteDocument ::
       StorageConfig
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handlePermanentDeleteDocument storageCfg rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    () <- runStorage storageCfg (\ handle -> Storage.permanentDeleteDocument handle ownerId docId)
    pure NoContent

handleListDocumentRevisions ::
       StorageConfig
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionListResponse
handleListDocumentRevisions storageCfg rawId sessionCtx mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawRevisionListQuery
        rawQuery = RawRevisionListQuery
            { rawLimit  = mLimit
            , rawOffset = mOffset
            }
    docId <- parseIdOrThrow rawId
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseRevisionListQuery rawQuery)
    runStorage storageCfg (\ handle -> Storage.listDocumentRevisions handle ownerId docId query.limit query.offset)

handleCompareDocumentRevisions ::
       StorageConfig
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionCompareResponse
handleCompareDocumentRevisions storageCfg rawId sessionCtx mFrom mTo = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    (fromRev, toRev) <- either (Servant.throwError . apiErrorToServerError) pure (parseCompareRevisionsQuery mFrom mTo)
    runStorage storageCfg (\ handle -> Storage.compareDocumentRevisions handle ownerId docId fromRev toRev)

handleGetDocumentRevision ::
       StorageConfig
    -> Text
    -> Text
    -> SessionAuthContext
    -> Handler RevisionDetail
handleGetDocumentRevision storageCfg rawId rawRev sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageCfg (\ handle -> Storage.getDocumentRevision handle ownerId docId targetRev)

handleRestoreDocumentRevision ::
       StorageConfig
    -> Text
    -> Text
    -> CsrfVerifiedSession
    -> RestoreRevisionRequest
    -> Handler Document
handleRestoreDocumentRevision storageCfg rawId rawRev csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageCfg (\ handle -> Storage.restoreDocumentRevision handle ownerId docId targetRev req)

handleListTags :: StorageConfig -> SessionAuthContext -> Handler TagListResponse
handleListTags storageCfg sessionCtx =
    runStorage storageCfg (`Storage.listTags` sessionCtx.authenticated.user.id)

handleListFolders :: StorageConfig -> SessionAuthContext -> Handler FolderListResponse
handleListFolders storageCfg sessionCtx =
    runStorage storageCfg (`Storage.listFolders` sessionCtx.authenticated.user.id)

extractPreviousSessionHash :: CookieName -> Maybe RawCookieHeader -> Maybe SessionTokenHash
extractPreviousSessionHash _ Nothing = Nothing
extractPreviousSessionHash targetCookieName (Just rawHdr) =
    case extractSessionTokenFromCookieValueWith targetCookieName rawHdr.unWrap of
        Nothing -> Nothing
        Just rawTokText -> case mkSessionToken rawTokText of
            Left _       -> Nothing
            Right oldTok -> Just (hashSessionToken oldTok)

dummyTimingSalt :: ByteString
dummyTimingSalt = "tamatsuzura-salt"

invalidCredentialsError :: ApiError
invalidCredentialsError = ApiError
    { code    = ErrUnauthorized
    , message = "Invalid username or password"
    , field   = Nothing
    }

internalServerError :: ApiError
internalServerError = ApiError
    { code    = ErrInternalServer
    , message = "Internal server error"
    , field   = Nothing
    }

parseIdOrThrow :: Text -> Handler DocumentId
parseIdOrThrow rawId =
    either (Servant.throwError . apiErrorToServerError) pure (parseDocumentIdParam rawId)

parseRevisionOrThrow :: Text -> Handler RevisionNumber
parseRevisionOrThrow rawRev =
    either (Servant.throwError . apiErrorToServerError) pure (parseRevisionNumberParam rawRev)

runStorage ::
       StorageConfig
    -> (StorageHandle -> IO (Either StorageError a))
    -> Handler a
runStorage storageCfg action = do
    eRes <- liftIO (Storage.withStorage storageCfg action)
    case eRes of
        Right val -> pure val
        Left err  -> do
            logIfInternalError err
            Servant.throwError (apiErrorToServerError (storageErrorToApiError err))
  where
    logIfInternalError :: StorageError -> Handler ()
    logIfInternalError storageErr = case storageErr of
        UnsupportedSchemaVersion{} -> logStderrText (toText storageErr)
        CorruptedData{}            -> logStderrText (toText storageErr)
        SqliteOperationError{}     -> logStderrText (toText storageErr)
        _                          -> pure ()

logStderrText :: Text -> Handler ()
logStderrText msg =
    -- CGI 環境では stdout が HTTP レスポンス本体となるため、診断ログは必ず stderr へ出力する
    liftIO (TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura] " <> msg))
