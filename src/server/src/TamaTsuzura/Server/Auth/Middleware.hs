{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Auth.Middleware
    ( -- * 定数
      csrfHeaderName
    , clientIpInternalHeaderName
    , authUserIdResponseHeaderName
      -- * HTTPS・Cookie・キャッシュ・Origin・セキュリティヘッダ検証ミドルウェア
    , isRequestHttps
    , resolveClientIp
    , normalizeCookieHeadersMiddleware
    , normalizeRequestSecurityMiddleware
    , noStoreCacheMiddleware
    , securityHeadersMiddleware
    , securityHeadersMiddlewareWith
    , defaultContentSecurityPolicy
    , validateRequestOrigin
    , originCheckMiddleware
      -- * スライディングセッション延長判定
    , slidingExtensionThreshold
    , shouldExtendSession
    , maybeExtendSession
    , maybeExtendSessionWithRunner
      -- * Servant Cookie セッション＋CSRF 認証ハンドラ
    , sessionAuthHandler
    , sessionAuthHandlerWith
    , sessionAuthHandlerWithRunner
    , csrfSessionAuthHandler
    , csrfSessionAuthHandlerWith
    , csrfSessionAuthHandlerWithRunner
    ) where

import           Control.Applicative              ((<|>))
import           Control.Monad                    (unless)
import           Control.Monad.IO.Class           (liftIO)
import qualified Data.Aeson                       as Aeson
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.IORef                       (IORef, writeIORef)
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import qualified Data.Text.IO                     as TxtIO
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import           Servant                          (Handler)
import qualified Servant
import           Servant.Server.Experimental.Auth (AuthHandler, mkAuthHandler)
import qualified System.IO                        as Sys
import           TamaTsuzura.Common.Api           (ApiError(..), ApiErrorCode(..))
import           TamaTsuzura.Common.Auth          (CsrfToken, UserId, mkCsrfToken)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    , apiErrorToServerError
    , jsonContentType
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( AuthConfig(..)
    , CookieName
    , buildSessionCookieHeaderWithPath
    , defaultSessionCookieName
    , extractSessionTokenFromHeadersWith
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionToken
    , mkSessionToken
    , verifyCsrfToken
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
    , lookupValidSession
    , parseCanonicalIp
    , sessionTtlDiffTime
    , touchSessionAt
    )
import           Text.Read                        (readMaybe)

-- | 状態変更リクエストに付与する CSRF トークン HTTP ヘッダ名 (@X-CSRF-Token@)。
csrfHeaderName :: Http.HeaderName
csrfHeaderName = "X-CSRF-Token"

-- | ミドルウェアで正規化したクライアント IP を Servant ハンドラへ渡すための内部ヘッダ名。
-- 'normalizeRequestSecurityMiddleware' がクライアント送信値を必ず除去して上書きするため、スプーフィング不可。
clientIpInternalHeaderName :: Http.HeaderName
clientIpInternalHeaderName = "X-TamaTsuzura-Client-IP"

-- | 認証済み API レスポンスへ付与する認証済みユーザー ID ヘッダ名 (@X-TamaTsuzura-User-Id@)。
-- マルチタブでのアカウント切替時にクライアント側が別ユーザー応答の取り込み・IndexedDB 汚染を検知するための多層防御として使用する。
authUserIdResponseHeaderName :: Http.HeaderName
authUserIdResponseHeaderName = "X-TamaTsuzura-User-Id"

-- | リクエストの送信元 IP アドレスを解決する。
-- @trustProxyHeaders@ が 'True' の場合は、@X-Forwarded-For@ ヘッダ列の**最右**エントリ
-- （Nginx / Apache / ALB 等のリバースプロキシが実接続元を末尾へ追記するため、クライアント偽装値より安全）を優先し、
-- それ以外は 'Wai.remoteHost' のホスト部 (ポート番号除去済み) を返す。
resolveClientIp :: Bool -> Wai.Request -> Text
resolveClientIp trustProxyHeaders req =
    let mForwarded :: Maybe Text
        mForwarded
            | trustProxyHeaders =
                case lastForwardedValue "X-Forwarded-For" (Wai.requestHeaders req) of
                    Just raw -> parseValidatedIp (TxtEnc.decodeLatin1 raw)
                    Nothing  -> Nothing
            | otherwise = Nothing

        remoteText :: Text
        remoteText = Txt.pack (show (Wai.remoteHost req))
    in  fromMaybe "unknown" (mForwarded <|> parseValidatedIp remoteText)
  where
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
            -- IPv4:port: "127.0.0.1:12345" -> ポート部が有効な 1..65535 の数値である場合のみ除去する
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

-- | リクエストが HTTPS 経由であるかを判定する。
-- @trustProxyHeaders@ が 'True' の場合に限り、@X-Forwarded-Proto@ の**最右**エントリ
-- （リバースプロキシが末尾へ追記する実接続スキーム。'resolveClientIp' と同一優先規則）も参照する。
isRequestHttps :: Bool -> Wai.Request -> Bool
isRequestHttps trustProxyHeaders req
    | Wai.isSecure req  = True
    | trustProxyHeaders =
        case lastForwardedValue "X-Forwarded-Proto" (Wai.requestHeaders req) of
            Just proto -> asciiLowerBS proto == "https"
            Nothing    -> False
    | otherwise         = False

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
-- リクエストへ正規化するミドルウェア。クライアントから偽装送信された内部 IP ヘッダは必ず除去する。
normalizeRequestSecurityMiddleware :: Bool -> Wai.Middleware
normalizeRequestSecurityMiddleware trustProxyHeaders app req =
    let clientIpBytes :: ByteString
        clientIpBytes = TxtEnc.encodeUtf8 (resolveClientIp trustProxyHeaders req)

        strippedHeaders :: Http.RequestHeaders
        strippedHeaders = filter (\ (name, _) -> name /= clientIpInternalHeaderName) (Wai.requestHeaders req)
    in  app req
            { Wai.isSecure       = isRequestHttps trustProxyHeaders req
            , Wai.requestHeaders = (clientIpInternalHeaderName, clientIpBytes) : strippedHeaders
            }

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

-- | 既定の Content-Security-Policy (GHC Wasm 実行に必要な @'wasm-unsafe-eval'@ を許可しつつ
-- 外部スクリプト・フレーム埋め込み・プラグインを遮断する)。
defaultContentSecurityPolicy :: ByteString
defaultContentSecurityPolicy =
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; worker-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'"

-- | 既定設定 (@includeSubDomains@ 無効) で基本的なセキュリティヘッダを付与するミドルウェア。
securityHeadersMiddleware :: Wai.Middleware
securityHeadersMiddleware = securityHeadersMiddlewareWith False

-- | すべての HTTP レスポンスへ基本的なセキュリティヘッダ (CSP, X-Content-Type-Options,
-- X-Frame-Options, Referrer-Policy、および HTTPS 時の Strict-Transport-Security) を付与する。
-- 共有ホスティングでの他サブドメイン副作用を防ぐため、@includeSubDomains@ は明示指定時のみ付与する。
securityHeadersMiddlewareWith :: Bool -> Wai.Middleware
securityHeadersMiddlewareWith includeSubDomains app req respond =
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
        [ ("Content-Security-Policy", defaultContentSecurityPolicy)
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

-- | 状態変更メソッド (@POST@ / @PUT@ / @DELETE@ / @PATCH@ 等) に対する
-- @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証を行う純粋関数。
-- ブラウザからのクロスサイトリクエスト (ログイン CSRF・状態変更 CSRF) を早期遮断する一方で、
-- @Origin@・@Referer@・@Sec-Fetch-Site@ を持たない非ブラウザクライアント (@curl@ や CGI テスト等) は
-- 後続のセッション＋CSRF トークン認証へ通す。
validateRequestOrigin :: Bool -> Wai.Request -> Either ApiError ()
validateRequestOrigin trustProxyHeaders req
    | isSafeHttpMethod (Wai.requestMethod req) = Right ()
    | otherwise = do
        checkFetchSite headers
        case lookupAll "Origin" headers of
            [] -> checkOptionalReferer headers
            [rawOrigin] -> do
                originVal <- parseOriginHeader rawOrigin
                targetVal <- resolveTargetOrigin trustProxyHeaders req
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
            targetVal <- resolveTargetOrigin trustProxyHeaders req
            if refOrigin == targetVal
                then Right ()
                else Left (forbiddenError "Request Referer origin does not match target origin")
        _ -> Left (forbiddenError "Multiple Referer headers are not allowed")

-- | 'validateRequestOrigin' を WAI ミドルウェアとして適用し、不一致時は即座に
-- HTTP 403 Forbidden の構造化 JSON 'ApiError' を返す。
originCheckMiddleware :: Bool -> Wai.Middleware
originCheckMiddleware trustProxyHeaders app req respond =
    case validateRequestOrigin trustProxyHeaders req of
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

-- | 1 リクエスト共有の 'StorageRunner' を用いた読み取り専用エンドポイント向け認証ハンドラ。
-- セッション有効確認後、閾値経過時のみベストエフォートでスライディング延長を行い、
-- 延長した場合は @extendedCookieRef@ へ更新済み @Set-Cookie@ ヘッダ値を記録する。
-- また応答ヘッダ付与用に @authUserIdRef@ へ認証済み 'UserId' を記録する。
sessionAuthHandlerWithRunner ::
       AuthConfig
    -> StorageRunner
    -> IORef (Maybe Text)
    -> IORef (Maybe UserId)
    -> AuthHandler Wai.Request SessionAuthContext
sessionAuthHandlerWithRunner authCfg runner extendedCookieRef authUserIdRef = mkAuthHandler $ \ req -> do
    (rawToken, authSess) <- lookupAuthenticatedSession authCfg.cookieName runner req
    extendedSess <- applySlidingExtension authCfg runner extendedCookieRef req rawToken authSess
    unless (skipsAuthUserIdHeader (normalizedRequestPathSegments req)) $
        liftIO (writeIORef authUserIdRef (Just extendedSess.session.userId))
    pure SessionAuthContext
        { authenticated = extendedSess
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
    providedCsrf <- extractAndValidateCsrfHeader (Wai.requestHeaders req)
    if verifyCsrfToken authSess.session.csrfToken providedCsrf
        then pure CsrfVerifiedSession
            { authenticated = authSess
            }
        else Servant.throwError (apiErrorToServerError invalidCsrfError)

-- | 1 リクエスト共有の 'StorageRunner' を用いた状態変更エンドポイント向け認証＋CSRF 検証ハンドラ。
-- CSRF 検証通過後、セッション破棄・ローテーション系エンドポイント (@logout@ / @sessions/revoke-all@ / @password@) 以外では、
-- 閾値経過時にスライディング延長を行い @extendedCookieRef@ へ更新済み Cookie を記録する。
-- またセッション破棄系エンドポイント (@logout@ / @sessions/revoke-all@) 以外では @authUserIdRef@ へ認証済み 'UserId' を記録する。
csrfSessionAuthHandlerWithRunner ::
       AuthConfig
    -> StorageRunner
    -> IORef (Maybe Text)
    -> IORef (Maybe UserId)
    -> AuthHandler Wai.Request CsrfVerifiedSession
csrfSessionAuthHandlerWithRunner authCfg runner extendedCookieRef authUserIdRef = mkAuthHandler $ \ req -> do
    (rawToken, authSess) <- lookupAuthenticatedSession authCfg.cookieName runner req
    providedCsrf <- extractAndValidateCsrfHeader (Wai.requestHeaders req)
    if verifyCsrfToken authSess.session.csrfToken providedCsrf
        then do
            extendedSess <- applySlidingExtension authCfg runner extendedCookieRef req rawToken authSess
            unless (skipsAuthUserIdHeader (normalizedRequestPathSegments req)) $
                liftIO (writeIORef authUserIdRef (Just extendedSess.session.userId))
            pure CsrfVerifiedSession
                { authenticated = extendedSess
                }
        else Servant.throwError (apiErrorToServerError invalidCsrfError)

authenticateSessionRequest ::
       CookieName
    -> StorageConfig
    -> Wai.Request
    -> Handler AuthenticatedSession
authenticateSessionRequest targetCookieName storageCfg req =
    snd <$> lookupAuthenticatedSession
        targetCookieName
        StorageRunner { runWithStorage = Storage.withStorage storageCfg }
        req

lookupAuthenticatedSession ::
       CookieName
    -> StorageRunner
    -> Wai.Request
    -> Handler (SessionToken, AuthenticatedSession)
lookupAuthenticatedSession targetCookieName runner req = do
    rawToken <- extractValidSessionToken targetCookieName (Wai.requestHeaders req)
    eLookup <- liftIO (runStorageWith runner (`lookupValidSession` rawToken))
    case eLookup of
        Right (Just authSess) -> pure (rawToken, authSess)
        Right Nothing         -> Servant.throwError (apiErrorToServerError unauthorizedError)
        Left storageErr       -> do
            logIfInternalError storageErr
            Servant.throwError (apiErrorToServerError (storageErrorToApiError storageErr))

applySlidingExtension ::
       AuthConfig
    -> StorageRunner
    -> IORef (Maybe Text)
    -> Wai.Request
    -> SessionToken
    -> AuthenticatedSession
    -> Handler AuthenticatedSession
applySlidingExtension authCfg runner extendedCookieRef req rawToken authSess
    | skipsSlidingExtension (normalizedRequestPathSegments req) = pure authSess
    | otherwise = do
        (updatedSess, wasExtended) <-
            liftIO (maybeExtendSessionWithRunner authCfg.sessionTtl runner authSess)
        if wasExtended
            then do
                let cookieHdr :: Text
                    cookieHdr = buildSessionCookieHeaderWithPath
                        authCfg.cookieName
                        authCfg.cookiePath
                        authCfg.cookieSecureMode
                        (Wai.isSecure req)
                        authCfg.sessionTtl
                        rawToken
                liftIO (writeIORef extendedCookieRef (Just cookieHdr))
                pure updatedSess
            else pure updatedSess
  where
    skipsSlidingExtension :: [Text] -> Bool
    skipsSlidingExtension pathSegs = case pathSegs of
        ["api", "auth", "logout"]                 -> True
        ["api", "auth", "password"]               -> True
        ["api", "auth", "sessions", "revoke-all"] -> True
        _                                         -> False

skipsAuthUserIdHeader :: [Text] -> Bool
skipsAuthUserIdHeader pathSegs = case pathSegs of
    ["api", "auth", "logout"]                 -> True
    ["api", "auth", "sessions", "revoke-all"] -> True
    _                                         -> False

-- | Servant の内部ルータが 'Wai.pathInfo' を消費した場合でも元のパスを正確に判定できるよう、
-- 'Wai.rawPathInfo' (空なら 'Wai.pathInfo') からパスセグメント列を正規化取得する。
normalizedRequestPathSegments :: Wai.Request -> [Text]
normalizedRequestPathSegments req =
    let rawSegs :: [Text]
        rawSegs =
            if BS.null (Wai.rawPathInfo req)
                then Wai.pathInfo req
                else Http.decodePathSegments (Wai.rawPathInfo req)
    in  filter (not . Txt.null) rawSegs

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
maybeExtendSessionWithRunner ttl runner authSess = do
    now <- getCurrentTime
    if not (shouldExtendSession ttl now authSess.session)
        then pure (authSess, False)
        else do
            let newExp :: UTCTime
                newExp = addUTCTime (sessionTtlDiffTime ttl) now
            eTouched <- runStorageWith runner $ \ handle ->
                touchSessionAt handle authSess.session.tokenHash now (Just newExp)
            case eTouched of
                Right True ->
                    let updatedSess :: StoredSession
                        updatedSess = authSess.session
                            { lastAccessedAt = now
                            , expiresAt      = newExp
                            }
                    in  pure (authSess { session = updatedSess }, True)
                _ -> pure (authSess, False)

extractValidSessionToken :: CookieName -> Http.RequestHeaders -> Handler SessionToken
extractValidSessionToken targetCookieName headers =
    case extractSessionTokenFromHeadersWith targetCookieName headers of
        Nothing -> Servant.throwError (apiErrorToServerError unauthorizedError)
        Just rawText -> case mkSessionToken rawText of
            Left _      -> Servant.throwError (apiErrorToServerError unauthorizedError)
            Right token -> pure token

extractAndValidateCsrfHeader :: Http.RequestHeaders -> Handler CsrfToken
extractAndValidateCsrfHeader headers =
    case lookupAll csrfHeaderName headers of
        [rawBytes] ->
            case TxtEnc.decodeUtf8' (trimAsciiBS rawBytes) of
                Left _ -> Servant.throwError (apiErrorToServerError invalidCsrfError)
                Right tokenText -> case mkCsrfToken tokenText of
                    Left _      -> Servant.throwError (apiErrorToServerError invalidCsrfError)
                    Right token -> pure token
        _ -> Servant.throwError (apiErrorToServerError invalidCsrfError)

data NormalizedOrigin = NormalizedOrigin
    { scheme :: !ByteString
    , host   :: !ByteString
    , port   :: !Int
    } deriving (Eq, Show)

resolveTargetOrigin :: Bool -> Wai.Request -> Either ApiError NormalizedOrigin
resolveTargetOrigin trustProxyHeaders req = do
    let schemeVal :: ByteString
        schemeVal = if isRequestHttps trustProxyHeaders req then "https" else "http"

        mDirectHost :: Maybe ByteString
        mDirectHost =
            Wai.requestHeaderHost req <|> lookup Http.hHost (Wai.requestHeaders req)

        mHostRaw :: Maybe ByteString
        mHostRaw =
            if trustProxyHeaders
                then lastForwardedValue "X-Forwarded-Host" (Wai.requestHeaders req) <|> mDirectHost
                else mDirectHost
    case mHostRaw of
        Nothing      -> Left (forbiddenError "Missing Host header for origin verification")
        Just hostRaw -> do
            let trimmedHost :: ByteString
                trimmedHost = trimAsciiBS hostRaw
            origin <- parseAuthorityOrigin schemeVal trimmedHost
            if trustProxyHeaders && not (authorityHasExplicitPort trimmedHost)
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

-- | リバースプロキシが末尾へ追記する @X-Forwarded-*@ ヘッダ列から最右の非空エントリを抽出する。
-- クライアントが左端へ偽装値を挿入していても、直近プロキシが付与した右端の値を優先する。
lastForwardedValue :: Http.HeaderName -> Http.RequestHeaders -> Maybe ByteString
lastForwardedValue hdrName hdrs =
    let allParts :: [ByteString]
        allParts =
            concatMap
                (filter (not . BS.null) . map trimAsciiBS . BS8.split ',')
                (lookupAll hdrName hdrs)
    in  case reverse allParts of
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

logIfInternalError :: StorageError -> Handler ()
logIfInternalError storageErr = case storageErr of
    UnsupportedSchemaVersion{} -> logStderr storageErr
    CorruptedData{}            -> logStderr storageErr
    SqliteOperationError{}     -> logStderr storageErr
    _                          -> pure ()
  where
    logStderr :: StorageError -> Handler ()
    logStderr err =
        -- CGI 環境では stdout が HTTP レスポンス本体となるため、診断ログは必ず stderr へ出力する
        liftIO (TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura] " <> toText err))
