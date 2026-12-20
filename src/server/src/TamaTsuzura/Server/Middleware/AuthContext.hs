{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Middleware.AuthContext
    ( -- * 定数・Vault 認証コンテキスト
      csrfHeaderName
    , authUserIdResponseHeaderName
    , PreAuthenticatedContext(..)
    , authContextVaultKey
    , lookupAuthContextFromVault
      -- * Cookie 正規化・スライディング延長・認証ミドルウェア
    , normalizeCookieHeadersMiddleware
    , slidingExtensionThreshold
    , shouldExtendSession
    , authContextMiddleware
      -- * Vault 経由 Servant 認証ハンドラ
    , sessionAuthHandlerFromVault
    , csrfSessionAuthHandlerFromVault
    ) where

import           Control.Applicative              ((<|>))
import           Control.Monad                    (when)
import qualified Data.Aeson                       as Aeson
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import           Data.Text                        (Text)
import qualified Data.Text.Encoding               as TxtEnc
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import qualified Data.Vault.Lazy                  as Vault
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import qualified Servant
import           Servant.Server.Experimental.Auth (AuthHandler, mkAuthHandler)
import           System.IO.Unsafe                 (unsafePerformIO)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , mkApiError
    , mkApiErrorWithReason
    )
import           TamaTsuzura.Common.Auth          (CsrfToken, mkCsrfToken)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Api
    ( ApiRoutePolicy(..)
    , CsrfVerifiedSession(..)
    , RouteAuthMode(..)
    , SessionAuthContext(..)
    , apiErrorHttpStatus
    , apiErrorToServerError
    , jsonContentType
    , normalizedRequestPathSegments
    , resolveApiRoutePolicy
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( CookieName
    , buildSessionCookieHeaderWithPath
    , extractSessionTokenFromHeadersWith
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionToken
    , mkSessionToken
    , verifyCsrfToken
    )
import           TamaTsuzura.Server.Config        (AuthSessionConfig(..))
import           TamaTsuzura.Server.Logging
    ( formatErrorLogLine
    , lookupClientIpFromVault
    , writeLogLineStderr
    )
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , SessionTtlSeconds
    , StoredSession(..)
    , lookupValidSession
    , normalizeSessionIp
    , sessionTtlDiffTime
    , touchSessionWithIpAt
    )
import           TamaTsuzura.Server.Storage.Error
    ( StorageError
    , isInternalStorageError
    , storageErrorToApiError
    )
import           TamaTsuzura.Server.Storage.Tx    (StorageRunner, runStorageWith)
import           TamaTsuzura.Server.TextUtil      (trimAsciiBS)

-- | 状態変更リクエストに付与する CSRF トークン HTTP ヘッダ名 (@X-CSRF-Token@)。
csrfHeaderName :: Http.HeaderName
csrfHeaderName = "X-CSRF-Token"

-- | 認証済み API レスポンスへ付与する認証済みユーザー ID ヘッダ名 (@X-TamaTsuzura-User-Id@)。
authUserIdResponseHeaderName :: Http.HeaderName
authUserIdResponseHeaderName = "X-TamaTsuzura-User-Id"

-- | WAI 'authContextMiddleware' が認証・CSRF 照合・スライディング延長を完了した結果を
-- 'Wai.vault' 経由で Servant 'AuthHandler' へ渡すための不変コンテキスト。
data PreAuthenticatedContext = PreAuthenticatedContext
    { authenticated :: !AuthenticatedSession
      -- ^ 検証済み (および必要に応じスライディング延長済み) のセッション
    , csrfVerified  :: !Bool
      -- ^ @X-CSRF-Token@ 定数時間照合を通過済みかどうか
    } deriving (Eq, Show)

-- | 'PreAuthenticatedContext' を 'Wai.vault' へ格納・参照するための型安全キー。
-- 'Vault.newKey' をプロセス内で 1 回のみ生成する WAI 標準パターンのため 'NOINLINE' を付与する。
{-# NOINLINE authContextVaultKey #-}
authContextVaultKey :: Vault.Key PreAuthenticatedContext
authContextVaultKey = unsafePerformIO Vault.newKey

-- | 'Wai.vault' から事前認証済みコンテキストを取り出す。
lookupAuthContextFromVault :: Vault.Vault -> Maybe PreAuthenticatedContext
lookupAuthContextFromVault = Vault.lookup authContextVaultKey

-- | HTTP/2 (RFC 9113 §8.2.3) 等で複数の @Cookie@ ヘッダへ分割送信されたリクエストを
-- @"; "@ で単一の @Cookie@ ヘッダへ結合するミドルウェア。
normalizeCookieHeadersMiddleware :: Wai.Middleware
normalizeCookieHeadersMiddleware app req =
    case lookupAll Http.hCookie origHeaders of
        _ : _ : _ ->
            let combined :: ByteString
                combined = BS.intercalate "; " (lookupAll Http.hCookie origHeaders)

                nonCookieHeaders :: Http.RequestHeaders
                nonCookieHeaders = filter (\ (name, _) -> name /= Http.hCookie) origHeaders
            in  app req { Wai.requestHeaders = (Http.hCookie, combined) : nonCookieHeaders }
        _ -> app req
  where
    origHeaders :: Http.RequestHeaders
    origHeaders = Wai.requestHeaders req

-- | スライディングセッション延長を発動させる最小経過時間 (TTL の 1/4)。
slidingExtensionThreshold :: SessionTtlSeconds -> NominalDiffTime
slidingExtensionThreshold ttl = sessionTtlDiffTime ttl / 4

-- | 最終アクセス時刻からの経過時間が閾値以上に達しているか判定する純粋関数。
shouldExtendSession :: SessionTtlSeconds -> UTCTime -> StoredSession -> Bool
shouldExtendSession ttl now sess =
    diffUTCTime now sess.lastAccessedAt >= slidingExtensionThreshold ttl

-- | ルート属性表 ('resolveApiRoutePolicy') でゲートされた WAI 認証コンテキストミドルウェア。
-- 未認証ルートでは DB 照合を一切行わず通過させ、認証必須ルートでのみセッション検証・CSRF 照合・
-- スライディング延長・'Wai.vault' 格納・@Set-Cookie@ / 2xx @X-TamaTsuzura-User-Id@ 応答ヘッダ付与を完結させる。
authContextMiddleware :: AuthSessionConfig -> StorageRunner -> Wai.Middleware
authContextMiddleware authCfg runner app req respond =
    let policy :: ApiRoutePolicy
        policy = resolveApiRoutePolicy (Wai.requestMethod req) (normalizedRequestPathSegments req)
    in  case policy.authMode of
            RouteAuthNone        -> app req respond
            RouteAuthSession     -> authenticateAndDispatch policy False
            RouteAuthSessionCsrf -> authenticateAndDispatch policy True
  where
    authenticateAndDispatch :: ApiRoutePolicy -> Bool -> IO Wai.ResponseReceived
    authenticateAndDispatch policy requireCsrf = do
        eAuth <- lookupAuthenticatedSessionIO authCfg.cookieName runner req
        case eAuth of
            Left apiErr ->
                respond (jsonApiErrorWaiResponse apiErr)
            Right (rawToken, authSess) ->
                case verifyOptionalCsrf requireCsrf authSess (Wai.requestHeaders req) of
                    Left apiErr ->
                        respond (jsonApiErrorWaiResponse apiErr)
                    Right () -> do
                        (finalSess, mRefreshedCookie) <-
                            if policy.slidingExtension
                                then applySlidingExtensionIO authCfg runner req rawToken authSess
                                else pure (authSess, Nothing)
                        let ctx :: PreAuthenticatedContext
                            ctx = PreAuthenticatedContext
                                { authenticated = finalSess
                                , csrfVerified  = requireCsrf
                                }

                            reqWithAuth :: Wai.Request
                            reqWithAuth = req
                                { Wai.vault = Vault.insert authContextVaultKey ctx (Wai.vault req)
                                }
                        app reqWithAuth $ \ res ->
                            respond (attachAuthResponseHeaders policy finalSess mRefreshedCookie res)

    verifyOptionalCsrf :: Bool -> AuthenticatedSession -> Http.RequestHeaders -> Either ApiError ()
    verifyOptionalCsrf False _ _ = Right ()
    verifyOptionalCsrf True authSess hdrs = do
        providedCsrf <- extractAndValidateCsrfHeaderPure hdrs
        if verifyCsrfToken authSess.session.csrfToken providedCsrf
            then Right ()
            else Left invalidCsrfError

    attachAuthResponseHeaders ::
           ApiRoutePolicy
        -> AuthenticatedSession
        -> Maybe Text
        -> Wai.Response
        -> Wai.Response
    attachAuthResponseHeaders policy authSess mRefreshedCookie res =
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
        in  if policy.emitAuthUserIdHeader && ((statusCodeVal >= 200 && statusCodeVal < 300) || statusCodeVal == 304)
                then
                    let hasUserHdr :: Bool
                        hasUserHdr = any (\ (name, _) -> name == authUserIdResponseHeaderName) (Wai.responseHeaders withCookie)
                    in  if hasUserHdr
                            then withCookie
                            else Wai.mapResponseHeaders
                                ((authUserIdResponseHeaderName, TxtEnc.encodeUtf8 (toText authSess.session.userId)) :)
                                withCookie
                else withCookie

    jsonApiErrorWaiResponse :: ApiError -> Wai.Response
    jsonApiErrorWaiResponse apiErr =
        Wai.responseLBS
            (apiErrorHttpStatus apiErr.code)
            [(Http.hContentType, jsonContentType)]
            (Aeson.encode apiErr)

-- | 'authContextMiddleware' が 'Wai.vault' へ格納した認証済みセッションを取り出す読み取り専用ハンドラ。
sessionAuthHandlerFromVault :: AuthHandler Wai.Request SessionAuthContext
sessionAuthHandlerFromVault = mkAuthHandler $ \ req ->
    case lookupAuthContextFromVault (Wai.vault req) of
        Just ctx -> pure SessionAuthContext { authenticated = ctx.authenticated }
        Nothing  -> Servant.throwError (apiErrorToServerError unauthorizedError)

-- | 'authContextMiddleware' が 'Wai.vault' へ格納した CSRF 検証済みセッションを取り出す状態変更向けハンドラ。
csrfSessionAuthHandlerFromVault :: AuthHandler Wai.Request CsrfVerifiedSession
csrfSessionAuthHandlerFromVault = mkAuthHandler $ \ req ->
    case lookupAuthContextFromVault (Wai.vault req) of
        Just ctx
            | ctx.csrfVerified -> pure CsrfVerifiedSession { authenticated = ctx.authenticated }
            | otherwise        -> Servant.throwError (apiErrorToServerError invalidCsrfError)
        Nothing -> Servant.throwError (apiErrorToServerError unauthorizedError)

lookupAuthenticatedSessionIO ::
       CookieName
    -> StorageRunner
    -> Wai.Request
    -> IO (Either ApiError (SessionToken, AuthenticatedSession))
lookupAuthenticatedSessionIO targetCookieName runner req =
    case extractValidSessionTokenPure targetCookieName (Wai.requestHeaders req) of
        Left apiErr -> pure (Left apiErr)
        Right rawToken -> do
            eLookup <- runStorageWith runner (`lookupValidSession` rawToken)
            case eLookup of
                Right (Just authSess) -> pure (Right (rawToken, authSess))
                Right Nothing         -> pure (Left unauthorizedError)
                Left storageErr       -> do
                    logIfInternalErrorIO storageErr
                    pure (Left (storageErrorToApiError storageErr))

applySlidingExtensionIO ::
       AuthSessionConfig
    -> StorageRunner
    -> Wai.Request
    -> SessionToken
    -> AuthenticatedSession
    -> IO (AuthenticatedSession, Maybe Text)
applySlidingExtensionIO authCfg runner req rawToken authSess = do
    let mClientIp :: Maybe Text
        mClientIp = lookupClientIpFromVault (Wai.vault req)
    (updatedSess, wasExtended) <-
        maybeExtendSessionWithRunnerAndIp authCfg.sessionTtl runner mClientIp authSess
    if wasExtended
        then
            let cookieHdr :: Text
                cookieHdr = buildSessionCookieHeaderWithPath
                    authCfg.cookieName
                    authCfg.cookiePath
                    authCfg.cookieSecureMode
                    (Wai.isSecure req)
                    authCfg.sessionTtl
                    rawToken
            in  pure (updatedSess, Just cookieHdr)
        else pure (updatedSess, Nothing)

maybeExtendSessionWithRunnerAndIp ::
       SessionTtlSeconds
    -> StorageRunner
    -> Maybe Text
    -> AuthenticatedSession
    -> IO (AuthenticatedSession, Bool)
maybeExtendSessionWithRunnerAndIp ttl runner mClientIp authSess = do
    now <- getCurrentTime
    if not (shouldExtendSession ttl now authSess.session)
        then pure (authSess, False)
        else do
            let newExp :: UTCTime
                newExp = addUTCTime (sessionTtlDiffTime ttl) now
            eTouched <- runStorageWith runner $ \ handle ->
                touchSessionWithIpAt handle authSess.session.tokenHash now (Just newExp) mClientIp
            case eTouched of
                Right True ->
                    let updatedSess :: StoredSession
                        updatedSess = authSess.session
                            { lastAccessedAt = now
                            , expiresAt      = newExp
                            , lastSeenIp     = normalizeSessionIp mClientIp <|> authSess.session.lastSeenIp
                            }
                    in  pure (authSess { session = updatedSess }, True)
                _ -> pure (authSess, False)

extractValidSessionTokenPure :: CookieName -> Http.RequestHeaders -> Either ApiError SessionToken
extractValidSessionTokenPure targetCookieName headers =
    case extractSessionTokenFromHeadersWith targetCookieName headers of
        Nothing -> Left unauthorizedError
        Just rawText -> case mkSessionToken rawText of
            Left _      -> Left unauthorizedError
            Right token -> Right token

extractAndValidateCsrfHeaderPure :: Http.RequestHeaders -> Either ApiError CsrfToken
extractAndValidateCsrfHeaderPure headers =
    case lookupAll csrfHeaderName headers of
        [rawBytes] ->
            case TxtEnc.decodeUtf8' (trimAsciiBS rawBytes) of
                Left _ -> Left invalidCsrfError
                Right tokenText -> case mkCsrfToken tokenText of
                    Left _      -> Left invalidCsrfError
                    Right token -> Right token
        _ -> Left invalidCsrfError

lookupAll :: forall k v. Eq k => k -> [(k, v)] -> [v]
lookupAll key = foldr collect []
  where
    collect :: (k, v) -> [v] -> [v]
    collect (k, v) acc
        | k == key  = v : acc
        | otherwise = acc

unauthorizedError :: ApiError
unauthorizedError =
    mkApiError ErrUnauthorized "Authentication required" Nothing

invalidCsrfError :: ApiError
invalidCsrfError =
    mkApiErrorWithReason ErrForbidden ReasonCsrfInvalid "Invalid or missing CSRF token" Nothing

logIfInternalErrorIO :: StorageError -> IO ()
logIfInternalErrorIO storageErr =
    when (isInternalStorageError storageErr) $ do
        now <- getCurrentTime
        writeLogLineStderr (formatErrorLogLine now "auth_storage_error" Nothing Nothing (toText storageErr))
