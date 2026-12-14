{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.App
    ( -- * WAI アプリケーション構築
      maxRawRequestBodyBytes
    , maxJsonNestingDepth
    , validateJsonNestingDepth
    , mkApplication
    , mkApplicationWithAuth
    , mkApplicationWithAuthAndVersion
    , mkApplicationWithPool
    , mkWarpApplication
    , mkWarpApplicationIO
    , mkWarpApplicationWithAuth
    , mkWarpApplicationWithAuthIO
    , mkWarpApplicationWithAuthAndVersion
    , mkWarpApplicationWithAuthAndVersionIO
    , mkWarpApplicationWithPoolIO
    , mkCgiApplication
    , configErrorApplication
    , catchUncaughtExceptionsMiddleware
    , warpBadRequestResponse
    , warpExceptionResponse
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

import           Control.Exception                (Exception, SomeAsyncException, SomeException, catch, evaluate, fromException, throwIO)
import           Control.Monad.IO.Class           (liftIO)
import qualified Data.Aeson                       as Aeson
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.IORef                       (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Maybe                       (fromMaybe, isJust)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import           Data.Time.Clock                  (getCurrentTime)
import           Data.Word                        (Word8)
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
import           System.OsPath                    (OsPath)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest
    , DeleteFolderRequest
    , DocumentBatchRequest
    , DocumentBatchResponse
    , DocumentListResponse
    , FolderListResponse
    , FolderMutationResponse
    , HealthStatus(..)
    , RenameFolderRequest
    , RenameTagRequest
    , SystemVersionInfo
    , TagListResponse
    , TagMutationResponse
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest
    , emptySystemVersionInfo
    , healthOk
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , DeleteAccountRequest(..)
    , LoginRequest(..)
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest(..)
    , UserId
    , UserProfile(..)
    , validateChangePasswordRequest
    , validateRegisterRequest
    , validateUpdateTrashRetentionRequest
    )
import           TamaTsuzura.Common.DocLink       (BacklinksResponse)
import           TamaTsuzura.Common.Document      (Document, DocumentId, DocumentSummary, RevisionNumber, Tag, mkTag)
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest
    , BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UpdateUserPreferencesRequest
    , UserPreferencesResponse
    , validateBatchUpsertCursorsRequest
    , validateUpdateUserPreferencesRequest
    )
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    , RevisionSummary
    , UpdateRevisionMetadataRequest
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , ShareToken
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , validateUpsertDocumentShareRequest
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , TemplateId
    , TemplateListResponse
    , UpsertTemplateRequest
    , validateUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Api
    ( AuthApi
    , AuthPreferencesApi
    , CompareRevisionsQuery(..)
    , CsrfVerifiedSession(..)
    , DocumentByIdApi
    , DocumentRevisionByNumberApi
    , DocumentRevisionsApi
    , DocumentShareApi
    , DocumentsApi
    , FoldersApi
    , PublicApi
    , TagsApi
    , TemplateByIdApi
    , TemplatesApi
    , RawCookieHeader(..)
    , RawDocumentListQuery(..)
    , RawRevisionListQuery(..)
    , RawUserAgentHeader(..)
    , RevisionListQuery(..)
    , SessionAuthContext(..)
    , TamaTsuzuraApi
    , apiErrorFormatters
    , apiErrorToServerError
    , jsonContentType
    , parseCompareRevisionsQuery
    , parseDiffContextParam
    , parseDocumentIdParam
    , parseDocumentListQuery
    , parseFoldersStatusQuery
    , parseRevisionListQuery
    , parseRevisionNumberParam
    , parseSessionIdParam
    , parseShareTokenParam
    , parseTemplateIdParam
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
    , generateShareToken
    , hashPassword
    , hashPasswordWithSalt
    , hashSessionToken
    , hashSharePasscode
    , hashSharePasscodeWithSalt
    , hashShareTokenForRateLimit
    , mkSessionToken
    , passwordHashToText
    , verifyPassword
    , verifySharePasscode
    )
import           TamaTsuzura.Server.Auth.Middleware
    ( apiSecurityHeadersMiddlewareWith
    , authUserIdResponseHeaderName
    , csrfSessionAuthHandlerWithRunner
    , defaultApiContentSecurityPolicy
    , defaultCrossOriginOpenerPolicy
    , defaultCrossOriginResourcePolicy
    , defaultPermissionsPolicy
    , noStoreCacheMiddleware
    , normalizeCookieHeadersMiddleware
    , normalizeRequestSecurityMiddlewareWith
    , originCheckMiddlewareWith
    , securityHeadersMiddlewareWith
    , sessionAuthHandlerWithRunner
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
import           TamaTsuzura.Server.Logging
    ( formatErrorLogLine
    , sanitizeLogPath
    , structuredAccessLogMiddleware
    , writeLogLineStderr
    )
import           TamaTsuzura.Server.Static        (mkStaticFilesMiddleware, staticFilesMiddleware)
import           TamaTsuzura.Server.Storage
    ( StorageConfig
    , StorageError(..)
    , StorageHandle
    , StoragePool
    , StorageRunner
    , checkStorageHealth
    , runStorageWith
    , storageErrorToApiError
    , withPooledRequestStorage
    , withRequestStorage
    )
import qualified TamaTsuzura.Server.Storage       as Storage
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , BurstLimitSpec(..)
    , SessionClientMeta
    , StoredSession(..)
    , StoredUser(..)
    , changeUserPasswordAndRotateSessionWithMeta
    , deleteOtherUserSessions
    , deleteUserById
    , deleteUserSessionById
    , deleteUserSessions
    , getUserById
    , getUserByUsername
    , listUserActiveSessions
    , logoutSession
    , mkSessionClientMeta
    , rateLimitIpBucket
    , registerUserWithSessionWithMeta
    , releaseAuthSuccess
    , reserveAuthLimits
    , rotateLoginSessionWithMeta
    , updateUserDisplayName
    )
import           TamaTsuzura.Server.Storage.Share
    ( PublicShareLookup(..)
    , SharePasscodeUpdate(..)
    , deleteDocumentShare
    , getDocumentShareStatus
    , lookupPublicShareByToken
    , upsertDocumentShareAt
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

-- | ユーザー設定同期 (@PUT /api/auth/preferences@) に対する生リクエストボディ上限 (512 KiB)。
-- 正規 JSON 上限 (256 KiB) に対して整形空白・エスケープ分の余裕を確保しつつ過大ボディを遮断する。
maxPreferencesRequestBodyBytes :: Int
maxPreferencesRequestBodyBytes = 512 * 1024

-- | カーソル位置バッチ同期 (@PUT /api/auth/preferences/cursors@) に対する生リクエストボディ上限 (64 KiB)。
maxCursorRequestBodyBytes :: Int
maxCursorRequestBodyBytes = 64 * 1024

-- | 文書一括操作 (@POST /api/documents/batch@) に対する生リクエストボディ上限 (64 KiB)。
-- 最大 200 件の UUID と最大 50 個の日本語タグ群を収容しつつ巨大ボディを遮断する。
maxBatchRequestBodyBytes :: Int
maxBatchRequestBodyBytes = 64 * 1024

-- | 文書テンプレート作成・更新 (@POST /api/templates@, @PUT /api/templates/{id}@) に対する生リクエストボディ上限 (256 KiB)。
-- テンプレート本文上限 (64 KiB UTF-8) に JSON エスケープ・メタデータの余裕を持たせつつ過大ボディを遮断する。
maxTemplateRequestBodyBytes :: Int
maxTemplateRequestBodyBytes = 256 * 1024

-- | 成功時にもリセットされない Argon2id 実行スロットリング (固定窓) の上限設定。
argon2UserBurstMaxRequests :: Int
argon2UserBurstMaxRequests = 15

argon2IpBurstMaxRequests :: Int
argon2IpBurstMaxRequests = 60

argon2BurstWindowSeconds :: Int
argon2BurstWindowSeconds = 60

loginUserFailureThreshold :: Int
loginUserFailureThreshold = 20

pwChangeUserFailureThreshold :: Int
pwChangeUserFailureThreshold = 10

shareUnlockTokenFailureThreshold :: Int
shareUnlockTokenFailureThreshold = 15

argon2ShareBurstMaxRequests :: Int
argon2ShareBurstMaxRequests = 15

-- | JSON リクエストボディの最大ネスト深度上限 (16 階層)。
-- Aeson の AST 構築前に過大な配列／オブジェクト入れ子によるメモリ増幅 DoS を遮断する。
maxJsonNestingDepth :: Int
maxJsonNestingDepth = 16

data JsonDepthScanState = JsonDepthScanState
    { inString :: !Bool
    , escaped  :: !Bool
    , depth    :: !Int
    }

initialJsonDepthScanState :: JsonDepthScanState
initialJsonDepthScanState = JsonDepthScanState
    { inString = False
    , escaped  = False
    , depth    = 0
    }

-- | JSON バイト列のネスト深度が @maxDepth@ 以下であることを軽量スキャナで事前検証する。
validateJsonNestingDepth :: Int -> ByteString -> Either Text ()
validateJsonNestingDepth maxDepth bs =
    case stepJsonDepthChunk maxDepth initialJsonDepthScanState bs of
        Left err -> Left err
        Right _  -> Right ()

stepJsonDepthChunk :: Int -> JsonDepthScanState -> ByteString -> Either Text JsonDepthScanState
stepJsonDepthChunk maxDepth initState bs =
    go initState 0
  where
    len :: Int
    len = BS.length bs

    go :: JsonDepthScanState -> Int -> Either Text JsonDepthScanState
    go !st !idx
        | idx >= len = Right st
        | otherwise  =
            let byte :: Word8
                byte = BS.index bs idx
            in  if st.inString
                    then
                        if st.escaped
                            then go st { escaped = False } (idx + 1)
                            else case byte of
                                92 -> go st { escaped = True } (idx + 1)   -- '\\'
                                34 -> go st { inString = False } (idx + 1) -- '"'
                                _  -> go st (idx + 1)
                    else case byte of
                        34  -> go st { inString = True } (idx + 1) -- '"'
                        91  -> enterContainer st (idx + 1)         -- '['
                        123 -> enterContainer st (idx + 1)         -- '{'
                        93  -> go st { depth = max 0 (st.depth - 1) } (idx + 1) -- ']'
                        125 -> go st { depth = max 0 (st.depth - 1) } (idx + 1) -- '}'
                        _   -> go st (idx + 1)

    enterContainer :: JsonDepthScanState -> Int -> Either Text JsonDepthScanState
    enterContainer st nextIdx =
        let nextDepth :: Int
            nextDepth = st.depth + 1
        in  if nextDepth > maxDepth
                then Left ("JSON nesting depth exceeds maximum allowed limit (" <> Txt.pack (show maxDepth) <> ")")
                else go st { depth = nextDepth } nextIdx

data RequestBodyTooLarge = RequestBodyTooLarge
    deriving (Show)

instance Exception RequestBodyTooLarge

newtype JsonNestingTooDeep = JsonNestingTooDeep Text
    deriving (Show)

instance Exception JsonNestingTooDeep

-- | 既定の 'defaultAuthConfig' と指定した 'StorageConfig' を用いて
-- CGI と Warp の双方で共有される完全ステートレスな WAI / Servant アプリケーションを構築する。
mkApplication :: StorageConfig -> Wai.Application
mkApplication = mkApplicationWithAuth defaultAuthConfig

-- | 指定した 'AuthConfig' と 'StorageConfig' を用いて
-- CGI と Warp の双方で共有される完全ステートレスな WAI / Servant アプリケーションを構築する。
-- 1 HTTP リクエスト単位で単一の SQLite 接続を遅延初期化・共有 ('withRequestStorage') し、
-- 認証とハンドラ・スライディングセッション延長間での多重 open/close を解消する。
mkApplicationWithAuth :: AuthConfig -> StorageConfig -> Wai.Application
mkApplicationWithAuth = mkApplicationWithAuthAndVersion emptySystemVersionInfo

-- | 指定した 'SystemVersionInfo'・'AuthConfig'・'StorageConfig' を用いて
-- WAI / Servant アプリケーションを構築する。
mkApplicationWithAuthAndVersion :: SystemVersionInfo -> AuthConfig -> StorageConfig -> Wai.Application
mkApplicationWithAuthAndVersion = mkApplicationWithAuthPeerAndVersion Nothing

-- | 接続プール ('StoragePool') を用いて Warp 常駐サーバ向け WAI / Servant アプリケーションを構築する。
-- DB 非参照リクエストでは接続を借用せず、DB 参照リクエスト内では 1 本の借用接続を再利用する。
mkApplicationWithPool :: StoragePool -> SystemVersionInfo -> AuthConfig -> Wai.Application
mkApplicationWithPool pool = mkApplicationWithRunner (withPooledRequestStorage pool) Nothing

mkApplicationWithAuthPeerAndVersion :: Maybe Text -> SystemVersionInfo -> AuthConfig -> StorageConfig -> Wai.Application
mkApplicationWithAuthPeerAndVersion mCgiRemoteAddr versionInfo authCfg storageCfg =
    mkApplicationWithRunner (withRequestStorage storageCfg) mCgiRemoteAddr versionInfo authCfg

mkApplicationWithRunner ::
       (forall b. (StorageRunner -> IO b) -> IO b)
    -> Maybe Text
    -> SystemVersionInfo
    -> AuthConfig
    -> Wai.Application
mkApplicationWithRunner withReqStorage mCgiRemoteAddr versionInfo authCfg =
    normalizeRequestSecurityMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies mCgiRemoteAddr
        . apiSecurityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
        . noStoreCacheMiddleware
        . publicRobotsHeaderMiddleware
        . catchUncaughtExceptionsMiddleware
        . limitRequestBodyMiddleware maxRawRequestBodyBytes maxAuthRequestBodyBytes maxJsonNestingDepth
        . normalizeErrorResponseMiddleware
        . normalizeCookieHeadersMiddleware
        . originCheckMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies authCfg.publicOrigin mCgiRemoteAddr
        $ \ req respond ->
            withReqStorage $ \ storageRunner -> do
                extendedCookieRef <- newIORef (Nothing :: Maybe Text)
                authUserIdRef <- newIORef (Nothing :: Maybe UserId)
                let respondWithAuthMeta :: Wai.Response -> IO Wai.ResponseReceived
                    respondWithAuthMeta res = do
                        mRefreshedCookie <- readIORef extendedCookieRef
                        mAuthUserId <- readIORef authUserIdRef
                        let withCookie :: Wai.Response
                            withCookie = case mRefreshedCookie of
                                Nothing -> res
                                Just cookieHdr ->
                                    let hasSetCookie :: Bool
                                        hasSetCookie = any (\ (name, _) -> name == Http.hSetCookie) (Wai.responseHeaders res)
                                    in  if hasSetCookie
                                            then res
                                            else Wai.mapResponseHeaders ((Http.hSetCookie, TxtEnc.encodeUtf8 cookieHdr) :) res

                            statusCodeVal :: Int
                            statusCodeVal = Http.statusCode (Wai.responseStatus withCookie)

                            withUserId :: Wai.Response
                            withUserId = case mAuthUserId of
                                Just uid | statusCodeVal >= 200 && statusCodeVal < 300 ->
                                    let hasUserHdr :: Bool
                                        hasUserHdr = any (\ (name, _) -> name == authUserIdResponseHeaderName) (Wai.responseHeaders withCookie)
                                    in  if hasUserHdr
                                            then withCookie
                                            else Wai.mapResponseHeaders ((authUserIdResponseHeaderName, TxtEnc.encodeUtf8 (toText uid)) :) withCookie
                                _ -> withCookie
                        respond withUserId

                    servantApp :: Wai.Application
                    servantApp = Servant.serveWithContext
                        tamaTsuzuraApiProxy
                        ( apiErrorFormatters
                            :. sessionAuthHandlerWithRunner authCfg storageRunner extendedCookieRef authUserIdRef
                            :. csrfSessionAuthHandlerWithRunner authCfg storageRunner extendedCookieRef authUserIdRef
                            :. EmptyContext
                        )
                        (serverHandlers versionInfo authCfg storageRunner authUserIdRef)
                servantApp req respondWithAuthMeta

-- | 既定の 'defaultAuthConfig' を用いた Warp 開発・スタンドアロン運用向け WAI アプリケーションを構築する。
-- @staticDir@ が指定された場合、@/api/...@ 以外へのリクエストを静的アセット配信へ振り分ける。
mkWarpApplication :: Maybe OsPath -> StorageConfig -> Wai.Application
mkWarpApplication mDir = mkWarpApplicationWithAuth mDir defaultAuthConfig

-- | 指定した 'AuthConfig' を用いた Warp 開発・スタンドアロン運用向け WAI アプリケーションを構築する。
mkWarpApplicationWithAuth :: Maybe OsPath -> AuthConfig -> StorageConfig -> Wai.Application
mkWarpApplicationWithAuth mDir = mkWarpApplicationWithAuthAndVersion mDir emptySystemVersionInfo

-- | 指定した 'SystemVersionInfo' および 'AuthConfig' を用いた Warp 運用向け WAI アプリケーションを構築する。
mkWarpApplicationWithAuthAndVersion :: Maybe OsPath -> SystemVersionInfo -> AuthConfig -> StorageConfig -> Wai.Application
mkWarpApplicationWithAuthAndVersion Nothing versionInfo authCfg storageCfg =
    mkApplicationWithAuthAndVersion versionInfo authCfg storageCfg
mkWarpApplicationWithAuthAndVersion (Just dir) versionInfo authCfg storageCfg =
    normalizeRequestSecurityMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies Nothing
        . securityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
        $ staticFilesMiddleware dir (mkApplicationWithAuthAndVersion versionInfo authCfg storageCfg)

-- | 静的配信ルートの正規化パスを起動時に 1 回キャッシュする Warp 向け WAI アプリケーションを構築する。
mkWarpApplicationIO :: Maybe OsPath -> StorageConfig -> IO Wai.Application
mkWarpApplicationIO mDir = mkWarpApplicationWithAuthIO mDir defaultAuthConfig

-- | 指定した 'AuthConfig' と起動時静的ルートキャッシュを用いた Warp 向け WAI アプリケーションを構築する。
mkWarpApplicationWithAuthIO :: Maybe OsPath -> AuthConfig -> StorageConfig -> IO Wai.Application
mkWarpApplicationWithAuthIO mDir = mkWarpApplicationWithAuthAndVersionIO mDir emptySystemVersionInfo

-- | 指定した 'SystemVersionInfo'・'AuthConfig'・起動時静的ルートキャッシュを用いた Warp 向け WAI アプリケーションを構築する。
mkWarpApplicationWithAuthAndVersionIO :: Maybe OsPath -> SystemVersionInfo -> AuthConfig -> StorageConfig -> IO Wai.Application
mkWarpApplicationWithAuthAndVersionIO Nothing versionInfo authCfg storageCfg =
    pure (mkApplicationWithAuthAndVersion versionInfo authCfg storageCfg)
mkWarpApplicationWithAuthAndVersionIO (Just dir) versionInfo authCfg storageCfg = do
    staticMw <- mkStaticFilesMiddleware dir
    pure
        $ normalizeRequestSecurityMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies Nothing
        . securityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
        $ staticMw (mkApplicationWithAuthAndVersion versionInfo authCfg storageCfg)

-- | 接続プール ('StoragePool')・構造化 JSONL アクセスログ・起動時静的ルートキャッシュを統合した
-- Warp 常駐モード向け WAI アプリケーションを構築する。
mkWarpApplicationWithPoolIO ::
       Maybe OsPath
    -> SystemVersionInfo
    -> AuthConfig
    -> StoragePool
    -> Bool
    -> IO Wai.Application
mkWarpApplicationWithPoolIO mStaticDir versionInfo authCfg pool accessLogOn = do
    let apiApp :: Wai.Application
        apiApp = mkApplicationWithPool pool versionInfo authCfg

        accessLogMw :: Wai.Middleware
        accessLogMw =
            if accessLogOn
                then structuredAccessLogMiddleware writeLogLineStderr
                else id
    case mStaticDir of
        Nothing ->
            pure
                $ normalizeRequestSecurityMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies Nothing
                . accessLogMw
                $ apiApp
        Just dir -> do
            staticMw <- mkStaticFilesMiddleware dir
            pure
                $ normalizeRequestSecurityMiddlewareWith authCfg.trustProxyHeaders authCfg.trustedProxies Nothing
                . accessLogMw
                . securityHeadersMiddlewareWith authCfg.hstsIncludeSubDomains
                $ staticMw apiApp

-- | CGI 環境 (@SCRIPT_NAME@ による @/api@ マウント差分および @HTTPS@ / @REMOTE_ADDR@ 環境変数の吸収を含む) 向けの
-- WAI アプリケーションを構築する。
mkCgiApplication :: CgiConfig -> Wai.Application
mkCgiApplication cgiCfg =
    cgiRequestMiddleware cgiCfg.scriptName cgiCfg.isHttps
        (mkApplicationWithAuthPeerAndVersion cgiCfg.remoteAddr cgiCfg.versionInfo cgiCfg.auth cgiCfg.storage)

-- | CGI 起動時の設定エラー発生時に、クライアントへ内部詳細を漏らさず
-- 構造化 JSON の HTTP 500 レスポンスを返すフォールバックアプリケーション。
configErrorApplication :: Wai.Application
configErrorApplication =
    noStoreCacheMiddleware . apiSecurityHeadersMiddlewareWith False $ \ _ respond ->
        respond (jsonErrorResponse Http.status500 internalServerError)

-- | リクエスト処理中の未捕捉同期例外を WAI ミドルウェア層で捕捉し、
-- ヘッダ未送出時のみ標準エラー出力へ記録したうえで構造化 JSON HTTP 500 を返却する。
-- 既に 'respond' 呼び出し済み (ヘッダ送出開始後) に例外が発生した場合は、
-- CGI / Warp 双方で二重 HTTP 出力を起こさないようそのまま上位へ再送出する。
catchUncaughtExceptionsMiddleware :: Wai.Middleware
catchUncaughtExceptionsMiddleware app req respond = do
    responseStartedRef <- newIORef False
    let trackedRespond :: Wai.Response -> IO Wai.ResponseReceived
        trackedRespond res = do
            writeIORef responseStartedRef True
            respond res
    app req trackedRespond `catch` \ (ex :: SomeException) ->
        case fromException ex :: Maybe SomeAsyncException of
            Just asyncEx -> throwIO asyncEx
            Nothing -> do
                now <- getCurrentTime
                let methodTxt :: Text
                    methodTxt = TxtEnc.decodeUtf8Lenient (Wai.requestMethod req)

                    pathTxt :: Text
                    pathTxt = sanitizeLogPath (Wai.rawPathInfo req)
                writeLogLineStderr
                    (formatErrorLogLine now "http_uncaught_exception" (Just methodTxt) (Just pathTxt) (Txt.pack (show ex)))
                alreadyStarted <- readIORef responseStartedRef
                if alreadyStarted
                    then throwIO ex
                    else respond (jsonErrorResponse Http.status500 internalServerError)

-- | Warp の @setOnExceptionResponse@ で使用する構造化 JSON HTTP 400 レスポンス。
warpBadRequestResponse :: Wai.Response
warpBadRequestResponse =
    Wai.responseLBS
        Http.status400
        hardenedErrorHeaders
        ( Aeson.encode ApiError
            { code    = ErrValidation
            , message = "Bad request"
            , field   = Nothing
            }
        )

-- | Warp の @setOnExceptionResponse@ で使用する構造化 JSON HTTP 500 レスポンス。
-- 例外詳細をクライアントへ漏洩せず、基本セキュリティヘッダと @Cache-Control: no-store@ を付与する。
warpExceptionResponse :: SomeException -> Wai.Response
warpExceptionResponse _ =
    Wai.responseLBS
        Http.status500
        hardenedErrorHeaders
        (Aeson.encode internalServerError)

hardenedErrorHeaders :: Http.ResponseHeaders
hardenedErrorHeaders =
    [ (Http.hContentType, jsonContentType)
    , ("Cache-Control", "no-store")
    , ("Content-Security-Policy", defaultApiContentSecurityPolicy)
    , ("Permissions-Policy", defaultPermissionsPolicy)
    , ("Cross-Origin-Opener-Policy", defaultCrossOriginOpenerPolicy)
    , ("Cross-Origin-Resource-Policy", defaultCrossOriginResourcePolicy)
    , ("X-Content-Type-Options", "nosniff")
    , ("X-Frame-Options", "DENY")
    , ("Referrer-Policy", "no-referrer")
    ]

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

limitRequestBodyMiddleware :: Int -> Int -> Int -> Wai.Middleware
limitRequestBodyMiddleware defaultMaxBytes smallMaxBytes maxNestDepth app req respond =
    let maxBytes :: Int
        maxBytes = resolveRouteBodyLimit (Wai.requestMethod req) (Wai.pathInfo req)

        scanJsonDepth :: Bool
        scanJsonDepth = isJsonContentTypeHeader (Wai.requestHeaders req)
    in  case Wai.requestBodyLength req of
            Wai.KnownLength len
                | len > fromIntegral maxBytes ->
                    respond (payloadTooLargeResponse maxBytes)
            _ -> do
                bytesReadRef <- newIORef (0 :: Int)
                depthStateRef <- newIORef initialJsonDepthScanState
                let guardedReq :: Wai.Request
                    guardedReq = Wai.setRequestBodyChunks (readLimitedChunk maxBytes scanJsonDepth bytesReadRef depthStateRef) req
                (app guardedReq respond `catch` handleTooLarge maxBytes) `catch` handleTooDeep
  where
    -- 本文サイズ上限 (defaultMaxBytes) を許可するのは文書作成・文書更新の 2 ルートのみに限定し、
    -- 設定同期・カーソルバッチ同期には専用上限を適用、それ以外の全エンドポイントは安全側で smallMaxBytes (16 KiB) を適用する。
    resolveRouteBodyLimit :: Http.Method -> [Text] -> Int
    resolveRouteBodyLimit method pathSegs =
        case (method, filter (not . Txt.null) pathSegs) of
            (m, ["api", "documents"])                       | m == Http.methodPost -> defaultMaxBytes
            (m, ["api", "documents", "batch"])              | m == Http.methodPost -> min defaultMaxBytes maxBatchRequestBodyBytes
            (m, ["api", "documents", _])                    | m == Http.methodPut  -> defaultMaxBytes
            (m, ["api", "templates"])                       | m == Http.methodPost -> min defaultMaxBytes maxTemplateRequestBodyBytes
            (m, ["api", "templates", _])                    | m == Http.methodPut  -> min defaultMaxBytes maxTemplateRequestBodyBytes
            (m, ["api", "auth", "preferences"])             | m == Http.methodPut  -> min defaultMaxBytes maxPreferencesRequestBodyBytes
            (m, ["api", "auth", "preferences", "cursors"])  | m == Http.methodPut  -> min defaultMaxBytes maxCursorRequestBodyBytes
            _                                                                      -> smallMaxBytes

    isJsonContentTypeHeader :: Http.RequestHeaders -> Bool
    isJsonContentTypeHeader hdrs = case lookup Http.hContentType hdrs of
        Nothing -> False
        Just ct ->
            let trimmed :: ByteString
                trimmed = BS8.dropWhile (\ ch -> ch == ' ' || ch == '\t') ct
            in  BS8.isPrefixOf "application/json" (BS8.map toLowerAscii trimmed)

    toLowerAscii :: Char -> Char
    toLowerAscii ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

    readLimitedChunk :: Int -> Bool -> IORef Int -> IORef JsonDepthScanState -> IO ByteString
    readLimitedChunk maxBytes scanJsonDepth bytesReadRef depthStateRef = do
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
                    else if scanJsonDepth
                        then do
                            curState <- readIORef depthStateRef
                            case stepJsonDepthChunk maxNestDepth curState chunk of
                                Left errMsg -> throwIO (JsonNestingTooDeep errMsg)
                                Right nextState -> do
                                    writeIORef depthStateRef nextState
                                    pure chunk
                        else pure chunk

    handleTooLarge :: Int -> RequestBodyTooLarge -> IO Wai.ResponseReceived
    handleTooLarge maxBytes RequestBodyTooLarge = respond (payloadTooLargeResponse maxBytes)

    handleTooDeep :: JsonNestingTooDeep -> IO Wai.ResponseReceived
    handleTooDeep (JsonNestingTooDeep errMsg) = respond $ jsonErrorResponse Http.status400 ApiError
        { code    = ErrValidation
        , message = errMsg
        , field   = Nothing
        }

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

-- | 未認証公開 API (@/api/public/*@) のすべてのレスポンスへ @X-Robots-Tag: noindex, nofollow@ を付与する。
publicRobotsHeaderMiddleware :: Wai.Middleware
publicRobotsHeaderMiddleware app req respond =
    app req $ \ res ->
        case Wai.pathInfo req of
            "api" : "public" : _ ->
                let hasRobots :: Bool
                    hasRobots = any (\ (name, _) -> name == "X-Robots-Tag") (Wai.responseHeaders res)
                in  if hasRobots
                        then respond res
                        else respond (Wai.mapResponseHeaders (("X-Robots-Tag", "noindex, nofollow") :) res)
            _ -> respond res

serverHandlers :: SystemVersionInfo -> AuthConfig -> StorageRunner -> IORef (Maybe UserId) -> Server TamaTsuzuraApi
serverHandlers versionInfo authCfg storageRunner authUserIdRef =
    handleHealth authCfg storageRunner
        :<|> handleSystemVersion versionInfo
        :<|> authHandlers authCfg storageRunner authUserIdRef
        :<|> documentsHandlers authCfg storageRunner
        :<|> tagsHandlers storageRunner
        :<|> foldersHandlers storageRunner
        :<|> templatesHandlers storageRunner
        :<|> publicHandlers authCfg storageRunner

authHandlers :: AuthConfig -> StorageRunner -> IORef (Maybe UserId) -> Server AuthApi
authHandlers authCfg storageRunner authUserIdRef =
    handleRegister authCfg storageRunner authUserIdRef
        :<|> handleLogin authCfg storageRunner authUserIdRef
        :<|> handleLogout authCfg storageRunner
        :<|> handleMe
        :<|> handleUpdateProfile storageRunner
        :<|> handleChangePassword authCfg storageRunner
        :<|> handleListActiveSessions storageRunner
        :<|> handleRevokeOtherSessions storageRunner
        :<|> handleRevokeAllSessions authCfg storageRunner
        :<|> handleRevokeSessionById storageRunner
        :<|> handleDeleteAccount authCfg storageRunner
        :<|> handleGetStorageUsage storageRunner
        :<|> handleUpdateTrashRetention storageRunner
        :<|> authPreferencesHandlers storageRunner

authPreferencesHandlers :: StorageRunner -> Server AuthPreferencesApi
authPreferencesHandlers storageRunner =
    handleGetUserPreferences storageRunner
        :<|> handleUpsertUserPreferences storageRunner
        :<|> handleListUserCursorPositions storageRunner
        :<|> handleUpsertUserCursorPositions storageRunner

documentsHandlers :: AuthConfig -> StorageRunner -> Server DocumentsApi
documentsHandlers authCfg storageRunner =
    handleListDocuments storageRunner
        :<|> handleCreateDocument storageRunner
        :<|> handleBatchMutateDocuments storageRunner
        :<|> documentByIdHandlers authCfg storageRunner

tagsHandlers :: StorageRunner -> Server TagsApi
tagsHandlers storageRunner =
    handleListTags storageRunner
        :<|> handleRenameTag storageRunner
        :<|> handleDeleteTagQuery storageRunner
        :<|> handleDeleteTagPath storageRunner

foldersHandlers :: StorageRunner -> Server FoldersApi
foldersHandlers storageRunner =
    handleListFolders storageRunner
        :<|> handleRenameFolder storageRunner
        :<|> handleDeleteFolder storageRunner

templatesHandlers :: StorageRunner -> Server TemplatesApi
templatesHandlers storageRunner =
    handleListTemplates storageRunner
        :<|> handleCreateTemplate storageRunner
        :<|> templateByIdHandlers storageRunner

templateByIdHandlers :: StorageRunner -> Text -> Server TemplateByIdApi
templateByIdHandlers storageRunner rawId =
    handleUpdateTemplate storageRunner rawId
        :<|> handleDeleteTemplate storageRunner rawId

documentByIdHandlers :: AuthConfig -> StorageRunner -> Text -> Server DocumentByIdApi
documentByIdHandlers authCfg storageRunner rawId =
    handleGetDocument storageRunner rawId
        :<|> handleUpdateDocument storageRunner rawId
        :<|> handleSetDocumentPinned storageRunner rawId
        :<|> handleSoftDeleteDocument storageRunner rawId
        :<|> handleRestoreDocument storageRunner rawId
        :<|> handlePermanentDeleteDocument storageRunner rawId
        :<|> handleListDocumentBacklinks storageRunner rawId
        :<|> documentShareHandlers authCfg storageRunner rawId
        :<|> documentRevisionsHandlers storageRunner rawId

documentShareHandlers :: AuthConfig -> StorageRunner -> Text -> Server DocumentShareApi
documentShareHandlers authCfg storageRunner rawId =
    handleGetDocumentShare storageRunner rawId
        :<|> handleUpsertDocumentShare authCfg storageRunner rawId
        :<|> handleDeleteDocumentShare storageRunner rawId

publicHandlers :: AuthConfig -> StorageRunner -> Server PublicApi
publicHandlers authCfg storageRunner rawToken =
    handleGetPublicSharedDocument storageRunner rawToken
        :<|> handleUnlockPublicSharedDocument authCfg storageRunner rawToken

documentRevisionsHandlers :: StorageRunner -> Text -> Server DocumentRevisionsApi
documentRevisionsHandlers storageRunner rawId =
    handleListDocumentRevisions storageRunner rawId
        :<|> handleCompareDocumentRevisions storageRunner rawId
        :<|> documentRevisionByNumberHandlers storageRunner rawId

documentRevisionByNumberHandlers :: StorageRunner -> Text -> Text -> Server DocumentRevisionByNumberApi
documentRevisionByNumberHandlers storageRunner rawId rawRev =
    handleGetDocumentRevision storageRunner rawId rawRev
        :<|> handleUpdateRevisionMetadata storageRunner rawId rawRev
        :<|> handleRestoreDocumentRevision storageRunner rawId rawRev

handleHealth :: AuthConfig -> StorageRunner -> Handler HealthStatus
handleHealth authCfg storageRunner = do
    runStorage storageRunner checkStorageHealth
    pure HealthStatus
        { status              = healthOk.status
        , registrationEnabled = authCfg.registrationPolicy == RegistrationOpen
        }

handleSystemVersion :: SystemVersionInfo -> SessionAuthContext -> Handler SystemVersionInfo
handleSystemVersion versionInfo _authCtx = pure versionInfo

handleRegister ::
       AuthConfig
    -> StorageRunner
    -> IORef (Maybe UserId)
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Maybe Text
    -> Maybe RawUserAgentHeader
    -> RegisterRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleRegister authCfg storageRunner authUserIdRef isSec mCookieHdr mClientIp mUserAgentHdr req = do
    case authCfg.registrationPolicy of
        RegistrationClosed ->
            Servant.throwError $ apiErrorToServerError ApiError
                { code    = ErrForbidden
                , message = "User registration is currently disabled"
                , field   = Nothing
                }
        RegistrationOpen -> pure ()

    let ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        registerIpKey :: Text
        registerIpKey = "register-ip:" <> ipBucket

        argon2IpBurst :: BurstLimitSpec
        argon2IpBurst = BurstLimitSpec
            { rateKey       = "argon2-ip:" <> ipBucket
            , maxRequests   = argon2IpBurstMaxRequests
            , windowSeconds = argon2BurstWindowSeconds
            }

    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateRegisterRequest req)

    -- 同時バーストによる並列 Argon2id CPU/RAM 枯渇を防ぐため、検証・ハッシュ計算前に
    -- BEGIN IMMEDIATE で失敗レート制限＋固定窓バースト制限を原子的に予約・検査する
    eReserve <- runStorage storageRunner (\ h -> reserveAuthLimits h [(registerIpKey, 5)] [argon2IpBurst] Nothing)
    case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right _ -> pure ()

    -- 重複ユーザー名の場合は高コストな Argon2id 計算を省略して即時 409 を返す
    -- (レースコンディション時は createUser の BEGIN IMMEDIATE が原子的重複検査を保証する)
    mExisting <- runStorage storageRunner (`getUserByUsername` validatedReq.username)
    case mExisting of
        Just _ ->
            Servant.throwError (apiErrorToServerError (storageErrorToApiError (UsernameAlreadyExists validatedReq.username)))
        Nothing -> pure ()

    -- Argon2id 計算中は SQLite トランザクションを一切保持しない
    ePwHash <- liftIO (hashPassword authCfg.passwordHashParams validatedReq.password)
    pwHash <- case ePwHash of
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

    liftIO (writeIORef authUserIdRef (Just storedUser.profile.id))
    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user             = storedUser.profile
        , csrfToken        = storedSession.csrfToken
        , sessionExpiresAt = Just storedSession.expiresAt
        }

handleLogin ::
       AuthConfig
    -> StorageRunner
    -> IORef (Maybe UserId)
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Maybe Text
    -> Maybe RawUserAgentHeader
    -> LoginRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleLogin authCfg storageRunner authUserIdRef isSec mCookieHdr mClientIp mUserAgentHdr req = do
    let ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText req.username

        userIpKey :: Text
        userIpKey = "login:" <> unameText <> ":" <> ipBucket

        ipOnlyKey :: Text
        ipOnlyKey = "login-ip:" <> ipBucket

        userOnlyKey :: Text
        userOnlyKey = "login-user:" <> unameText

        burstSpecs :: [BurstLimitSpec]
        burstSpecs =
            [ BurstLimitSpec
                { rateKey       = "argon2-user:" <> unameText
                , maxRequests   = argon2UserBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            , BurstLimitSpec
                { rateKey       = "argon2-ip:" <> ipBucket
                , maxRequests   = argon2IpBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            ]

    -- CGI 同時バースト・IPv6 回転・正常認証連打による並列 Argon2id DoS を防ぐため、
    -- 検証前に失敗バックオフ制限と成功時非リセットのバースト制限を原子的に予約・検査する
    eReserve <- runStorage storageRunner $ \ h ->
        reserveAuthLimits
            h
            [(userIpKey, 5), (ipOnlyKey, 20), (userOnlyKey, loginUserFailureThreshold)]
            burstSpecs
            (Just ipOnlyKey)
    mIpReceipt <- case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right receipt -> pure receipt

    mStoredUser <- runStorage storageRunner (`getUserByUsername` req.username)
    storedUser <- case mStoredUser of
        Nothing -> do
            -- 未登録ユーザーでも同一パラメータの Argon2id 計算を正格評価してユーザー列挙を抑制する
            let dummyHashResult = hashPasswordWithSalt authCfg.passwordHashParams dummyTimingSalt req.password
            _ <- liftIO $ evaluate $ case dummyHashResult of
                Right h  -> Txt.length (passwordHashToText h)
                Left err -> Txt.length (toText err)
            Servant.throwError (apiErrorToServerError invalidCredentialsError)
        Just userRec ->
            if verifyPassword req.password userRec.passwordHash
                then pure userRec
                else Servant.throwError (apiErrorToServerError invalidCredentialsError)

    () <- runStorage storageRunner (\ h -> releaseAuthSuccess h [userIpKey, userOnlyKey] mIpReceipt)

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

    liftIO (writeIORef authUserIdRef (Just storedUser.profile.id))
    let cookieHeader :: Text
        cookieHeader = buildSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure) authCfg.sessionTtl rawToken
    pure $ Servant.addHeader cookieHeader AuthSessionResponse
        { user             = storedUser.profile
        , csrfToken        = storedSession.csrfToken
        , sessionExpiresAt = Just storedSession.expiresAt
        }

handleLogout ::
       AuthConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleLogout authCfg storageRunner csrfSession isSec = do
    () <- runStorage storageRunner (`logoutSession` csrfSession.authenticated.session.tokenHash)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

handleMe ::
       SessionAuthContext
    -> IsSecure
    -> Maybe RawCookieHeader
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleMe sessionCtx _isSec _mCookieHdr =
    -- スライディングセッション延長と Set-Cookie 付与は認証ハンドラおよび応答ラッパで
    -- 全認証済みエンドポイント共通に処理される。
    pure $ Servant.noHeader AuthSessionResponse
        { user             = sessionCtx.authenticated.user
        , csrfToken        = sessionCtx.authenticated.session.csrfToken
        , sessionExpiresAt = Just sessionCtx.authenticated.session.expiresAt
        }

handleUpdateProfile ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateProfileRequest
    -> Handler UserProfile
handleUpdateProfile storageRunner csrfSession req =
    runStorage storageRunner (\ handle -> updateUserDisplayName handle csrfSession.authenticated.user.id req.displayName)

handleChangePassword ::
       AuthConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Maybe Text
    -> Maybe RawUserAgentHeader
    -> ChangePasswordRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
handleChangePassword authCfg storageRunner csrfSession isSec mClientIp mUserAgentHdr req = do
    let uid :: UserId
        uid = csrfSession.authenticated.user.id

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText csrfSession.authenticated.user.username

        pwRateKey :: Text
        pwRateKey = "pwchange:" <> unameText <> ":" <> ipBucket

        pwUserKey :: Text
        pwUserKey = "pwchange-user:" <> unameText

        burstSpecs :: [BurstLimitSpec]
        burstSpecs =
            [ BurstLimitSpec
                { rateKey       = "argon2-user:" <> unameText
                , maxRequests   = argon2UserBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            , BurstLimitSpec
                { rateKey       = "argon2-ip:" <> ipBucket
                , maxRequests   = argon2IpBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            ]

    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateChangePasswordRequest req)

    -- 同時バースト・正常変更連打による並列 Argon2id 検証 DoS を防ぐため、
    -- 検証前に失敗バックオフ制限と成功時非リセットのバースト制限を原子的に予約・検査する
    eReserve <- runStorage storageRunner $ \ h ->
        reserveAuthLimits h [(pwRateKey, 5), (pwUserKey, pwChangeUserFailureThreshold)] burstSpecs Nothing
    case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right _ -> pure ()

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

    () <- runStorage storageRunner (\ h -> releaseAuthSuccess h [pwRateKey, pwUserKey] Nothing)

    -- Argon2id ハッシュ計算は SQLite トランザクション外で実行する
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

rateLimitedServerError :: Int -> Servant.ServerError
rateLimitedServerError retrySec =
    let baseErr :: Servant.ServerError
        baseErr = apiErrorToServerError ApiError
            { code    = ErrRateLimited
            , message = "Too many attempts. Please retry later."
            , field   = Nothing
            }
    in  baseErr
            { Servant.errHeaders =
                ("Retry-After", BS8.pack (show retrySec)) : Servant.errHeaders baseErr
            }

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

handleRevokeOtherSessions ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Handler RevokeSessionsResponse
handleRevokeOtherSessions storageRunner csrfSession = do
    count <- runStorage storageRunner $ \ handle ->
        deleteOtherUserSessions handle csrfSession.authenticated.user.id csrfSession.authenticated.session.tokenHash
    pure RevokeSessionsResponse
        { revokedCount = count
        }

handleRevokeAllSessions ::
       AuthConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Handler (Headers '[Header "Set-Cookie" Text] RevokeSessionsResponse)
handleRevokeAllSessions authCfg storageRunner csrfSession isSec = do
    count <- runStorage storageRunner (`deleteUserSessions` csrfSession.authenticated.user.id)
    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure $ Servant.addHeader clearHeader RevokeSessionsResponse
        { revokedCount = count
        }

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

handleDeleteAccount ::
       AuthConfig
    -> StorageRunner
    -> CsrfVerifiedSession
    -> IsSecure
    -> Maybe Text
    -> DeleteAccountRequest
    -> Handler (Headers '[Header "Set-Cookie" Text] NoContent)
handleDeleteAccount authCfg storageRunner csrfSession isSec mClientIp req = do
    let uid :: UserId
        uid = csrfSession.authenticated.user.id

        ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        unameText :: Text
        unameText = toText csrfSession.authenticated.user.username

        delRateKey :: Text
        delRateKey = "delacct:" <> unameText <> ":" <> ipBucket

        delUserKey :: Text
        delUserKey = "delacct-user:" <> unameText

        burstSpecs :: [BurstLimitSpec]
        burstSpecs =
            [ BurstLimitSpec
                { rateKey       = "argon2-user:" <> unameText
                , maxRequests   = argon2UserBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            , BurstLimitSpec
                { rateKey       = "argon2-ip:" <> ipBucket
                , maxRequests   = argon2IpBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            ]

    -- 同時バースト・総当たりによる並列 Argon2id DoS を防ぐため、検証前にレート制限を原子的に予約・検査する
    eReserve <- runStorage storageRunner $ \ h ->
        reserveAuthLimits h [(delRateKey, 5), (delUserKey, pwChangeUserFailureThreshold)] burstSpecs Nothing
    case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right _ -> pure ()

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

    () <- runStorage storageRunner (\ h -> releaseAuthSuccess h [delRateKey, delUserKey] Nothing)
    () <- runStorage storageRunner (`deleteUserById` uid)

    let clearHeader :: Text
        clearHeader = buildClearSessionCookieHeaderWithPath authCfg.cookieName authCfg.cookiePath authCfg.cookieSecureMode (isSec == Secure)
    pure (Servant.addHeader clearHeader NoContent)

buildSessionClientMeta :: Maybe RawUserAgentHeader -> Maybe Text -> SessionClientMeta
buildSessionClientMeta mUaHdr =
    mkSessionClientMeta (fmap (TxtEnc.decodeUtf8Lenient . (.unWrap)) mUaHdr)

handleGetStorageUsage ::
       StorageRunner
    -> SessionAuthContext
    -> Handler StorageUsageResponse
handleGetStorageUsage storageRunner authCtx =
    runStorage storageRunner (`Storage.getUserStorageUsageSummary` authCtx.authenticated.user.id)

handleUpdateTrashRetention ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateTrashRetentionRequest
    -> Handler StorageUsageResponse
handleUpdateTrashRetention storageRunner csrfSession req = do
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateTrashRetentionRequest req)
    runStorage storageRunner $ \ handle ->
        Storage.updateUserTrashRetention
            handle
            csrfSession.authenticated.user.id
            validatedReq.trashRetentionDays

handleGetUserPreferences ::
       StorageRunner
    -> SessionAuthContext
    -> Handler UserPreferencesResponse
handleGetUserPreferences storageRunner authCtx =
    runStorage storageRunner (`Storage.getUserPreferences` authCtx.authenticated.user.id)

handleUpsertUserPreferences ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateUserPreferencesRequest
    -> Handler UserPreferencesResponse
handleUpsertUserPreferences storageRunner csrfSession req =
    case validateUpdateUserPreferencesRequest req of
        Left apiErr -> Servant.throwError (apiErrorToServerError apiErr)
        Right (validReq, _, _) ->
            runStorage storageRunner (\ handle -> Storage.upsertUserPreferences handle csrfSession.authenticated.user.id validReq)

handleListUserCursorPositions ::
       StorageRunner
    -> SessionAuthContext
    -> Handler CursorPositionsResponse
handleListUserCursorPositions storageRunner authCtx =
    runStorage storageRunner (`Storage.listUserCursorPositions` authCtx.authenticated.user.id)

handleUpsertUserCursorPositions ::
       StorageRunner
    -> CsrfVerifiedSession
    -> BatchUpsertCursorsRequest
    -> Handler BatchUpsertCursorsResponse
handleUpsertUserCursorPositions storageRunner csrfSession req =
    case validateBatchUpsertCursorsRequest req of
        Left apiErr -> Servant.throwError (apiErrorToServerError apiErr)
        Right validReq ->
            runStorage storageRunner (\ handle -> Storage.upsertUserCursorPositions handle csrfSession.authenticated.user.id validReq)

handleListDocuments ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler DocumentListResponse
handleListDocuments storageRunner sessionCtx mStatus mTag mTags mTagMode mUntagged mFolder mIncludeSub mUnfoldered mFormat mPinned mSearch mSort mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawDocumentListQuery
        rawQuery = RawDocumentListQuery
            { rawStatus            = mStatus
            , rawTag               = mTag
            , rawTags              = mTags
            , rawTagMode           = mTagMode
            , rawUntagged          = mUntagged
            , rawFolder            = mFolder
            , rawIncludeSubfolders = mIncludeSub
            , rawUnfoldered        = mUnfoldered
            , rawFormat            = mFormat
            , rawPinned            = mPinned
            , rawSearch            = mSearch
            , rawSort              = mSort
            , rawLimit             = mLimit
            , rawOffset            = mOffset
            }
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseDocumentListQuery rawQuery)
    runStorage storageRunner (\ handle -> Storage.listDocuments handle ownerId query)

handleCreateDocument ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe Text
    -> CreateDocumentRequest
    -> Handler Document
handleCreateDocument storageRunner csrfSession mRawIdempotencyKey req = do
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
    runStorage storageRunner (\ handle -> Storage.createDocumentWithIdempotency handle ownerId mIdempotencyKey validatedReq)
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
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Handler Document
handleGetDocument storageRunner rawId sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.getDocument handle ownerId docId)

handleUpdateDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpdateDocumentRequest
    -> Handler Document
handleUpdateDocument storageRunner rawId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateDocumentRequest req)
    runStorage storageRunner (\ handle -> Storage.updateDocument handle ownerId docId validatedReq)

handleSetDocumentPinned ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpdateDocumentPinRequest
    -> Handler DocumentSummary
handleSetDocumentPinned storageRunner rawId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.setDocumentPinned handle ownerId docId req.isPinned)

handleSoftDeleteDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleSoftDeleteDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.softDeleteDocument handle ownerId docId)

handleRestoreDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleRestoreDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.restoreDocument handle ownerId docId)

handlePermanentDeleteDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handlePermanentDeleteDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    () <- runStorage storageRunner (\ handle -> Storage.permanentDeleteDocument handle ownerId docId)
    pure NoContent

handleListDocumentBacklinks ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Handler BacklinksResponse
handleListDocumentBacklinks storageRunner rawId authCtx = do
    let ownerId :: UserId
        ownerId = authCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.listDocumentBacklinks handle ownerId docId)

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

handleUpsertDocumentShare ::
       AuthConfig
    -> StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Maybe Text
    -> UpsertDocumentShareRequest
    -> Handler DocumentShareStatusResponse
handleUpsertDocumentShare authCfg storageRunner rawId csrfSession mClientIp rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    now <- liftIO getCurrentTime
    req <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpsertDocumentShareRequest now rawReq)
    passcodeUpdate <- case req.passcode of
        Just pc -> do
            let ipBucket :: Text
                ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

                unameText :: Text
                unameText = toText csrfSession.authenticated.user.username

                burstSpecs :: [BurstLimitSpec]
                burstSpecs =
                    [ BurstLimitSpec
                        { rateKey       = "argon2-user:" <> unameText
                        , maxRequests   = argon2UserBurstMaxRequests
                        , windowSeconds = argon2BurstWindowSeconds
                        }
                    , BurstLimitSpec
                        { rateKey       = "argon2-ip:" <> ipBucket
                        , maxRequests   = argon2IpBurstMaxRequests
                        , windowSeconds = argon2BurstWindowSeconds
                        }
                    ]
            eReserve <- runStorage storageRunner (\ h -> reserveAuthLimits h [] burstSpecs Nothing)
            case eReserve of
                Left retryAfterSec ->
                    Servant.throwError (rateLimitedServerError retryAfterSec)
                Right _ -> pure ()
            eHashed <- liftIO (hashSharePasscode authCfg.passwordHashParams pc)
            case eHashed of
                Right ph -> pure (SetPasscode ph)
                Left cryptoErr -> do
                    logStderrText ("Share passcode hashing failed: " <> toText cryptoErr)
                    Servant.throwError (apiErrorToServerError internalServerError)
        Nothing ->
            pure (if req.clearPasscode then ClearPasscode else KeepPasscode)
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

handleGetPublicSharedDocument ::
       StorageRunner
    -> Text
    -> Handler PublicSharedDocumentResponse
handleGetPublicSharedDocument storageRunner rawToken = do
    token <- parseShareTokenOrThrow rawToken
    mLookup <- runStorage storageRunner (`lookupPublicShareByToken` token)
    case mLookup of
        Nothing ->
            Servant.throwError (apiErrorToServerError (storageErrorToApiError SharedDocumentNotFound))
        Just lookupRec ->
            if isJust lookupRec.passcodeHash
                then pure PublicSharedDocumentResponse
                    { passcodeRequired = True
                    , expiresAt        = lookupRec.document.expiresAt
                    , document         = Nothing
                    }
                else pure PublicSharedDocumentResponse
                    { passcodeRequired = False
                    , expiresAt        = lookupRec.document.expiresAt
                    , document         = Just lookupRec.document
                    }

handleUnlockPublicSharedDocument ::
       AuthConfig
    -> StorageRunner
    -> Text
    -> Maybe Text
    -> UnlockSharedDocumentRequest
    -> Handler PublicSharedDocumentResponse
handleUnlockPublicSharedDocument authCfg storageRunner rawToken mClientIp req = do
    token <- parseShareTokenOrThrow rawToken
    let ipBucket :: Text
        ipBucket = rateLimitIpBucket authCfg.rateLimitIpv6PrefixBits (fromMaybe "unknown" mClientIp)

        tokHash :: Text
        tokHash = hashShareTokenForRateLimit token

        tokIpKey :: Text
        tokIpKey = "share-unlock:" <> tokHash <> ":" <> ipBucket

        ipOnlyKey :: Text
        ipOnlyKey = "share-unlock-ip:" <> ipBucket

        tokOnlyKey :: Text
        tokOnlyKey = "share-unlock-token:" <> tokHash

        burstSpecs :: [BurstLimitSpec]
        burstSpecs =
            [ BurstLimitSpec
                { rateKey       = "argon2-share:" <> tokHash
                , maxRequests   = argon2ShareBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            , BurstLimitSpec
                { rateKey       = "argon2-ip:" <> ipBucket
                , maxRequests   = argon2IpBurstMaxRequests
                , windowSeconds = argon2BurstWindowSeconds
                }
            ]

    -- Argon2id 計算前にレート制限と固定窓バースト制限を原子的に予約・検査する
    eReserve <- runStorage storageRunner $ \ h ->
        reserveAuthLimits
            h
            [(tokIpKey, 5), (ipOnlyKey, 20), (tokOnlyKey, shareUnlockTokenFailureThreshold)]
            burstSpecs
            (Just ipOnlyKey)
    mIpReceipt <- case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right receipt -> pure receipt

    mLookup <- runStorage storageRunner (`lookupPublicShareByToken` token)
    case mLookup of
        Just lookupRec | Just storedHash <- lookupRec.passcodeHash ->
            if verifySharePasscode req.passcode storedHash
                then do
                    () <- runStorage storageRunner (\ h -> releaseAuthSuccess h [tokIpKey, tokOnlyKey] mIpReceipt)
                    pure PublicSharedDocumentResponse
                        { passcodeRequired = False
                        , expiresAt        = lookupRec.document.expiresAt
                        , document         = Just lookupRec.document
                        }
                else
                    Servant.throwError $ apiErrorToServerError ApiError
                        { code    = ErrUnauthorized
                        , message = "Invalid passcode"
                        , field   = Just "passcode"
                        }
        _ -> do
            -- 未存在・期限切れ・パスコード不要トークンに対しても同一コストの Argon2id 計算を正格評価し
            -- タイミング差によるトークン存在推定を抑制する
            let dummyHashResult = hashSharePasscodeWithSalt authCfg.passwordHashParams dummyTimingSalt req.passcode
            _ <- liftIO $ evaluate $ case dummyHashResult of
                Right h  -> Txt.length (passwordHashToText h)
                Left err -> Txt.length (toText err)
            Servant.throwError (apiErrorToServerError (storageErrorToApiError SharedDocumentNotFound))

handleListDocumentRevisions ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionListResponse
handleListDocumentRevisions storageRunner rawId sessionCtx mNamedOnly mSearch mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawRevisionListQuery
        rawQuery = RawRevisionListQuery
            { rawNamedOnly = mNamedOnly
            , rawSearch    = mSearch
            , rawLimit     = mLimit
            , rawOffset    = mOffset
            }
    docId <- parseIdOrThrow rawId
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseRevisionListQuery rawQuery)
    let flt :: Storage.RevisionListFilter
        flt = Storage.RevisionListFilter
            { namedOnly = query.namedOnly
            , search    = query.search
            }
    runStorage storageRunner (\ handle -> Storage.listDocumentRevisionsFiltered handle ownerId docId flt query.limit query.offset)

handleCompareDocumentRevisions ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionCompareResponse
handleCompareDocumentRevisions storageRunner rawId sessionCtx mFrom mTo mContext = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    cmpQuery <- either (Servant.throwError . apiErrorToServerError) pure (parseCompareRevisionsQuery mFrom mTo mContext)
    runStorage storageRunner
        (\ handle -> Storage.compareDocumentRevisionsWithContext handle ownerId docId cmpQuery.fromRevision cmpQuery.toRevision cmpQuery.contextLines)

handleGetDocumentRevision ::
       StorageRunner
    -> Text
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Handler RevisionDetail
handleGetDocumentRevision storageRunner rawId rawRev sessionCtx mContext = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    ctxLines <- either (Servant.throwError . apiErrorToServerError) pure (parseDiffContextParam mContext)
    runStorage storageRunner (\ handle -> Storage.getDocumentRevisionWithContext handle ownerId docId targetRev ctxLines)

handleUpdateRevisionMetadata ::
       StorageRunner
    -> Text
    -> Text
    -> CsrfVerifiedSession
    -> UpdateRevisionMetadataRequest
    -> Handler RevisionSummary
handleUpdateRevisionMetadata storageRunner rawId rawRev csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageRunner (\ handle -> Storage.updateRevisionMetadata handle ownerId docId targetRev req)

handleRestoreDocumentRevision ::
       StorageRunner
    -> Text
    -> Text
    -> CsrfVerifiedSession
    -> RestoreRevisionRequest
    -> Handler Document
handleRestoreDocumentRevision storageRunner rawId rawRev csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageRunner (\ handle -> Storage.restoreDocumentRevision handle ownerId docId targetRev req)

handleBatchMutateDocuments ::
       StorageRunner
    -> CsrfVerifiedSession
    -> DocumentBatchRequest
    -> Handler DocumentBatchResponse
handleBatchMutateDocuments storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateDocumentBatchRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.batchMutateDocuments handle csrfSession.authenticated.user.id req)

handleListTags :: StorageRunner -> SessionAuthContext -> Maybe Text -> Handler TagListResponse
handleListTags storageRunner sessionCtx mRawStatus = do
    statusFilter <- either (Servant.throwError . apiErrorToServerError) pure (parseFoldersStatusQuery mRawStatus)
    runStorage storageRunner (\ handle -> Storage.listTagsWithStatus handle sessionCtx.authenticated.user.id statusFilter)

handleRenameTag ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RenameTagRequest
    -> Handler TagMutationResponse
handleRenameTag storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateRenameTagRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.renameTag handle csrfSession.authenticated.user.id req)

handleDeleteTagQuery ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe Text
    -> Handler TagMutationResponse
handleDeleteTagQuery storageRunner csrfSession mRawTag = do
    rawTag <- case mRawTag of
        Nothing ->
            Servant.throwError $ apiErrorToServerError ApiError
                { code    = ErrValidation
                , message = "Query parameter \"tag\" is required"
                , field   = Just "tag"
                }
        Just t -> pure t
    targetTag <- parseTagParamOrThrow rawTag
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

handleDeleteTagPath ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler TagMutationResponse
handleDeleteTagPath storageRunner rawTag csrfSession = do
    targetTag <- parseTagParamOrThrow rawTag
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

parseTagParamOrThrow :: Text -> Handler Tag
parseTagParamOrThrow rawTag =
    case mkTag rawTag of
        Right tg -> pure tg
        Left err ->
            let baseErr :: ApiError
                baseErr = validationErrorToApiError err
            in  Servant.throwError (apiErrorToServerError (baseErr { field = Just "tag" }))

handleListFolders :: StorageRunner -> SessionAuthContext -> Maybe Text -> Handler FolderListResponse
handleListFolders storageRunner sessionCtx mRawStatus = do
    statusFilter <- either (Servant.throwError . apiErrorToServerError) pure (parseFoldersStatusQuery mRawStatus)
    runStorage storageRunner (\ handle -> Storage.listFolders handle sessionCtx.authenticated.user.id statusFilter)

handleRenameFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RenameFolderRequest
    -> Handler FolderMutationResponse
handleRenameFolder storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateRenameFolderRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.renameFolder handle csrfSession.authenticated.user.id req)

handleDeleteFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> DeleteFolderRequest
    -> Handler FolderMutationResponse
handleDeleteFolder storageRunner csrfSession req =
    runStorage storageRunner (\ handle -> Storage.deleteFolder handle csrfSession.authenticated.user.id req)

handleListTemplates :: StorageRunner -> SessionAuthContext -> Handler TemplateListResponse
handleListTemplates storageRunner sessionCtx =
    runStorage storageRunner (\ handle -> Storage.listUserTemplates handle sessionCtx.authenticated.user.id)

handleCreateTemplate ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpsertTemplateRequest
    -> Handler DocumentTemplate
handleCreateTemplate storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateUpsertTemplateRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.createUserTemplate handle csrfSession.authenticated.user.id req)

handleUpdateTemplate ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpsertTemplateRequest
    -> Handler DocumentTemplate
handleUpdateTemplate storageRunner rawId csrfSession rawReq = do
    tplId <- parseTemplateIdOrThrow rawId
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateUpsertTemplateRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.updateUserTemplate handle csrfSession.authenticated.user.id tplId req)

handleDeleteTemplate ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handleDeleteTemplate storageRunner rawId csrfSession = do
    tplId <- parseTemplateIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.deleteUserTemplate handle csrfSession.authenticated.user.id tplId)
    pure NoContent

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

parseTemplateIdOrThrow :: Text -> Handler TemplateId
parseTemplateIdOrThrow rawId =
    either (Servant.throwError . apiErrorToServerError) pure (parseTemplateIdParam rawId)

parseRevisionOrThrow :: Text -> Handler RevisionNumber
parseRevisionOrThrow rawRev =
    either (Servant.throwError . apiErrorToServerError) pure (parseRevisionNumberParam rawRev)

parseShareTokenOrThrow :: Text -> Handler ShareToken
parseShareTokenOrThrow rawToken =
    either (Servant.throwError . apiErrorToServerError) pure (parseShareTokenParam rawToken)

runStorage ::
       StorageRunner
    -> (StorageHandle -> IO (Either StorageError a))
    -> Handler a
runStorage storageRunner action = do
    eRes <- liftIO (runStorageWith storageRunner action)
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
    -- CGI 環境では stdout が HTTP レスポンス本体となるため、診断ログは必ず stderr へ構造化 JSONL で出力する
    liftIO $ do
        now <- getCurrentTime
        writeLogLineStderr (formatErrorLogLine now "internal_error" Nothing Nothing msg)
