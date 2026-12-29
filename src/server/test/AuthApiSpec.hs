{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module AuthApiSpec
    ( authApiSpec
    ) where

import           Control.Concurrent                (forkIO, newEmptyMVar, putMVar, takeMVar, tryPutMVar)
import           Control.Exception                 (bracket, finally, try)
import qualified Data.Aeson                        as Aeson
import           Data.ByteString                   (ByteString)
import qualified Data.ByteString.Char8             as BS8
import qualified Data.ByteString.Lazy              as LazyBS
import           Data.Either                       (isLeft)
import           Data.Int                          (Int64)
import           Data.Maybe                        (fromMaybe, isJust)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Encoding                as TxtEnc
import           Data.Time.Clock                   (UTCTime, addUTCTime, getCurrentTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import qualified Data.Vault.Lazy                   as Vault
import qualified Database.SQLite.Simple            as SQLite
import qualified Network.HTTP.Types                as Http
import qualified Network.Wai                       as Wai
import qualified Network.Wai.Test                  as WaiTest
import qualified Servant
import           Servant.Server.Experimental.Auth  (unAuthHandler)
import qualified System.Directory.OsPath           as DirOS
import           System.OsPath                     (OsPath)
import qualified System.OsPath                     as OS
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , SystemVersionInfo(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , emptySystemVersionInfo
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserProfile(..)
    , mkCsrfToken
    , mkSessionId
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentSummary(..)
    , mkFolderPath
    , mkTag
    , mkTagSet
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , nonNegativeInt64Value
    , nonNegativeIntValue
    , positiveInt64Value
    , positiveIntValue
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , EditorFontFamily(..)
    , SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , ThemeMode(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    , UserPreferencesResponse(..)
    , defaultSyncedDisplaySettings
    , emptyUserPreferencesPayload
    )
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.App
    ( ServerAppOptions(..)
    , defaultServerAppOptions
    , mkCgiApplication
    , mkServerApplication
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( CookieSecureMode(..)
    , RegistrationPolicy(..)
    , buildClearSessionCookieHeader
    , buildClearSessionCookieHeaderWith
    , buildClearSessionCookieHeaderWithPath
    , buildSessionCookieHeader
    , buildSessionCookieHeaderWith
    , buildSessionCookieHeaderWithPath
    , cookieNameText
    , cookiePathText
    , extractSessionTokenFromHeaders
    , extractSessionTokenFromHeadersWith
    , maxCookieNameLength
    , mkCookieName
    , mkCookiePath
    , parseCookieHeader
    , sessionCookieName
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( fastTestPasswordHashParams
    , hashSessionToken
    , mkSessionToken
    )
import           TamaTsuzura.Server.Config
    ( AuthSessionConfig(..)
    , CgiConfig(..)
    , HttpSecurityConfig(..)
    , defaultAuthSessionConfig
    , defaultHttpSecurityConfig
    , mkPublicOrigin
    )
import           TamaTsuzura.Server.Middleware.AuthContext
    ( PreAuthenticatedContext(..)
    , authContextVaultKey
    , authUserIdResponseHeaderName
    , csrfHeaderName
    , csrfSessionAuthHandlerFromVault
    , sessionAuthHandlerFromVault
    , shouldExtendSession
    , slidingExtensionThreshold
    )
import           TamaTsuzura.Server.Middleware.Security
    ( defaultApiContentSecurityPolicy
    , defaultContentSecurityPolicy
    , isRequestHttps
    , isRequestHttpsWith
    , resolveClientIpWith
    , validateRequestOrigin
    , validateRequestOriginWith
    )
import           TamaTsuzura.Server.Storage
    ( StorageConfig(..)
    , defaultStorageConfig
    , mkBusyTimeoutMs
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , StoredSession(..)
    , createSessionAt
    , defaultSessionTtlSeconds
    , mkMaxSessionsPerUser
    , mkSessionTtlSeconds
    , parseTrustedProxiesList
    )
import           Test.Hspec                        (Spec, describe, expectationFailure, it, shouldBe, shouldSatisfy)

data TestSessionCreds = TestSessionCreds
    { cookieHeader :: !ByteString
    , csrfToken    :: !ByteString
    , profile      :: !UserProfile
    } deriving (Eq, Show)

authApiSpec :: Spec
authApiSpec = do
    cookieUtilSpec
    originValidationSpec
    authLifecycleSpec
    csrfAndIsolationSpec
    walNonBlockingMeSpec
    systemVersionSpec
    m71StorageUsageApiSpec
    m71SessionsAndAccountDeleteApiSpec
    m75VaultMiddlewareSpec

cookieUtilSpec :: Spec
cookieUtilSpec = describe "Session cookie parsing and Set-Cookie formatting" $ do
    it "parses RFC 6265 Cookie headers with multiple pairs, whitespace, quoted values, and multiple Cookie headers" $ do
        parseCookieHeader "foo=bar; tamatsuzura_session=tok123; theme=\"dark\"; invalid; =noval"
            `shouldBe`
                [ ("foo", "bar")
                , ("tamatsuzura_session", "tok123")
                , ("theme", "dark")
                ]
        extractSessionTokenFromHeaders
            [ (Http.hCookie, "a=1; b=2")
            , (Http.hCookie, "tamatsuzura_session=\"my_token_val\"")
            ] `shouldBe` Just "my_token_val"
        extractSessionTokenFromHeaders [(Http.hCookie, "other=value")] `shouldBe` Nothing

    it "formats Set-Cookie and clearing headers with HttpOnly, SameSite=Lax, Path=/, Max-Age, and Secure modes" $ do
        tok <- mustRight (mkSessionToken (Txt.replicate 43 "a"))
        ttl <- mustRight (mkSessionTtlSeconds 3600)

        let autoHttp :: Text
            autoHttp = buildSessionCookieHeader CookieSecureAuto False ttl tok

            autoHttps :: Text
            autoHttps = buildSessionCookieHeader CookieSecureAuto True ttl tok

            alwaysHttp :: Text
            alwaysHttp = buildSessionCookieHeader CookieSecureAlways False ttl tok

            neverHttps :: Text
            neverHttps = buildSessionCookieHeader CookieSecureNever True ttl tok

            clearHttps :: Text
            clearHttps = buildClearSessionCookieHeader CookieSecureAuto True

            clearHttp :: Text
            clearHttp = buildClearSessionCookieHeader CookieSecureAuto False

        autoHttp `shouldBe` ("tamatsuzura_session=" <> Txt.replicate 43 "a" <> "; Path=/; HttpOnly; SameSite=Lax; Max-Age=3600")
        autoHttps `shouldBe` (autoHttp <> "; Secure")
        alwaysHttp `shouldSatisfy` Txt.isSuffixOf "; Secure"
        neverHttps `shouldSatisfy` (not . Txt.isInfixOf "Secure")
        clearHttps `shouldBe` "tamatsuzura_session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Secure"
        clearHttp `shouldBe` "tamatsuzura_session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT"

    it "validates custom CookieName boundaries and isolates custom session cookies" $ do
        customName <- mustRight (mkCookieName "  editor_app.v1-sess  ")
        cookieNameText customName `shouldBe` "editor_app.v1-sess"
        toText customName `shouldBe` "editor_app.v1-sess"
        oneCharName <- mustRight (mkCookieName "a")
        cookieNameText oneCharName `shouldBe` "a"
        maxLenName <- mustRight (mkCookieName (Txt.replicate maxCookieNameLength "a"))
        Txt.length (cookieNameText maxLenName) `shouldBe` maxCookieNameLength
        mkCookieName "" `shouldSatisfy` isLeftEither
        mkCookieName "   " `shouldSatisfy` isLeftEither
        mkCookieName "my_cookie\n" `shouldSatisfy` isLeftEither
        mkCookieName "my\rcookie" `shouldSatisfy` isLeftEither
        mkCookieName (Txt.replicate (maxCookieNameLength + 1) "a") `shouldSatisfy` isLeftEither
        mkCookieName "bad;name" `shouldSatisfy` isLeftEither
        mkCookieName "bad=name" `shouldSatisfy` isLeftEither
        mkCookieName "bad name" `shouldSatisfy` isLeftEither
        mkCookieName "日本語" `shouldSatisfy` isLeftEither

        tok <- mustRight (mkSessionToken (Txt.replicate 43 "b"))
        ttl <- mustRight (mkSessionTtlSeconds 1800)
        buildSessionCookieHeaderWith customName CookieSecureNever False ttl tok
            `shouldBe` ("editor_app.v1-sess=" <> Txt.replicate 43 "b" <> "; Path=/; HttpOnly; SameSite=Lax; Max-Age=1800")
        buildClearSessionCookieHeaderWith customName CookieSecureNever False
            `shouldBe` "editor_app.v1-sess=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT"
        extractSessionTokenFromHeadersWith customName [(Http.hCookie, "tamatsuzura_session=other; editor_app.v1-sess=mine")]
            `shouldBe` Just "mine"
        extractSessionTokenFromHeadersWith customName [(Http.hCookie, "tamatsuzura_session=other")]
            `shouldBe` Nothing

        let customAuthCfg :: AuthSessionConfig
            customAuthCfg = defaultFastAuthConfig { cookieName = customName }
        withFastTestApp customAuthCfg $ \ app _ -> do
            resReg <- sendRequest app Http.methodPost "/api/auth/register" [] (Just "{\"username\":\"custom_ck_user\",\"password\":\"correct-horse-battery\"}")
            assertStatusCode 201 resReg
            setCookieHdr <- extractSetCookieHeader resReg
            setCookieHdr `shouldSatisfy` Txt.isPrefixOf "editor_app.v1-sess="
            cookiePairVal <- extractCookiePair setCookieHdr

            -- カスタム Cookie 名では /api/me が成功し、既定 Cookie 名へ差し替えると 401 になる
            resMeOk <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookiePairVal)] Nothing
            assertStatusCode 200 resMeOk

            let wrongNameCookie :: ByteString
                wrongNameCookie = "tamatsuzura_session=" <> BS8.drop 1 (BS8.dropWhile (/= '=') cookiePairVal)
            resMeWrong <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, wrongNameCookie)] Nothing
            assertStatusCode 401 resMeWrong

            -- 再ログイン時はカスタム Cookie 名の旧セッションが失効し、新しいカスタム Cookie が発行される
            resLogin <- sendRequest app Http.methodPost "/api/auth/login"
                [(Http.hCookie, "tamatsuzura_session=unrelated; " <> cookiePairVal)]
                (Just "{\"username\":\"custom_ck_user\",\"password\":\"correct-horse-battery\"}")
            assertStatusCode 200 resLogin
            loginSetCookieHdr <- extractSetCookieHeader resLogin
            loginSetCookieHdr `shouldSatisfy` Txt.isPrefixOf "editor_app.v1-sess="
            rotatedCookiePair <- extractCookiePair loginSetCookieHdr
            loginBody <- decodeBody resLogin :: IO AuthSessionResponse
            (rotatedCookiePair /= cookiePairVal) `shouldBe` True

            resOldMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookiePairVal)] Nothing
            assertStatusCode 401 resOldMe

            resNewMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, rotatedCookiePair)] Nothing
            assertStatusCode 200 resNewMe

            -- ログアウト時はカスタム Cookie 名がクリアされる
            resLogout <- sendRequest app Http.methodPost "/api/auth/logout"
                [ (Http.hCookie, rotatedCookiePair)
                , (csrfHeaderName, TxtEnc.encodeUtf8 (toText loginBody.csrfToken))
                ]
                Nothing
            assertStatusCode 204 resLogout
            clearHdr <- extractSetCookieHeader resLogout
            clearHdr `shouldSatisfy` Txt.isPrefixOf "editor_app.v1-sess=;"
  where
    isLeftEither :: Either a b -> Bool
    isLeftEither (Left _)  = True
    isLeftEither (Right _) = False

originValidationSpec :: Spec
originValidationSpec = describe "Origin / Referer / Sec-Fetch-Site / Proxy HTTPS validation" $ do
    it "allows safe methods, absent Origin/Referer, and same-origin requests including default-port and IPv6 normalization" $ do
        let mkPost :: Bool -> Http.RequestHeaders -> Wai.Request
            mkPost isSec hdrs =
                (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                    { Wai.requestMethod  = Http.methodPost
                    , Wai.isSecure       = isSec
                    , Wai.requestHeaders = hdrs
                    }

            getCrossOrigin :: Wai.Request
            getCrossOrigin =
                (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                    { Wai.requestMethod  = Http.methodGet
                    , Wai.requestHeaders =
                        [ (Http.hHost, "notes.example.com")
                        , ("Origin", "https://evil.example")
                        , ("Sec-Fetch-Site", "cross-site")
                        ]
                    }

        validateRequestOrigin False getCrossOrigin `shouldBe` Right ()
        validateRequestOrigin False (mkPost False [(Http.hHost, "127.0.0.1:8080")]) `shouldBe` Right ()
        validateRequestOrigin False (mkPost False [(Http.hHost, "example.com"), ("Origin", "http://EXAMPLE.COM:80")]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost True [(Http.hHost, "example.com:443"), ("Origin", "https://example.com")]) `shouldBe` Right ()
        validateRequestOrigin False (mkPost False [(Http.hHost, "[::1]:8080"), ("Origin", "http://[::1]:8080")]) `shouldBe` Right ()
        -- M77 RF-SRV-04: unified strict Origin parser canonicalizes IPv6 RFC 5952 (including IPv4-mapped IPv6) and rejects leading-zero ports & invalid IPv6 literals
        validateRequestOrigin True (mkPost True [(Http.hHost, "[2001:0db8:0000:0000:0000:0000:0000:0001]:8443"), ("Origin", "https://[2001:DB8::1]:8443")]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost True [(Http.hHost, "[::ffff:127.0.0.1]:8443"), ("Origin", "https://[::ffff:7f00:1]:8443")]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost True [(Http.hHost, "127.0.0.1:8443"), ("Origin", "https://[::ffff:127.0.0.1]:8443")]) `shouldSatisfy` isForbidden
        validateRequestOrigin True (mkPost True [(Http.hHost, "notes.example.com:443"), ("Origin", "https://notes.example.com:0443")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), (Http.hReferer, "http://notes.example.com:080/edit")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "[::1]:8080"), ("Origin", "http://[not-ipv6]:8080")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "example.com"), (Http.hReferer, "http://example.com/editor?doc=1")]) `shouldBe` Right ()
        -- リバースプロキシは実接続値を末尾へ追記するため、X-Forwarded-Proto/Host/Port は X-Forwarded-For と同様に最右値を優先する
        validateRequestOrigin True (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "http, https"), ("X-Forwarded-Host", "spoof.example, notes.example.com"), ("Origin", "https://notes.example.com")]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "https, http"), ("X-Forwarded-Host", "notes.example.com"), ("Origin", "https://notes.example.com")]) `shouldSatisfy` isForbidden
        validateRequestOrigin True (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "https"), ("X-Forwarded-Host", "evil.example, notes.example.com"), ("Origin", "https://evil.example")]) `shouldSatisfy` isForbidden
        validateRequestOrigin True (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "https"), ("X-Forwarded-Host", "notes.example.com"), ("X-Forwarded-Port", "9999, 8443"), ("Origin", "https://notes.example.com:8443")]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "https"), ("X-Forwarded-Host", "notes.example.com"), ("X-Forwarded-Port", "9999, 8443"), ("Origin", "https://notes.example.com:9999")]) `shouldSatisfy` isForbidden
        isRequestHttps True (mkPost False [("X-Forwarded-Proto", "https")]) `shouldBe` True
        isRequestHttps True (mkPost False [("X-Forwarded-Proto", "http, https")]) `shouldBe` True
        isRequestHttps True (mkPost False [("X-Forwarded-Proto", "https, http")]) `shouldBe` False
        isRequestHttps True (mkPost False [("X-Forwarded-Proto", "https"), ("X-Forwarded-Proto", "http")]) `shouldBe` False
        isRequestHttps False (mkPost False [("X-Forwarded-Proto", "https")]) `shouldBe` False

    it "rejects mismatched Origin, opaque null Origin, mismatched Referer, cross-site Sec-Fetch-Site, and untrusted proxy headers" $ do
        let mkPost :: Bool -> Http.RequestHeaders -> Wai.Request
            mkPost isSec hdrs =
                (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                    { Wai.requestMethod  = Http.methodPost
                    , Wai.isSecure       = isSec
                    , Wai.requestHeaders = hdrs
                    }
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Origin", "https://evil.example")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Origin", "null")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Origin", "https://notes.example.com")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com:8080"), ("Origin", "http://notes.example.com:9090")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [("Origin", "http://notes.example.com")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), (Http.hReferer, "http://evil.example/phish")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Sec-Fetch-Site", "cross-site")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Sec-Fetch-Site", "same-site")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Sec-Fetch-Site", "same-origin"), ("Sec-Fetch-Site", "same-origin")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Origin", "http://notes.example.com"), ("Origin", "http://notes.example.com")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), (Http.hReferer, "http://notes.example.com/a"), (Http.hReferer, "http://notes.example.com/b")]) `shouldSatisfy` isForbidden
        validateRequestOrigin False (mkPost False [(Http.hHost, "notes.example.com"), ("Sec-Fetch-Site", "same-origin")]) `shouldBe` Right ()
        validateRequestOrigin False (mkPost False [(Http.hHost, "internal:8080"), ("X-Forwarded-Proto", "https"), ("X-Forwarded-Host", "notes.example.com"), ("Origin", "https://notes.example.com")]) `shouldSatisfy` isForbidden

    it "enforces trustedProxies allowlist (fail-closed, multi-hop stripping, dual-stack ::ffff:) and explicit PublicOrigin override" $ do
        proxies <- mustRight (parseTrustedProxiesList "127.0.0.1, 10.0.0.0/8, 2001:db8:1::/48")
        pubOrig <- mustRight (mkPublicOrigin "https://notes.example.com")
        let mkPost :: Http.RequestHeaders -> Wai.Request
            mkPost hdrs =
                (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                    { Wai.requestMethod  = Http.methodPost
                    , Wai.requestHeaders = hdrs
                    }
            reqMultiHop :: Wai.Request
            reqMultiHop = mkPost
                [ ("X-Forwarded-For", "198.51.100.7, 10.0.0.5")
                , ("X-Forwarded-Proto", "https")
                , ("X-Forwarded-Host", "notes.example.com")
                , ("Origin", "https://notes.example.com")
                ]

        -- Multi-hop: direct peer 127.0.0.1 (trusted) -> strips 10.0.0.5 (trusted) -> selects 198.51.100.7
        resolveClientIpWith True proxies (Just "127.0.0.1") reqMultiHop `shouldBe` "198.51.100.7"
        -- Dual-stack ::ffff:127.0.0.1 matches IPv4 127.0.0.1 in trustedProxies
        resolveClientIpWith True proxies (Just "::ffff:127.0.0.1") reqMultiHop `shouldBe` "198.51.100.7"
        isRequestHttpsWith True proxies (Just "::ffff:127.0.0.1") reqMultiHop `shouldBe` True

        -- Untrusted direct peer (203.0.113.9) -> fail-closed: ignores X-Forwarded-For and X-Forwarded-Proto
        resolveClientIpWith True proxies (Just "203.0.113.9") reqMultiHop `shouldBe` "203.0.113.9"
        isRequestHttpsWith True proxies (Just "203.0.113.9") reqMultiHop `shouldBe` False
        validateRequestOriginWith True proxies Nothing (Just "203.0.113.9") reqMultiHop `shouldSatisfy` isForbidden

        -- IPv6 trusted proxy peer works cleanly
        resolveClientIpWith True proxies (Just "2001:db8:1::99") reqMultiHop `shouldBe` "198.51.100.7"

        -- IPv4-mapped IPv6 CIDR (::ffff:10.0.0.0/104) matches both canonical IPv4 and ::ffff: peers; /0, /32, /128 work accurately
        mappedProxies <- mustRight (parseTrustedProxiesList "::ffff:10.0.0.0/104")
        resolveClientIpWith True mappedProxies (Just "10.0.0.5") reqMultiHop `shouldBe` "198.51.100.7"
        resolveClientIpWith True mappedProxies (Just "::ffff:10.0.0.5") reqMultiHop `shouldBe` "198.51.100.7"
        exactProxies <- mustRight (parseTrustedProxiesList "192.0.2.1/32, 2001:db8::9/128")
        resolveClientIpWith True exactProxies (Just "192.0.2.1") reqMultiHop `shouldBe` "10.0.0.5"
        resolveClientIpWith True exactProxies (Just "192.0.2.2") reqMultiHop `shouldBe` "192.0.2.2"
        resolveClientIpWith True exactProxies (Just "2001:db8::9") reqMultiHop `shouldBe` "10.0.0.5"
        resolveClientIpWith True exactProxies (Just "2001:db8::a") reqMultiHop `shouldBe` "2001:db8::a"

        -- Warp remoteHost fallback (mCgiRemoteAddr = Nothing; defaultRequest has SockAddrInet 0 0 -> 0.0.0.0)
        anyV4Proxy <- mustRight (parseTrustedProxiesList "0.0.0.0/0")
        resolveClientIpWith True anyV4Proxy Nothing reqMultiHop `shouldBe` "198.51.100.7"
        resolveClientIpWith True proxies Nothing reqMultiHop `shouldBe` "0.0.0.0"

        -- Explicit PublicOrigin overrides spoofed Host / X-Forwarded-Host headers
        let spoofedReq :: Wai.Request
            spoofedReq = mkPost
                [ (Http.hHost, "evil.example")
                , ("X-Forwarded-Host", "evil.example")
                , ("X-Forwarded-Proto", "http")
                , ("Origin", "https://notes.example.com")
                ]
            wrongOriginReq :: Wai.Request
            wrongOriginReq = mkPost
                [ (Http.hHost, "evil.example")
                , ("Origin", "http://evil.example")
                ]
        validateRequestOriginWith False [] (Just pubOrig) Nothing spoofedReq `shouldBe` Right ()
        validateRequestOriginWith False [] (Just pubOrig) Nothing wrongOriginReq `shouldSatisfy` isForbidden

    it "uses CGI REMOTE_ADDR (including IPv6) for rate-limit IP bucketing in mkCgiApplication" $
        withTempDbPath "cgi-remote-addr.sqlite3" $ \ dbPath -> do
            let cgiCfg :: CgiConfig
                cgiCfg = CgiConfig
                    { storage      = defaultStorageConfig dbPath
                    , scriptName   = Nothing
                    , isHttps      = True
                    , remoteAddr   = Just "2001:db8:cafe:1::a"
                    , auth         = defaultFastAuthConfig
                    , httpSecurity = defaultHttpSecurityConfig { trustProxyHeaders = False }
                    , versionInfo  = emptySystemVersionInfo
                    }
                app1 :: Wai.Application
                app1 = mkCgiApplication cgiCfg

                app2 :: Wai.Application
                app2 = mkCgiApplication cgiCfg { remoteAddr = Just "2001:db8:cafe:1::b" }

                badLogin :: LazyBS.ByteString
                badLogin = "{\"username\":\"cgi_ipv6_target\",\"password\":\"wrong-pass-123\"}"

            -- 5 failures from 2001:db8:cafe:1::a lock the /64 bucket; 6th from ::b in same /64 gets 429
            mapM_ (\ _ -> do
                r <- sendRequest app1 Http.methodPost "/api/auth/login" [] (Just badLogin)
                assertStatusCode 401 r
                ) ([1 .. 5] :: [Int])
            resLocked <- sendRequest app2 Http.methodPost "/api/auth/login" [] (Just badLogin)
            assertStatusCode 429 resLocked

authLifecycleSpec :: Spec
authLifecycleSpec = describe "Auth endpoints (/api/auth/register, /login, /me, /logout)" $ do
    it "registers, validates inputs, rejects duplicate usernames, rotates sessions on login, inspects /me, and logs out" $
        withFastTestApp defaultFastAuthConfig $ \ app dbPath -> do
            -- 1. パスワード 8 文字未満は 400 (field="password")
            resShortPw <- sendRequest app Http.methodPost "/api/auth/register" [] (Just "{\"username\":\"alice\",\"password\":\"short77\"}")
            assertStatusCode 400 resShortPw
            shortPwErr <- decodeBody resShortPw :: IO ApiError
            shortPwErr.code `shouldBe` ErrValidation
            shortPwErr.field `shouldBe` Just "password"

            -- 2. 新規登録成功 (201 Created + Set-Cookie + Cache-Control: no-store)
            let regPayload :: LazyBS.ByteString
                regPayload = Aeson.encode $ Aeson.object
                    [ "username"     Aeson..= (" Alice_01 " :: Text)
                    , "display_name" Aeson..= ("アリス" :: Text)
                    , "password"     Aeson..= ("correct-horse-battery" :: Text)
                    ]
            resReg <- sendRequest app Http.methodPost "/api/auth/register" [] (Just regPayload)
            assertStatusCode 201 resReg
            assertNoStoreHeader resReg
            regBody <- decodeBody resReg :: IO AuthSessionResponse
            toText regBody.user.username `shouldBe` "alice_01"
            fmap toText regBody.user.displayName `shouldBe` Just "アリス"
            setCookieReg <- extractSetCookieHeader resReg
            setCookieReg `shouldSatisfy` Txt.isInfixOf "HttpOnly"
            setCookieReg `shouldSatisfy` Txt.isInfixOf "SameSite=Lax"
            setCookieReg `shouldSatisfy` Txt.isInfixOf "Path=/"
            setCookieReg `shouldSatisfy` (not . Txt.isInfixOf "Secure")
            cookie1 <- extractCookiePair setCookieReg

            -- 3. 重複ユーザー名 (大文字小文字違い) は 409 Conflict (field="username")
            resDup <- sendRequest app Http.methodPost "/api/auth/register" [] (Just "{\"username\":\"ALICE_01\",\"password\":\"another-valid-pass\"}")
            assertStatusCode 409 resDup
            dupErr <- decodeBody resDup :: IO ApiError
            dupErr.code `shouldBe` ErrConflict
            dupErr.field `shouldBe` Just "username"

            -- 4. GET /api/me は有効 Cookie で 200 OK、未認証/不正 Cookie で 401
            resMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1)] Nothing
            assertStatusCode 200 resMe
            assertNoStoreHeader resMe
            meBody <- decodeBody resMe :: IO AuthSessionResponse
            meBody `shouldBe` regBody

            resMeNoCookie <- sendRequest app Http.methodGet "/api/me" [] Nothing
            assertStatusCode 401 resMeNoCookie

            resMeBadCookie <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, "tamatsuzura_session=invalid-short")] Nothing
            assertStatusCode 401 resMeBadCookie

            -- 5. ログイン失敗 (パスワード不一致・未知ユーザー双方で同一形式の 401)
            resWrongPw <- sendRequest app Http.methodPost "/api/auth/login" [] (Just "{\"username\":\"alice_01\",\"password\":\"wrong-password\"}")
            assertStatusCode 401 resWrongPw
            wrongPwErr <- decodeBody resWrongPw :: IO ApiError

            resUnknownUser <- sendRequest app Http.methodPost "/api/auth/login" [] (Just "{\"username\":\"nobody_here\",\"password\":\"wrong-password\"}")
            assertStatusCode 401 resUnknownUser
            unknownErr <- decodeBody resUnknownUser :: IO ApiError
            wrongPwErr `shouldBe` unknownErr
            wrongPwErr.code `shouldBe` ErrUnauthorized

            -- 6. 再ログイン時は旧セッション Cookie が失効し新セッション・新 CSRF トークンが発行される
            resLogin <- sendRequest app Http.methodPost "/api/auth/login" [(Http.hCookie, cookie1)] (Just "{\"username\":\"ALICE_01\",\"password\":\"correct-horse-battery\"}")
            assertStatusCode 200 resLogin
            assertNoStoreHeader resLogin
            loginBody <- decodeBody resLogin :: IO AuthSessionResponse
            loginBody.user `shouldBe` regBody.user
            (loginBody.csrfToken /= regBody.csrfToken) `shouldBe` True
            setCookieLogin <- extractSetCookieHeader resLogin
            cookie2 <- extractCookiePair setCookieLogin
            (cookie2 /= cookie1) `shouldBe` True

            resOldMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1)] Nothing
            assertStatusCode 401 resOldMe

            resNewMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie2)] Nothing
            assertStatusCode 200 resNewMe

            -- 7. ログアウトは CSRF 必須 (未添付 403)、正常時 204 + Cookie クリア + 以後 401
            resLogoutNoCsrf <- sendRequest app Http.methodPost "/api/auth/logout" [(Http.hCookie, cookie2)] Nothing
            assertStatusCode 403 resLogoutNoCsrf

            resLogoutNoAuth <- sendRequest app Http.methodPost "/api/auth/logout" [] Nothing
            assertStatusCode 401 resLogoutNoAuth

            resLogout <- sendRequest
                app
                Http.methodPost
                "/api/auth/logout"
                [ (Http.hCookie, cookie2)
                , (csrfHeaderName, TxtEnc.encodeUtf8 (toText loginBody.csrfToken))
                ]
                Nothing
            assertStatusCode 204 resLogout
            WaiTest.simpleBody resLogout `shouldBe` ""
            clearCookie <- extractSetCookieHeader resLogout
            clearCookie `shouldSatisfy` Txt.isInfixOf "Max-Age=0"
            clearCookie `shouldSatisfy` Txt.isInfixOf "tamatsuzura_session=;"

            resAfterLogout <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie2)] Nothing
            assertStatusCode 401 resAfterLogout

            -- 7b. HTTP/2 の複数 Cookie ヘッダ分割送信および非 UTF-8 兄弟 Cookie 混在時も
            --     ログイン・再登録の旧セッション失効および /me 検証が 400 にならず正しく機能する
            resLoginAgain <- sendRequest
                app
                Http.methodPost
                "/api/auth/login"
                [(Http.hCookie, "nonutf8=\xff\xfe")]
                (Just "{\"username\":\"alice_01\",\"password\":\"correct-horse-battery\"}")
            assertStatusCode 200 resLoginAgain
            cookie3 <- extractCookiePair =<< extractSetCookieHeader resLoginAgain

            resMeWithNonUtf8 <- sendRequest
                app
                Http.methodGet
                "/api/me"
                [ (Http.hCookie, "nonutf8=\xff\xfe")
                , (Http.hCookie, cookie3)
                ]
                Nothing
            assertStatusCode 200 resMeWithNonUtf8

            resRotateSplit <- sendRequest
                app
                Http.methodPost
                "/api/auth/login"
                [ (Http.hCookie, "theme=dark")
                , (Http.hCookie, cookie3)
                ]
                (Just "{\"username\":\"alice_01\",\"password\":\"correct-horse-battery\"}")
            assertStatusCode 200 resRotateSplit
            cookie4 <- extractCookiePair =<< extractSetCookieHeader resRotateSplit

            resCookie3Revoked <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie3)] Nothing
            assertStatusCode 401 resCookie3Revoked

            -- ログイン済み状態からの別アカウント新規登録でも分割 Cookie 上の旧セッションが失効する
            resReRegSplit <- sendRequest
                app
                Http.methodPost
                "/api/auth/register"
                [ (Http.hCookie, "theme=dark")
                , (Http.hCookie, cookie4)
                ]
                (Just "{\"username\":\"alice_second\",\"password\":\"second-valid-pass\"}")
            assertStatusCode 201 resReRegSplit
            resCookie4Revoked <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie4)] Nothing
            assertStatusCode 401 resCookie4Revoked

            -- 8. 失効済みセッション (expires_at <= now) は GET /api/me で 401 になる
            now <- getCurrentTime
            expiredTok <- mustRight (mkSessionToken (Txt.replicate 43 "z"))
            expiredCsrf <- mustRight (mkCsrfToken (Txt.replicate 43 "y"))
            let expiredCreated = addUTCTime (-7200) now
                expiredAt      = addUTCTime (-60) now
            -- sqlite-simple の withConnection には OsPath 版がないためテスト準備時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            uidRows <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query_ conn "SELECT id FROM users WHERE username = 'alice_01'" :: IO [SQLite.Only Text]
            case uidRows of
                [SQLite.Only rawUid] -> do
                    aliceId <- mustRight (Aeson.eitherDecode ("\"" <> LazyBS.fromStrict (TxtEnc.encodeUtf8 rawUid) <> "\""))
                    _ <- mustRight =<< withStorage (defaultStorageConfig dbPath) (\ h ->
                        createSessionAt h (hashSessionToken expiredTok) aliceId expiredCsrf expiredCreated expiredAt)
                    resExp <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, sessionCookieName <> "=" <> BS8.replicate 43 'z')] Nothing
                    assertStatusCode 401 resExp
                _ -> expectationFailure "Expected alice_01 row in database"

    it "rejects registration with 403 Forbidden and reports registration_enabled=false on /api/health when RegistrationClosed" $
        withFastTestApp defaultFastAuthConfig { registrationPolicy = RegistrationClosed } $ \ app _ -> do
            resHealth <- sendRequest app Http.methodGet "/api/health" [] Nothing
            assertStatusCode 200 resHealth
            healthBody <- decodeBody resHealth :: IO HealthStatus
            healthBody `shouldBe` HealthStatus { status = "ok", registrationEnabled = False }

            res <- sendRequest app Http.methodPost "/api/auth/register" [] (Just "{\"username\":\"closed_user\",\"password\":\"valid-password-123\"}")
            assertStatusCode 403 res
            err <- decodeBody res :: IO ApiError
            err.code `shouldBe` ErrForbidden

    it "sets Secure attribute on Set-Cookie according to CookieSecureMode and HTTPS/X-Forwarded-Proto" $
        withFastTestAppWith defaultFastAuthConfig defaultHttpSecurityConfig { trustProxyHeaders = True } $ \ app _ -> do
            resProxyHttps <- sendRequest
                app
                Http.methodPost
                "/api/auth/register"
                [("X-Forwarded-Proto", "https")]
                (Just "{\"username\":\"https_user\",\"password\":\"valid-password-123\"}")
            assertStatusCode 201 resProxyHttps
            sc <- extractSetCookieHeader resProxyHttps
            sc `shouldSatisfy` Txt.isInfixOf "; Secure"

    it "manages account profile, password change with other-device revocation, revoke-all sessions, and sliding session extension" $
        withFastTestApp defaultFastAuthConfig $ \ app dbPath -> do
            -- Register device 1 & login device 2
            let regPayloadAcct :: LazyBS.ByteString
                regPayloadAcct = Aeson.encode $ Aeson.object
                    [ "username"     Aeson..= ("acct_user" :: Text)
                    , "display_name" Aeson..= ("初期名" :: Text)
                    , "password"     Aeson..= ("initial-pass-123" :: Text)
                    ]
            resReg <- sendRequest app Http.methodPost "/api/auth/register" [] (Just regPayloadAcct)
            assertStatusCode 201 resReg
            sess1 <- decodeBody resReg :: IO AuthSessionResponse
            cookie1 <- extractCookiePair =<< extractSetCookieHeader resReg
            let csrf1 :: ByteString
                csrf1 = TxtEnc.encodeUtf8 (toText sess1.csrfToken)

            resLogin2 <- sendRequest app Http.methodPost "/api/auth/login" []
                (Just "{\"username\":\"acct_user\",\"password\":\"initial-pass-123\"}")
            assertStatusCode 200 resLogin2
            cookie2 <- extractCookiePair =<< extractSetCookieHeader resLogin2

            -- 1. PUT /api/me/profile updates and clears display_name (CSRF required)
            let updProfPayload :: LazyBS.ByteString
                updProfPayload = Aeson.encode $ Aeson.object
                    [ "display_name" Aeson..= ("新しい名前" :: Text)
                    ]
            resProfNoCsrf <- sendRequest app Http.methodPut "/api/me/profile"
                [(Http.hCookie, cookie1)]
                (Just updProfPayload)
            assertStatusCode 403 resProfNoCsrf

            resProfUpd <- sendRequest app Http.methodPut "/api/me/profile"
                [(Http.hCookie, cookie1), (csrfHeaderName, csrf1)]
                (Just updProfPayload)
            assertStatusCode 200 resProfUpd
            profUpd <- decodeBody resProfUpd :: IO UserProfile
            fmap toText profUpd.displayName `shouldBe` Just "新しい名前"

            resProfClear <- sendRequest app Http.methodPut "/api/me/profile"
                [(Http.hCookie, cookie1), (csrfHeaderName, csrf1)]
                (Just "{\"display_name\":null}")
            assertStatusCode 200 resProfClear
            profCleared <- decodeBody resProfClear :: IO UserProfile
            profCleared.displayName `shouldBe` Nothing

            -- 2. PUT /api/me/password rejects wrong current_password (401 field="current_password") and short new_password (400)
            resWrongCur <- sendRequest app Http.methodPut "/api/me/password"
                [(Http.hCookie, cookie1), (csrfHeaderName, csrf1)]
                (Just "{\"current_password\":\"wrong-pass\",\"new_password\":\"brand-new-pass-123\"}")
            assertStatusCode 401 resWrongCur
            wrongCurErr <- decodeBody resWrongCur :: IO ApiError
            wrongCurErr.code `shouldBe` ErrUnauthorized
            wrongCurErr.field `shouldBe` Just "current_password"

            resShortNew <- sendRequest app Http.methodPut "/api/me/password"
                [(Http.hCookie, cookie1), (csrfHeaderName, csrf1)]
                (Just "{\"current_password\":\"initial-pass-123\",\"new_password\":\"short77\"}")
            assertStatusCode 400 resShortNew

            -- Valid password change rotates current session and revokes device 2
            resPwChg <- sendRequest app Http.methodPut "/api/me/password"
                [(Http.hCookie, cookie1), (csrfHeaderName, csrf1)]
                (Just "{\"current_password\":\"initial-pass-123\",\"new_password\":\"brand-new-pass-123\"}")
            assertStatusCode 200 resPwChg
            sessRotated <- decodeBody resPwChg :: IO AuthSessionResponse
            (sessRotated.csrfToken /= sess1.csrfToken) `shouldBe` True
            cookie1New <- extractCookiePair =<< extractSetCookieHeader resPwChg
            (cookie1New /= cookie1) `shouldBe` True

            -- Old device 1 cookie and device 2 cookie are both revoked; new cookie works without Set-Cookie when recent
            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1)] Nothing
            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie2)] Nothing
            resMeRecent <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1New)] Nothing
            assertStatusCode 200 resMeRecent
            lookup Http.hSetCookie (WaiTest.simpleHeaders resMeRecent) `shouldBe` Nothing

            -- Old password is rejected on login
            resOldPwLogin <- sendRequest app Http.methodPost "/api/auth/login" []
                (Just "{\"username\":\"acct_user\",\"password\":\"initial-pass-123\"}")
            assertStatusCode 401 resOldPwLogin

            -- 3. Sliding session extension triggers when last_accessed_at is older than threshold (including very short TTLs 60..240s)
            slidingExtensionThreshold defaultSessionTtlSeconds `shouldBe` (7 * 24 * 60 * 60 / 4)
            ttl60 <- mustRight (mkSessionTtlSeconds 60)
            ttl120 <- mustRight (mkSessionTtlSeconds 120)
            ttl240 <- mustRight (mkSessionTtlSeconds 240)
            slidingExtensionThreshold ttl60 `shouldBe` 15
            slidingExtensionThreshold ttl120 `shouldBe` 30
            slidingExtensionThreshold ttl240 `shouldBe` 60
            baseTime <- getCurrentTime
            dummyUid <- mustRight (mkUserId "short-ttl-user")
            dummySid <- mustRight (mkSessionId "short-ttl-session")
            dummyTok <- mustRight (mkSessionToken (Txt.replicate 43 "s"))
            dummyCsrf <- mustRight (mkCsrfToken (Txt.replicate 43 "c"))
            let shortSession :: StoredSession
                shortSession = StoredSession
                    { tokenHash        = hashSessionToken dummyTok
                    , sessionId        = dummySid
                    , userId           = dummyUid
                    , csrfToken        = dummyCsrf
                    , createdAt        = baseTime
                    , expiresAt        = addUTCTime 60 baseTime
                    , lastAccessedAt   = baseTime
                    , userAgentSummary = Nothing
                    , createdIp        = Nothing
                    , lastSeenIp       = Nothing
                    }
            shouldExtendSession ttl60 (addUTCTime 14 baseTime) shortSession `shouldBe` False
            shouldExtendSession ttl60 (addUTCTime 15 baseTime) shortSession `shouldBe` True
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"

            -- Even when SQLite has an active write lock (busy_timeout=0), GET /api/auth/me still returns 200 OK without Set-Cookie
            lockAcquired <- newEmptyMVar
            releaseLock <- newEmptyMVar
            lockDone <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired ()
                        takeMVar releaseLock
                        _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
                        pure ()
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired ()
                        _ <- tryPutMVar lockDone ()
                        pure ()
                    )
            takeMVar lockAcquired
            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let zeroTimeoutApp :: Wai.Application
                zeroTimeoutApp = mkFastTestApp defaultFastAuthConfig defaultHttpSecurityConfig (defaultStorageConfig dbPath) { busyTimeoutMs = zeroTimeout }
            resMeLocked <- sendRequest zeroTimeoutApp Http.methodGet "/api/me" [(Http.hCookie, cookie1New)] Nothing
            putMVar releaseLock ()
            takeMVar lockDone
            assertStatusCode 200 resMeLocked
            lookup Http.hSetCookie (WaiTest.simpleHeaders resMeLocked) `shouldBe` Nothing

            -- Once write lock is released, GET /api/me extends session and emits Set-Cookie
            resMeExtended <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1New)] Nothing
            assertStatusCode 200 resMeExtended
            refreshedSetCookie <- extractSetCookieHeader resMeExtended
            refreshedSetCookie `shouldSatisfy` Txt.isInfixOf "Max-Age="

            -- 3b. Sliding session extension also fires on authenticated document APIs (not only /api/auth/me),
            -- but invalid CSRF requests must NEVER trigger sliding extension
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"
            resBadCsrf <- sendRequest app Http.methodPost "/api/documents"
                [(Http.hCookie, cookie1New), (csrfHeaderName, "invalid-csrf-token-value-12345678901234567890")]
                (Just "{\"title\":\"nope\",\"body\":\"x\",\"format\":\"markdown\"}")
            assertStatusCode 403 resBadCsrf
            lookup Http.hSetCookie (WaiTest.simpleHeaders resBadCsrf) `shouldBe` Nothing

            resDocsExtended <- sendRequest app Http.methodGet "/api/documents" [(Http.hCookie, cookie1New)] Nothing
            assertStatusCode 200 resDocsExtended
            refreshedDocsCookie <- extractSetCookieHeader resDocsExtended
            refreshedDocsCookie `shouldSatisfy` Txt.isInfixOf "Max-Age="

            -- Immediate subsequent request within throttle window does NOT emit Set-Cookie
            resDocsNoExtend <- sendRequest app Http.methodGet "/api/documents" [(Http.hCookie, cookie1New)] Nothing
            assertStatusCode 200 resDocsNoExtend
            lookup Http.hSetCookie (WaiTest.simpleHeaders resDocsNoExtend) `shouldBe` Nothing

            -- revoke-all with stale last_accessed_at must only emit the single Max-Age=0 clear cookie
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"

            -- 4. POST /api/auth/sessions/revoke-all revokes all sessions across devices
            resLoginNew2 <- sendRequest app Http.methodPost "/api/auth/login" []
                (Just "{\"username\":\"acct_user\",\"password\":\"brand-new-pass-123\"}")
            assertStatusCode 200 resLoginNew2
            cookieDeviceB <- extractCookiePair =<< extractSetCookieHeader resLoginNew2

            let csrfRotated :: ByteString
                csrfRotated = TxtEnc.encodeUtf8 (toText sessRotated.csrfToken)
            resRevokeAll <- sendRequest app Http.methodPost "/api/auth/sessions/revoke-all"
                [(Http.hCookie, cookie1New), (csrfHeaderName, csrfRotated)]
                Nothing
            assertStatusCode 200 resRevokeAll
            revokedBody <- decodeBody resRevokeAll :: IO RevokeSessionsResponse
            nonNegativeIntValue revokedBody.revokedCount `shouldBe` 2
            clearAllHdr <- extractSetCookieHeader resRevokeAll
            clearAllHdr `shouldSatisfy` Txt.isInfixOf "Max-Age=0"
            length (filter (\ (k, _) -> k == Http.hSetCookie) (WaiTest.simpleHeaders resRevokeAll)) `shouldBe` 1

            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookie1New)] Nothing
            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me" [(Http.hCookie, cookieDeviceB)] Nothing

            -- Logout with stale last_accessed_at must also emit only the single Max-Age=0 clear cookie
            resLoginForLogout <- sendRequest app Http.methodPost "/api/auth/login" []
                (Just "{\"username\":\"acct_user\",\"password\":\"brand-new-pass-123\"}")
            assertStatusCode 200 resLoginForLogout
            sessForLogout <- decodeBody resLoginForLogout :: IO AuthSessionResponse
            cookieForLogout <- extractCookiePair =<< extractSetCookieHeader resLoginForLogout
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"
            resStaleLogout <- sendRequest app Http.methodPost "/api/auth/logout"
                [(Http.hCookie, cookieForLogout), (csrfHeaderName, TxtEnc.encodeUtf8 (toText sessForLogout.csrfToken))]
                Nothing
            assertStatusCode 204 resStaleLogout
            clearLogoutHdr <- extractSetCookieHeader resStaleLogout
            clearLogoutHdr `shouldSatisfy` Txt.isInfixOf "Max-Age=0"
            length (filter (\ (k, _) -> k == Http.hSetCookie) (WaiTest.simpleHeaders resStaleLogout)) `shouldBe` 1

    it "enforces auth 16 KiB body limit, login 429 rate-limiting, security headers, CookiePath, and X-Forwarded-Port" $ do
        -- CookiePath validation & formatting
        customPath <- mustRight (mkCookiePath "/editor")
        cookiePathText customPath `shouldBe` "/editor"
        mkCookiePath "no-leading-slash" `shouldSatisfy` isLeft
        mkCookiePath "/bad;path" `shouldSatisfy` isLeft
        tok <- mustRight (mkSessionToken (Txt.replicate 43 "p"))
        ttl <- mustRight (mkSessionTtlSeconds 600)
        buildSessionCookieHeaderWithPath defaultAuthSessionConfig.cookieName customPath CookieSecureNever False ttl tok
            `shouldSatisfy` Txt.isInfixOf "Path=/editor;"
        buildClearSessionCookieHeaderWithPath defaultAuthSessionConfig.cookieName customPath CookieSecureNever False
            `shouldSatisfy` Txt.isInfixOf "Path=/editor;"

        -- X-Forwarded-Port origin check
        let mkPost :: Http.RequestHeaders -> Wai.Request
            mkPost hdrs =
                (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                    { Wai.requestMethod  = Http.methodPost
                    , Wai.requestHeaders = hdrs
                    }
        validateRequestOrigin True (mkPost
            [ (Http.hHost, "internal")
            , ("X-Forwarded-Proto", "https")
            , ("X-Forwarded-Host", "notes.example.com")
            , ("X-Forwarded-Port", "8443")
            , ("Origin", "https://notes.example.com:8443")
            ]) `shouldBe` Right ()
        validateRequestOrigin True (mkPost
            [ (Http.hHost, "internal")
            , ("X-Forwarded-Proto", "https")
            , ("X-Forwarded-Host", "notes.example.com")
            , ("X-Forwarded-Port", "8443")
            , ("Origin", "https://notes.example.com")
            ]) `shouldSatisfy` isForbidden
        -- Reject out-of-range and 64-bit Int wraparound X-Forwarded-Port values (2^64 + 443)
        validateRequestOrigin True (mkPost
            [ (Http.hHost, "internal")
            , ("X-Forwarded-Proto", "https")
            , ("X-Forwarded-Host", "notes.example.com")
            , ("X-Forwarded-Port", "18446744073709552059")
            , ("Origin", "https://notes.example.com")
            ]) `shouldSatisfy` isForbidden
        validateRequestOrigin True (mkPost
            [ (Http.hHost, "internal")
            , ("X-Forwarded-Proto", "https")
            , ("X-Forwarded-Host", "notes.example.com")
            , ("X-Forwarded-Port", "65536")
            , ("Origin", "https://notes.example.com")
            ]) `shouldSatisfy` isForbidden

        -- Security headers, 16 KiB auth body limit, and 429 brute-force backoff
        withFastTestAppWith defaultFastAuthConfig { cookiePath = customPath } defaultHttpSecurityConfig { trustProxyHeaders = True } $ \ app _ -> do
            resHealthHttps <- sendRequest app Http.methodGet "/api/health" [("X-Forwarded-Proto", "https")] Nothing
            assertStatusCode 200 resHealthHttps
            let hdrs = WaiTest.simpleHeaders resHealthHttps
            lookup "X-Content-Type-Options" hdrs `shouldBe` Just "nosniff"
            lookup "X-Frame-Options" hdrs `shouldBe` Just "DENY"
            lookup "Referrer-Policy" hdrs `shouldBe` Just "no-referrer"
            lookup "Content-Security-Policy" hdrs `shouldBe` Just "default-src 'none'; frame-ancestors 'none'"
            lookup "Permissions-Policy" hdrs `shouldBe` Just "camera=(), microphone=(), geolocation=(), payment=()"
            lookup "Cross-Origin-Opener-Policy" hdrs `shouldBe` Just "same-origin"
            lookup "Cross-Origin-Resource-Policy" hdrs `shouldBe` Just "same-origin"
            lookup "Strict-Transport-Security" hdrs `shouldBe` Just "max-age=31536000"

            -- Oversized auth body (>16 KiB) rejected with 413
            let hugeAuthBody :: LazyBS.ByteString
                hugeAuthBody = "{\"username\":\"alice\",\"password\":\"" <> LazyBS.replicate 20000 97 <> "\"}"
            resHuge <- sendRequest app Http.methodPost "/api/auth/login" [] (Just hugeAuthBody)
            assertStatusCode 413 resHuge

            -- 5 failed logins from IP A -> 6th from IP A returns 429; IP B is NOT locked out (no account lockout DoS)
            mapM_ (\ _ -> do
                r <- sendRequest app Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.10")] (Just "{\"username\":\"brute_user\",\"password\":\"wrong-pass\"}")
                assertStatusCode 401 r
                ) ([1 .. 5] :: [Int])
            resLocked <- sendRequest app Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.10")] (Just "{\"username\":\"brute_user\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resLocked
            lookup "Retry-After" (WaiTest.simpleHeaders resLocked) `shouldSatisfy` maybe False (not . BS8.null)
            lockedErr <- decodeBody resLocked :: IO ApiError
            lockedErr.code `shouldBe` ErrRateLimited
            -- Spoofing internal client IP header cannot bypass lockout
            resSpoofed <- sendRequest app Http.methodPost "/api/auth/login"
                [("X-Forwarded-For", "203.0.113.10"), ("X-TamaTsuzura-Client-IP", "198.51.100.99")]
                (Just "{\"username\":\"brute_user\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resSpoofed
            -- Spoofing X-Forwarded-For left side cannot bypass rightmost real peer IP
            resXffSpoof <- sendRequest app Http.methodPost "/api/auth/login"
                [("X-Forwarded-For", "198.51.100.77, 203.0.113.10")]
                (Just "{\"username\":\"brute_user\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resXffSpoof
            -- Different IP can still attempt login without lockout DoS
            resOtherIp <- sendRequest app Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.20")] (Just "{\"username\":\"brute_user\",\"password\":\"wrong-pass\"}")
            assertStatusCode 401 resOtherIp

            -- Password spraying across 20 distinct usernames from same IP -> 21st triggers IP-level 429
            mapM_ (\ i -> do
                let body :: LazyBS.ByteString
                    body = "{\"username\":\"spray_u_" <> LazyBS.fromStrict (BS8.pack (show i)) <> "\",\"password\":\"wrong-pass\"}"
                r <- sendRequest app Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.55")] (Just body)
                assertStatusCode 401 r
                ) ([1 .. 20] :: [Int])
            resSprayLocked <- sendRequest app Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.55")]
                (Just "{\"username\":\"spray_u_21\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resSprayLocked

            -- Registration IP rate limit: 5 attempts (including 409 conflicts) from same IP -> 6th returns 429
            mapM_ (\ i -> do
                let body :: LazyBS.ByteString
                    body = "{\"username\":\"reg_rl_" <> LazyBS.fromStrict (BS8.pack (show i)) <> "\",\"password\":\"valid-pass-1234\"}"
                r <- sendRequest app Http.methodPost "/api/auth/register" [("X-Forwarded-For", "198.51.100.5")] (Just body)
                assertStatusCode 201 r
                ) ([1 .. 4] :: [Int])
            resRegConflict <- sendRequest app Http.methodPost "/api/auth/register" [("X-Forwarded-For", "198.51.100.5")]
                (Just "{\"username\":\"reg_rl_1\",\"password\":\"valid-pass-1234\"}")
            assertStatusCode 409 resRegConflict
            resRegLocked <- sendRequest app Http.methodPost "/api/auth/register" [("X-Forwarded-For", "198.51.100.5")]
                (Just "{\"username\":\"reg_rl_6\",\"password\":\"valid-pass-1234\"}")
            assertStatusCode 429 resRegLocked

            -- Password change composite rate limit: 4 failures -> success clears counter; 5 failures -> 6th returns 429
            resPwUser <- sendRequest app Http.methodPost "/api/auth/register" [("X-Forwarded-For", "198.51.100.6")]
                (Just "{\"username\":\"pw_rl_user\",\"password\":\"correct-pass-123\"}")
            assertStatusCode 201 resPwUser
            pwSession <- decodeBody resPwUser :: IO AuthSessionResponse
            pwCookie <- extractSetCookieHeader resPwUser >>= extractCookiePair
            let pwHeaders :: Http.RequestHeaders
                pwHeaders =
                    [ (Http.hCookie, pwCookie)
                    , (csrfHeaderName, TxtEnc.encodeUtf8 (toText pwSession.csrfToken))
                    , ("X-Forwarded-For", "198.51.100.6")
                    ]
            mapM_ (\ _ -> do
                r <- sendRequest app Http.methodPut "/api/me/password" pwHeaders
                    (Just "{\"current_password\":\"wrong-current-pass\",\"new_password\":\"new-strong-pass-1\"}")
                assertStatusCode 401 r
                ) ([1 .. 4] :: [Int])
            resPwOk <- sendRequest app Http.methodPut "/api/me/password" pwHeaders
                (Just "{\"current_password\":\"correct-pass-123\",\"new_password\":\"rotated-pass-123\"}")
            assertStatusCode 200 resPwOk
            pwSession2 <- decodeBody resPwOk :: IO AuthSessionResponse
            pwCookie2 <- extractSetCookieHeader resPwOk >>= extractCookiePair
            let pwHeaders2 :: Http.RequestHeaders
                pwHeaders2 =
                    [ (Http.hCookie, pwCookie2)
                    , (csrfHeaderName, TxtEnc.encodeUtf8 (toText pwSession2.csrfToken))
                    , ("X-Forwarded-For", "198.51.100.6")
                    ]
            mapM_ (\ _ -> do
                r <- sendRequest app Http.methodPut "/api/me/password" pwHeaders2
                    (Just "{\"current_password\":\"wrong-current-pass\",\"new_password\":\"new-strong-pass-2\"}")
                assertStatusCode 401 r
                ) ([1 .. 5] :: [Int])
            resPwLocked <- sendRequest app Http.methodPut "/api/me/password" pwHeaders2
                (Just "{\"current_password\":\"wrong-current-pass\",\"new_password\":\"new-strong-pass-2\"}")
            assertStatusCode 429 resPwLocked

        -- When trustProxyHeaders = False, spoofed X-Forwarded-For is ignored for rate limiting
        withFastTestAppWith defaultFastAuthConfig defaultHttpSecurityConfig { trustProxyHeaders = False } $ \ appNoProxy _ -> do
            mapM_ (\ i -> do
                let fakeIp :: ByteString
                    fakeIp = "203.0.113." <> BS8.pack (show i)
                r <- sendRequest appNoProxy Http.methodPost "/api/auth/login" [("X-Forwarded-For", fakeIp)]
                    (Just "{\"username\":\"noproxy_user\",\"password\":\"wrong-pass\"}")
                assertStatusCode 401 r
                ) ([1 .. 5] :: [Int])
            resNoProxyLocked <- sendRequest appNoProxy Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.99")]
                (Just "{\"username\":\"noproxy_user\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resNoProxyLocked

        -- HSTS includeSubDomains is opt-in via hstsIncludeSubDomains = True
        withFastTestAppWith defaultFastAuthConfig defaultHttpSecurityConfig { trustProxyHeaders = True, hstsIncludeSubDomains = True } $ \ appSub _ -> do
            resSub <- sendRequest appSub Http.methodGet "/api/health" [("X-Forwarded-Proto", "https")] Nothing
            assertStatusCode 200 resSub
            lookup "Strict-Transport-Security" (WaiTest.simpleHeaders resSub)
                `shouldBe` Just "max-age=31536000; includeSubDomains"

        -- M32 Phase 1: IPv6 /64 rotation defense, IP-independent user defense, success-independent Argon2id burst cap,
        -- per-user session cap, X-TamaTsuzura-User-Id response header, and session_expires_at
        cap2 <- mustRight (mkMaxSessionsPerUser 2)
        withFastTestAppWith defaultFastAuthConfig { maxSessionsPerUser = cap2 } defaultHttpSecurityConfig { trustProxyHeaders = True } $ \ appM32 _ -> do
            -- 1. IPv6 /64 rotation cannot bypass login rate limit
            mapM_ (\ i -> do
                let v6 :: ByteString
                    v6 = "2001:db8:abcd:1234::" <> BS8.pack (show i)
                r <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", v6)]
                    (Just "{\"username\":\"v6_victim\",\"password\":\"wrong-pass\"}")
                assertStatusCode 401 r
                ) ([1 .. 5] :: [Int])
            resV6Locked <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "2001:db8:abcd:1234::ffff")]
                (Just "{\"username\":\"v6_victim\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resV6Locked
            -- Different /64 subnet is not blocked by the first /64's user+ip key
            resOtherV6 <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "2001:db8:abcd:9999::1")]
                (Just "{\"username\":\"v6_victim\",\"password\":\"wrong-pass\"}")
            assertStatusCode 401 resOtherV6

            -- 2. Distributed login attempts across distinct IPv4 addresses are capped by per-user Argon2id burst (15/min)
            mapM_ (\ i -> do
                let ip :: ByteString
                    ip = "198.51.100." <> BS8.pack (show i)
                r <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", ip)]
                    (Just "{\"username\":\"distributed_victim\",\"password\":\"wrong-pass\"}")
                assertStatusCode 401 r
                ) ([1 .. 15] :: [Int])
            resDistLocked <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "198.51.100.250")]
                (Just "{\"username\":\"distributed_victim\",\"password\":\"wrong-pass\"}")
            assertStatusCode 429 resDistLocked

            -- 3. Authenticated user ID response header, session_expires_at, and per-user session cap (max=2)
            resHealth <- sendRequest appM32 Http.methodGet "/api/health" [] Nothing
            assertStatusCode 200 resHealth
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resHealth) `shouldBe` Nothing

            resReg <- sendRequest appM32 Http.methodPost "/api/auth/register" [("X-Forwarded-For", "203.0.113.101")]
                (Just "{\"username\":\"m32_alice\",\"password\":\"m32-secret-pass-1\"}")
            assertStatusCode 201 resReg
            regSession <- decodeBody resReg :: IO AuthSessionResponse
            regSession.sessionExpiresAt `shouldSatisfy` (/= Nothing)
            let expectedUidHdr :: ByteString
                expectedUidHdr = TxtEnc.encodeUtf8 (toText regSession.user.id)
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resReg) `shouldBe` Just expectedUidHdr
            cookie1 <- extractSetCookieHeader resReg >>= extractCookiePair

            -- Login #2 without prior cookie -> creates 2nd active session
            resLogin2 <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.102")]
                (Just "{\"username\":\"m32_alice\",\"password\":\"m32-secret-pass-1\"}")
            assertStatusCode 200 resLogin2
            login2Session <- decodeBody resLogin2 :: IO AuthSessionResponse
            login2Session.sessionExpiresAt `shouldSatisfy` (/= Nothing)
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resLogin2) `shouldBe` Just expectedUidHdr
            cookie2 <- extractSetCookieHeader resLogin2 >>= extractCookiePair

            -- Login #3 without prior cookie -> cap=2 evicts oldest session (cookie1)
            resLogin3 <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.103")]
                (Just "{\"username\":\"m32_alice\",\"password\":\"m32-secret-pass-1\"}")
            assertStatusCode 200 resLogin3
            cookie3 <- extractSetCookieHeader resLogin3 >>= extractCookiePair

            resMe1 <- sendRequest appM32 Http.methodGet "/api/me" [(Http.hCookie, cookie1)] Nothing
            assertStatusCode 401 resMe1
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resMe1) `shouldBe` Nothing

            resMe2 <- sendRequest appM32 Http.methodGet "/api/me" [(Http.hCookie, cookie2)] Nothing
            assertStatusCode 200 resMe2
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resMe2) `shouldBe` Just expectedUidHdr

            resDocs <- sendRequest appM32 Http.methodGet "/api/documents" [(Http.hCookie, cookie3)] Nothing
            assertStatusCode 200 resDocs
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDocs) `shouldBe` Just expectedUidHdr

            -- 4. Success-independent Argon2id burst cap blocks rapid repeated valid logins (>15/min for same user)
            -- Already ran 2 valid logins for m32_alice above; next 13 succeed (total 15), 16th returns 429
            mapM_ (\ _ -> do
                r <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.104")]
                    (Just "{\"username\":\"m32_alice\",\"password\":\"m32-secret-pass-1\"}")
                assertStatusCode 200 r
                ) ([1 .. 13] :: [Int])
            resBurstBlocked <- sendRequest appM32 Http.methodPost "/api/auth/login" [("X-Forwarded-For", "203.0.113.104")]
                (Just "{\"username\":\"m32_alice\",\"password\":\"m32-secret-pass-1\"}")
            assertStatusCode 429 resBurstBlocked

            -- 5. Authenticated 4xx error responses, logout, and revoke-all omit X-TamaTsuzura-User-Id;
            --    password change includes X-TamaTsuzura-User-Id + session_expires_at and enforces pwchange-user limit (10 across IPs)
            resLatestLogin <- sendRequest appM32 Http.methodPost "/api/auth/register" [("X-Forwarded-For", "203.0.113.105")]
                (Just "{\"username\":\"m32_bob\",\"password\":\"m32-secret-pass-2\"}")
            assertStatusCode 201 resLatestLogin
            bobSess <- decodeBody resLatestLogin :: IO AuthSessionResponse
            bobCookie <- extractSetCookieHeader resLatestLogin >>= extractCookiePair
            let bobUidHdr :: ByteString
                bobUidHdr = TxtEnc.encodeUtf8 (toText bobSess.user.id)

            -- Authenticated 404 must NOT leak X-TamaTsuzura-User-Id
            resBobMissingDoc <- sendRequest appM32 Http.methodGet "/api/documents/nonexistent-doc-id"
                [(Http.hCookie, bobCookie)]
                Nothing
            assertStatusCode 404 resBobMissingDoc
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resBobMissingDoc) `shouldBe` Nothing

            -- Authenticated 401 on wrong current_password must NOT leak X-TamaTsuzura-User-Id
            resBobBadPw <- sendRequest appM32 Http.methodPut "/api/me/password"
                [ (Http.hCookie, bobCookie)
                , (csrfHeaderName, TxtEnc.encodeUtf8 (toText bobSess.csrfToken))
                , ("X-Forwarded-For", "203.0.113.110")
                ]
                (Just "{\"current_password\":\"wrong-current\",\"new_password\":\"m32-new-secret-2\"}")
            assertStatusCode 401 resBobBadPw
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resBobBadPw) `shouldBe` Nothing

            -- Successful PUT /api/me/password emits X-TamaTsuzura-User-Id and session_expires_at
            resBobPwOk <- sendRequest appM32 Http.methodPut "/api/me/password"
                [ (Http.hCookie, bobCookie)
                , (csrfHeaderName, TxtEnc.encodeUtf8 (toText bobSess.csrfToken))
                , ("X-Forwarded-For", "203.0.113.110")
                ]
                (Just "{\"current_password\":\"m32-secret-pass-2\",\"new_password\":\"m32-new-secret-2\"}")
            assertStatusCode 200 resBobPwOk
            bobPwSess <- decodeBody resBobPwOk :: IO AuthSessionResponse
            bobPwSess.sessionExpiresAt `shouldSatisfy` (/= Nothing)
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resBobPwOk) `shouldBe` Just bobUidHdr
            bobCookie2 <- extractSetCookieHeader resBobPwOk >>= extractCookiePair

            -- IP-independent pwchange-user limit triggers after 10 failures across distinct IPs
            mapM_ (\ i -> do
                let ip :: ByteString
                    ip = "203.0.113." <> BS8.pack (show (120 + i))
                r <- sendRequest appM32 Http.methodPut "/api/me/password"
                    [ (Http.hCookie, bobCookie2)
                    , (csrfHeaderName, TxtEnc.encodeUtf8 (toText bobPwSess.csrfToken))
                    , ("X-Forwarded-For", ip)
                    ]
                    (Just "{\"current_password\":\"wrong-current\",\"new_password\":\"m32-new-secret-3\"}")
                assertStatusCode 401 r
                ) ([1 .. 10] :: [Int])
            resPwUserLocked <- sendRequest appM32 Http.methodPut "/api/me/password"
                [ (Http.hCookie, bobCookie2)
                , (csrfHeaderName, TxtEnc.encodeUtf8 (toText bobPwSess.csrfToken))
                , ("X-Forwarded-For", "203.0.113.199")
                ]
                (Just "{\"current_password\":\"wrong-current\",\"new_password\":\"m32-new-secret-3\"}")
            assertStatusCode 429 resPwUserLocked

            -- Revoke-all omits X-TamaTsuzura-User-Id
            resBobRevoke <- sendRequest appM32 Http.methodPost "/api/auth/sessions/revoke-all"
                [(Http.hCookie, bobCookie2), (csrfHeaderName, TxtEnc.encodeUtf8 (toText bobPwSess.csrfToken))]
                Nothing
            assertStatusCode 200 resBobRevoke
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resBobRevoke) `shouldBe` Nothing

            -- Logout omits X-TamaTsuzura-User-Id
            resCarol <- sendRequest appM32 Http.methodPost "/api/auth/register" [("X-Forwarded-For", "203.0.113.106")]
                (Just "{\"username\":\"m32_carol\",\"password\":\"m32-secret-pass-3\"}")
            assertStatusCode 201 resCarol
            carolSess <- decodeBody resCarol :: IO AuthSessionResponse
            carolCookie <- extractSetCookieHeader resCarol >>= extractCookiePair
            resCarolLogout <- sendRequest appM32 Http.methodPost "/api/auth/logout"
                [(Http.hCookie, carolCookie), (csrfHeaderName, TxtEnc.encodeUtf8 (toText carolSess.csrfToken))]
                Nothing
            assertStatusCode 204 resCarolLogout
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resCarolLogout) `shouldBe` Nothing

csrfAndIsolationSpec :: Spec
csrfAndIsolationSpec = describe "CSRF enforcement, Origin check, and multi-user API isolation" $ do
    it "enforces 401 unauthenticated, 403 missing/mismatched CSRF or bad Origin, and strict 404 owner isolation across all document endpoints" $
        withFastTestApp defaultFastAuthConfig $ \ app _ -> do
            -- 未認証アクセスは全文書・メタデータエンドポイントで 401
            resUnauthList <- sendRequest app Http.methodGet "/api/documents" [] Nothing
            assertStatusCode 401 resUnauthList
            resUnauthCreate <- sendRequest app Http.methodPost "/api/documents" [] (Just "{}")
            assertStatusCode 401 resUnauthCreate
            resUnauthTags <- sendRequest app Http.methodGet "/api/tags" [] Nothing
            assertStatusCode 401 resUnauthTags
            resUnauthFolders <- sendRequest app Http.methodGet "/api/folders" [] Nothing
            assertStatusCode 401 resUnauthFolders

            -- クロスオリジン Origin はログイン・登録を含め 403 で遮断
            resEvilReg <- sendRequest
                app
                Http.methodPost
                "/api/auth/register"
                [(Http.hHost, "app.example"), ("Origin", "https://evil.example")]
                (Just "{\"username\":\"evil_user\",\"password\":\"valid-password-123\"}")
            assertStatusCode 403 resEvilReg
            resEvilLogin <- sendRequest
                app
                Http.methodPost
                "/api/auth/login"
                [(Http.hHost, "app.example"), ("Origin", "https://evil.example")]
                (Just "{\"username\":\"evil_user\",\"password\":\"valid-password-123\"}")
            assertStatusCode 403 resEvilLogin

            -- Alice と Bob を登録
            alice <- registerUser app "alice" "password-alice-1"
            bob <- registerUser app "bob" "password-bob-1"

            -- 同一オリジン Origin + 正しい CSRF トークンで Alice が文書を作成できる
            resAliceCreate <- sendRequest
                app
                Http.methodPost
                "/api/documents"
                [ (Http.hCookie, alice.cookieHeader)
                , (csrfHeaderName, alice.csrfToken)
                , (Http.hHost, "app.example")
                , ("Origin", "http://app.example")
                ]
                (Just "{\"title\":\"Alice Secret\",\"body\":\"private\",\"folder\":\"alice/dir\",\"tags\":[\"secret\"]}")
            assertStatusCode 201 resAliceCreate
            aliceDoc <- decodeBody resAliceCreate :: IO Document
            let aliceDocPath :: ByteString
                aliceDocPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText aliceDoc.id)

            -- CSRF トークン未添付・他ユーザーの CSRF トークン・不正 Origin は全変更 API で 403
            let updateJson :: LazyBS.ByteString
                updateJson = "{\"title\":\"Edited\",\"body\":\"x\",\"format\":\"markdown\",\"folder\":null,\"tags\":[]}"

            resNoCsrfCreate <- sendRequest app Http.methodPost "/api/documents" [(Http.hCookie, alice.cookieHeader)] (Just "{}")
            assertStatusCode 403 resNoCsrfCreate

            resWrongCsrfCreate <- sendRequest app Http.methodPost "/api/documents" [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, bob.csrfToken)] (Just "{}")
            assertStatusCode 403 resWrongCsrfCreate

            resNoCsrfPut <- sendRequest app Http.methodPut aliceDocPath [(Http.hCookie, alice.cookieHeader)] (Just updateJson)
            assertStatusCode 403 resNoCsrfPut

            resNoCsrfDel <- sendRequest app Http.methodDelete aliceDocPath [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 403 resNoCsrfDel

            resNoCsrfRestore <- sendRequest app Http.methodPost (aliceDocPath <> "/restore") [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 403 resNoCsrfRestore

            resNoCsrfPerm <- sendRequest app Http.methodDelete (aliceDocPath <> "/permanent") [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 403 resNoCsrfPerm

            resBadOriginDoc <- sendRequest
                app
                Http.methodPost
                "/api/documents"
                [ (Http.hCookie, alice.cookieHeader)
                , (csrfHeaderName, alice.csrfToken)
                , (Http.hHost, "app.example")
                , ("Origin", "https://attacker.example")
                ]
                (Just "{}")
            assertStatusCode 403 resBadOriginDoc

            -- Bob は自身の文書を作成でき、Alice の文書・タグ・フォルダは完全に不可視 (404)
            resBobCreate <- sendRequest
                app
                Http.methodPost
                "/api/documents"
                [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)]
                (Just "{\"title\":\"Bob Public\",\"body\":\"hi\",\"folder\":\"bob/dir\",\"tags\":[\"bobtag\"]}")
            assertStatusCode 201 resBobCreate
            bobDoc <- decodeBody resBobCreate :: IO Document

            resBobList <- sendRequest app Http.methodGet "/api/documents?status=all" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resBobList
            bobList <- decodeBody resBobList :: IO DocumentListResponse
            nonNegativeIntValue bobList.total `shouldBe` 1
            map (\ s -> s.id) bobList.documents `shouldBe` [bobDoc.id]

            resBobTags <- sendRequest app Http.methodGet "/api/tags" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resBobTags
            bobTags <- decodeBody resBobTags :: IO TagListResponse
            map toText bobTags.tags `shouldBe` ["bobtag"]

            resBobFolders <- sendRequest app Http.methodGet "/api/folders" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resBobFolders
            bobFolders <- decodeBody resBobFolders :: IO FolderListResponse
            map toText bobFolders.folders `shouldBe` ["bob/dir"]

            -- Bob が Alice の文書 ID へアクセス・変更を試みてもすべて 404 Not Found
            resBobGetAlice <- sendRequest app Http.methodGet aliceDocPath [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 404 resBobGetAlice

            resBobPutAlice <- sendRequest app Http.methodPut aliceDocPath [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)] (Just updateJson)
            assertStatusCode 404 resBobPutAlice

            resBobDelAlice <- sendRequest app Http.methodDelete aliceDocPath [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)] Nothing
            assertStatusCode 404 resBobDelAlice

            resBobRestoreAlice <- sendRequest app Http.methodPost (aliceDocPath <> "/restore") [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)] Nothing
            assertStatusCode 404 resBobRestoreAlice

            resBobPermAlice <- sendRequest app Http.methodDelete (aliceDocPath <> "/permanent") [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)] Nothing
            assertStatusCode 404 resBobPermAlice

            -- Alice がゴミ箱へ移動しても Bob の PUT は 409 ではなく 404 のまま (状態漏洩なし)
            resAliceTrash <- sendRequest app Http.methodDelete aliceDocPath [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)] Nothing
            assertStatusCode 200 resAliceTrash

            resBobPutAliceTrashed <- sendRequest app Http.methodPut aliceDocPath [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)] (Just updateJson)
            assertStatusCode 404 resBobPutAliceTrashed

walNonBlockingMeSpec :: Spec
walNonBlockingMeSpec = describe "CGI/WAL non-blocking read on authenticated GET /api/auth/me" $ do
    it "serves GET /api/auth/me with busy_timeout=0 during an active SQLite write lock" $
        withTempDbPath "wal-me.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath

                app :: Wai.Application
                app = mkFastTestApp defaultFastAuthConfig defaultHttpSecurityConfig baseCfg
            alice <- registerUser app "wal_alice" "valid-password-123"

            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let noWaitCfg :: StorageConfig
                noWaitCfg = (defaultStorageConfig dbPath) { busyTimeoutMs = zeroTimeout }

                noWaitApp :: Wai.Application
                noWaitApp = mkFastTestApp defaultFastAuthConfig defaultHttpSecurityConfig noWaitCfg

            -- sqlite-simple の withConnection には OsPath 版がないためロック検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            lockAcquired <- newEmptyMVar
            releaseSignal <- newEmptyMVar
            lockDone <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired (Right ())
                        takeMVar releaseSignal
                        _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
                        pure ()
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired (Left ("Lock thread exited early" :: Text))
                        _ <- tryPutMVar lockDone ()
                        pure ()
                    )
            _ <- mustRight =<< takeMVar lockAcquired
            resMe <- sendRequest noWaitApp Http.methodGet "/api/me" [(Http.hCookie, alice.cookieHeader)] Nothing
            putMVar releaseSignal ()
            takeMVar lockDone
            assertStatusCode 200 resMe
            meBody <- decodeBody resMe :: IO AuthSessionResponse
            meBody.user `shouldBe` alice.profile

systemVersionSpec :: Spec
systemVersionSpec = describe "Authenticated GET /api/system/version metadata diagnostics" $ do
    it "protects GET /api/system/version with session auth, returns configured metadata, and keeps /api/health free of version details" $
        withTempDbPath "system-version.sqlite3" $ \ dbPath -> do
            let configuredVersion :: SystemVersionInfo
                configuredVersion = SystemVersionInfo
                    { commit     = Just "942e559"
                    , commitDate = Just "2026-12-04T12:15:56+09:00"
                    , builtAt    = Just "2026-12-04T03:20:00Z"
                    , deployedAt = Just "2026-12-04T03:25:00Z"
                    }
                app :: Wai.Application
                app = mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
                    { appAuth        = defaultFastAuthConfig
                    , appVersionInfo = configuredVersion
                    }

            -- Unauthenticated /api/system/version must be rejected with 401
            resUnauth <- sendRequest app Http.methodGet "/api/system/version" [] Nothing
            assertStatusCode 401 resUnauth
            assertNoStoreHeader resUnauth
            unauthErr <- decodeBody resUnauth :: IO ApiError
            unauthErr.code `shouldBe` ErrUnauthorized

            -- Unauthenticated /api/health must not expose commit/build/deploy details
            resHealth <- sendRequest app Http.methodGet "/api/health" [] Nothing
            assertStatusCode 200 resHealth
            healthJson <- decodeBody resHealth :: IO Aeson.Value
            healthJson `shouldBe` Aeson.object
                [ "status" Aeson..= ("ok" :: Text)
                , "registration_enabled" Aeson..= True
                ]

            -- Authenticated /api/system/version returns configured metadata with no-store & X-TamaTsuzura-User-Id
            alice <- registerUser app "version_alice" "correct-horse-battery"
            resAuthed <- sendRequest app Http.methodGet "/api/system/version" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resAuthed
            assertNoStoreHeader resAuthed
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resAuthed)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText alice.profile.id))
            verBody <- decodeBody resAuthed :: IO SystemVersionInfo
            verBody `shouldBe` configuredVersion

            -- CGI application also wires CgiConfig.versionInfo identically
            let cgiApp :: Wai.Application
                cgiApp = mkCgiApplication CgiConfig
                    { storage      = defaultStorageConfig dbPath
                    , scriptName   = Just "/api"
                    , remoteAddr   = Just "127.0.0.1"
                    , isHttps      = True
                    , auth         = defaultFastAuthConfig
                    , httpSecurity = defaultHttpSecurityConfig
                    , versionInfo  = configuredVersion
                    }
            resCgi <- sendRequest cgiApp Http.methodGet "/system/version" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resCgi
            cgiVerBody <- decodeBody resCgi :: IO SystemVersionInfo
            cgiVerBody `shouldBe` configuredVersion

    it "serves /api/me/preferences and /api/me/cursors with auth, CSRF, optimistic lock, isolation, security headers, and cascade" $
        withFastTestApp defaultFastAuthConfig $ \ app dbPath -> do
            -- Unauthenticated requests return 401
            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me/preferences" [] Nothing
            assertStatusCode 401 =<< sendRequest app Http.methodPut "/api/me/preferences" []
                (Just (Aeson.encode (UpdateUserPreferencesRequest (Just 0) emptyUserPreferencesPayload)))
            assertStatusCode 401 =<< sendRequest app Http.methodGet "/api/me/cursors" [] Nothing
            assertStatusCode 401 =<< sendRequest app Http.methodPut "/api/me/cursors" []
                (Just (Aeson.encode (BatchUpsertCursorsRequest [])))

            alice <- registerUser app "pref_alice" "alice-pass-1234"
            bob <- registerUser app "pref_bob" "bob-pass-12345"

            -- Initial GET /api/me/preferences returns version=0, X-TamaTsuzura-User-Id, and Cache-Control: no-store
            resGet0 <- sendRequest app Http.methodGet "/api/me/preferences" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resGet0
            assertNoStoreHeader resGet0
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resGet0)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText alice.profile.id))
            pref0 <- decodeBody resGet0 :: IO UserPreferencesResponse
            nonNegativeIntValue pref0.version `shouldBe` 0
            pref0.updatedAt `shouldBe` Nothing

            -- PUT without CSRF returns 403
            Right sqActive <- pure (mkSearchQuery "第一章 -没")
            Right tagNovel <- pure (mkTag "novel")
            Right tsNovel  <- pure (mkTagSet [tagNovel])
            Right fpNovels <- pure (mkFolderPath "novels")
            let sampleSavedSearch :: SavedSearch
                sampleSavedSearch = SavedSearch
                    { id           = "ss-active-novels"
                    , name         = "執筆中の長編"
                    , query        = sqActive
                    , tagFilter    = TagFilterTags tsNovel TagModeAnd
                    , folderFilter = FolderFilterPath fpNovels True
                    , format       = Just FormatMarkdown
                    , pinned       = True
                    , sort         = Just SortUpdatedDesc
                    }
                req1 :: UpdateUserPreferencesRequest
                req1 = UpdateUserPreferencesRequest
                    { baseVersion = Just 0
                    , preferences = emptyUserPreferencesPayload
                        { display           = Just defaultSyncedDisplaySettings
                            { theme      = ThemeDark
                            , fontFamily = FontFamilySerif
                            }
                        , enabledExtensions = ["ruby-tools", "markdown-formatter"]
                        , savedSearches     = [sampleSavedSearch]
                        }
                    }
            resNoCsrf <- sendRequest app Http.methodPut "/api/me/preferences"
                [(Http.hCookie, alice.cookieHeader)]
                (Just (Aeson.encode req1))
            assertStatusCode 403 resNoCsrf

            -- Valid PUT persists version=1 with X-TamaTsuzura-User-Id & Cache-Control: no-store
            resPut1 <- sendRequest app Http.methodPut "/api/me/preferences"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode req1))
            assertStatusCode 200 resPut1
            assertNoStoreHeader resPut1
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resPut1)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText alice.profile.id))
            pref1 <- decodeBody resPut1 :: IO UserPreferencesResponse
            nonNegativeIntValue pref1.version `shouldBe` 1
            pref1.preferences.enabledExtensions `shouldBe` ["markdown-formatter", "ruby-tools"]
            pref1.preferences.savedSearches `shouldBe` [sampleSavedSearch]

            -- Stale base_version returns 409 Conflict with field=base_version
            resStale <- sendRequest app Http.methodPut "/api/me/preferences"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode req1))
            assertStatusCode 409 resStale
            staleErr <- decodeBody resStale :: IO ApiError
            staleErr.code `shouldBe` ErrConflict
            staleErr.field `shouldBe` Just "base_version"

            -- Valid > 16 KiB preferences PUT (e.g. 24 KiB macro store) succeeds via dedicated 512 KiB route limit
            let mediumPayload :: UpdateUserPreferencesRequest
                mediumPayload = UpdateUserPreferencesRequest
                    { baseVersion = Just 1
                    , preferences = req1.preferences
                        { keyboardMacros = Just MacroStore
                            { activeSlotId       = MacroSlotId "slot-med"
                            , slots              =
                                [ MacroSlot
                                    { slotId = MacroSlotId "slot-med"
                                    , name   = "中規模マクロ"
                                    , steps  = replicate 8 (MacroInsertText (Txt.replicate 3000 "m"))
                                    }
                                ]
                            , lastRepeatCount    = 2
                            , lastRepeatUntilEnd = False
                            }
                        }
                    }
            resMedium <- sendRequest app Http.methodPut "/api/me/preferences"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode mediumPayload))
            assertStatusCode 200 resMedium
            prefMed <- decodeBody resMedium :: IO UserPreferencesResponse
            nonNegativeIntValue prefMed.version `shouldBe` 2

            -- Oversized payload (> 256 KiB canonical, still below 512 KiB HTTP cap) returns 413 with field=preferences
            let bigPayload :: UpdateUserPreferencesRequest
                bigPayload = UpdateUserPreferencesRequest
                    { baseVersion = Just 2
                    , preferences = emptyUserPreferencesPayload
                        { keyboardMacros = Just MacroStore
                            { activeSlotId       = MacroSlotId "quick"
                            , slots              =
                                [ MacroSlot
                                    { slotId = MacroSlotId "x"
                                    , name   = "Big"
                                    , steps  = replicate 80 (MacroInsertText (Txt.replicate 4000 "a"))
                                    }
                                ]
                            , lastRepeatCount    = 1
                            , lastRepeatUntilEnd = False
                            }
                        }
                    }
            resBig <- sendRequest app Http.methodPut "/api/me/preferences"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode bigPayload))
            assertStatusCode 413 resBig
            bigErr <- decodeBody resBig :: IO ApiError
            bigErr.code `shouldBe` ErrPayloadTooLarge
            bigErr.field `shouldBe` Just "preferences"

            -- Oversized cursor batch (> 64 KiB raw HTTP limit) rejected with 413 at middleware layer
            let hugeCursorRaw :: LazyBS.ByteString
                hugeCursorRaw = "{\"cursors\":[{\"document_id\":\"" <> LazyBS.replicate 70000 97 <> "\",\"cursor_offset\":0,\"scroll_top\":0,\"updated_at\":\"2026-12-08T00:00:00Z\"}]}"
            resHugeCursor <- sendRequest app Http.methodPut "/api/me/cursors"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just hugeCursorRaw)
            assertStatusCode 413 resHugeCursor

            -- CGI SCRIPT_NAME=/api routing works identically for /me/preferences (>16 KiB body limit included)
            let cgiPrefApp :: Wai.Application
                cgiPrefApp = mkCgiApplication CgiConfig
                    { storage      = defaultStorageConfig dbPath
                    , scriptName   = Just "/api"
                    , remoteAddr   = Just "127.0.0.1"
                    , isHttps      = True
                    , auth         = defaultFastAuthConfig
                    , httpSecurity = defaultHttpSecurityConfig
                    , versionInfo  = emptySystemVersionInfo
                    }
            resCgiPref <- sendRequest cgiPrefApp Http.methodGet "/me/preferences" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resCgiPref
            cgiPrefBody <- decodeBody resCgiPref :: IO UserPreferencesResponse
            nonNegativeIntValue cgiPrefBody.version `shouldBe` 2
            resCgiPut <- sendRequest cgiPrefApp Http.methodPut "/me/preferences"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode (UpdateUserPreferencesRequest (Just 2) mediumPayload.preferences)))
            assertStatusCode 200 resCgiPut
            cgiPutBody <- decodeBody resCgiPut :: IO UserPreferencesResponse
            nonNegativeIntValue cgiPutBody.version `shouldBe` 3

            -- Owner isolation: Bob still sees version=0
            resBobGet <- sendRequest app Http.methodGet "/api/me/preferences" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resBobGet
            bobPref <- decodeBody resBobGet :: IO UserPreferencesResponse
            nonNegativeIntValue bobPref.version `shouldBe` 0

            -- Create docs for Alice and Bob to test cursor sync, isolation, CSRF, and permanent delete cascade
            resAliceDoc <- sendRequest app Http.methodPost "/api/documents"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just "{\"title\":\"Alice Cursor\",\"body\":\"hello world\",\"format\":\"markdown\"}")
            assertStatusCode 201 resAliceDoc
            aliceDoc <- decodeBody resAliceDoc :: IO Document

            resBobDoc <- sendRequest app Http.methodPost "/api/documents"
                [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)]
                (Just "{\"title\":\"Bob Cursor\",\"body\":\"secret\",\"format\":\"markdown\"}")
            assertStatusCode 201 resBobDoc
            bobDoc <- decodeBody resBobDoc :: IO Document

            now <- getCurrentTime
            let cursorBatch :: BatchUpsertCursorsRequest
                cursorBatch = BatchUpsertCursorsRequest
                    [ SyncedCursorPosition aliceDoc.id 42 180 now
                    , SyncedCursorPosition bobDoc.id 10 20 now
                    ]
            -- PUT cursors without CSRF returns 403
            resCurNoCsrf <- sendRequest app Http.methodPut "/api/me/cursors"
                [(Http.hCookie, alice.cookieHeader)]
                (Just (Aeson.encode cursorBatch))
            assertStatusCode 403 resCurNoCsrf

            -- Valid PUT cursors applies Alice's doc and silently skips Bob's doc
            resCurPut <- sendRequest app Http.methodPut "/api/me/cursors"
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                (Just (Aeson.encode cursorBatch))
            assertStatusCode 200 resCurPut
            assertNoStoreHeader resCurPut
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resCurPut)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText alice.profile.id))
            curPutBody <- decodeBody resCurPut :: IO BatchUpsertCursorsResponse
            curPutBody `shouldBe` BatchUpsertCursorsResponse
                { appliedCount = clampNonNegativeInt 1
                , skippedCount = clampNonNegativeInt 1
                }

            -- GET cursors returns Alice's doc only
            resCurGet <- sendRequest app Http.methodGet "/api/me/cursors"
                [(Http.hCookie, alice.cookieHeader)]
                Nothing
            assertStatusCode 200 resCurGet
            assertNoStoreHeader resCurGet
            curGetBody <- decodeBody resCurGet :: IO CursorPositionsResponse
            map (.documentId) curGetBody.cursors `shouldBe` [aliceDoc.id]
            map (.cursorOffset) curGetBody.cursors `shouldBe` [42]

            -- Permanent delete of Alice's doc cascades removal of cursor position
            let docPath :: ByteString
                docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText aliceDoc.id)
            assertStatusCode 200 =<< sendRequest app Http.methodDelete docPath
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)] Nothing
            assertStatusCode 204 =<< sendRequest app Http.methodDelete (docPath <> "/permanent")
                [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)] Nothing
            resCurAfter <- sendRequest app Http.methodGet "/api/me/cursors"
                [(Http.hCookie, alice.cookieHeader)]
                Nothing
            assertStatusCode 200 resCurAfter
            curAfterBody <- decodeBody resCurAfter :: IO CursorPositionsResponse
            curAfterBody.cursors `shouldBe` []

m71StorageUsageApiSpec :: Spec
m71StorageUsageApiSpec = describe "M71 Phase 1 /api/me/storage-usage and /api/me/trash-retention" $ do
    it "returns storage usage, enforces CSRF and validation on trash-retention, and isolates users" $
        withFastTestApp defaultFastAuthConfig $ \ app _dbPath -> do
            -- 1. Unauthenticated requests rejected with 401
            resUnauthGet <- sendRequest app Http.methodGet "/api/me/storage-usage" [] Nothing
            assertStatusCode 401 resUnauthGet
            resUnauthPut <- sendRequest app Http.methodPut "/api/me/trash-retention" [] (Just "{\"trash_retention_days\":30}")
            assertStatusCode 401 resUnauthPut

            alice <- registerUser app "m71_api_alice" "alice-pass-1234"
            bob   <- registerUser app "m71_api_bob"   "bob-pass-1234"

            -- 2. Create 2 docs for Alice and trash 1 of them
            let aliceHeaders :: Http.RequestHeaders
                aliceHeaders = [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
            resDoc1 <- sendRequest app Http.methodPost "/api/documents" aliceHeaders
                (Just "{\"title\":\"Active Doc\",\"body\":\"Hello active\",\"format\":\"markdown\"}")
            assertStatusCode 201 resDoc1
            resDoc2 <- sendRequest app Http.methodPost "/api/documents" aliceHeaders
                (Just "{\"title\":\"Trash Doc\",\"body\":\"Hello trashed\",\"format\":\"markdown\"}")
            assertStatusCode 201 resDoc2
            doc2 <- decodeBody resDoc2 :: IO Document
            resTrash <- sendRequest app Http.methodDelete ("/api/documents/" <> TxtEnc.encodeUtf8 (toText doc2.id)) aliceHeaders Nothing
            assertStatusCode 200 resTrash

            -- 3. GET /api/me/storage-usage returns counts, bytes, quotas, no-store, and isolates Bob
            resUsageAlice <- sendRequest app Http.methodGet "/api/me/storage-usage" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resUsageAlice
            assertNoStoreHeader resUsageAlice
            usageAlice <- decodeBody resUsageAlice :: IO StorageUsageResponse
            nonNegativeIntValue usageAlice.activeDocuments `shouldBe` 1
            nonNegativeIntValue usageAlice.trashedDocuments `shouldBe` 1
            nonNegativeInt64Value usageAlice.activeBytes `shouldSatisfy` (> 0)
            nonNegativeInt64Value usageAlice.trashedBytes `shouldSatisfy` (> 0)
            nonNegativeInt64Value usageAlice.totalBytes `shouldBe` (nonNegativeInt64Value usageAlice.activeBytes + nonNegativeInt64Value usageAlice.trashedBytes + nonNegativeInt64Value usageAlice.preferencesBytes)
            positiveIntValue usageAlice.maxDocumentsPerUser `shouldSatisfy` (> 0)
            positiveInt64Value usageAlice.maxTotalStorageBytesPerUser `shouldSatisfy` (> 0)
            positiveIntValue usageAlice.maxRevisionsPerDocument `shouldSatisfy` (> 0)
            usageAlice.trashRetentionDays `shouldBe` Nothing

            resUsageBob <- sendRequest app Http.methodGet "/api/me/storage-usage" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resUsageBob
            usageBob <- decodeBody resUsageBob :: IO StorageUsageResponse
            nonNegativeIntValue usageBob.activeDocuments `shouldBe` 0
            nonNegativeIntValue usageBob.trashedDocuments `shouldBe` 0
            nonNegativeInt64Value usageBob.totalBytes `shouldBe` 0

            -- 4. PUT /api/me/trash-retention requires CSRF and validates bounds
            resNoCsrf <- sendRequest app Http.methodPut "/api/me/trash-retention"
                [(Http.hCookie, alice.cookieHeader)]
                (Just "{\"trash_retention_days\":30}")
            assertStatusCode 403 resNoCsrf

            resOutOfRange <- sendRequest app Http.methodPut "/api/me/trash-retention"
                aliceHeaders
                (Just "{\"trash_retention_days\":0}")
            assertStatusCode 400 resOutOfRange
            errOutOfRange <- decodeBody resOutOfRange :: IO ApiError
            errOutOfRange.code `shouldBe` ErrValidation
            errOutOfRange.field `shouldBe` Just "trash_retention_days"

            resMissingKey <- sendRequest app Http.methodPut "/api/me/trash-retention"
                aliceHeaders
                (Just "{}")
            assertStatusCode 400 resMissingKey

            -- 5. PUT /api/me/trash-retention returns dedicated TrashRetentionResponse, persists, and disables cleanly with null
            resEnable <- sendRequest app Http.methodPut "/api/me/trash-retention"
                aliceHeaders
                (Just "{\"trash_retention_days\":30}")
            assertStatusCode 200 resEnable
            assertNoStoreHeader resEnable
            retEnabled <- decodeBody resEnable :: IO TrashRetentionResponse
            fmap trashRetentionDaysValue retEnabled.trashRetentionDays `shouldBe` Just 30
            nonNegativeIntValue retEnabled.purgedCount `shouldBe` 0

            -- Bob remains unaffected (Nothing)
            resUsageBob2 <- sendRequest app Http.methodGet "/api/me/storage-usage" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resUsageBob2
            usageBob2 <- decodeBody resUsageBob2 :: IO StorageUsageResponse
            usageBob2.trashRetentionDays `shouldBe` Nothing

            resDisable <- sendRequest app Http.methodPut "/api/me/trash-retention"
                aliceHeaders
                (Just "{\"trash_retention_days\":null}")
            assertStatusCode 200 resDisable
            retDisabled <- decodeBody resDisable :: IO TrashRetentionResponse
            retDisabled.trashRetentionDays `shouldBe` Nothing
            nonNegativeIntValue retDisabled.purgedCount `shouldBe` 0

    it "M92 Phase 1: GET /api/me/storage-usage/documents ranks documents including past revision bytes, supports filters/pagination, and isolates owners" $
        withFastTestApp defaultFastAuthConfig $ \ app _dbPath -> do
            -- 1. Unauthenticated request rejected with 401
            resUnauth <- sendRequest app Http.methodGet "/api/me/storage-usage/documents" [] Nothing
            assertStatusCode 401 resUnauth

            alice <- registerUser app "m92_api_alice" "alice-pass-1234"
            bob   <- registerUser app "m92_api_bob"   "bob-pass-1234"

            let aliceReadHdrs :: Http.RequestHeaders
                aliceReadHdrs = [(Http.hCookie, alice.cookieHeader)]
                aliceWriteHdrs :: Http.RequestHeaders
                aliceWriteHdrs = [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                bobReadHdrs :: Http.RequestHeaders
                bobReadHdrs = [(Http.hCookie, bob.cookieHeader)]

            -- 2. Empty account returns zeroed list
            resEmpty <- sendRequest app Http.methodGet "/api/me/storage-usage/documents" aliceReadHdrs Nothing
            assertStatusCode 200 resEmpty
            assertNoStoreHeader resEmpty
            emptyList <- decodeBody resEmpty :: IO DocumentStorageUsageListResponse
            emptyList.documents `shouldBe` []
            nonNegativeIntValue emptyList.total `shouldBe` 0
            nonNegativeInt64Value emptyList.totalStorageBytes `shouldBe` 0

            -- 3. Create 3 docs for Alice:
            --    docHist: initially 16 KiB body, then trimmed to "short" so past revision diff dominates storage_bytes!
            --    docTrash: 4 KiB body moved to trash
            --    docSmall: 20 B active doc
            let largePayload :: LazyBS.ByteString
                largePayload = Aeson.encode $ Aeson.object
                    [ "title"  Aeson..= ("History Heavy" :: Text)
                    , "body"   Aeson..= Txt.replicate 16384 "x"
                    , "format" Aeson..= ("markdown" :: Text)
                    , "folder" Aeson..= ("archive" :: Text)
                    ]
            resHist <- sendRequest app Http.methodPost "/api/documents" aliceWriteHdrs (Just largePayload)
            assertStatusCode 201 resHist
            docHist <- decodeBody resHist :: IO Document

            let shrinkPayload :: LazyBS.ByteString
                shrinkPayload = Aeson.encode $ Aeson.object
                    [ "title"         Aeson..= ("History Heavy" :: Text)
                    , "body"          Aeson..= ("short" :: Text)
                    , "format"        Aeson..= ("markdown" :: Text)
                    , "folder"        Aeson..= ("archive" :: Text)
                    , "tags"          Aeson..= ([] :: [Text])
                    , "base_revision" Aeson..= (1 :: Int)
                    ]
            resHistUpd <- sendRequest app Http.methodPut ("/api/documents/" <> TxtEnc.encodeUtf8 (toText docHist.id)) aliceWriteHdrs (Just shrinkPayload)
            assertStatusCode 200 resHistUpd

            let trashPayload :: LazyBS.ByteString
                trashPayload = Aeson.encode $ Aeson.object
                    [ "title"  Aeson..= ("Trashed Medium" :: Text)
                    , "body"   Aeson..= Txt.replicate 4096 "y"
                    , "format" Aeson..= ("plain_text" :: Text)
                    ]
            resTrashCreate <- sendRequest app Http.methodPost "/api/documents" aliceWriteHdrs (Just trashPayload)
            assertStatusCode 201 resTrashCreate
            docTrash <- decodeBody resTrashCreate :: IO Document
            resTrashDel <- sendRequest app Http.methodDelete ("/api/documents/" <> TxtEnc.encodeUtf8 (toText docTrash.id)) aliceWriteHdrs Nothing
            assertStatusCode 200 resTrashDel

            resSmall <- sendRequest app Http.methodPost "/api/documents" aliceWriteHdrs
                (Just "{\"title\":\"Tiny\",\"body\":\"tiny text\",\"format\":\"markdown\"}")
            assertStatusCode 201 resSmall
            docSmall <- decodeBody resSmall :: IO Document

            -- 4. Default query (status=all) returns all 3 ranked by storage_bytes DESC
            resAll <- sendRequest app Http.methodGet "/api/me/storage-usage/documents" aliceReadHdrs Nothing
            assertStatusCode 200 resAll
            assertNoStoreHeader resAll
            allUsage <- decodeBody resAll :: IO DocumentStorageUsageListResponse
            nonNegativeIntValue allUsage.total `shouldBe` 3
            map (.id) allUsage.documents `shouldBe` [docHist.id, docTrash.id, docSmall.id]
            let sumItems :: Int64
                sumItems = sum (map (nonNegativeInt64Value . (.storageBytes)) allUsage.documents)
            nonNegativeInt64Value allUsage.totalStorageBytes `shouldBe` sumItems

            -- Verify History Heavy has small current_bytes but huge history_bytes and revision == 2
            case allUsage.documents of
                (topItem : secondItem : _) -> do
                    revisionNumberValue topItem.revision `shouldBe` 2
                    fmap toText topItem.folder `shouldBe` Just "archive"
                    topItem.deletedAt `shouldBe` Nothing
                    nonNegativeInt64Value topItem.currentBytes `shouldSatisfy` (< 100)
                    nonNegativeInt64Value topItem.historyBytes `shouldSatisfy` (> 16000)
                    nonNegativeInt64Value topItem.storageBytes
                        `shouldBe` (nonNegativeInt64Value topItem.currentBytes + nonNegativeInt64Value topItem.historyBytes)
                    secondItem.deletedAt `shouldSatisfy` isJust
                _ -> expectationFailure "Expected 3 document usage items"

            -- 5. Status filters (active / trashed) and pagination (limit / offset)
            resActive <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?status=active" aliceReadHdrs Nothing
            assertStatusCode 200 resActive
            activeUsage <- decodeBody resActive :: IO DocumentStorageUsageListResponse
            nonNegativeIntValue activeUsage.total `shouldBe` 2
            map (.id) activeUsage.documents `shouldBe` [docHist.id, docSmall.id]

            resTrashed <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?status=trashed" aliceReadHdrs Nothing
            assertStatusCode 200 resTrashed
            trashedUsage <- decodeBody resTrashed :: IO DocumentStorageUsageListResponse
            nonNegativeIntValue trashedUsage.total `shouldBe` 1
            map (.id) trashedUsage.documents `shouldBe` [docTrash.id]

            resPage <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?status=all&limit=1&offset=1" aliceReadHdrs Nothing
            assertStatusCode 200 resPage
            pageUsage <- decodeBody resPage :: IO DocumentStorageUsageListResponse
            nonNegativeIntValue pageUsage.total `shouldBe` 3
            nonNegativeInt64Value pageUsage.totalStorageBytes `shouldBe` sumItems
            map (.id) pageUsage.documents `shouldBe` [docTrash.id]

            -- Beyond-end offset preserves total and total_storage_bytes while returning empty page
            resBeyond <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?status=all&limit=10&offset=10" aliceReadHdrs Nothing
            assertStatusCode 200 resBeyond
            beyondUsage <- decodeBody resBeyond :: IO DocumentStorageUsageListResponse
            beyondUsage.documents `shouldBe` []
            nonNegativeIntValue beyondUsage.total `shouldBe` 3
            nonNegativeInt64Value beyondUsage.totalStorageBytes `shouldBe` sumItems

            -- 6. Invalid query parameters rejected with 400 + exact field
            resBadStatus <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?status=bogus" aliceReadHdrs Nothing
            assertStatusCode 400 resBadStatus
            errBadStatus <- decodeBody resBadStatus :: IO ApiError
            errBadStatus.code `shouldBe` ErrValidation
            errBadStatus.field `shouldBe` Just "status"

            resBadLimit <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?limit=201" aliceReadHdrs Nothing
            assertStatusCode 400 resBadLimit
            errBadLimit <- decodeBody resBadLimit :: IO ApiError
            errBadLimit.code `shouldBe` ErrValidation
            errBadLimit.field `shouldBe` Just "limit"

            resBadOffset <- sendRequest app Http.methodGet "/api/me/storage-usage/documents?offset=-1" aliceReadHdrs Nothing
            assertStatusCode 400 resBadOffset
            errBadOffset <- decodeBody resBadOffset :: IO ApiError
            errBadOffset.code `shouldBe` ErrValidation
            errBadOffset.field `shouldBe` Just "offset"

            -- 7. Owner isolation: Bob sees zero documents
            resBob <- sendRequest app Http.methodGet "/api/me/storage-usage/documents" bobReadHdrs Nothing
            assertStatusCode 200 resBob
            bobUsage <- decodeBody resBob :: IO DocumentStorageUsageListResponse
            bobUsage.documents `shouldBe` []
            nonNegativeIntValue bobUsage.total `shouldBe` 0
            nonNegativeInt64Value bobUsage.totalStorageBytes `shouldBe` 0

m71SessionsAndAccountDeleteApiSpec :: Spec
m71SessionsAndAccountDeleteApiSpec = describe "M71 Phase 2 active sessions management and self-service account deletion" $ do
    it "lists active sessions without leaking secrets, revokes single/other sessions with CSRF & owner isolation, and handles non-UTF8 User-Agent" $
        withFastTestApp defaultFastAuthConfig $ \ app _dbPath -> do
            -- 1. Unauthenticated requests rejected
            resUnauth <- sendRequest app Http.methodGet "/api/auth/sessions" [] Nothing
            assertStatusCode 401 resUnauth

            -- 2. Register Alice on Device 1 (Chrome on macOS) and log in on Device 2 (Safari on iPhone) + Device 3 (non-UTF8 UA)
            let regPayload :: LazyBS.ByteString
                regPayload = Aeson.encode $ Aeson.object
                    [ "username" Aeson..= ("m71_p2_alice" :: Text)
                    , "password" Aeson..= ("alice-secret-123" :: Text)
                    ]
                loginPayload :: LazyBS.ByteString
                loginPayload = regPayload
            resReg <- sendRequest app Http.methodPost "/api/auth/register"
                [(Http.hUserAgent, "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Chrome/124.0 Safari/537.36")]
                (Just regPayload)
            assertStatusCode 201 resReg
            regBody <- decodeBody resReg :: IO AuthSessionResponse
            regCookie <- extractCookiePair =<< extractSetCookieHeader resReg
            let alice1Headers :: Http.RequestHeaders
                alice1Headers = [(Http.hCookie, regCookie), (csrfHeaderName, TxtEnc.encodeUtf8 (toText regBody.csrfToken))]

            resDev2 <- sendRequest app Http.methodPost "/api/auth/login"
                [(Http.hUserAgent, "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) Version/17.4 Mobile/15E148 Safari/604.1")]
                (Just loginPayload)
            assertStatusCode 200 resDev2
            dev2Cookie <- extractCookiePair =<< extractSetCookieHeader resDev2

            -- Non-UTF8 User-Agent bytes must NOT fail with 400
            resDev3 <- sendRequest app Http.methodPost "/api/auth/login"
                [(Http.hUserAgent, "CustomAgent/\xff\xfe/1.0")]
                (Just loginPayload)
            assertStatusCode 200 resDev3
            dev3Cookie <- extractCookiePair =<< extractSetCookieHeader resDev3

            bob <- registerUser app "m71_p2_bob" "bob-secret-123"

            -- 3. GET /api/auth/sessions lists all 3 of Alice's sessions, current first, no secret leaks
            resList <- sendRequest app Http.methodGet "/api/auth/sessions" [(Http.hCookie, regCookie)] Nothing
            assertStatusCode 200 resList
            assertNoStoreHeader resList
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resList)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText regBody.user.id))
            let rawListText :: Text
                rawListText = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (WaiTest.simpleBody resList))
            rawListText `shouldSatisfy` (not . Txt.isInfixOf (toText regBody.csrfToken))
            rawListText `shouldSatisfy` (not . Txt.isInfixOf "token_hash")
            listBody <- decodeBody resList :: IO ActiveSessionListResponse
            length listBody.sessions `shouldBe` 3
            (curSess, otherSessions) <- case listBody.sessions of
                (c : rest) -> pure (c, rest)
                []         -> fail "Expected at least 1 session"
            curSess.isCurrent `shouldBe` True
            curSess.userAgentSummary `shouldBe` Just "Chrome on macOS"
            any (\ s -> s.userAgentSummary == Just "Safari on iPhone" && not s.isCurrent) otherSessions `shouldBe` True

            -- 4. DELETE /api/auth/sessions/{sessionId} guards: CSRF 403, invalid ID 400, current session 409, cross-user 404
            let targetDev :: ActiveSessionInfo
                targetDev = case filter (\ s -> s.userAgentSummary == Just "Safari on iPhone") otherSessions of
                    (s : _) -> s
                    []      -> curSess
            resNoCsrf <- sendRequest app Http.methodDelete
                ("/api/auth/sessions/" <> TxtEnc.encodeUtf8 (toText targetDev.sessionId))
                [(Http.hCookie, regCookie)]
                Nothing
            assertStatusCode 403 resNoCsrf

            resBadId <- sendRequest app Http.methodDelete "/api/auth/sessions/bad%20id" alice1Headers Nothing
            assertStatusCode 400 resBadId

            resSelf <- sendRequest app Http.methodDelete
                ("/api/auth/sessions/" <> TxtEnc.encodeUtf8 (toText curSess.sessionId))
                alice1Headers
                Nothing
            assertStatusCode 409 resSelf
            errSelf <- decodeBody resSelf :: IO ApiError
            errSelf.code `shouldBe` ErrConflict
            errSelf.field `shouldBe` Just "session_id"

            let bobHeaders :: Http.RequestHeaders
                bobHeaders = [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)]
            resCross <- sendRequest app Http.methodDelete
                ("/api/auth/sessions/" <> TxtEnc.encodeUtf8 (toText targetDev.sessionId))
                bobHeaders
                Nothing
            assertStatusCode 404 resCross

            -- 5. Revoke Device 2 by ID -> 204, Device 2 immediately gets 401 while Device 1 & 3 stay valid
            resDel2 <- sendRequest app Http.methodDelete
                ("/api/auth/sessions/" <> TxtEnc.encodeUtf8 (toText targetDev.sessionId))
                alice1Headers
                Nothing
            assertStatusCode 204 resDel2
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDel2)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText regBody.user.id))

            resDev2Me <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, dev2Cookie)] Nothing
            assertStatusCode 401 resDev2Me
            resDev3Me <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, dev3Cookie)] Nothing
            assertStatusCode 200 resDev3Me

            -- 6. POST /api/auth/sessions/revoke-others requires CSRF and revokes Device 3 while keeping Device 1 signed in
            resOthersNoCsrf <- sendRequest app Http.methodPost "/api/auth/sessions/revoke-others"
                [(Http.hCookie, regCookie)]
                Nothing
            assertStatusCode 403 resOthersNoCsrf

            resRevokeOthers <- sendRequest app Http.methodPost "/api/auth/sessions/revoke-others" alice1Headers Nothing
            assertStatusCode 200 resRevokeOthers
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resRevokeOthers)
                `shouldBe` Just (TxtEnc.encodeUtf8 (toText regBody.user.id))
            revokedBody <- decodeBody resRevokeOthers :: IO RevokeSessionsResponse
            nonNegativeIntValue revokedBody.revokedCount `shouldBe` 1

            resDev3After <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, dev3Cookie)] Nothing
            assertStatusCode 401 resDev3After
            resDev1After <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, regCookie)] Nothing
            assertStatusCode 200 resDev1After

    it "deletes user account via POST /api/me/delete only after CSRF + password re-authentication with rate limiting and cascades owned data" $
        withFastTestApp defaultFastAuthConfig $ \ app dbPath -> do
            alice <- registerUser app "m71_del_alice" "alice-delete-123"
            bob   <- registerUser app "m71_del_bob"   "bob-keep-123"
            let aliceHeaders :: Http.RequestHeaders
                aliceHeaders = [(Http.hCookie, alice.cookieHeader), (csrfHeaderName, alice.csrfToken)]
                bobHeaders :: Http.RequestHeaders
                bobHeaders = [(Http.hCookie, bob.cookieHeader), (csrfHeaderName, bob.csrfToken)]

            -- Create a document for Alice and Bob
            resADoc <- sendRequest app Http.methodPost "/api/documents" aliceHeaders
                (Just "{\"title\":\"Alice Doc\",\"body\":\"Will be deleted\",\"format\":\"markdown\"}")
            assertStatusCode 201 resADoc
            resBDoc <- sendRequest app Http.methodPost "/api/documents" bobHeaders
                (Just "{\"title\":\"Bob Doc\",\"body\":\"Must remain intact\",\"format\":\"markdown\"}")
            assertStatusCode 201 resBDoc

            -- 1. Unauthenticated / missing CSRF rejected
            resUnauth <- sendRequest app Http.methodPost "/api/me/delete" []
                (Just "{\"current_password\":\"alice-delete-123\"}")
            assertStatusCode 401 resUnauth
            resNoCsrf <- sendRequest app Http.methodPost "/api/me/delete" [(Http.hCookie, alice.cookieHeader)]
                (Just "{\"current_password\":\"alice-delete-123\"}")
            assertStatusCode 403 resNoCsrf

            -- 2. Wrong password returns 401 with field="current_password" and does NOT trigger sliding extension
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"
            resWrong1 <- sendRequest app Http.methodPost "/api/me/delete" aliceHeaders
                (Just "{\"current_password\":\"wrong-pass-1\"}")
            assertStatusCode 401 resWrong1
            lookup "Set-Cookie" (WaiTest.simpleHeaders resWrong1) `shouldBe` Nothing
            errWrong1 <- decodeBody resWrong1 :: IO ApiError
            errWrong1.code `shouldBe` ErrUnauthorized
            errWrong1.field `shouldBe` Just "current_password"

            -- 3. Valid password permanently deletes Alice, clears cookie, omits X-TamaTsuzura-User-Id, cleans delacct rate-limit rows, and leaves Bob intact
            resDelOk <- sendRequest app Http.methodPost "/api/me/delete" aliceHeaders
                (Just "{\"current_password\":\"alice-delete-123\"}")
            assertStatusCode 204 resDelOk
            assertNoStoreHeader resDelOk
            clearCookie <- extractSetCookieHeader resDelOk
            clearCookie `shouldSatisfy` Txt.isInfixOf "Max-Age=0"
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDelOk) `shouldBe` Nothing

            (remBackoffRows, remBurstRows) <- SQLite.withConnection dbStr $ \ conn -> do
                b1 <- SQLite.query_
                    conn
                    "SELECT kind FROM auth_backoff_limits WHERE username = 'm71_del_alice'"
                    :: IO [SQLite.Only Text]
                b2 <- SQLite.query_
                    conn
                    "SELECT kind FROM auth_burst_limits WHERE username = 'm71_del_alice'"
                    :: IO [SQLite.Only Text]
                pure (b1, b2)
            remBackoffRows `shouldBe` []
            remBurstRows `shouldBe` []

            -- Old session and login both rejected after deletion
            resAliceMeAfter <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 401 resAliceMeAfter
            resAliceLoginAfter <- sendRequest app Http.methodPost "/api/auth/login" []
                (Just "{\"username\":\"m71_del_alice\",\"password\":\"alice-delete-123\"}")
            assertStatusCode 401 resAliceLoginAfter

            -- Bob's account and document remain completely intact
            resBobDocs <- sendRequest app Http.methodGet "/api/documents" [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 200 resBobDocs
            bobDocs <- decodeBody resBobDocs :: IO DocumentListResponse
            length bobDocs.documents `shouldBe` 1

            -- 4. Rate-limit enforcement on repeated wrong-password attempts against Bob's account
            mapM_
                (\ _ -> do
                    r <- sendRequest app Http.methodPost "/api/me/delete" bobHeaders
                        (Just "{\"current_password\":\"wrong-bob-pw\"}")
                    assertStatusCode 401 r
                )
                ([1 .. 5] :: [Int])
            resBobLimited <- sendRequest app Http.methodPost "/api/me/delete" bobHeaders
                (Just "{\"current_password\":\"bob-keep-123\"}")
            assertStatusCode 429 resBobLimited

    it "serves GET /api/auth/sessions non-blocking under active SQLite write lock and updates last_seen_ip on sliding extension" $
        withTempDbPath "m71-p2-wal-ip.sqlite3" $ \ dbPath -> do
            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let storageCfg :: StorageConfig
                storageCfg = (defaultStorageConfig dbPath) { busyTimeoutMs = zeroTimeout }

                proxyHttpSec :: HttpSecurityConfig
                proxyHttpSec = defaultHttpSecurityConfig { trustProxyHeaders = True }

                app :: Wai.Application
                app = mkFastTestApp defaultFastAuthConfig proxyHttpSec storageCfg

            -- Register with initial IP 203.0.113.10
            let regBodyPayload :: LazyBS.ByteString
                regBodyPayload = Aeson.encode $ Aeson.object
                    [ "username" Aeson..= ("m71_wal_alice" :: Text)
                    , "password" Aeson..= ("wal-secret-123" :: Text)
                    ]
            resReg <- sendRequest app Http.methodPost "/api/auth/register"
                [("X-Forwarded-For", "203.0.113.10")]
                (Just regBodyPayload)
            assertStatusCode 201 resReg
            cookieHdr <- extractCookiePair =<< extractSetCookieHeader resReg

            -- Backdate last_accessed_at so sliding extension fires on next request from a new IP 198.51.100.77
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "UPDATE sessions SET last_accessed_at = 1577836800000000"

            resSlide <- sendRequest app Http.methodGet "/api/auth/sessions"
                [(Http.hCookie, cookieHdr), ("X-Forwarded-For", "198.51.100.77")]
                Nothing
            assertStatusCode 200 resSlide
            _ <- extractSetCookieHeader resSlide
            slidBody <- decodeBody resSlide :: IO ActiveSessionListResponse
            case slidBody.sessions of
                [s] -> do
                    s.createdIp `shouldBe` Just "203.0.113.10"
                    s.lastSeenIp `shouldBe` Just "198.51.100.77"
                other -> expectationFailure ("Expected 1 active session after sliding IP update, got: " <> show other)

            -- Under an active BEGIN IMMEDIATE write lock (busy_timeout=0), GET /api/auth/sessions still succeeds with 200
            lockAcquired <- newEmptyMVar
            releaseLock <- newEmptyMVar
            lockDone <- newEmptyMVar
            _ <- forkIO $
                (`finally` tryPutMVar lockDone ()) $
                    SQLite.withConnection dbStr $ \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired ()
                        takeMVar releaseLock
                        SQLite.execute_ conn "ROLLBACK"

            takeMVar lockAcquired
            resDuringLock <-
                sendRequest app Http.methodGet "/api/auth/sessions" [(Http.hCookie, cookieHdr)] Nothing
                    `finally` (putMVar releaseLock () >> takeMVar lockDone)
            assertStatusCode 200 resDuringLock
            lockedBody <- decodeBody resDuringLock :: IO ActiveSessionListResponse
            length lockedBody.sessions `shouldBe` 1

    it "manages read-only public share links, passcode protection, expiry, rotation, trash revocation, and rate limits" $
        withFastTestApp defaultFastAuthConfig $ \ app _dbPath -> do
            alice <- registerUser app "m71_share_alice" "alice-secret-123"
            bob   <- registerUser app "m71_share_bob"   "bob-secret-123"

            -- Create a document owned by Alice with private tags & folder
            let createPayload :: LazyBS.ByteString
                createPayload = Aeson.encode $ Aeson.object
                    [ "title"  Aeson..= ("公開テスト文書" :: Text)
                    , "body"   Aeson..= ("# 見出し\n\n本文のテストです。" :: Text)
                    , "format" Aeson..= ("markdown" :: Text)
                    , "folder" Aeson..= ("/private/secret-folder" :: Text)
                    , "tags"   Aeson..= (["internal-only", "confidential"] :: [Text])
                    ]
            resDoc <- sendRequest app Http.methodPost "/api/documents"
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just createPayload)
            assertStatusCode 201 resDoc
            doc <- decodeBody resDoc :: IO Document
            let docIdBytes :: ByteString
                docIdBytes = TxtEnc.encodeUtf8 (toText doc.id)
                sharePath :: ByteString
                sharePath = "/api/documents/" <> docIdBytes <> "/share"

            -- Initial share status is unshared for owner; 404 for another user; 401 without auth
            resAnonStatus <- sendRequest app Http.methodGet sharePath [] Nothing
            assertStatusCode 401 resAnonStatus

            resBobStatus <- sendRequest app Http.methodGet sharePath [(Http.hCookie, bob.cookieHeader)] Nothing
            assertStatusCode 404 resBobStatus

            resInitStatus <- sendRequest app Http.methodGet sharePath [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resInitStatus
            initStatus <- decodeBody resInitStatus :: IO DocumentShareStatusResponse
            initStatus `shouldBe` ShareNotShared

            -- CSRF is required on PUT /share
            resNoCsrf <- sendRequest app Http.methodPut sharePath
                [(Http.hCookie, alice.cookieHeader)]
                (Just (Aeson.encode (Aeson.object [])))
            assertStatusCode 403 resNoCsrf

            -- Past expires_at is rejected with 400
            now <- getCurrentTime
            let pastIso :: Text
                pastIso = "2020-01-01T00:00:00Z"
                futureIso :: UTCTime
                futureIso = addUTCTime 3600 now
            resPast <- sendRequest app Http.methodPut sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just (Aeson.encode (Aeson.object ["expires_at" Aeson..= pastIso])))
            assertStatusCode 400 resPast

            -- Create active share without passcode
            resCreate <- sendRequest app Http.methodPut sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just (Aeson.encode (Aeson.object ["expires_at" Aeson..= futureIso])))
            assertStatusCode 200 resCreate
            createdStatus <- decodeBody resCreate :: IO DocumentShareStatusResponse
            createdStatus.shared `shouldBe` True
            shareInfo1 <- maybe (fail "Expected active DocumentShareInfo") pure createdStatus.share
            shareInfo1.hasPasscode `shouldBe` False
            shareInfo1.isExpired `shouldBe` False

            -- Public GET returns document body without authentication and sets X-Robots-Tag: noindex, nofollow
            let pubPath1 :: ByteString
                pubPath1 = "/api/public/shared/" <> TxtEnc.encodeUtf8 (toText shareInfo1.token)
            resPub1 <- sendRequest app Http.methodGet pubPath1 [] Nothing
            assertStatusCode 200 resPub1
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resPub1) `shouldBe` Just "noindex, nofollow"
            pubResp1 <- decodeBody resPub1 :: IO PublicSharedDocumentResponse
            pubResp1.passcodeRequired `shouldBe` False
            case pubResp1.document of
                Nothing -> fail "Expected public document payload"
                Just pubDoc -> do
                    toText pubDoc.title `shouldBe` "公開テスト文書"
                    toText pubDoc.body `shouldBe` "# 見出し\n\n本文のテストです。"
                    pubDoc.format `shouldBe` FormatMarkdown
            -- Verify private metadata (folder, tags, owner username, document id) is NOT leaked in JSON
            let rawPubJson :: Text
                rawPubJson = TxtEnc.decodeUtf8 (LazyBS.toStrict (WaiTest.simpleBody resPub1))
            rawPubJson `shouldSatisfy` (not . Txt.isInfixOf "secret-folder")
            rawPubJson `shouldSatisfy` (not . Txt.isInfixOf "internal-only")
            rawPubJson `shouldSatisfy` (not . Txt.isInfixOf "m71_share_alice")
            rawPubJson `shouldSatisfy` (not . Txt.isInfixOf (toText doc.id))

            -- Update share: set passcode + rotate token
            resRotate <- sendRequest app Http.methodPut sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just (Aeson.encode (Aeson.object
                    [ "passcode" Aeson..= ("pass-2026" :: Text)
                    , "rotate_token" Aeson..= True
                    ])))
            assertStatusCode 200 resRotate
            rotatedStatus <- decodeBody resRotate :: IO DocumentShareStatusResponse
            shareInfo2 <- maybe (fail "Expected rotated DocumentShareInfo") pure rotatedStatus.share
            shareInfo2.token `shouldSatisfy` (/= shareInfo1.token)
            shareInfo2.hasPasscode `shouldBe` True

            -- Old token returns 404 with X-Robots-Tag
            resOld <- sendRequest app Http.methodGet pubPath1 [] Nothing
            assertStatusCode 404 resOld
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resOld) `shouldBe` Just "noindex, nofollow"

            -- New token GET returns passcode_required: true and document: null
            let pubPath2 :: ByteString
                pubPath2 = "/api/public/shared/" <> TxtEnc.encodeUtf8 (toText shareInfo2.token)
                unlockPath2 :: ByteString
                unlockPath2 = pubPath2 <> "/unlock"
            resLocked <- sendRequest app Http.methodGet pubPath2 [] Nothing
            assertStatusCode 200 resLocked
            lockedResp <- decodeBody resLocked :: IO PublicSharedDocumentResponse
            lockedResp.passcodeRequired `shouldBe` True
            lockedResp.document `shouldBe` Nothing

            -- Wrong passcode returns 401 with passcode field error
            resWrongPc <- sendRequest app Http.methodPost unlockPath2 []
                (Just (Aeson.encode (Aeson.object ["passcode" Aeson..= ("wrong-pass" :: Text)])))
            assertStatusCode 401 resWrongPc
            wrongErr <- decodeBody resWrongPc :: IO ApiError
            wrongErr.code `shouldBe` ErrUnauthorized
            wrongErr.field `shouldBe` Just "passcode"

            -- Correct passcode unlocks and returns document content
            resUnlockOk <- sendRequest app Http.methodPost unlockPath2 []
                (Just (Aeson.encode (Aeson.object ["passcode" Aeson..= ("pass-2026" :: Text)])))
            assertStatusCode 200 resUnlockOk
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resUnlockOk) `shouldBe` Just "noindex, nofollow"
            unlockedResp <- decodeBody resUnlockOk :: IO PublicSharedDocumentResponse
            unlockedResp.passcodeRequired `shouldBe` False
            fmap (toText . (.title)) unlockedResp.document `shouldBe` Just "公開テスト文書"

            -- Repeated wrong passcodes trigger 429 rate limit
            mapM_
                (\ _ -> do
                    r <- sendRequest app Http.methodPost unlockPath2 []
                        (Just (Aeson.encode (Aeson.object ["passcode" Aeson..= ("bad-attempt" :: Text)])))
                    assertStatusCode 401 r
                )
                ([1 .. 5] :: [Int])
            resLockedOut <- sendRequest app Http.methodPost unlockPath2 []
                (Just (Aeson.encode (Aeson.object ["passcode" Aeson..= ("pass-2026" :: Text)])))
            assertStatusCode 429 resLockedOut
            lookup "Retry-After" (WaiTest.simpleHeaders resLockedOut) `shouldSatisfy` (/= Nothing)

            -- DELETE /share stops sharing; subsequent public GET returns 404
            resDelShare <- sendRequest app Http.methodDelete sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                Nothing
            assertStatusCode 204 resDelShare
            resAfterDel <- sendRequest app Http.methodGet pubPath2 [] Nothing
            assertStatusCode 404 resAfterDel

            -- Recreate share, soft delete document -> public link immediately 404 and PUT /share returns 409
            resCreateAgain <- sendRequest app Http.methodPut sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just (Aeson.encode (Aeson.object [])))
            assertStatusCode 200 resCreateAgain
            againStatus <- decodeBody resCreateAgain :: IO DocumentShareStatusResponse
            shareInfo3 <- maybe (fail "Expected recreated share") pure againStatus.share
            let pubPath3 :: ByteString
                pubPath3 = "/api/public/shared/" <> TxtEnc.encodeUtf8 (toText shareInfo3.token)

            resTrash <- sendRequest app Http.methodDelete ("/api/documents/" <> docIdBytes)
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                Nothing
            assertStatusCode 200 resTrash
            resAfterTrash <- sendRequest app Http.methodGet pubPath3 [] Nothing
            assertStatusCode 404 resAfterTrash

            resShareTrashed <- sendRequest app Http.methodPut sharePath
                [ (Http.hCookie, alice.cookieHeader)
                , ("X-CSRF-Token", alice.csrfToken)
                ]
                (Just (Aeson.encode (Aeson.object [])))
            assertStatusCode 409 resShareTrashed

            -- Invalid share token format returns 400 (BadRequest per OpenAPI) and nonexistent valid token returns 404, both with X-Robots-Tag
            resBadTok <- sendRequest app Http.methodGet "/api/public/shared/too-short" [] Nothing
            assertStatusCode 400 resBadTok
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resBadTok) `shouldBe` Just "noindex, nofollow"
            resMissingTok <- sendRequest app Http.methodGet "/api/public/shared/ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ" [] Nothing
            assertStatusCode 404 resMissingTok
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resMissingTok) `shouldBe` Just "noindex, nofollow"

defaultFastAuthConfig :: AuthSessionConfig
defaultFastAuthConfig = defaultAuthSessionConfig
    { passwordHashParams = fastTestPasswordHashParams
    , sessionTtl         = defaultSessionTtlSeconds
    }

m75VaultMiddlewareSpec :: Spec
m75VaultMiddlewareSpec = describe "M75 Phase 1: WAI AuthContext + Vault middleware and single-pass Warp assembly (RF-SRV-03)" $ do
    it "bypasses DB auth on unauthenticated routes even with bogus session cookies and emits X-TamaTsuzura-User-Id directly from register/login" $
        withFastTestApp defaultFastAuthConfig $ \ app _ -> do
            let bogusCookie :: Http.RequestHeaders
                bogusCookie = [(Http.hCookie, "tamatsuzura_session=not-a-valid-token-at-all")]
            resHealth <- sendRequest app Http.methodGet "/api/health" bogusCookie Nothing
            assertStatusCode 200 resHealth
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resHealth) `shouldBe` Nothing

            -- Public share endpoint with bogus session cookie returns 404 (not 401) + X-Robots-Tag
            resPub <- sendRequest app Http.methodGet "/api/public/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcd" bogusCookie Nothing
            assertStatusCode 404 resPub
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resPub) `shouldBe` Just "noindex, nofollow"
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resPub) `shouldBe` Nothing

            -- Register and login emit both Set-Cookie and X-TamaTsuzura-User-Id via Servant Headers directly
            alice <- registerUser app "m75_vault_alice" "m75-secret-pass-1"
            let expectedUid :: ByteString
                expectedUid = TxtEnc.encodeUtf8 (toText alice.profile.id)

                loginPayload :: LazyBS.ByteString
                loginPayload = Aeson.encode $ Aeson.object
                    [ "username" Aeson..= ("m75_vault_alice" :: Text)
                    , "password" Aeson..= ("m75-secret-pass-1" :: Text)
                    ]
            resLogin <- sendRequest app Http.methodPost "/api/auth/login" [] (Just loginPayload)
            assertStatusCode 200 resLogin
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resLogin) `shouldBe` Just expectedUid
            lookup Http.hSetCookie (WaiTest.simpleHeaders resLogin) `shouldSatisfy` (/= Nothing)

            -- Authenticated GET /api/me works via Vault AuthContext without extra Servant cookie/IsSecure params
            resMe <- sendRequest app Http.methodGet "/api/me" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 200 resMe
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resMe) `shouldBe` Just expectedUid

            -- Authenticated 404 does NOT leak X-TamaTsuzura-User-Id
            resMissing <- sendRequest app Http.methodGet "/api/documents/missing-doc" [(Http.hCookie, alice.cookieHeader)] Nothing
            assertStatusCode 404 resMissing
            lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resMissing) `shouldBe` Nothing

    it "applies distinct strict API CSP vs Web App CSP cleanly in Warp single-pass middleware assembly" $
        withTempDbPath "m75-warp-single-pass.sqlite3" $ \ dbPath -> do
            staticName <- OS.encodeFS "m75-static"
            indexName <- OS.encodeFS "index.html"
            let staticRoot :: OsPath
                staticRoot = OS.takeDirectory dbPath OS.</> staticName
            DirOS.createDirectoryIfMissing True staticRoot
            indexStr <- OS.decodeFS (staticRoot OS.</> indexName)
            writeFile indexStr "<!doctype html><html><body>OK</body></html>"

            let warpApp :: Wai.Application
                warpApp = mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
                    { appStaticDir   = Just staticRoot
                    , appVersionInfo = emptySystemVersionInfo
                    , appAuth        = defaultFastAuthConfig
                    }

            resApi <- sendRequest warpApp Http.methodGet "/api/health" [] Nothing
            assertStatusCode 200 resApi
            lookup "Content-Security-Policy" (WaiTest.simpleHeaders resApi)
                `shouldBe` Just defaultApiContentSecurityPolicy

            resWeb <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/")) warpApp
            assertStatusCode 200 resWeb
            lookup "Content-Security-Policy" (WaiTest.simpleHeaders resWeb)
                `shouldBe` Just defaultContentSecurityPolicy

    it "fails closed in vault-backed Servant auth handlers when vault context is missing or CSRF is unverified" $ do
        let emptyReq :: Wai.Request
            emptyReq = WaiTest.defaultRequest
        eSessMissing <- Servant.runHandler (unAuthHandler sessionAuthHandlerFromVault emptyReq)
        case eSessMissing of
            Left err -> Servant.errHTTPCode err `shouldBe` 401
            Right _  -> expectationFailure "Expected 401 when authContextVaultKey is missing"

        eCsrfMissing <- Servant.runHandler (unAuthHandler csrfSessionAuthHandlerFromVault emptyReq)
        case eCsrfMissing of
            Left err -> Servant.errHTTPCode err `shouldBe` 401
            Right _  -> expectationFailure "Expected 401 when authContextVaultKey is missing for CSRF handler"

        now <- getCurrentTime
        uid <- mustRight (mkUserId "vault-test-uid")
        uname <- mustRight (mkUsername "vault_test_user")
        sid <- mustRight (mkSessionId "11111111-1111-4111-8111-111111111111")
        tok <- mustRight (mkSessionToken (Txt.replicate 43 "a"))
        csrf <- mustRight (mkCsrfToken (Txt.replicate 43 "b"))
        let dummyAuth :: AuthenticatedSession
            dummyAuth = AuthenticatedSession
                { user = UserProfile
                    { id          = uid
                    , username    = uname
                    , displayName = Nothing
                    , createdAt   = now
                    }
                , session = StoredSession
                    { tokenHash        = hashSessionToken tok
                    , sessionId        = sid
                    , userId           = uid
                    , csrfToken        = csrf
                    , createdAt        = now
                    , expiresAt        = addUTCTime 3600 now
                    , lastAccessedAt   = now
                    , userAgentSummary = Nothing
                    , createdIp        = Nothing
                    , lastSeenIp       = Nothing
                    }
                }

            readOnlyCtx :: PreAuthenticatedContext
            readOnlyCtx = PreAuthenticatedContext
                { authenticated = dummyAuth
                , csrfVerified  = False
                }

            readOnlyReq :: Wai.Request
            readOnlyReq = WaiTest.defaultRequest
                { Wai.vault = Vault.insert authContextVaultKey readOnlyCtx (Wai.vault WaiTest.defaultRequest)
                }
        eReadOk <- Servant.runHandler (unAuthHandler sessionAuthHandlerFromVault readOnlyReq)
        case eReadOk of
            Right _  -> pure ()
            Left err -> expectationFailure ("Expected Right for read-only vault context, got: " <> show err)

        eCsrfBlocked <- Servant.runHandler (unAuthHandler csrfSessionAuthHandlerFromVault readOnlyReq)
        case eCsrfBlocked of
            Left err -> Servant.errHTTPCode err `shouldBe` 403
            Right _  -> expectationFailure "Expected 403 when csrfVerified is False"

mkFastTestApp :: AuthSessionConfig -> HttpSecurityConfig -> StorageConfig -> Wai.Application
mkFastTestApp authCfg httpSecCfg storageCfg =
    mkServerApplication (defaultServerAppOptions storageCfg)
        { appAuth         = authCfg
        , appHttpSecurity = httpSecCfg
        }

withFastTestApp :: AuthSessionConfig -> (Wai.Application -> OsPath -> IO a) -> IO a
withFastTestApp authCfg =
    withFastTestAppWith authCfg defaultHttpSecurityConfig

withFastTestAppWith :: AuthSessionConfig -> HttpSecurityConfig -> (Wai.Application -> OsPath -> IO a) -> IO a
withFastTestAppWith authCfg httpSecCfg action =
    withTempDbPath "auth-api.sqlite3" $ \ dbPath ->
        action (mkFastTestApp authCfg httpSecCfg (defaultStorageConfig dbPath)) dbPath

registerUser :: Wai.Application -> Text -> Text -> IO TestSessionCreds
registerUser app uname pw = do
    let payload :: LazyBS.ByteString
        payload = Aeson.encode $ Aeson.object
            [ "username" Aeson..= uname
            , "password" Aeson..= pw
            ]
    res <- sendRequest app Http.methodPost "/api/auth/register" [] (Just payload)
    assertStatusCode 201 res
    body <- decodeBody res :: IO AuthSessionResponse
    setCookieVal <- extractSetCookieHeader res
    cookiePair <- extractCookiePair setCookieVal
    pure TestSessionCreds
        { cookieHeader = cookiePair
        , csrfToken    = TxtEnc.encodeUtf8 (toText body.csrfToken)
        , profile      = body.user
        }

-- | WaiTest.Session の暗黙 Cookie Jar によるヘッダ上書きを避けるため、
-- 1 リクエストごとに独立したセッションで実行して明示的なヘッダ挙動を厳密に検証する。
sendRequest ::
       Wai.Application
    -> Http.Method
    -> ByteString
    -> Http.RequestHeaders
    -> Maybe LazyBS.ByteString
    -> IO WaiTest.SResponse
sendRequest app method rawPath extraHeaders mBody =
    let baseHeaders :: Http.RequestHeaders
        baseHeaders = case mBody of
            Nothing -> [(Http.hAccept, "application/json")]
            Just _  ->
                [ (Http.hContentType, "application/json")
                , (Http.hAccept, "application/json")
                ]

        bodyBytes :: LazyBS.ByteString
        bodyBytes = fromMaybe "" mBody

        req :: Wai.Request
        req =
            (WaiTest.setPath WaiTest.defaultRequest rawPath)
                { Wai.requestMethod  = method
                , Wai.requestHeaders = baseHeaders <> extraHeaders
                }
    in  WaiTest.runSession (WaiTest.srequest (WaiTest.SRequest req bodyBytes)) app

assertStatusCode :: Int -> WaiTest.SResponse -> IO ()
assertStatusCode expected res =
    Http.statusCode (WaiTest.simpleStatus res) `shouldBe` expected

assertNoStoreHeader :: WaiTest.SResponse -> IO ()
assertNoStoreHeader res =
    case lookup Http.hCacheControl (WaiTest.simpleHeaders res) of
        Just val | "no-store" `Txt.isInfixOf` Txt.toLower (TxtEnc.decodeUtf8Lenient val) -> pure ()
        other -> expectationFailure ("Expected Cache-Control: no-store, got: " <> show other)

extractSetCookieHeader :: WaiTest.SResponse -> IO Text
extractSetCookieHeader res =
    case lookup "Set-Cookie" (WaiTest.simpleHeaders res) of
        Just raw -> pure (TxtEnc.decodeUtf8Lenient raw)
        Nothing  -> do
            expectationFailure "Missing Set-Cookie header in response"
            fail "Unreachable after expectationFailure"

extractCookiePair :: Text -> IO ByteString
extractCookiePair setCookieVal =
    case Txt.splitOn ";" setCookieVal of
        pair : _ -> pure (TxtEnc.encodeUtf8 (Txt.strip pair))
        []       -> do
            expectationFailure ("Malformed Set-Cookie header: " <> Txt.unpack setCookieVal)
            fail "Unreachable after expectationFailure"

decodeBody :: Aeson.FromJSON a => WaiTest.SResponse -> IO a
decodeBody res =
    case Aeson.eitherDecode (WaiTest.simpleBody res) of
        Left err -> do
            expectationFailure ("Failed to decode JSON body: " <> err <> " (body=" <> show (WaiTest.simpleBody res) <> ")")
            fail "Unreachable after expectationFailure"
        Right val -> pure val

isForbidden :: Either ApiError () -> Bool
isForbidden (Left err) = err.code == ErrForbidden
isForbidden (Right ()) = False

withTempDbPath :: String -> (OsPath -> IO a) -> IO a
withTempDbPath relFileName action = do
    tmpRoot <- DirOS.getTemporaryDirectory
    rawUuid <- UUID4.nextRandom
    -- UUID 文字列およびテスト用ファイル名から OsPath を生成するため encodeFS を使用する
    dirPart <- OS.encodeFS ("tamatsuzura-auth-api-test-" <> UUID.toString rawUuid)
    filePart <- OS.encodeFS relFileName
    let testDir :: OsPath
        testDir = tmpRoot OS.</> dirPart

        dbPath :: OsPath
        dbPath = testDir OS.</> filePart
    bracket
        (DirOS.createDirectoryIfMissing True testDir >> pure dbPath)
        (const (DirOS.removePathForcibly testDir))
        action

mustRight :: Show e => Either e a -> IO a
mustRight (Right val) = pure val
mustRight (Left err)  = do
    expectationFailure ("Expected Right, got Left: " <> show err)
    fail "Unreachable after expectationFailure"
