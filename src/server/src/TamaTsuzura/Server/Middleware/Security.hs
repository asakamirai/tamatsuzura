{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Middleware.Security
    ( -- * クライアント IP・HTTPS 判定
      isRequestHttps
    , isRequestHttpsWith
    , resolveClientIp
    , resolveClientIpWith
    , normalizeRequestSecurityMiddlewareWith
      -- * セキュリティヘッダ・キャッシュ・公開 robots
    , noStoreCacheMiddleware
    , securityHeadersMiddlewareWith
    , apiSecurityHeadersMiddlewareWith
    , publicRobotsHeaderMiddleware
    , defaultContentSecurityPolicy
    , defaultApiContentSecurityPolicy
    , defaultPermissionsPolicy
    , defaultCrossOriginOpenerPolicy
    , defaultCrossOriginResourcePolicy
      -- * Origin / Referer / Fetch Metadata 検証
    , validateRequestOrigin
    , validateRequestOriginWith
    , originCheckMiddlewareWith
    ) where

import           Control.Applicative             ((<|>))
import qualified Data.Aeson                      as Aeson
import           Data.ByteString                 (ByteString)
import qualified Data.ByteString.Char8           as BS8
import qualified Data.Char                       as Char
import           Data.Maybe                      (fromMaybe)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import qualified Network.HTTP.Types              as Http
import qualified Network.Wai                     as Wai
import           TamaTsuzura.Common.Api
    ( ApiError
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , mkApiErrorWithReason
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Server.Api
    ( ApiRoutePolicy(..)
    , jsonContentType
    , normalizedRequestPathSegments
    , resolveApiRoutePolicy
    )
import           TamaTsuzura.Server.Logging      (setClientIpInVault)
import           TamaTsuzura.Server.Origin
    ( PublicOrigin
    , parseAuthorityOriginBytes
    , parseOriginHeaderBytes
    , parseRefererOriginBytes
    , parseStrictPortBytes
    , withPublicOriginPort
    )
import           TamaTsuzura.Server.Storage.Auth
    ( TrustedProxyRange
    , ipMatchesTrustedProxy
    , parseCanonicalIp
    )
import           TamaTsuzura.Server.TextUtil     (asciiLowerBS, trimAsciiBS)
import           Text.Read                       (readMaybe)

-- | リクエストの送信元 IP アドレスを解決する (単一ホップ互換ラッパ)。
resolveClientIp :: Bool -> Wai.Request -> Text
resolveClientIp trustProxyHeaders =
    resolveClientIpWith trustProxyHeaders [] Nothing

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮してリクエストの送信元 IP アドレスを解決する。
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

-- | リクエストが HTTPS 経由であるかを判定する (単一ホップ互換ラッパ)。
isRequestHttps :: Bool -> Wai.Request -> Bool
isRequestHttps trustProxyHeaders =
    isRequestHttpsWith trustProxyHeaders [] Nothing

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮してリクエストが HTTPS 経由であるかを判定する。
isRequestHttpsWith :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Request -> Bool
isRequestHttpsWith trustProxyHeaders trustedProxies mCgiRemoteAddr req
    | Wai.isSecure req = True
    | shouldTrustProxyHeaders trustProxyHeaders trustedProxies mCgiRemoteAddr req =
        case lastForwardedValue "X-Forwarded-Proto" (Wai.requestHeaders req) of
            Just proto -> asciiLowerBS proto == "https"
            Nothing    -> False
    | otherwise = False

-- | 信頼プロキシ許可リストおよび CGI @REMOTE_ADDR@ を考慮して HTTPS 判定結果と信頼済みクライアント IP を
-- リクエストへ正規化するミドルウェア。クライアント IP は 'Wai.vault' へ格納する。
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
noStoreCacheMiddleware :: Wai.Middleware
noStoreCacheMiddleware app req respond =
    app req $ \ res ->
        let headers :: Http.ResponseHeaders
            headers = Wai.responseHeaders res
        in  case lookup Http.hCacheControl headers of
                Just _  -> respond res
                Nothing -> respond (Wai.mapResponseHeaders (("Cache-Control", "no-store") :) res)

-- | 既定の Web アプリ向け Content-Security-Policy。
defaultContentSecurityPolicy :: ByteString
defaultContentSecurityPolicy =
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; script-src-attr 'none'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; worker-src 'self'; frame-src 'none'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'; require-trusted-types-for 'script'; trusted-types tamatsuzura-sw"

-- | API レスポンス (@/api/*@) 向けの厳格な Content-Security-Policy。
defaultApiContentSecurityPolicy :: ByteString
defaultApiContentSecurityPolicy =
    "default-src 'none'; frame-ancestors 'none'"

-- | 既定の @Permissions-Policy@ ヘッダ値。
defaultPermissionsPolicy :: ByteString
defaultPermissionsPolicy =
    "camera=(), microphone=(), geolocation=(), payment=()"

-- | 既定の @Cross-Origin-Opener-Policy@ ヘッダ値。
defaultCrossOriginOpenerPolicy :: ByteString
defaultCrossOriginOpenerPolicy = "same-origin"

-- | 既定の @Cross-Origin-Resource-Policy@ ヘッダ値。
defaultCrossOriginResourcePolicy :: ByteString
defaultCrossOriginResourcePolicy = "same-origin"

-- | Web アプリ向け CSP と基本セキュリティヘッダを付与するミドルウェア。
securityHeadersMiddlewareWith :: Bool -> Wai.Middleware
securityHeadersMiddlewareWith = securityHeadersMiddlewareForPolicy defaultContentSecurityPolicy

-- | API レスポンス向けに厳格 CSP と基本セキュリティヘッダを付与するミドルウェア。
apiSecurityHeadersMiddlewareWith :: Bool -> Wai.Middleware
apiSecurityHeadersMiddlewareWith = securityHeadersMiddlewareForPolicy defaultApiContentSecurityPolicy

-- | 未認証公開 API (@/api/public/*@) のすべてのレスポンスへ @X-Robots-Tag: noindex, nofollow@ を付与する。
publicRobotsHeaderMiddleware :: Wai.Middleware
publicRobotsHeaderMiddleware app req respond =
    app req $ \ res ->
        let policy :: ApiRoutePolicy
            policy = resolveApiRoutePolicy (Wai.requestMethod req) (normalizedRequestPathSegments req)
        in  if policy.publicRobotsNoIndex
                then
                    let hasRobots :: Bool
                        hasRobots = any (\ (name, _) -> name == "X-Robots-Tag") (Wai.responseHeaders res)
                    in  if hasRobots
                            then respond res
                            else respond (Wai.mapResponseHeaders (("X-Robots-Tag", "noindex, nofollow") :) res)
                else respond res

-- | 状態変更メソッドに対する @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証を行う純粋関数 (互換ラッパ)。
validateRequestOrigin :: Bool -> Wai.Request -> Either ApiError ()
validateRequestOrigin trustProxyHeaders =
    validateRequestOriginWith trustProxyHeaders [] Nothing Nothing

-- | 信頼プロキシ許可リスト・明示的公開オリジン・CGI @REMOTE_ADDR@ を考慮して
-- 状態変更メソッドに対する @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証を行う。
-- 単一の厳格 Origin パーサ ('TamaTsuzura.Server.Origin') を利用し、
-- 先頭ゼロポート拒否・IPv6 RFC 5952 正規化を一貫適用する。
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
                originVal <- either (Left . forbiddenError . toText) Right (parseOriginHeaderBytes rawOrigin)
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
            refOrigin <- either (Left . forbiddenError . toText) Right (parseRefererOriginBytes rawRef)
            targetVal <- resolveTargetOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req
            if refOrigin == targetVal
                then Right ()
                else Left (forbiddenError "Request Referer origin does not match target origin")
        _ -> Left (forbiddenError "Multiple Referer headers are not allowed")

-- | 'validateRequestOriginWith' を WAI ミドルウェアとして適用し、不一致時は即座に HTTP 403 を返す。
originCheckMiddlewareWith :: Bool -> [TrustedProxyRange] -> Maybe PublicOrigin -> Maybe Text -> Wai.Middleware
originCheckMiddlewareWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr app req respond =
    case validateRequestOriginWith trustProxyHeaders trustedProxies mPublicOrigin mCgiRemoteAddr req of
        Right () -> app req respond
        Left apiErr ->
            respond $
                Wai.responseLBS
                    Http.status403
                    [(Http.hContentType, jsonContentType)]
                    (Aeson.encode apiErr)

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

resolveTargetOriginWith ::
       Bool
    -> [TrustedProxyRange]
    -> Maybe PublicOrigin
    -> Maybe Text
    -> Wai.Request
    -> Either ApiError PublicOrigin
resolveTargetOriginWith _ _ (Just pubOrigin) _ _ = Right pubOrigin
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
            origin <- either (Left . forbiddenError . toText) Right (parseAuthorityOriginBytes schemeVal trimmedHost)
            if proxyTrusted && not (authorityHasExplicitPort trimmedHost)
                then case lastForwardedValue "X-Forwarded-Port" (Wai.requestHeaders req) of
                    Nothing -> Right origin
                    Just rawPort -> case parseStrictPortBytes (trimAsciiBS rawPort) of
                        Left _     -> Left (forbiddenError "Malformed X-Forwarded-Port header")
                        Right pVal -> Right (withPublicOriginPort pVal origin)
                else Right origin
  where
    authorityHasExplicitPort :: ByteString -> Bool
    authorityHasExplicitPort auth =
        case BS8.uncons auth of
            Just ('[', _) ->
                let (_, rest) = BS8.break (== ']') auth
                in  BS8.isPrefixOf "]:" rest
            _ -> BS8.elem ':' auth

resolveDirectPeerIp :: Maybe Text -> Wai.Request -> Maybe Text
resolveDirectPeerIp mCgiRemoteAddr req =
    (mCgiRemoteAddr >>= parseValidatedIp)
        <|> parseValidatedIp (Txt.pack (show (Wai.remoteHost req)))

shouldTrustProxyHeaders :: Bool -> [TrustedProxyRange] -> Maybe Text -> Wai.Request -> Bool
shouldTrustProxyHeaders False _       _              _   = False
shouldTrustProxyHeaders True  []      _              _   = True
shouldTrustProxyHeaders True  proxies mCgiRemoteAddr req =
    maybe False (ipMatchesTrustedProxy proxies) (resolveDirectPeerIp mCgiRemoteAddr req)

stripStrictSockAddrPort :: Text -> Maybe Text
stripStrictSockAddrPort raw
    | Txt.isPrefixOf "[" raw =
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
        let (hostPart, rest) = Txt.breakOn ":" raw
            portPart :: Text
            portPart = Txt.drop 1 rest
        in  if isValidPortText portPart
                then Just hostPart
                else Nothing
    | otherwise =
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

isSafeHttpMethod :: Http.Method -> Bool
isSafeHttpMethod method =
    method == Http.methodGet
        || method == Http.methodHead
        || method == Http.methodOptions
        || method == Http.methodTrace

allForwardedValues :: Http.HeaderName -> Http.RequestHeaders -> [ByteString]
allForwardedValues hdrName hdrs =
    concatMap
        (filter (not . BS8.null) . map trimAsciiBS . BS8.split ',')
        (lookupAll hdrName hdrs)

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

forbiddenError :: Text -> ApiError
forbiddenError msg =
    mkApiErrorWithReason ErrForbidden ReasonOriginMismatch msg Nothing
