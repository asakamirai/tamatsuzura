{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Auth.Middleware
    ( -- * 定数・Vault 認証コンテキスト
      csrfHeaderName
    , authUserIdResponseHeaderName
    , PreAuthenticatedContext(..)
    , authContextVaultKey
    , lookupAuthContextFromVault
      -- * HTTPS・Cookie・キャッシュ・Origin・セキュリティヘッダ・認証ミドルウェア
    , isRequestHttps
    , isRequestHttpsWith
    , resolveClientIp
    , resolveClientIpWith
    , normalizeCookieHeadersMiddleware
    , normalizeRequestSecurityMiddleware
    , normalizeRequestSecurityMiddlewareWith
    , noStoreCacheMiddleware
    , securityHeadersMiddleware
    , securityHeadersMiddlewareWith
    , apiSecurityHeadersMiddlewareWith
    , defaultContentSecurityPolicy
    , defaultApiContentSecurityPolicy
    , defaultPermissionsPolicy
    , defaultCrossOriginOpenerPolicy
    , defaultCrossOriginResourcePolicy
    , validateRequestOrigin
    , validateRequestOriginWith
    , originCheckMiddleware
    , originCheckMiddlewareWith
    , authContextMiddleware
      -- * スライディングセッション延長判定
    , slidingExtensionThreshold
    , shouldExtendSession
    , maybeExtendSession
    , maybeExtendSessionWithRunner
    , maybeExtendSessionWithRunnerAndIp
      -- * Servant Cookie セッション＋CSRF 認証ハンドラ
    , sessionAuthHandler
    , sessionAuthHandlerWith
    , sessionAuthHandlerFromVault
    , csrfSessionAuthHandler
    , csrfSessionAuthHandlerWith
    , csrfSessionAuthHandlerFromVault
    ) where

import           Control.Applicative              ((<|>))
import           Control.Monad.IO.Class           (liftIO)
import qualified Data.Aeson                       as Aeson
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import qualified Data.Vault.Lazy                  as Vault
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import           Servant                          (Handler)
import qualified Servant
import           Servant.Server.Experimental.Auth (AuthHandler, mkAuthHandler)
import           System.IO.Unsafe                 (unsafePerformIO)
import           TamaTsuzura.Common.Api           (ApiError(..), ApiErrorCode(..))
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
    ( AuthConfig(..)
    , CookieName
    , PublicOrigin
    , buildSessionCookieHeaderWithPath
    , defaultSessionCookieName
    , extractSessionTokenFromHeadersWith
    , publicOriginHost
    , publicOriginPort
    , publicOriginScheme
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionToken
    , mkSessionToken
    , verifyCsrfToken
    )
import           TamaTsuzura.Server.Logging
    ( formatErrorLogLine
    , lookupClientIpFromVault
    , setClientIpInVault
    , writeLogLineStderr
    )
import           TamaTsuzura.Server.Storage
    ( StorageConfig
    , StorageError(..)
    , StorageRunner(..)
    , runStorageWith
    , storageErrorToApiError
    )
import qualified TamaTsuzura.Server.Storage       as Storage
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , SessionTtlSeconds
    , StoredSession(..)
    , TrustedProxyRange
    , ipMatchesTrustedProxy
    , lookupValidSession
    , normalizeSessionIp
    , parseCanonicalIp
    , sessionTtlDiffTime
    , touchSessionWithIpAt
    )
import           Text.Read                        (readMaybe)

-- | 状態変更リクエストに付与する CSRF トークン HTTP ヘッダ名 (@X-CSRF-Token@)。
csrfHeaderName :: Http.HeaderName
csrfHeaderName = "X-CSRF-Token"

-- | 認証済み API レスポンスへ付与する認証済みユーザー ID ヘッダ名 (@X-TamaTsuzura-User-Id@)。
-- マルチタブでのアカウント切替時にクライアント側が別ユーザー応答の取り込み・IndexedDB 汚染を検知するための多層防御として使用する。
authUserIdResponseHeaderName :: Http.HeaderName
authUserIdResponseHeaderName = "X-TamaTsuzura-User-Id"

-- | WAI 'authContextMiddleware' が認証・CSRF 照合・スライディング延長を完了した結果を
-- 'Wai.vault' 経由で Servant 'AuthHandler' へ渡すための不変コンテキスト (M75 RF-SRV-03)。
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

-- | リクエストの送信元 IP アドレスを解決する (単一ホップ互換ラッパ)。
resolveClientIp :: Bool -> Wai.Request -> Text
resolveClientIp trustProxyHeaders =
    resolveClientIpWith trustProxyHeaders [] Nothing

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮してリクエストの送信元 IP アドレスを解決する。
-- @trustedProxies@ が非空の場合は、直接ピア IP が許可リストに一致するときのみ @X-Forwarded-For@ を信頼し、
-- 右から左へ信頼プロキシ分をストリップした最初の非信頼 IP を実クライアント IP として採用する。
-- @trustedProxies@ が空かつ @trustProxyHeaders == True@ の場合は単一ホップ互換として最右エントリを採用する。
resolveClientIpWith :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Request -> Text
resolveClientIpWith trustProxyHeaders trustedProxies mCgiRemoteAddr req =
    let mDirectPeer :: Maybe Text
        mDirectPeer = resolveDirectPeerIp mCgiRemoteAddr req

        mForwarded :: Maybe Text
        mForwarded
            | shouldTrustProxyHeaders trustProxyHeaders trustedProxies mCgiRemoteAddr req =
                if null trustedProxies
                    then case lastForwardedValue "X-Forwarded-For" (Wai.requestHeaders req) of
                        Just raw -> parseValidatedIp (TxtEnc.decodeLatin1 raw)
                        Nothing  -> Nothing
                    else resolveMultiHopForwardedIp trustedProxies (allForwardedValues "X-Forwarded-For" (Wai.requestHeaders req))
            | otherwise = Nothing
    in  fromMaybe "unknown" (mForwarded <|> mDirectPeer)
  where
    resolveMultiHopForwardedIp :: [TrustedProxyRange] -> [ByteString] -> Maybe Text
    resolveMultiHopForwardedIp proxies entries =
        walkRight Nothing (reverse entries)
      where
        walkRight :: Maybe Text -> [ByteString] -> Maybe Text
        walkRight lastTrusted [] = lastTrusted
        walkRight _ (rawEntry : rest) =
            case parseValidatedIp (TxtEnc.decodeLatin1 rawEntry) of
                Nothing -> Nothing
                Just validIp
                    | ipMatchesTrustedProxy proxies validIp -> walkRight (Just validIp) rest
                    | otherwise                             -> Just validIp

resolveDirectPeerIp :: Maybe Text -> Wai.Request -> Maybe Text
resolveDirectPeerIp mCgiRemoteAddr req =
    (mCgiRemoteAddr >>= parseValidatedIp)
        <|> parseValidatedIp (Txt.pack (show (Wai.remoteHost req)))

shouldTrustProxyHeaders :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Request -> Bool
shouldTrustProxyHeaders False _ _ _ = False
shouldTrustProxyHeaders True [] _ _ = True
shouldTrustProxyHeaders True proxies mCgiRemoteAddr req =
    maybe False (ipMatchesTrustedProxy proxies) (resolveDirectPeerIp mCgiRemoteAddr req)

stripStrictSockAddrPort :: Text -> Maybe Text
stripStrictSockAddrPort raw
    | Txt.isPrefixOf "[" raw =
        -- IPv6: "[::1]" または "[::1]:12345" のみを許容し、閉じ括弧欠落や末尾ゴミを拒否する
        let inner :: Text
            inner = Txt.drop 1 raw
            (hostPart, rest) = Txt.breakOn "]" inner
        in  case Txt.stripPrefix "]" rest of
                Nothing -> Nothing
                Just "" -> Just ("[" <> hostPart <> "]")
                Just afterBracket -> case Txt.stripPrefix ":" afterBracket of
                    Just portPart | isValidPortText portPart -> Just ("[" <> hostPart <> "]")
                    _                                        -> Nothing
    | Txt.count ":" raw == 1 =
        -- IPv4:port: "127.0.0.1:12345" -> ポート部が有効な 0..65535 の数値である場合のみ除去する
        let (hostPart, rest) = Txt.breakOn ":" raw
            portPart :: Text
            portPart = Txt.drop 1 rest
        in  if isValidPortText portPart
                then Just hostPart
                else Nothing
    | otherwise =
        -- Bare IPv4 or bare IPv6 (e.g. "2001:db8::1")
        Just raw

isValidPortText :: Text -> Bool
isValidPortText p =
    not (Txt.null p)
        && Txt.length p <= 5
        && Txt.all Char.isDigit p
        && case readMaybe (Txt.unpack p) :: Maybe Int of
            Just n  -> n >= 0 && n <= 65535
            Nothing -> False

parseValidatedIp :: Text -> Maybe Text
parseValidatedIp raw =
    let stripped :: Text
        stripped = Txt.strip raw
    in  if Txt.null stripped || Txt.length stripped > 72
            then Nothing
            else do
                candidate <- stripStrictSockAddrPort stripped
                parseCanonicalIp candidate

-- | リクエストが HTTPS 経由であるかを判定する (単一ホップ互換ラッパ)。
isRequestHttps :: Bool -> Wai.Request -> Bool
isRequestHttps trustProxyHeaders =
    isRequestHttpsWith trustProxyHeaders [] Nothing

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮してリクエストが HTTPS 経由であるかを判定する。
-- @X-Forwarded-Proto@ の参照は信頼プロキシからの接続時に限定し、最右エントリを採用する。
isRequestHttpsWith :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Request -> Bool
isRequestHttpsWith trustProxyHeaders trustedProxies mCgiRemoteAddr req
    | Wai.isSecure req = True
    | shouldTrustProxyHeaders trustProxyHeaders trustedProxies mCgiRemoteAddr req =
        case lastForwardedValue "X-Forwarded-Proto" (Wai.requestHeaders req) of
            Just proto -> asciiLowerBS proto == "https"
            Nothing    -> False
    | otherwise = False

-- | HTTP/2 (RFC 9113 §8.2.3) 等で複数の @Cookie@ ヘッダへ分割送信されたリクエストを
-- @"; "@ で単一の @Cookie@ ヘッダへ結合するミドルウェア。
-- Servant の @Header "Cookie"@ 抽出 (先頭 1 件参照) を含むすべての経路で
-- 全 Cookie を漏れなく解釈できるようにする。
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

-- | リバースプロキシ設定を考慮した HTTPS 判定結果と信頼済みクライアント IP を
-- リクエストへ正規化するミドルウェア (単一ホップ互換ラッパ)。
normalizeRequestSecurityMiddleware :: Bool -> Wai.Middleware
normalizeRequestSecurityMiddleware trustProxyHeaders =
    normalizeRequestSecurityMiddlewareWith trustProxyHeaders [] Nothing

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮して HTTPS 判定結果と信頼済みクライアント IP を
-- リクエストへ正規化するミドルウェア。クライアント IP は合成 HTTP ヘッダではなく 'Wai.vault' へ
-- 直接格納するため、外部リクエストヘッダによる偽装は構造的に不可能 (M75 RF-SRV-03)。
normalizeRequestSecurityMiddlewareWith :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Middleware
normalizeRequestSecurityMiddlewareWith trustProxyHeaders trustedProxies mCgiRemoteAddr app req =
    let resolvedIp :: Text
        resolvedIp = resolveClientIpWith trustProxyHeaders trustedProxies mCgiRemoteAddr req

        normalizedReq :: Wai.Request
        normalizedReq = setClientIpInVault resolvedIp req
            { Wai.isSecure = isRequestHttpsWith trustProxyHeaders trustedProxies mCgiRemoteAddr req
            }
    in  app normalizedReq

-- | すべての API レスポンスへ @Cache-Control: no-store@ を付与するミドルウェア。
-- セッション Cookie・CSRF トークンおよび認証済みユーザーの個人文書が中間プロキシや
-- ブラウザキャッシュへ残留するのを防ぐ。
noStoreCacheMiddleware :: Wai.Middleware
noStoreCacheMiddleware app req respond =
    app req $ \ res ->
        let headers :: Http.ResponseHeaders
            headers = Wai.responseHeaders res
        in  case lookup Http.hCacheControl headers of
                Just _  -> respond res
                Nothing -> respond (Wai.mapResponseHeaders (("Cache-Control", "no-store") :) res)

-- | 既定の Web アプリ向け Content-Security-Policy (GHC Wasm 実行に必要な @'wasm-unsafe-eval'@ を許可しつつ
-- 外部スクリプト・インラインイベントハンドラ・フレーム・プラグインを遮断し、Trusted Types で DOM XSS シンクを封鎖する)。
defaultContentSecurityPolicy :: ByteString
defaultContentSecurityPolicy =
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; script-src-attr 'none'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; worker-src 'self'; frame-src 'none'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'; require-trusted-types-for 'script'; trusted-types tamatsuzura-sw"

-- | API レスポンス (@/api/*@) 向けの厳格な Content-Security-Policy。
-- JSON 応答上でのスクリプト実行・リソース読み込み・フレーム埋め込みを全面禁止する。
defaultApiContentSecurityPolicy :: ByteString
defaultApiContentSecurityPolicy =
    "default-src 'none'; frame-ancestors 'none'"

-- | 既定の @Permissions-Policy@ ヘッダ値 (カメラ・マイク・位置情報・決済 API を全面禁止する)。
defaultPermissionsPolicy :: ByteString
defaultPermissionsPolicy =
    "camera=(), microphone=(), geolocation=(), payment=()"

-- | 既定の @Cross-Origin-Opener-Policy@ ヘッダ値 (他オリジンウィンドウとのブラウジングコンテキスト分離)。
defaultCrossOriginOpenerPolicy :: ByteString
defaultCrossOriginOpenerPolicy = "same-origin"

-- | 既定の @Cross-Origin-Resource-Policy@ ヘッダ値 (他オリジンからのリソース埋込・読込を遮断)。
defaultCrossOriginResourcePolicy :: ByteString
defaultCrossOriginResourcePolicy = "same-origin"

-- | 既定設定 (@includeSubDomains@ 無効) で基本的なセキュリティヘッダを付与するミドルウェア。
securityHeadersMiddleware :: Wai.Middleware
securityHeadersMiddleware = securityHeadersMiddlewareWith False

-- | すべての HTTP レスポンスへ基本的なセキュリティヘッダ (Web アプリ向け CSP, Permissions-Policy,
-- X-Content-Type-Options, X-Frame-Options, Referrer-Policy、および HTTPS 時の HSTS) を付与する。
-- 共有ホスティングでの他サブドメイン副作用を防ぐため、@includeSubDomains@ は明示指定時のみ付与する。
securityHeadersMiddlewareWith :: Bool -> Wai.Middleware
securityHeadersMiddlewareWith = securityHeadersMiddlewareForPolicy defaultContentSecurityPolicy

-- | API レスポンス向けに厳格 CSP (@defaultApiContentSecurityPolicy@) と基本セキュリティヘッダを付与するミドルウェア。
apiSecurityHeadersMiddlewareWith :: Bool -> Wai.Middleware
apiSecurityHeadersMiddlewareWith = securityHeadersMiddlewareForPolicy defaultApiContentSecurityPolicy

securityHeadersMiddlewareForPolicy :: ByteString -> Bool -> Wai.Middleware
securityHeadersMiddlewareForPolicy cspPolicy includeSubDomains app req respond =
    app req $ \ res ->
        respond (Wai.mapResponseHeaders addMissingHeaders res)
  where
    hstsValue :: ByteString
    hstsValue =
        if includeSubDomains
            then "max-age=31536000; includeSubDomains"
            else "max-age=31536000"

    baseHeaders :: Http.ResponseHeaders
    baseHeaders =
        [ ("Content-Security-Policy", cspPolicy)
        , ("Permissions-Policy", defaultPermissionsPolicy)
        , ("Cross-Origin-Opener-Policy", defaultCrossOriginOpenerPolicy)
        , ("Cross-Origin-Resource-Policy", defaultCrossOriginResourcePolicy)
        , ("X-Content-Type-Options", "nosniff")
        , ("X-Frame-Options", "DENY")
        , ("Referrer-Policy", "no-referrer")
        ] <> [("Strict-Transport-Security", hstsValue) | Wai.isSecure req]

    addMissingHeaders :: Http.ResponseHeaders -> Http.ResponseHeaders
    addMissingHeaders existing =
        foldr
            (\ hdr@(name, _) acc -> case lookup name acc of
                Just _  -> acc
                Nothing -> hdr : acc
            )
            existing
            baseHeaders

-- | 状態変更メソッドに対する @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証を行う純粋関数 (互換ラッパ)。
validateRequestOrigin :: Bool -> Wai.Request -> Either ApiError ()
validateRequestOrigin trustProxyHeaders =
    validateRequestOriginWith trustProxyHeaders [] Nothing Nothing

-- | 信頼プロキシ許可リスト・明示的公開オリジン (@TAMATSUZURA_PUBLIC_ORIGIN@)・CGI @REMOTE_ADDR@ を考慮して
-- 状態変更メソッド (@POST@ / @PUT@ / @DELETE@ / @PATCH@ 等) に対する @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証を行う。
validateRequestOriginWith ::
       Bool
    -> [TrustedProxyRange]
    -> Maybe PublicOrigin
    -> Maybe Text
    -> Wai.Request
    -> Either ApiError ()
validateRequestOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req
    | isSafeHttpMethod (Wai.requestMethod req) = Right ()
    | otherwise = do
        checkFetchSite headers
        case lookupAll "Origin" headers of
            [] -> checkOptionalReferer headers
            [rawOrigin] -> do
                originVal <- parseOriginHeader rawOrigin
                targetVal <- resolveTargetOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req
                if originVal == targetVal
                    then Right ()
                    else Left (forbiddenError "Request Origin does not match target origin")
            _ -> Left (forbiddenError "Multiple Origin headers are not allowed")
  where
    headers :: Http.RequestHeaders
    headers = Wai.requestHeaders req

    checkFetchSite :: Http.RequestHeaders -> Either ApiError ()
    checkFetchSite hdrs = case lookupAll "Sec-Fetch-Site" hdrs of
        [] -> Right ()
        [rawVal] ->
            let lowered :: ByteString
                lowered = asciiLowerBS (trimAsciiBS rawVal)
            in  if lowered == "same-origin" || lowered == "none"
                    then Right ()
                    else Left (forbiddenError "Cross-site or same-site request blocked by Fetch Metadata")
        _ -> Left (forbiddenError "Multiple Sec-Fetch-Site headers are not allowed")

    checkOptionalReferer :: Http.RequestHeaders -> Either ApiError ()
    checkOptionalReferer hdrs = case lookupAll Http.hReferer hdrs of
        [] -> Right ()
        [rawRef] -> do
            refOrigin <- parseRefererOrigin rawRef
            targetVal <- resolveTargetOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req
            if refOrigin == targetVal
                then Right ()
                else Left (forbiddenError "Request Referer origin does not match target origin")
        _ -> Left (forbiddenError "Multiple Referer headers are not allowed")

-- | 'validateRequestOrigin' を WAI ミドルウェアとして適用する (互換ラッパ)。
originCheckMiddleware :: Bool -> Wai.Middleware
originCheckMiddleware trustProxyHeaders =
    originCheckMiddlewareWith trustProxyHeaders [] Nothing Nothing

-- | 'validateRequestOriginWith' を WAI ミドルウェアとして適用し、不一致時は即座に
-- HTTP 403 Forbidden の構造化 JSON 'ApiError' を返す。
originCheckMiddlewareWith :: Bool -> [TrustedProxyRange] -> Maybe PublicOrigin -> Maybe Text -> Wai.Middleware
originCheckMiddlewareWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr app req respond =
    case validateRequestOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req of
        Right ()     -> app req respond
        Left apiErr  ->
            respond $
                Wai.responseLBS
                    Http.status403
                    [(Http.hContentType, jsonContentType)]
                    (Aeson.encode apiErr)

-- | スライディングセッション延長を発動させる最小経過時間 (TTL の 1/4。最小 TTL 60 秒時は 15 秒)。
-- 認証済み GET リクエストのたびに書き込みロックを取得しないようスロットリングしつつ、
-- 極短 TTL (60〜240 秒) でも失効前に確実に延長が発動するようにする。
slidingExtensionThreshold :: SessionTtlSeconds -> NominalDiffTime
slidingExtensionThreshold ttl = sessionTtlDiffTime ttl / 4

-- | 最終アクセス時刻からの経過時間が閾値以上に達しているか判定する純粋関数。
shouldExtendSession :: SessionTtlSeconds -> UTCTime -> StoredSession -> Bool
shouldExtendSession ttl now sess =
    diffUTCTime now sess.lastAccessedAt >= slidingExtensionThreshold ttl

-- | ルート属性表 ('resolveApiRoutePolicy') でゲートされた WAI 認証コンテキストミドルウェア (M75 RF-SRV-03)。
-- 未認証ルート (@/api/health@・@/api/auth/login@・@/api/public/*@) や未一致ルート (404/405 対象) では
-- DB 照合を一切行わずに通過させ、認証必須ルートでのみセッション検証・CSRF 照合・スライディング延長・
-- 'Wai.vault' 格納・@Set-Cookie@ / 2xx @X-TamaTsuzura-User-Id@ 応答ヘッダ付与を 'IORef' なしで完結させる。
authContextMiddleware :: AuthConfig -> StorageRunner -> Wai.Middleware
authContextMiddleware authCfg runner app req respond =
    let policy :: ApiRoutePolicy
        policy = resolveApiRoutePolicy (Wai.requestMethod req) (normalizedRequestPathSegments req)
    in  case policy.authMode of
            RouteAuthNone ->
                app req respond
            RouteAuthSession ->
                authenticateAndDispatch policy False
            RouteAuthSessionCsrf ->
                authenticateAndDispatch policy True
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
        in  if policy.emitAuthUserIdHeader && statusCodeVal >= 200 && statusCodeVal < 300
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
-- Vault 未格納時は fail-closed で 401 を返す。
sessionAuthHandlerFromVault :: AuthHandler Wai.Request SessionAuthContext
sessionAuthHandlerFromVault = mkAuthHandler $ \ req ->
    case lookupAuthContextFromVault (Wai.vault req) of
        Just ctx -> pure SessionAuthContext { authenticated = ctx.authenticated }
        Nothing  -> Servant.throwError (apiErrorToServerError unauthorizedError)

-- | 'authContextMiddleware' が 'Wai.vault' へ格納した CSRF 検証済みセッションを取り出す状態変更向けハンドラ。
-- Vault 未格納時は 401、CSRF 未検証時は fail-closed で 403 を返す。
csrfSessionAuthHandlerFromVault :: AuthHandler Wai.Request CsrfVerifiedSession
csrfSessionAuthHandlerFromVault = mkAuthHandler $ \ req ->
    case lookupAuthContextFromVault (Wai.vault req) of
        Just ctx
            | ctx.csrfVerified -> pure CsrfVerifiedSession { authenticated = ctx.authenticated }
            | otherwise        -> Servant.throwError (apiErrorToServerError invalidCsrfError)
        Nothing -> Servant.throwError (apiErrorToServerError unauthorizedError)

-- | 読み取り専用エンドポイント向けの既定 Cookie 名 Servant Cookie セッション認証ハンドラ。
sessionAuthHandler :: StorageConfig -> AuthHandler Wai.Request SessionAuthContext
sessionAuthHandler = sessionAuthHandlerWith defaultSessionCookieName

-- | 読み取り専用エンドポイント向けの指定 Cookie 名 Servant Cookie セッション認証ハンドラ。
-- SQLite の読み取り専用トランザクション ('lookupValidSession') のみを用い、
-- 認証済み GET リクエストで書き込みロックを取得しない。
sessionAuthHandlerWith :: CookieName -> StorageConfig -> AuthHandler Wai.Request SessionAuthContext
sessionAuthHandlerWith targetCookieName storageCfg = mkAuthHandler $ \ req -> do
    authSess <- authenticateSessionRequest targetCookieName storageCfg req
    pure SessionAuthContext
        { authenticated = authSess
        }

-- | 状態変更エンドポイント向けの既定 Cookie 名 Servant Cookie セッション＋CSRF トークン認証ハンドラ。
csrfSessionAuthHandler :: StorageConfig -> AuthHandler Wai.Request CsrfVerifiedSession
csrfSessionAuthHandler = csrfSessionAuthHandlerWith defaultSessionCookieName

-- | 状態変更エンドポイント向けの指定 Cookie 名 Servant Cookie セッション＋CSRF トークン認証ハンドラ。
-- 先にセッション Cookie を検証 (失敗時 401) し、続いて @X-CSRF-Token@ ヘッダを
-- 定数時間比較 ('verifyCsrfToken') で照合 (失敗時 403) する。
csrfSessionAuthHandlerWith :: CookieName -> StorageConfig -> AuthHandler Wai.Request CsrfVerifiedSession
csrfSessionAuthHandlerWith targetCookieName storageCfg = mkAuthHandler $ \ req -> do
    authSess <- authenticateSessionRequest targetCookieName storageCfg req
    providedCsrf <- either (Servant.throwError . apiErrorToServerError) pure (extractAndValidateCsrfHeaderPure (Wai.requestHeaders req))
    if verifyCsrfToken authSess.session.csrfToken providedCsrf
        then pure CsrfVerifiedSession
            { authenticated = authSess
            }
        else Servant.throwError (apiErrorToServerError invalidCsrfError)

authenticateSessionRequest ::
       CookieName
    -> StorageConfig
    -> Wai.Request
    -> Handler AuthenticatedSession
authenticateSessionRequest targetCookieName storageCfg req = do
    eAuth <- liftIO $ lookupAuthenticatedSessionIO
        targetCookieName
        StorageRunner { runWithStorage = Storage.withStorage storageCfg }
        req
    either (Servant.throwError . apiErrorToServerError) (pure . snd) eAuth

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
       AuthConfig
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

-- | 最終アクセス時刻が閾値以上古い場合にのみベストエフォートで 'touchSessionAt' を実行し、
-- 延長されたセッションと延長有無フラグを返す。SQLite の一時的なロック競合時は延長をスキップして
-- 元の有効セッションを維持する (WAL 読み取り可用性を損なわない)。
maybeExtendSession ::
       SessionTtlSeconds
    -> StorageConfig
    -> AuthenticatedSession
    -> IO (AuthenticatedSession, Bool)
maybeExtendSession ttl storageCfg =
    maybeExtendSessionWithRunner ttl StorageRunner { runWithStorage = Storage.withStorage storageCfg }

-- | 既存の 'StorageRunner' を再利用してスライディングセッション延長を行う。
maybeExtendSessionWithRunner ::
       SessionTtlSeconds
    -> StorageRunner
    -> AuthenticatedSession
    -> IO (AuthenticatedSession, Bool)
maybeExtendSessionWithRunner ttl runner =
    maybeExtendSessionWithRunnerAndIp ttl runner Nothing

-- | 既存の 'StorageRunner' と任意の送信元 IP を用いてスライディングセッション延長を行う。
-- 延長成功時は @last_accessed_at@・@expires_at@ に加えて @last_seen_ip@ も最新 IP へ更新する。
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

data NormalizedOrigin = NormalizedOrigin
    { scheme :: !ByteString
    , host   :: !ByteString
    , port   :: !Int
    } deriving (Eq, Show)

resolveTargetOriginWith ::
       Bool
    -> [TrustedProxyRange]
    -> Maybe PublicOrigin
    -> Maybe Text
    -> Wai.Request
    -> Either ApiError NormalizedOrigin
resolveTargetOriginWith _ _ (Just pubOrigin) _ _ =
    Right NormalizedOrigin
        { scheme = publicOriginScheme pubOrigin
        , host   = publicOriginHost pubOrigin
        , port   = publicOriginPort pubOrigin
        }
resolveTargetOriginWith trustProxyHeaders trustedProxies Nothing mCgiRemoteAddr req = do
    let proxyTrusted :: Bool
        proxyTrusted = shouldTrustProxyHeaders trustProxyHeaders trustedProxies mCgiRemoteAddr req

        schemeVal :: ByteString
        schemeVal = if isRequestHttpsWith trustProxyHeaders trustedProxies mCgiRemoteAddr req then "https" else "http"

        mDirectHost :: Maybe ByteString
        mDirectHost =
            Wai.requestHeaderHost req <|> lookup Http.hHost (Wai.requestHeaders req)

        mHostRaw :: Maybe ByteString
        mHostRaw =
            if proxyTrusted
                then lastForwardedValue "X-Forwarded-Host" (Wai.requestHeaders req) <|> mDirectHost
                else mDirectHost
    case mHostRaw of
        Nothing      -> Left (forbiddenError "Missing Host header for origin verification")
        Just hostRaw -> do
            let trimmedHost :: ByteString
                trimmedHost = trimAsciiBS hostRaw
            origin <- parseAuthorityOrigin schemeVal trimmedHost
            if proxyTrusted && not (authorityHasExplicitPort trimmedHost)
                then case lastForwardedValue "X-Forwarded-Port" (Wai.requestHeaders req) of
                    Nothing -> Right origin
                    Just rawPort -> case parseForwardedPort rawPort of
                        Nothing   -> Left (forbiddenError "Malformed X-Forwarded-Port header")
                        Just port -> Right origin { port = port }
                else Right origin
  where
    authorityHasExplicitPort :: ByteString -> Bool
    authorityHasExplicitPort auth =
        case BS8.uncons auth of
            Just ('[', _) ->
                let (_, rest) = BS8.break (== ']') auth
                in  BS8.isPrefixOf "]:" rest
            _ -> BS8.elem ':' auth

    parseForwardedPort :: ByteString -> Maybe Int
    parseForwardedPort raw =
        let trimmed :: ByteString
            trimmed = trimAsciiBS raw
        in  if BS.null trimmed || BS.length trimmed > 5 || not (BS8.all Char.isDigit trimmed)
                then Nothing
                else case readMaybe (BS8.unpack trimmed) :: Maybe Integer of
                    Just p | p >= 1 && p <= 65535 -> Just (fromIntegral p)
                    _                             -> Nothing

parseOriginHeader :: ByteString -> Either ApiError NormalizedOrigin
parseOriginHeader raw =
    let trimmed :: ByteString
        trimmed = trimAsciiBS raw
    in  if asciiLowerBS trimmed == "null"
            then Left (forbiddenError "Opaque Origin \"null\" is not allowed")
            else parseSchemeAndAuthority trimmed

parseRefererOrigin :: ByteString -> Either ApiError NormalizedOrigin
parseRefererOrigin raw =
    let trimmed :: ByteString
        trimmed = trimAsciiBS raw
    in  case splitScheme trimmed of
            Nothing -> Left (forbiddenError "Malformed Referer header")
            Just (schemeVal, rest) ->
                let authority :: ByteString
                    authority = BS8.takeWhile (\ ch -> ch /= '/' && ch /= '?' && ch /= '#') rest
                in  parseAuthorityOrigin schemeVal authority

parseSchemeAndAuthority :: ByteString -> Either ApiError NormalizedOrigin
parseSchemeAndAuthority raw =
    case splitScheme raw of
        Nothing -> Left (forbiddenError "Malformed Origin header")
        Just (schemeVal, authority)
            | BS8.any (\ ch -> ch == '/' || ch == '?' || ch == '#') authority ->
                Left (forbiddenError "Origin header must not contain a path or query")
            | otherwise ->
                parseAuthorityOrigin schemeVal authority

splitScheme :: ByteString -> Maybe (ByteString, ByteString)
splitScheme raw =
    let (schemeRaw, rest) = BS.breakSubstring "://" raw
    in  if BS.null rest
            then Nothing
            else
                let lowered :: ByteString
                    lowered = asciiLowerBS schemeRaw
                in  if lowered == "http" || lowered == "https"
                        then Just (lowered, BS.drop 3 rest)
                        else Nothing

parseAuthorityOrigin :: ByteString -> ByteString -> Either ApiError NormalizedOrigin
parseAuthorityOrigin schemeVal authority
    | BS.null authority || BS8.elem '@' authority || BS8.any Char.isSpace authority =
        Left (forbiddenError "Malformed host authority in origin verification")
    | otherwise =
        case BS8.uncons authority of
            Just ('[', _) -> parseIpv6Authority schemeVal authority
            _             -> parseHostPortAuthority schemeVal authority

parseIpv6Authority :: ByteString -> ByteString -> Either ApiError NormalizedOrigin
parseIpv6Authority schemeVal authority =
    let (hostInside, rest) = BS8.break (== ']') authority
    in  case BS8.uncons rest of
            Nothing -> Left (forbiddenError "Unterminated IPv6 literal in host")
            Just (']', afterBracket) ->
                let hostLit :: ByteString
                    hostLit = asciiLowerBS (hostInside <> "]")
                in  if BS.length hostLit <= 2
                        then Left (forbiddenError "Empty IPv6 literal in host")
                        else case BS8.uncons afterBracket of
                            Nothing -> Right NormalizedOrigin
                                { scheme = schemeVal
                                , host   = hostLit
                                , port   = defaultPortForScheme schemeVal
                                }
                            Just (':', portRaw) -> do
                                portVal <- parseStrictPort portRaw
                                Right NormalizedOrigin
                                    { scheme = schemeVal
                                    , host   = hostLit
                                    , port   = portVal
                                    }
                            _ -> Left (forbiddenError "Malformed port suffix after IPv6 host")
            _ -> Left (forbiddenError "Malformed IPv6 host")

parseHostPortAuthority :: ByteString -> ByteString -> Either ApiError NormalizedOrigin
parseHostPortAuthority schemeVal authority =
    let (hostRaw, portPart) = BS8.break (== ':') authority
        loweredHost :: ByteString
        loweredHost = asciiLowerBS hostRaw
    in  if BS.null loweredHost
            then Left (forbiddenError "Empty host in origin verification")
            else case BS8.uncons portPart of
                Nothing -> Right NormalizedOrigin
                    { scheme = schemeVal
                    , host   = loweredHost
                    , port   = defaultPortForScheme schemeVal
                    }
                Just (':', portRaw) -> do
                    portVal <- parseStrictPort portRaw
                    Right NormalizedOrigin
                        { scheme = schemeVal
                        , host   = loweredHost
                        , port   = portVal
                        }
                _ -> Left (forbiddenError "Malformed host port")

parseStrictPort :: ByteString -> Either ApiError Int
parseStrictPort raw
    | BS.null raw || not (BS8.all Char.isDigit raw) =
        Left (forbiddenError "Malformed port in origin verification")
    | otherwise =
        case readMaybe (BS8.unpack raw) :: Maybe Integer of
            Just n | n >= 1 && n <= 65535 -> Right (fromInteger n)
            _                             -> Left (forbiddenError "Port out of range in origin verification")

defaultPortForScheme :: ByteString -> Int
defaultPortForScheme "https" = 443
defaultPortForScheme _       = 80

isSafeHttpMethod :: Http.Method -> Bool
isSafeHttpMethod method =
    method == Http.methodGet
        || method == Http.methodHead
        || method == Http.methodOptions
        || method == Http.methodTrace

-- | @X-Forwarded-*@ ヘッダ列からカンマ区切りの非空エントリ一覧を左→右順で抽出する。
allForwardedValues :: Http.HeaderName -> Http.RequestHeaders -> [ByteString]
allForwardedValues hdrName hdrs =
    concatMap
        (filter (not . BS.null) . map trimAsciiBS . BS8.split ',')
        (lookupAll hdrName hdrs)

-- | リバースプロキシが末尾へ追記する @X-Forwarded-*@ ヘッダ列から最右の非空エントリを抽出する。
-- クライアントが左端へ偽装値を挿入していても、直近プロキシが付与した右端の値を優先する。
lastForwardedValue :: Http.HeaderName -> Http.RequestHeaders -> Maybe ByteString
lastForwardedValue hdrName hdrs =
    case reverse (allForwardedValues hdrName hdrs) of
        (p : _) -> Just p
        []      -> Nothing

lookupAll :: forall k v. Eq k => k -> [(k, v)] -> [v]
lookupAll key = foldr collect []
  where
    collect :: (k, v) -> [v] -> [v]
    collect (k, v) acc
        | k == key  = v : acc
        | otherwise = acc

asciiLowerBS :: ByteString -> ByteString
asciiLowerBS = BS8.map toLowerAscii
  where
    toLowerAscii :: Char -> Char
    toLowerAscii ch
        | Char.isAsciiUpper ch = Char.toLower ch
        | otherwise            = ch

trimAsciiBS :: ByteString -> ByteString
trimAsciiBS = BS8.dropWhileEnd isAsciiSpace . BS8.dropWhile isAsciiSpace
  where
    isAsciiSpace :: Char -> Bool
    isAsciiSpace ch = ch == ' ' || ch == '\t' || (Char.isAscii ch && Char.isSpace ch)

unauthorizedError :: ApiError
unauthorizedError = ApiError
    { code    = ErrUnauthorized
    , message = "Authentication required"
    , field   = Nothing
    }

invalidCsrfError :: ApiError
invalidCsrfError = ApiError
    { code    = ErrForbidden
    , message = "Invalid or missing CSRF token"
    , field   = Nothing
    }

forbiddenError :: Text -> ApiError
forbiddenError msg = ApiError
    { code    = ErrForbidden
    , message = msg
    , field   = Nothing
    }

logIfInternalErrorIO :: StorageError -> IO ()
logIfInternalErrorIO storageErr = case storageErr of
    UnsupportedSchemaVersion{} -> logStderr storageErr
    CorruptedData{}            -> logStderr storageErr
    SqliteOperationError{}     -> logStderr storageErr
    StoragePoolTimeout{}       -> logStderr storageErr
    _                          -> pure ()
  where
    logStderr :: StorageError -> IO ()
    logStderr err = do
        -- CGI 環境では stdout が HTTP レスポンス本体となるため、診断ログは必ず stderr へ構造化 JSONL で出力する
        now <- getCurrentTime
        writeLogLineStderr (formatErrorLogLine now "auth_storage_error" Nothing Nothing (toText err))
