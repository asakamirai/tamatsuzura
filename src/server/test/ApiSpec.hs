{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE LambdaCase            #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module ApiSpec
    ( apiSpec
    ) where

import           Control.Concurrent                 (threadDelay)
import           Control.Exception                  (bracket)
import           Control.Monad                      (forM_)
import           Control.Monad.IO.Class             (liftIO)
import qualified Data.Aeson                         as Aeson
import qualified Data.Aeson.Key                     as Key
import qualified Data.Aeson.KeyMap                  as KeyMap
import           Data.ByteString                    (ByteString)
import qualified Data.ByteString                    as BS
import qualified Data.ByteString.Builder            as Builder
import qualified Data.ByteString.Char8              as BS8
import qualified Data.ByteString.Lazy               as LazyBS
import           Data.Either                        (isLeft)
import           Data.IORef                         (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                    as Map
import           Data.Maybe                         (fromMaybe, isJust)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import qualified Data.Text.Encoding                 as TxtEnc
import           Data.Time.Clock                    (getCurrentTime)
import qualified Data.UUID                          as UUID
import qualified Data.UUID.V4                       as UUID4
import qualified Database.SQLite.Simple             as SQLite
import qualified Network.HTTP.Types                 as Http
import qualified Network.Wai                        as Wai
import qualified Network.Wai.Internal               as WaiInternal
import qualified Network.Wai.Test                   as WaiTest
import qualified System.Directory.OsPath            as DirOS
import           System.OsPath                      (OsPath)
import qualified System.OsPath                      as OS
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , BatchFetchDocumentsResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , DocumentBatchResponse(..)
    , HealthStatus(..)
    , ListCursor
    , SystemVersionInfo(..)
    , TagCountEntry(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , WorkspaceBootstrapResponse(..)
    , defaultDocumentListQuery
    , emptySystemVersionInfo
    , healthOk
    , listCursorValue
    , listLimitValue
    , listOffsetValue
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserProfile(..)
    )
import           TamaTsuzura.Common.DocLink         (BacklinkItem(..), BacklinksResponse(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , tagSetToList
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , UserPreferencesResponse(..)
    )
import           TamaTsuzura.Common.Quantity
    ( nonNegativeIntValue
    , positiveIntValue
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Revision        (RevisionListResponse(..))
import           TamaTsuzura.Common.Search          (SearchMatchInfo(..))
import           TamaTsuzura.Common.Share           (DocumentShareStatusResponse(..))
import           TamaTsuzura.Common.Template        (DocumentTemplate(..), TemplateListResponse(..))
import           TamaTsuzura.Common.Text            (ToText(..))
import           TamaTsuzura.Common.Validation      (maxDocumentBodyBytes, maxListCursorLength, maxTemplateBodyBytes)
import           TamaTsuzura.Server.Api
    ( ApiRoutePolicy(..)
    , RawDocumentListQuery(..)
    , RouteAuthMode(..)
    , RouteBodyLimitClass(..)
    , emptyRawDocumentListQuery
    , isApiPathSegments
    , parseDocumentIdParam
    , parseDocumentListQuery
    , parseFoldersStatusQuery
    , resolveApiRoutePolicy
    )
import           TamaTsuzura.Server.Api.Params      (lookupAllUtf8QueryParam)
import           TamaTsuzura.Server.App
    ( ServerAppOptions(..)
    , defaultServerAppOptions
    , maxJsonNestingDepth
    , maxRawRequestBodyBytes
    , mkServerApplication
    , normalizeCgiRequest
    , validateJsonNestingDepth
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( CookieSecureMode(..)
    , RegistrationPolicy(..)
    , cookieNameText
    )
import           TamaTsuzura.Server.Auth.Crypto            (fastTestPasswordHashParams)
import           TamaTsuzura.Server.Config
    ( AdminConfig(..)
    , AuthSessionConfig(..)
    , CgiConfig(..)
    , ConfigError(..)
    , HttpSecurityConfig(..)
    , RawWarpOptions(..)
    , WarpConfig(..)
    , defaultAuthSessionConfig
    , defaultHttpSecurityConfig
    , defaultServerPort
    , envAccessLog
    , envAllowRegistration
    , envBuildBuiltAt
    , envBuildCommit
    , envBuildCommitDate
    , envCookieName
    , envCookieSecure
    , envDbBusyTimeoutMs
    , envDbPath
    , envDbPoolAcquireTimeoutMs
    , envDbPoolSize
    , envDeployedAt
    , envGracefulShutdownSeconds
    , envHstsIncludeSubDomains
    , envHttps
    , envMaxDocumentsPerUser
    , envMaxRevisionsPerDocument
    , envMaxSessionsPerUser
    , envMaxUserStorageBytes
    , envPort
    , envPublicOrigin
    , envRateLimitIpv6PrefixBits
    , envRemoteAddr
    , envRequestScheme
    , envScriptName
    , envSessionTtlSeconds
    , envTrustProxyHeaders
    , envTrustedProxies
    , gracefulShutdownSecondsValue
    , mkServerPort
    , parsePortArgs
    , parseWarpArgs
    , poolAcquireTimeoutMsValue
    , poolSizeValue
    , publicOriginText
    , resolveAdminConfig
    , resolveAuthSessionConfig
    , resolveCgiConfig
    , resolveHttpSecurityConfig
    , resolveStorageQuotas
    , resolveSystemVersionInfo
    , resolveWarpConfig
    , serverPortValue
    )
import           TamaTsuzura.Server.Middleware.AuthContext
    ( authUserIdResponseHeaderName
    , csrfHeaderName
    )
import           TamaTsuzura.Server.Storage
    ( StorageConfig(..)
    , StorageTarget(..)
    , UserStorageQuotas(..)
    , busyTimeoutMsValue
    , defaultStorageConfig
    )
import           TamaTsuzura.Server.Storage.Auth
    ( ipv6RateLimitPrefixBitsValue
    , maxSessionsPerUserValue
    , sessionTtlSecondsValue
    )
import           Test.Hspec                         (Spec, describe, expectationFailure, it, shouldBe, shouldSatisfy)

data SessionHeaders = SessionHeaders
    { cookie :: !ByteString
    , csrf   :: !ByteString
    } deriving (Eq, Show)

apiSpec :: Spec
apiSpec = do
    configSpec
    queryParserSpec
    restEndpointSpec
    errorHandlingSpec
    m80RfApi05Spec
    m80RfApi06Spec

configSpec :: Spec
configSpec = describe "Server configuration and CGI path normalization" $ do
    it "parses legacy parsePortArgs boundaries and rejects invalid values" $ do
        parsePortArgs [] `shouldBe` Right defaultServerPort
        fmap serverPortValue (parsePortArgs ["--port", "1"]) `shouldBe` Right 1
        fmap serverPortValue (parsePortArgs ["--port", "3000"]) `shouldBe` Right 3000
        fmap serverPortValue (parsePortArgs ["--port", "65535"]) `shouldBe` Right 65535
        parsePortArgs ["--port", "0"] `shouldBe` Left (ConfigOutOfRange "port" 1 65535 "0")
        parsePortArgs ["--port", "65536"] `shouldBe` Left (ConfigOutOfRange "port" 1 65535 "65536")
        parsePortArgs ["--port", "999999999999999999999"] `shouldBe` Left (ConfigOutOfRange "port" 1 65535 "999999999999999999999")
        mkServerPort (-1) `shouldBe` Left "Invalid port number: -1"
        parsePortArgs ["--port", "abc"] `shouldBe` Left (ConfigInvalidInteger "port" "abc")
        parsePortArgs ["--port"] `shouldBe` Left (ConfigUsageError "Usage: tamatsuzura-server [--port PORT]")
        parsePortArgs ["--foo"] `shouldBe` Left (ConfigUsageError "Usage: tamatsuzura-server [--port PORT]")

    it "parses extended Warp CLI flags and rejects duplicates or malformed flags" $ do
        parseWarpArgs
            [ "--port", "9090"
            , "--host", "127.0.0.1"
            , "--db-path", "tmp/app.sqlite3"
            , "--busy-timeout-ms", "2500"
            , "--db-pool-size", "12"
            , "--graceful-shutdown-seconds", "30"
            , "--no-access-log"
            ]
            `shouldBe` Right RawWarpOptions
                { rawPort                    = Just "9090"
                , rawBindHost                = Just "127.0.0.1"
                , rawDbPath                  = Just "tmp/app.sqlite3"
                , rawBusyTimeoutMs           = Just "2500"
                , rawStaticDir               = Nothing
                , rawDbPoolSize              = Just "12"
                , rawGracefulShutdownSeconds = Just "30"
                , rawAccessLog               = Just False
                }
        parseWarpArgs ["--host", "127.0.0.1", "--host", "0.0.0.0"] `shouldSatisfy` isLeft
        parseWarpArgs ["--port", "8080", "--port", "9090"] `shouldSatisfy` isLeft
        parseWarpArgs ["--db-pool-size", "4", "--db-pool-size", "8"] `shouldSatisfy` isLeft
        parseWarpArgs ["--graceful-shutdown-seconds", "5", "--graceful-shutdown-seconds", "10"] `shouldSatisfy` isLeft
        parseWarpArgs ["--no-access-log", "--no-access-log"] `shouldSatisfy` isLeft
        parseWarpArgs ["--db-path"] `shouldSatisfy` isLeft
        parseWarpArgs ["--unknown", "1"] `shouldSatisfy` isLeft

    it "resolves AuthSessionConfig, HttpSecurityConfig, and AdminConfig environment variables and rejects invalid values" $ do
        defaultAuthResolved <- mustRight (resolveAuthSessionConfig [])
        defaultAuthResolved `shouldBe` defaultAuthSessionConfig

        defaultHttpSecResolved <- mustRight (resolveHttpSecurityConfig [])
        defaultHttpSecResolved `shouldBe` defaultHttpSecurityConfig

        resolveAuthSessionConfig
            [ ("TAMATSUZURA_COOKIE_NAME", "__Host-sess")
            , ("TAMATSUZURA_COOKIE_PATH", "/editor")
            , ("TAMATSUZURA_COOKIE_SECURE", "always")
            ] `shouldSatisfy` isLeft

        customAuth <- mustRight $ resolveAuthSessionConfig
            [ (envAllowRegistration, "false")
            , (envSessionTtlSeconds, "3600")
            , (envMaxSessionsPerUser, "12")
            , (envRateLimitIpv6PrefixBits, "56")
            , (envCookieSecure, "always")
            , (envCookieName, "editor_prod_session")
            ]
        customHttpSec <- mustRight $ resolveHttpSecurityConfig
            [ (envTrustProxyHeaders, "true")
            , (envHstsIncludeSubDomains, "true")
            ]
        customAuth.registrationPolicy `shouldBe` RegistrationClosed
        sessionTtlSecondsValue customAuth.sessionTtl `shouldBe` 3600
        maxSessionsPerUserValue customAuth.maxSessionsPerUser `shouldBe` 12
        ipv6RateLimitPrefixBitsValue customAuth.rateLimitIpv6PrefixBits `shouldBe` 56
        customAuth.cookieSecureMode `shouldBe` CookieSecureAlways
        cookieNameText customAuth.cookieName `shouldBe` "editor_prod_session"
        customHttpSec.trustProxyHeaders `shouldBe` True
        customHttpSec.hstsIncludeSubDomains `shouldBe` True
        defaultHttpSecurityConfig.hstsIncludeSubDomains `shouldBe` False
        resolveHttpSecurityConfig [(envHstsIncludeSubDomains, "invalid")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envMaxSessionsPerUser, "0")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envMaxSessionsPerUser, "1001")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envRateLimitIpv6PrefixBits, "31")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envRateLimitIpv6PrefixBits, "129")] `shouldSatisfy` isLeft

        neverResolved <- mustRight $ resolveAuthSessionConfig [(envCookieSecure, "never")]
        neverResolved.cookieSecureMode `shouldBe` CookieSecureNever

        resolveAuthSessionConfig [(envAllowRegistration, "maybe")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envSessionTtlSeconds, "59")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envSessionTtlSeconds, "abc")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envCookieSecure, "strict")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envCookieName, "")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envCookieName, "bad;cookie")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envCookieName, "__Host-sess"), (envCookieSecure, "never")] `shouldSatisfy` isLeft
        resolveAuthSessionConfig [(envCookieName, "__Secure-sess"), (envCookieSecure, "never")] `shouldSatisfy` isLeft
        hostPrefixResolved <- mustRight $ resolveAuthSessionConfig [(envCookieName, "__Host-sess"), (envCookieSecure, "always")]
        cookieNameText hostPrefixResolved.cookieName `shouldBe` "__Host-sess"
        resolveHttpSecurityConfig [(envTrustProxyHeaders, "yes")] `shouldSatisfy` isLeft

        -- M32 Phase 2: TAMATSUZURA_TRUSTED_PROXIES, TAMATSUZURA_PUBLIC_ORIGIN, and storage quotas
        proxyResolved <- mustRight $ resolveHttpSecurityConfig
            [ (envTrustProxyHeaders, "true")
            , (envTrustedProxies, "127.0.0.1, 10.0.0.0/8, 2001:db8::/32")
            , (envPublicOrigin, "https://Notes.Example.COM:443")
            ]
        length proxyResolved.trustedProxies `shouldBe` 3
        fmap publicOriginText proxyResolved.publicOrigin `shouldBe` Just "https://notes.example.com"
        resolveHttpSecurityConfig [(envTrustedProxies, "not-a-cidr")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "https://notes.example.com/subpath")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "ftp://notes.example.com")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "https://user:pass@notes.example.com")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "https://bad;host.example")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "https://[not-ipv6]")] `shouldSatisfy` isLeft
        resolveHttpSecurityConfig [(envPublicOrigin, "https://notes.example.com:080")] `shouldSatisfy` isLeft
        ipv6OriginResolved <- mustRight $ resolveHttpSecurityConfig [(envPublicOrigin, "https://[2001:DB8::1]:8443")]
        fmap publicOriginText ipv6OriginResolved.publicOrigin `shouldBe` Just "https://[2001:db8::1]:8443"
        ipv4MappedOrigin <- mustRight $ resolveHttpSecurityConfig [(envPublicOrigin, "https://[::ffff:7f00:1]:8443")]
        fmap publicOriginText ipv4MappedOrigin.publicOrigin `shouldBe` Just "https://[::ffff:127.0.0.1]:8443"
        ipv4MappedRoundTrip <- mustRight $ resolveHttpSecurityConfig [(envPublicOrigin, "https://[::ffff:127.0.0.1]:8443")]
        ipv4MappedRoundTrip.publicOrigin `shouldBe` ipv4MappedOrigin.publicOrigin

        -- AdminConfig resolution (CLI override > env) and structured ConfigError variants (M77 RF-SRV-04)
        adminCfg <- mustRight =<< resolveAdminConfig (Just "cli.sqlite3") [(envDbPath, "env.sqlite3"), (envRateLimitIpv6PrefixBits, "48")]
        ipv6RateLimitPrefixBitsValue adminCfg.rateLimitIpv6PrefixBits `shouldBe` 48
        expectedAdminDb <- OS.encodeFS "cli.sqlite3"
        adminCfg.storage.target `shouldBe` StorageFile expectedAdminDb
        parseWarpArgs ["--port", "8080", "--port", "9090"] `shouldBe` Left (ConfigDuplicateOption "--port")
        resolveHttpSecurityConfig [(envTrustProxyHeaders, "yes")] `shouldBe` Left (ConfigInvalidBoolean (Txt.pack envTrustProxyHeaders) "yes")
        resolveAuthSessionConfig [(envCookieName, "__Host-sess"), (envCookieSecure, "never")] `shouldSatisfy` \ case
            Left ConfigIncompatibleOptions{} -> True
            _                                -> False
        Txt.null (toText (ConfigDuplicateOption "--port")) `shouldBe` False

        quotasResolved <- mustRight $ resolveStorageQuotas
            [ (envMaxDocumentsPerUser, "250")
            , (envMaxRevisionsPerDocument, "100")
            , (envMaxUserStorageBytes, "4096")
            ]
        quotasResolved.maxDocumentsPerUser `shouldBe` 250
        quotasResolved.maxRevisionsPerDocument `shouldBe` 100
        quotasResolved.maxTotalStorageBytesPerUser `shouldBe` 4096
        resolveStorageQuotas [(envMaxDocumentsPerUser, "0")] `shouldSatisfy` isLeft
        resolveStorageQuotas [(envMaxUserStorageBytes, "512")] `shouldSatisfy` isLeft

    it "resolves WarpConfig with CLI > env > defaults precedence" $ do
        eDefault <- resolveWarpConfig [] []
        cfgDefault <- mustRight eDefault
        serverPortValue cfgDefault.port `shouldBe` 8080
        cfgDefault.bindHost `shouldBe` "127.0.0.1"
        busyTimeoutMsValue cfgDefault.storage.busyTimeoutMs `shouldBe` 5000
        poolSizeValue cfgDefault.dbPoolSize `shouldBe` 8
        poolAcquireTimeoutMsValue cfgDefault.dbPoolAcquireTimeoutMs `shouldBe` 5000
        gracefulShutdownSecondsValue cfgDefault.gracefulShutdownSeconds `shouldBe` 15
        cfgDefault.accessLogEnabled `shouldBe` True
        cfgDefault.auth `shouldBe` defaultAuthSessionConfig
        cfgDefault.httpSecurity `shouldBe` defaultHttpSecurityConfig

        let envVars :: [(String, String)]
            envVars =
                [ (envPort, "4000")
                , (envDbPath, "/tmp/env.sqlite3")
                , (envDbBusyTimeoutMs, "1200")
                , (envDbPoolSize, "16")
                , (envDbPoolAcquireTimeoutMs, "2500")
                , (envGracefulShutdownSeconds, "45")
                , (envAccessLog, "false")
                , (envAllowRegistration, "false")
                ]
        cfgFromEnv <- mustRight =<< resolveWarpConfig [] envVars
        serverPortValue cfgFromEnv.port `shouldBe` 4000
        busyTimeoutMsValue cfgFromEnv.storage.busyTimeoutMs `shouldBe` 1200
        poolSizeValue cfgFromEnv.dbPoolSize `shouldBe` 16
        poolAcquireTimeoutMsValue cfgFromEnv.dbPoolAcquireTimeoutMs `shouldBe` 2500
        gracefulShutdownSecondsValue cfgFromEnv.gracefulShutdownSeconds `shouldBe` 45
        cfgFromEnv.accessLogEnabled `shouldBe` False
        cfgFromEnv.auth.registrationPolicy `shouldBe` RegistrationClosed

        cfgCliOverride <- mustRight =<< resolveWarpConfig
            ["--port", "5000", "--busy-timeout-ms", "0", "--db-pool-size", "4", "--graceful-shutdown-seconds", "0", "--no-access-log"]
            ((envAccessLog, "true") : envVars)
        serverPortValue cfgCliOverride.port `shouldBe` 5000
        busyTimeoutMsValue cfgCliOverride.storage.busyTimeoutMs `shouldBe` 0
        poolSizeValue cfgCliOverride.dbPoolSize `shouldBe` 4
        gracefulShutdownSecondsValue cfgCliOverride.gracefulShutdownSeconds `shouldBe` 0
        cfgCliOverride.accessLogEnabled `shouldBe` False

        eEmptyPath <- resolveWarpConfig ["--db-path", "   "] []
        eEmptyPath `shouldSatisfy` isLeft
        eBadTimeout <- resolveWarpConfig [] [(envDbBusyTimeoutMs, "99999999999999999999")]
        eBadTimeout `shouldSatisfy` isLeft
        resolveWarpConfig [] [(envDbPoolSize, "0")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envDbPoolSize, "65")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envDbPoolAcquireTimeoutMs, "0")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envDbPoolAcquireTimeoutMs, "300001")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envDbPoolAcquireTimeoutMs, "abc")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envGracefulShutdownSeconds, "301")] >>= (`shouldSatisfy` isLeft)
        resolveWarpConfig [] [(envAccessLog, "yes")] >>= (`shouldSatisfy` isLeft)

    it "resolves centralized API route policies consistently for auth, body limits, sliding extension, user-id header, and robots tag (M75 RF-SRV-03)" $ do
        isApiPathSegments ["api", "health"] `shouldBe` True
        isApiPathSegments ["documents", "123"] `shouldBe` False

        -- Unauthenticated endpoints & wrong-method 405 pass-through
        (resolveApiRoutePolicy Http.methodGet ["api", "health"]).authMode `shouldBe` RouteAuthNone
        (resolveApiRoutePolicy Http.methodPost ["api", "auth", "register"]).authMode `shouldBe` RouteAuthNone
        (resolveApiRoutePolicy Http.methodPost ["api", "auth", "login"]).authMode `shouldBe` RouteAuthNone
        (resolveApiRoutePolicy Http.methodDelete ["api", "documents"]).authMode `shouldBe` RouteAuthNone
        (resolveApiRoutePolicy Http.methodGet ["api", "documents", "d1", "restore"]).authMode `shouldBe` RouteAuthNone

        let pubPolicy :: ApiRoutePolicy
            pubPolicy = resolveApiRoutePolicy Http.methodGet ["api", "public", "shared", "tok"]
        pubPolicy.authMode `shouldBe` RouteAuthNone
        pubPolicy.publicRobotsNoIndex `shouldBe` True

        -- Authenticated read routes
        let mePolicy :: ApiRoutePolicy
            mePolicy = resolveApiRoutePolicy Http.methodGet ["api", "auth", "me"]
        mePolicy.authMode `shouldBe` RouteAuthSession
        mePolicy.slidingExtension `shouldBe` True
        mePolicy.emitAuthUserIdHeader `shouldBe` True

        -- Authenticated write routes with specialized body limits & session-teardown exceptions
        (resolveApiRoutePolicy Http.methodPost ["api", "documents"]).bodyLimitClass `shouldBe` BodyLimitDocument
        (resolveApiRoutePolicy Http.methodPut ["api", "documents", "d1"]).bodyLimitClass `shouldBe` BodyLimitDocument
        (resolveApiRoutePolicy Http.methodPost ["api", "documents", "batch"]).bodyLimitClass `shouldBe` BodyLimitBatch
        (resolveApiRoutePolicy Http.methodPut ["api", "auth", "preferences"]).bodyLimitClass `shouldBe` BodyLimitPreferences
        (resolveApiRoutePolicy Http.methodPut ["api", "auth", "preferences", "cursors"]).bodyLimitClass `shouldBe` BodyLimitCursor
        (resolveApiRoutePolicy Http.methodPost ["api", "templates"]).bodyLimitClass `shouldBe` BodyLimitTemplate
        (resolveApiRoutePolicy Http.methodPut ["api", "templates", "t1"]).bodyLimitClass `shouldBe` BodyLimitTemplate

        let logoutPol :: ApiRoutePolicy
            logoutPol = resolveApiRoutePolicy Http.methodPost ["api", "auth", "logout"]
        logoutPol.authMode `shouldBe` RouteAuthSessionCsrf
        logoutPol.slidingExtension `shouldBe` False
        logoutPol.emitAuthUserIdHeader `shouldBe` False

        let pwPol :: ApiRoutePolicy
            pwPol = resolveApiRoutePolicy Http.methodPut ["api", "auth", "password"]
        pwPol.authMode `shouldBe` RouteAuthSessionCsrf
        pwPol.slidingExtension `shouldBe` False
        pwPol.emitAuthUserIdHeader `shouldBe` True

        let revokeAllPol :: ApiRoutePolicy
            revokeAllPol = resolveApiRoutePolicy Http.methodPost ["api", "auth", "sessions", "revoke-all"]
        revokeAllPol.slidingExtension `shouldBe` False
        revokeAllPol.emitAuthUserIdHeader `shouldBe` False

        let delAcctPol :: ApiRoutePolicy
            delAcctPol = resolveApiRoutePolicy Http.methodDelete ["api", "auth", "account"]
        delAcctPol.slidingExtension `shouldBe` False
        delAcctPol.emitAuthUserIdHeader `shouldBe` False

    it "resolves CgiConfig from CGI environment variables including HTTPS detection" $ do
        cfg <- mustRight =<< resolveCgiConfig
            [ (envDbPath, "/tmp/cgi.sqlite3")
            , (envDbBusyTimeoutMs, "3500")
            , (envScriptName, "/api")
            , (envRemoteAddr, "2001:db8::42")
            , (envHttps, "on")
            , (envSessionTtlSeconds, "7200")
            , (envCookieName, "cgi_app_session")
            ]
        cfg.scriptName `shouldBe` Just "/api"
        cfg.remoteAddr `shouldBe` Just "2001:db8::42"
        cfg.isHttps `shouldBe` True
        busyTimeoutMsValue cfg.storage.busyTimeoutMs `shouldBe` 3500
        sessionTtlSecondsValue cfg.auth.sessionTtl `shouldBe` 7200
        cookieNameText cfg.auth.cookieName `shouldBe` "cgi_app_session"
        -- テスト用にエンコードして一致を確認する
        expectedPath <- OS.encodeFS "/tmp/cgi.sqlite3"
        cfg.storage.target `shouldBe` StorageFile expectedPath

        cfgScheme <- mustRight =<< resolveCgiConfig [(envRequestScheme, "https")]
        cfgScheme.isHttps `shouldBe` True

        cfgHttp <- mustRight =<< resolveCgiConfig []
        cfgHttp.isHttps `shouldBe` False

    it "resolves and sanitizes SystemVersionInfo from build/deploy env vars in WarpConfig and CgiConfig" $ do
        resolveSystemVersionInfo [] `shouldBe` emptySystemVersionInfo
        let validEnv :: [(String, String)]
            validEnv =
                [ (envBuildCommit, "  942e559-dirty  ")
                , (envBuildCommitDate, "2026-12-04T12:15:56+09:00")
                , (envBuildBuiltAt, "2026-12-04T03:20:00Z")
                , (envDeployedAt, "2026-12-04T03:25:00Z")
                ]
            expected :: SystemVersionInfo
            expected = SystemVersionInfo
                { commit     = Just "942e559-dirty"
                , commitDate = Just "2026-12-04T12:15:56+09:00"
                , builtAt    = Just "2026-12-04T03:20:00Z"
                , deployedAt = Just "2026-12-04T03:25:00Z"
                }
        resolveSystemVersionInfo validEnv `shouldBe` expected

        -- Blank, control-character, and overly long (>128) values normalize safely to Nothing
        resolveSystemVersionInfo
            [ (envBuildCommit, "   ")
            , (envBuildCommitDate, "2026-12-04\nmalicious")
            , (envBuildBuiltAt, replicate 129 'a')
            , (envDeployedAt, "2026-12-04T03:25:00Z")
            ]
            `shouldBe` emptySystemVersionInfo { deployedAt = Just "2026-12-04T03:25:00Z" }

        warpCfg <- mustRight =<< resolveWarpConfig [] validEnv
        warpCfg.versionInfo `shouldBe` expected

        cgiCfg <- mustRight =<< resolveCgiConfig validEnv
        cgiCfg.versionInfo `shouldBe` expected

    it "normalizes CGI requests when SCRIPT_NAME consumes /api without double-prefixing" $ do
        let reqHealth :: Wai.Request
            reqHealth = WaiTest.setPath WaiTest.defaultRequest "/health"

            reqApiHealth :: Wai.Request
            reqApiHealth = WaiTest.setPath WaiTest.defaultRequest "/api/health"

            reqDocs :: Wai.Request
            reqDocs = WaiTest.setPath WaiTest.defaultRequest "/documents/doc-1"

            reqEmpty :: Wai.Request
            reqEmpty = WaiTest.defaultRequest
                { Wai.pathInfo    = []
                , Wai.rawPathInfo = ""
                }

        Wai.pathInfo (normalizeCgiRequest (Just "/api") reqHealth) `shouldBe` ["api", "health"]
        Wai.rawPathInfo (normalizeCgiRequest (Just "/api") reqHealth) `shouldBe` "/api/health"
        Wai.pathInfo (normalizeCgiRequest (Just "/app/api/") reqDocs) `shouldBe` ["api", "documents", "doc-1"]
        Wai.pathInfo (normalizeCgiRequest (Just "/api") reqEmpty) `shouldBe` ["api"]
        Wai.rawPathInfo (normalizeCgiRequest (Just "/api") reqEmpty) `shouldBe` "/api"
        Wai.pathInfo (normalizeCgiRequest (Just "/api") reqApiHealth) `shouldBe` ["api", "health"]
        Wai.pathInfo (normalizeCgiRequest (Just "/cgi-bin/tamatsuzura.cgi") reqHealth) `shouldBe` ["health"]
        Wai.pathInfo (normalizeCgiRequest Nothing reqHealth) `shouldBe` ["health"]

queryParserSpec :: Spec
queryParserSpec = describe "Query and path parameter validation" $ do
    it "returns defaultDocumentListQuery when all raw parameters are absent" $
        parseDocumentListQuery emptyRawDocumentListQuery `shouldBe` Right defaultDocumentListQuery

    it "parses valid query combinations and treats whitespace-only q as Nothing" $ do
        parsed <- mustRight $ parseDocumentListQuery RawDocumentListQuery
            { rawStatus            = Just "all"
            , rawTag               = Just "  仕事  "
            , rawRepeatedTags      = []
            , rawTags              = Nothing
            , rawTagMode           = Nothing
            , rawUntagged          = Nothing
            , rawFolder            = Just "/work/notes/"
            , rawUnfoldered        = Nothing
            , rawIncludeSubfolders = Just "true"
            , rawFormat            = Nothing
            , rawPinned            = Nothing
            , rawSearch            = Just "   "
            , rawSort              = Just "title_asc"
            , rawLimit             = Just "25"
            , rawOffset            = Just "10"
            , rawCursor            = Nothing
            }
        parsed.status `shouldBe` StatusAll
        case parsed.tagFilter of
            TagFilterTags ts mode -> do
                map toText (tagSetToList ts) `shouldBe` ["仕事"]
                mode `shouldBe` TagModeAnd
            other -> expectationFailure ("Expected TagFilterTags, got: " <> show other)
        case parsed.folderFilter of
            FolderFilterPath fp inc -> do
                toText fp `shouldBe` "work/notes"
                inc `shouldBe` True
            other -> expectationFailure ("Expected FolderFilterPath, got: " <> show other)
        parsed.formatFilter `shouldBe` Nothing
        parsed.pinnedOnly `shouldBe` False
        parsed.search `shouldBe` Nothing
        parsed.sort `shouldBe` SortTitleAsc
        listLimitValue parsed.limit `shouldBe` 25
        listOffsetValue parsed.offset `shouldBe` 10

        -- M65 Phase 1: tags + tag_mode, tag + tags merge, untagged, format, pinned
        parsedMulti <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawTag     = Just "alpha"
            , rawTags    = Just "beta, alpha, gamma"
            , rawTagMode = Just "or"
            , rawFormat  = Just "plain_text"
            , rawPinned  = Just "true"
            }
        case parsedMulti.tagFilter of
            TagFilterTags ts mode -> do
                map toText (tagSetToList ts) `shouldBe` ["alpha", "beta", "gamma"]
                mode `shouldBe` TagModeOr
            other -> expectationFailure ("Expected TagFilterTags, got: " <> show other)
        parsedMulti.formatFilter `shouldBe` Just FormatPlainText
        parsedMulti.pinnedOnly `shouldBe` True

        parsedUntagged <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawUntagged = Just "true"
            , rawPinned   = Just "false"
            }
        parsedUntagged.tagFilter `shouldBe` TagFilterUntagged
        parsedUntagged.pinnedOnly `shouldBe` False

        -- untagged=false with tags is valid
        parsedFalseUntagged <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawTags     = Just "alpha,beta"
            , rawUntagged = Just "false"
            }
        case parsedFalseUntagged.tagFilter of
            TagFilterTags ts TagModeAnd ->
                map toText (tagSetToList ts) `shouldBe` ["alpha", "beta"]
            other -> expectationFailure ("Expected TagFilterTags TagModeAnd, got: " <> show other)

        -- M51: unfoldered=true/false and /api/folders?status=...
        parsedRoot <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawUnfoldered = Just "true"
            }
        parsedRoot.folderFilter `shouldBe` FolderFilterRoot
        parsedNotRoot <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawUnfoldered = Just "false"
            }
        parsedNotRoot.folderFilter `shouldBe` FolderFilterAll

        -- M80 RF-API-05: repeated ?tag=... preserves commas without splitting and rejects invalid UTF-8
        lookupAllUtf8QueryParam "tag"
            [ ("tag", Just "alpha,beta")
            , ("other", Just "ignored")
            , ("tag", Nothing)
            , ("tag", Just "gamma")
            ] `shouldBe` Right ["alpha,beta", "gamma"]
        assertFieldError "tag" (lookupAllUtf8QueryParam "tag" [("tag", Just "\xff")])

        parsedRepeated <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawRepeatedTags = ["alpha,beta", "gamma"]
            , rawTagMode      = Just "or"
            }
        case parsedRepeated.tagFilter of
            TagFilterTags ts mode -> do
                map toText (tagSetToList ts) `shouldBe` ["alpha,beta", "gamma"]
                mode `shouldBe` TagModeOr
            other -> expectationFailure ("Expected TagFilterTags, got: " <> show other)

        parseFoldersStatusQuery Nothing `shouldBe` Right StatusActive
        parseFoldersStatusQuery (Just "active") `shouldBe` Right StatusActive
        parseFoldersStatusQuery (Just "trashed") `shouldBe` Right StatusTrashed
        parseFoldersStatusQuery (Just "all") `shouldBe` Right StatusAll

    it "reports exact API field names on invalid query and path parameters" $ do
        assertFieldError "status" (parseDocumentListQuery emptyRawDocumentListQuery { rawStatus = Just "deleted" })
        assertFieldError "status" (parseFoldersStatusQuery (Just "deleted"))
        assertFieldError "tag" (parseDocumentListQuery emptyRawDocumentListQuery { rawTag = Just "" })
        assertFieldError "tag" (parseDocumentListQuery emptyRawDocumentListQuery { rawRepeatedTags = ["ok", ""] })
        assertFieldError "tag" (parseDocumentListQuery emptyRawDocumentListQuery
            { rawRepeatedTags = [ "t" <> Txt.pack (show i) | i <- [1 .. 51 :: Int] ]
            })
        assertFieldError "tags" (parseDocumentListQuery emptyRawDocumentListQuery { rawTags = Just "" })
        assertFieldError "tags" (parseDocumentListQuery emptyRawDocumentListQuery { rawTags = Just "alpha,,beta" })
        let fiftyOneTags :: Text
            fiftyOneTags = Txt.intercalate "," [ "t" <> Txt.pack (show i) | i <- [1 .. 51 :: Int] ]
            fiftyTags :: Text
            fiftyTags = Txt.intercalate "," [ "t" <> Txt.pack (show i) | i <- [1 .. 50 :: Int] ]
        assertFieldError "tags" (parseDocumentListQuery emptyRawDocumentListQuery { rawTags = Just fiftyOneTags })
        assertFieldError "tags" (parseDocumentListQuery emptyRawDocumentListQuery
            { rawTag  = Just "extra"
            , rawTags = Just fiftyTags
            })
        assertFieldError "tag_mode" (parseDocumentListQuery emptyRawDocumentListQuery { rawTagMode = Just "xor" })
        assertFieldError "untagged" (parseDocumentListQuery emptyRawDocumentListQuery { rawUntagged = Just "yes" })
        assertFieldError "untagged" (parseDocumentListQuery emptyRawDocumentListQuery
            { rawTag      = Just "alpha"
            , rawUntagged = Just "true"
            })
        assertFieldError "untagged" (parseDocumentListQuery emptyRawDocumentListQuery
            { rawTags     = Just "alpha,beta"
            , rawUntagged = Just "true"
            })
        assertFieldError "format" (parseDocumentListQuery emptyRawDocumentListQuery { rawFormat = Just "html" })
        assertFieldError "pinned" (parseDocumentListQuery emptyRawDocumentListQuery { rawPinned = Just "yes" })
        assertFieldError "folder" (parseDocumentListQuery emptyRawDocumentListQuery { rawFolder = Just "../escape" })
        assertFieldError "unfoldered" (parseDocumentListQuery emptyRawDocumentListQuery { rawUnfoldered = Just "yes" })
        assertFieldError "unfoldered" (parseDocumentListQuery emptyRawDocumentListQuery
            { rawFolder     = Just "work"
            , rawUnfoldered = Just "true"
            })
        assertFieldError "include_subfolders" (parseDocumentListQuery emptyRawDocumentListQuery { rawIncludeSubfolders = Just "yes" })
        assertFieldError "q" (parseDocumentListQuery emptyRawDocumentListQuery { rawSearch = Just "bad\nquery" })
        assertFieldError "sort" (parseDocumentListQuery emptyRawDocumentListQuery { rawSort = Just "random_order" })
        assertFieldError "limit" (parseDocumentListQuery emptyRawDocumentListQuery { rawLimit = Just "abc" })
        assertFieldError "limit" (parseDocumentListQuery emptyRawDocumentListQuery { rawLimit = Just "0" })
        assertFieldError "limit" (parseDocumentListQuery emptyRawDocumentListQuery { rawLimit = Just "201" })
        assertFieldError "limit" (parseDocumentListQuery emptyRawDocumentListQuery { rawLimit = Just "99999999999999999999999999" })
        assertFieldError "offset" (parseDocumentListQuery emptyRawDocumentListQuery { rawOffset = Just "xyz" })
        assertFieldError "offset" (parseDocumentListQuery emptyRawDocumentListQuery { rawOffset = Just "-1" })
        assertFieldError "offset" (parseDocumentListQuery emptyRawDocumentListQuery { rawOffset = Just "99999999999999999999999999" })
        parsedCur <- mustRight $ parseDocumentListQuery emptyRawDocumentListQuery
            { rawLimit  = Just "20"
            , rawCursor = Just "eyJ2IjoxfQ"
            }
        fmap listCursorValue parsedCur.cursor `shouldBe` Just "eyJ2IjoxfQ"
        assertFieldError "cursor" (parseDocumentListQuery emptyRawDocumentListQuery { rawCursor = Just "" })
        assertFieldError "cursor" (parseDocumentListQuery emptyRawDocumentListQuery { rawCursor = Just "bad!cursor" })
        assertFieldError "cursor" (parseDocumentListQuery emptyRawDocumentListQuery { rawCursor = Just (Txt.replicate (maxListCursorLength + 1) "a") })
        assertFieldError "cursor" (parseDocumentListQuery emptyRawDocumentListQuery { rawCursor = Just "eyJ2IjoxfQ", rawOffset = Just "0" })
        assertFieldError "id" (parseDocumentIdParam "bad!id")

restEndpointSpec :: Spec
restEndpointSpec = describe "WAI / Servant REST API endpoints" $ do
    it "serves GET /api/health with 200 OK JSON without authentication and returns 500 on storage failure" $ do
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    res <- sendJsonRequest Http.methodGet "/api/health" [] Nothing
                    WaiTest.assertStatus 200 res
                    assertJsonContentType res
                    body <- liftDecode res :: WaiTest.Session HealthStatus
                    liftEq body healthOk
                )
                app
        badDbPath <- OS.encodeUtf "/dev/null/impossible-tamatsuzura.sqlite3"
        let failingApp = mkServerApplication (defaultServerAppOptions (defaultStorageConfig badDbPath))
        WaiTest.runSession
            ( do
                res <- sendJsonRequest Http.methodGet "/api/health" [] Nothing
                WaiTest.assertStatus 500 res
                assertJsonContentType res
                WaiTest.assertHeader Http.hCacheControl "no-store" res
                apiErr <- liftDecode res :: WaiTest.Session ApiError
                liftEq apiErr.code ErrInternalServer
            )
            failingApp

    it "executes full authenticated CRUD, trash, restore, permanent delete, filtering, and metadata listing" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "api_user"
                    let readHdrs :: Http.RequestHeaders
                        readHdrs = [(Http.hCookie, sess.cookie)]

                        writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

                    -- 1. 空オブジェクト {} による即時メモ作成 (201 Created)
                    resBlank <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just "{}")
                    WaiTest.assertStatus 201 resBlank
                    assertJsonContentType resBlank
                    blankDoc <- liftDecode resBlank :: WaiTest.Session Document
                    liftEq blankDoc.title emptyDocumentTitle
                    liftEq blankDoc.body emptyDocumentBody
                    liftEq blankDoc.format FormatMarkdown
                    liftEq blankDoc.folder Nothing
                    liftEq blankDoc.tags emptyTagSet
                    liftEq blankDoc.deletedAt Nothing

                    -- 2. 全項目指定による文書作成 (201 Created)
                    let createPayload :: LazyBS.ByteString
                        createPayload = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("設計メモ" :: Text)
                            , "body"   Aeson..= ("# 見出し\nWAI Servant 実装" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= ("/work/notes/" :: Text)
                            , "tags"   Aeson..= (["haskell", "設計", "haskell"] :: [Text])
                            ]
                    resFull <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just createPayload)
                    WaiTest.assertStatus 201 resFull
                    fullDoc <- liftDecode resFull :: WaiTest.Session Document
                    liftEq (toText fullDoc.title) "設計メモ"
                    liftEq (fmap toText fullDoc.folder) (Just "work/notes")

                    let fullIdPath :: ByteString
                        fullIdPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText fullDoc.id)

                    -- 3. 単一取得 (200 OK)
                    resGet <- sendJsonRequest Http.methodGet fullIdPath readHdrs Nothing
                    WaiTest.assertStatus 200 resGet
                    fetchedDoc <- liftDecode resGet :: WaiTest.Session Document
                    liftEq fetchedDoc fullDoc

                    -- 4. 更新 (PUT /api/documents/{id} -> 200 OK)
                    let updatePayload :: LazyBS.ByteString
                        updatePayload = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("設計メモ 改訂" :: Text)
                            , "body"   Aeson..= ("改訂後の本文 Servant" :: Text)
                            , "format" Aeson..= ("plain_text" :: Text)
                            , "folder" Aeson..= ("work/notes/v2" :: Text)
                            , "tags"   Aeson..= (["haskell", "v2"] :: [Text])
                            ]
                    resUpdate <- sendJsonRequest Http.methodPut fullIdPath writeHdrs (Just updatePayload)
                    WaiTest.assertStatus 200 resUpdate
                    updatedDoc <- liftDecode resUpdate :: WaiTest.Session Document
                    liftEq (toText updatedDoc.title) "設計メモ 改訂"
                    liftEq updatedDoc.format FormatPlainText
                    liftEq (fmap toText updatedDoc.folder) (Just "work/notes/v2")
                    liftEq updatedDoc.createdAt fullDoc.createdAt

                    -- 5. 一覧・フィルタ・検索・ページネーション (GET /api/documents)
                    resListFiltered <- sendJsonRequest
                        Http.methodGet
                        "/api/documents?status=active&tag=haskell&folder=work&include_subfolders=true&q=servant&limit=10&offset=0"
                        readHdrs
                        Nothing
                    WaiTest.assertStatus 200 resListFiltered
                    filteredList <- liftDecode resListFiltered :: WaiTest.Session DocumentListResponse
                    liftEq (nonNegativeIntValue filteredList.total) 1
                    liftEq (map (\ s -> s.id) filteredList.documents) [fullDoc.id]

                    -- 6. タグ・フォルダ一覧 (GET /api/tags, GET /api/folders)
                    resTags <- sendJsonRequest Http.methodGet "/api/tags" readHdrs Nothing
                    WaiTest.assertStatus 200 resTags
                    tagList <- liftDecode resTags :: WaiTest.Session TagListResponse
                    liftEq (map toText tagList.tags) ["haskell", "v2"]

                    resFolders <- sendJsonRequest Http.methodGet "/api/folders" readHdrs Nothing
                    WaiTest.assertStatus 200 resFolders
                    folderList <- liftDecode resFolders :: WaiTest.Session FolderListResponse
                    liftEq (map toText folderList.folders) ["work/notes/v2"]

                    -- 7. 稼働中文書の完全削除は 409 Conflict
                    resPermActive <- sendJsonRequest Http.methodDelete (fullIdPath <> "/permanent") writeHdrs Nothing
                    WaiTest.assertStatus 409 resPermActive
                    permActiveErr <- liftDecode resPermActive :: WaiTest.Session ApiError
                    liftEq permActiveErr.code ErrConflict

                    -- 8. 論理削除 (DELETE /api/documents/{id} -> 200 OK) および冪等性
                    resTrash1 <- sendJsonRequest Http.methodDelete fullIdPath writeHdrs Nothing
                    WaiTest.assertStatus 200 resTrash1
                    trashed1 <- liftDecode resTrash1 :: WaiTest.Session Document
                    liftSatisfy trashed1.deletedAt isJust
                    liftEq trashed1.updatedAt updatedDoc.updatedAt

                    resTrash2 <- sendJsonRequest Http.methodDelete fullIdPath writeHdrs Nothing
                    WaiTest.assertStatus 200 resTrash2
                    trashed2 <- liftDecode resTrash2 :: WaiTest.Session Document
                    liftEq trashed2 trashed1

                    -- 9. ゴミ箱内文書のプレビュー取得は 200 OK、更新は 409 Conflict
                    resPreview <- sendJsonRequest Http.methodGet fullIdPath readHdrs Nothing
                    WaiTest.assertStatus 200 resPreview
                    previewed <- liftDecode resPreview :: WaiTest.Session Document
                    liftEq previewed trashed1

                    resUpdateTrashed <- sendJsonRequest Http.methodPut fullIdPath writeHdrs (Just updatePayload)
                    WaiTest.assertStatus 409 resUpdateTrashed
                    updateTrashedErr <- liftDecode resUpdateTrashed :: WaiTest.Session ApiError
                    liftEq updateTrashedErr.code ErrConflict

                    -- 10. ゴミ箱内文書は active フィルタおよび /api/tags, /api/folders から除外される
                    resTrashedList <- sendJsonRequest Http.methodGet "/api/documents?status=trashed" readHdrs Nothing
                    WaiTest.assertStatus 200 resTrashedList
                    trashedList <- liftDecode resTrashedList :: WaiTest.Session DocumentListResponse
                    liftEq (nonNegativeIntValue trashedList.total) 1
                    liftEq (map (\ s -> s.id) trashedList.documents) [fullDoc.id]

                    resEmptyTags <- sendJsonRequest Http.methodGet "/api/tags" readHdrs Nothing
                    WaiTest.assertStatus 200 resEmptyTags
                    emptyTagList <- liftDecode resEmptyTags :: WaiTest.Session TagListResponse
                    liftEq emptyTagList.tags []

                    -- 11. 復元 (POST /api/documents/{id}/restore -> 200 OK) および冪等性
                    resRestore1 <- sendJsonRequest Http.methodPost (fullIdPath <> "/restore") writeHdrs Nothing
                    WaiTest.assertStatus 200 resRestore1
                    restored1 <- liftDecode resRestore1 :: WaiTest.Session Document
                    liftEq restored1.deletedAt Nothing
                    liftEq restored1 updatedDoc

                    resRestore2 <- sendJsonRequest Http.methodPost (fullIdPath <> "/restore") writeHdrs Nothing
                    WaiTest.assertStatus 200 resRestore2
                    restored2 <- liftDecode resRestore2 :: WaiTest.Session Document
                    liftEq restored2 restored1

                    -- 12. 再度ゴミ箱移動後に完全削除 (DELETE /api/documents/{id}/permanent -> 204 No Content)
                    resTrash3 <- sendJsonRequest Http.methodDelete fullIdPath writeHdrs Nothing
                    WaiTest.assertStatus 200 resTrash3

                    resPerm <- sendJsonRequest Http.methodDelete (fullIdPath <> "/permanent") writeHdrs Nothing
                    WaiTest.assertStatus 204 resPerm
                    liftEq (WaiTest.simpleBody resPerm) ""

                    -- 13. 完全削除後は 404 Not Found
                    resGone <- sendJsonRequest Http.methodGet fullIdPath readHdrs Nothing
                    WaiTest.assertStatus 404 resGone
                    goneErr <- liftDecode resGone :: WaiTest.Session ApiError
                    liftEq goneErr.code ErrNotFound
                )
                app

    it "M51: supports PUT /api/documents/{id}/pin, unfoldered=true filter, and GET /api/folders?status=... with counts" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m51_alice") app
            bob <- WaiTest.runSession (registerTestUser "m51_bob") app
            let aliceRead :: Http.RequestHeaders
                aliceRead = [(Http.hCookie, alice.cookie)]

                aliceWrite :: Http.RequestHeaders
                aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]

                bobWrite :: Http.RequestHeaders
                bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]

            (docRoot, docFold) <- WaiTest.runSession
                ( do
                    -- Create root doc (older) and foldered doc (newer)
                    resRoot <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite
                        (Just (Aeson.encode (Aeson.object ["title" Aeson..= ("Z Root" :: Text), "body" Aeson..= ("r" :: Text)])))
                    WaiTest.assertStatus 201 resRoot
                    dRoot <- liftDecode resRoot :: WaiTest.Session Document
                    liftEq dRoot.isPinned False

                    resFold <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite
                        (Just (Aeson.encode (Aeson.object ["title" Aeson..= ("A Folder" :: Text), "body" Aeson..= ("f" :: Text), "folder" Aeson..= ("novel/ch1" :: Text)])))
                    WaiTest.assertStatus 201 resFold
                    dFold <- liftDecode resFold :: WaiTest.Session Document
                    pure (dRoot, dFold)
                )
                app

            let rootPinPath :: ByteString
                rootPinPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText docRoot.id) <> "/pin"

                rootDocPath :: ByteString
                rootDocPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText docRoot.id)

            -- Unauthenticated -> 401 (clean session without cookies)
            WaiTest.runSession
                ( do
                    resNoAuth <- sendJsonRequest Http.methodPut rootPinPath [] (Just "{\"is_pinned\":true}")
                    WaiTest.assertStatus 401 resNoAuth
                )
                app

            -- Cross-user pin attempt -> 404 Not Found (Bob's session)
            WaiTest.runSession
                ( do
                    resBobPin <- sendJsonRequest Http.methodPut rootPinPath bobWrite (Just "{\"is_pinned\":true}")
                    WaiTest.assertStatus 404 resBobPin
                )
                app

            -- Alice's authenticated pin, filter, folder-count, and trash lifecycle
            WaiTest.runSession
                ( do
                    -- Missing CSRF -> 403
                    resNoCsrf <- sendJsonRequest Http.methodPut rootPinPath aliceRead (Just "{\"is_pinned\":true}")
                    WaiTest.assertStatus 403 resNoCsrf

                    -- Oversized body (> 16 KiB) on /pin -> 413
                    let bigPinBody :: LazyBS.ByteString
                        bigPinBody = "{\"is_pinned\":" <> LazyBS.fromStrict (BS8.replicate 20000 ' ') <> "true}"
                    resBigPin <- sendJsonRequest Http.methodPut rootPinPath aliceWrite (Just bigPinBody)
                    WaiTest.assertStatus 413 resBigPin

                    -- Malformed/missing is_pinned on /pin -> 400
                    resPinMissing <- sendJsonRequest Http.methodPut rootPinPath aliceWrite (Just "{}")
                    WaiTest.assertStatus 400 resPinMissing
                    errPinMissing <- liftDecode resPinMissing :: WaiTest.Session ApiError
                    liftEq errPinMissing.code ErrValidation

                    -- Pin root doc -> 200 DocumentSummary with no-store & X-TamaTsuzura-User-Id, revision & updated_at unchanged
                    resPin <- sendJsonRequest Http.methodPut rootPinPath aliceWrite (Just "{\"is_pinned\":true}")
                    WaiTest.assertStatus 200 resPin
                    WaiTest.assertHeader Http.hCacheControl "no-store" resPin
                    liftSatisfy (lookup "X-TamaTsuzura-User-Id" (WaiTest.simpleHeaders resPin)) isJust
                    pinnedSum <- liftDecode resPin :: WaiTest.Session DocumentSummary
                    liftEq pinnedSum.id docRoot.id
                    liftEq pinnedSum.isPinned True
                    liftEq pinnedSum.revision docRoot.revision
                    liftEq pinnedSum.updatedAt docRoot.updatedAt

                    -- GET /api/documents?sort=title_asc lists pinned "Z Root" BEFORE unpinned "A Folder"
                    resSorted <- sendJsonRequest Http.methodGet "/api/documents?sort=title_asc" aliceRead Nothing
                    WaiTest.assertStatus 200 resSorted
                    sortedList <- liftDecode resSorted :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) sortedList.documents) [docRoot.id, docFold.id]
                    liftEq (map (.isPinned) sortedList.documents) [True, False]

                    -- PUT /api/documents/{id} omitting is_pinned preserves is_pinned = True
                    resUpdKeepPin <- sendJsonRequest Http.methodPut rootDocPath aliceWrite
                        ( Just $ Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("Z Root Edited" :: Text)
                            , "body"   Aeson..= ("r2" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= Aeson.Null
                            , "tags"   Aeson..= ([] :: [Text])
                            ]
                        )
                    WaiTest.assertStatus 200 resUpdKeepPin
                    keptPinDoc <- liftDecode resUpdKeepPin :: WaiTest.Session Document
                    liftEq keptPinDoc.isPinned True

                    -- GET /api/documents?unfoldered=true returns only root doc; combining folder + unfoldered=true returns 400
                    resUnfoldered <- sendJsonRequest Http.methodGet "/api/documents?unfoldered=true" aliceRead Nothing
                    WaiTest.assertStatus 200 resUnfoldered
                    unfolderedList <- liftDecode resUnfoldered :: WaiTest.Session DocumentListResponse
                    liftEq (nonNegativeIntValue unfolderedList.total) 1
                    liftEq (map (.id) unfolderedList.documents) [docRoot.id]

                    resConflictParams <- sendJsonRequest Http.methodGet "/api/documents?folder=novel&unfoldered=true" aliceRead Nothing
                    WaiTest.assertStatus 400 resConflictParams
                    errConflictParams <- liftDecode resConflictParams :: WaiTest.Session ApiError
                    liftEq errConflictParams.code ErrValidation
                    liftEq errConflictParams.field (Just "unfoldered")

                    -- Soft-delete pinned root doc clears is_pinned = False and subsequent /pin returns 409
                    resTrash <- sendJsonRequest Http.methodDelete rootDocPath aliceWrite Nothing
                    WaiTest.assertStatus 200 resTrash
                    trashedRoot <- liftDecode resTrash :: WaiTest.Session Document
                    liftEq trashedRoot.isPinned False

                    resPinTrashed <- sendJsonRequest Http.methodPut rootPinPath aliceWrite (Just "{\"is_pinned\":true}")
                    WaiTest.assertStatus 409 resPinTrashed
                    errPinTrashed <- liftDecode resPinTrashed :: WaiTest.Session ApiError
                    liftEq errPinTrashed.code ErrConflict
                    liftEq errPinTrashed.field (Just "deleted_at")

                    -- GET /api/folders?status=active|trashed|all|invalid
                    resFoldersActive <- sendJsonRequest Http.methodGet "/api/folders" aliceRead Nothing
                    WaiTest.assertStatus 200 resFoldersActive
                    flActive <- liftDecode resFoldersActive :: WaiTest.Session FolderListResponse
                    liftEq (map toText flActive.folders) ["novel/ch1"]
                    liftEq (map (\ fc -> (toText fc.folder, nonNegativeIntValue fc.count)) flActive.folderCounts) [("novel/ch1", 1)]
                    liftEq (nonNegativeIntValue flActive.rootCount) 0
                    liftEq (nonNegativeIntValue flActive.totalCount) 1

                    resFoldersTrashed <- sendJsonRequest Http.methodGet "/api/folders?status=trashed" aliceRead Nothing
                    WaiTest.assertStatus 200 resFoldersTrashed
                    flTrashed <- liftDecode resFoldersTrashed :: WaiTest.Session FolderListResponse
                    liftEq flTrashed.folders []
                    liftEq flTrashed.folderCounts []
                    liftEq (nonNegativeIntValue flTrashed.rootCount) 1
                    liftEq (nonNegativeIntValue flTrashed.totalCount) 1

                    resFoldersAll <- sendJsonRequest Http.methodGet "/api/folders?status=all" aliceRead Nothing
                    WaiTest.assertStatus 200 resFoldersAll
                    flAll <- liftDecode resFoldersAll :: WaiTest.Session FolderListResponse
                    liftEq (map toText flAll.folders) ["novel/ch1"]
                    liftEq (nonNegativeIntValue flAll.rootCount) 1
                    liftEq (nonNegativeIntValue flAll.totalCount) 2

                    resFoldersBad <- sendJsonRequest Http.methodGet "/api/folders?status=invalid" aliceRead Nothing
                    WaiTest.assertStatus 400 resFoldersBad
                    errFoldersBad <- liftDecode resFoldersBad :: WaiTest.Session ApiError
                    liftEq errFoldersBad.code ErrValidation
                    liftEq errFoldersBad.field (Just "status")

                    -- M63 Phase 2: GET /api/tags?status=active|trashed|all|invalid & sort=deleted_desc|deleted_asc
                    resTagActDoc <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("TagActive" :: Text)
                        , "body"  Aeson..= ("body" :: Text)
                        , "tags"  Aeson..= (["t-active", "t-shared"] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resTagActDoc
                    _ <- liftDecode resTagActDoc :: WaiTest.Session Document

                    resTagTr1 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("TagTrash1" :: Text)
                        , "body"  Aeson..= ("body" :: Text)
                        , "tags"  Aeson..= (["t-trash-1", "t-shared"] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resTagTr1
                    tagTr1 <- liftDecode resTagTr1 :: WaiTest.Session Document

                    resTagTr2 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("TagTrash2" :: Text)
                        , "body"  Aeson..= ("body" :: Text)
                        , "tags"  Aeson..= (["t-trash-2"] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resTagTr2
                    tagTr2 <- liftDecode resTagTr2 :: WaiTest.Session Document

                    liftIO (threadDelay 2000)
                    resDelT1 <- sendJsonRequest Http.methodDelete ("/api/documents/" <> TxtEnc.encodeUtf8 (toText tagTr1.id)) aliceWrite Nothing
                    WaiTest.assertStatus 200 resDelT1
                    liftIO (threadDelay 2000)
                    resDelT2 <- sendJsonRequest Http.methodDelete ("/api/documents/" <> TxtEnc.encodeUtf8 (toText tagTr2.id)) aliceWrite Nothing
                    WaiTest.assertStatus 200 resDelT2

                    resTagsActive <- sendJsonRequest Http.methodGet "/api/tags" aliceRead Nothing
                    WaiTest.assertStatus 200 resTagsActive
                    tlActive <- liftDecode resTagsActive :: WaiTest.Session TagListResponse
                    liftEq (map toText tlActive.tags) ["t-active", "t-shared"]

                    resTagsTrashed <- sendJsonRequest Http.methodGet "/api/tags?status=trashed" aliceRead Nothing
                    WaiTest.assertStatus 200 resTagsTrashed
                    tlTrashed <- liftDecode resTagsTrashed :: WaiTest.Session TagListResponse
                    liftEq (map toText tlTrashed.tags) ["t-shared", "t-trash-1", "t-trash-2"]

                    resTagsAll <- sendJsonRequest Http.methodGet "/api/tags?status=all" aliceRead Nothing
                    WaiTest.assertStatus 200 resTagsAll
                    tlAll <- liftDecode resTagsAll :: WaiTest.Session TagListResponse
                    liftEq (map toText tlAll.tags) ["t-active", "t-shared", "t-trash-1", "t-trash-2"]

                    resTagsBad <- sendJsonRequest Http.methodGet "/api/tags?status=invalid" aliceRead Nothing
                    WaiTest.assertStatus 400 resTagsBad
                    errTagsBad <- liftDecode resTagsBad :: WaiTest.Session ApiError
                    liftEq errTagsBad.code ErrValidation
                    liftEq errTagsBad.field (Just "status")

                    resDelSortDesc <- sendJsonRequest Http.methodGet "/api/documents?status=trashed&sort=deleted_desc" aliceRead Nothing
                    WaiTest.assertStatus 200 resDelSortDesc
                    delSortDesc <- liftDecode resDelSortDesc :: WaiTest.Session DocumentListResponse
                    liftEq (length delSortDesc.documents) 3
                    liftEq (take 2 (map (.id) delSortDesc.documents)) [tagTr2.id, tagTr1.id]

                    resDelSortAsc <- sendJsonRequest Http.methodGet "/api/documents?status=trashed&sort=deleted_asc" aliceRead Nothing
                    WaiTest.assertStatus 200 resDelSortAsc
                    delSortAsc <- liftDecode resDelSortAsc :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) delSortAsc.documents) (reverse (map (.id) delSortDesc.documents))
                )
                app

    it "M66 Phase 1: supports batch document API, folder rename/delete, tag counts/rename/delete (including slash-safe query fallback), and CSRF/validation guards" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "alice_m66") app
            let aliceRead :: Http.RequestHeaders
                aliceRead = [(Http.hCookie, alice.cookie)]

                aliceWrite :: Http.RequestHeaders
                aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
            WaiTest.runSession
                ( do
                    resD1 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title"  Aeson..= ("M66 Doc 1" :: Text)
                        , "body"   Aeson..= ("body 1" :: Text)
                        , "folder" Aeson..= ("work/old" :: Text)
                        , "tags"   Aeson..= (["企画", "C/C++"] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resD1
                    d1 <- liftDecode resD1 :: WaiTest.Session Document

                    resD2 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title"  Aeson..= ("M66 Doc 2" :: Text)
                        , "body"   Aeson..= ("body 2" :: Text)
                        , "folder" Aeson..= ("work/old/sub" :: Text)
                        , "tags"   Aeson..= (["企画"] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resD2
                    d2 <- liftDecode resD2 :: WaiTest.Session Document

                    -- CSRF guard (403 without CSRF token)
                    resNoCsrf <- sendJsonRequest Http.methodPost "/api/documents/batch" aliceRead $ Just $ Aeson.encode $ Aeson.object
                        [ "document_ids" Aeson..= [toText d1.id]
                        , "action"       Aeson..= ("soft_delete" :: Text)
                        ]
                    WaiTest.assertStatus 403 resNoCsrf

                    -- Validation guard (400 on empty document_ids)
                    resEmptyBatch <- sendJsonRequest Http.methodPost "/api/documents/batch" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "document_ids" Aeson..= ([] :: [Text])
                        , "action"       Aeson..= ("soft_delete" :: Text)
                        ]
                    WaiTest.assertStatus 400 resEmptyBatch

                    -- Batch set_pinned + add_tags
                    resBatchPin <- sendJsonRequest Http.methodPost "/api/documents/batch" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "document_ids" Aeson..= [toText d1.id, toText d2.id]
                        , "action"       Aeson..= ("set_pinned" :: Text)
                        , "is_pinned"    Aeson..= True
                        ]
                    WaiTest.assertStatus 200 resBatchPin
                    batchPin <- liftDecode resBatchPin :: WaiTest.Session DocumentBatchResponse
                    liftEq batchPin.affectedCount 2

                    -- GET /api/tags returns tag_counts
                    resTagCounts <- sendJsonRequest Http.methodGet "/api/tags" aliceRead Nothing
                    WaiTest.assertStatus 200 resTagCounts
                    tl <- liftDecode resTagCounts :: WaiTest.Session TagListResponse
                    liftEq (map (\ e -> (toText e.tag, nonNegativeIntValue e.count)) tl.tagCounts) [("C/C++", 1), ("企画", 2)]

                    -- POST /api/tags/rename (Japanese tag -> merged tag)
                    resTagRen <- sendJsonRequest Http.methodPost "/api/tags/rename" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "from_tag" Aeson..= ("企画" :: Text)
                        , "to_tag"   Aeson..= ("確定" :: Text)
                        ]
                    WaiTest.assertStatus 200 resTagRen
                    tagRen <- liftDecode resTagRen :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue tagRen.affectedCount) 2

                    -- DELETE /api/tags/{tag} with percent-encoded Japanese tag
                    resTagDelPath <- sendJsonRequest Http.methodDelete "/api/tags/%E7%A2%BA%E5%AE%9A" aliceWrite Nothing
                    WaiTest.assertStatus 200 resTagDelPath
                    tagDelPath <- liftDecode resTagDelPath :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue tagDelPath.affectedCount) 2

                    -- DELETE /api/tags?tag=... slash-safe fallback for "C/C++"
                    resTagDelQuery <- sendJsonRequest Http.methodDelete "/api/tags?tag=C%2FC%2B%2B" aliceWrite Nothing
                    WaiTest.assertStatus 200 resTagDelQuery
                    tagDelQuery <- liftDecode resTagDelQuery :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue tagDelQuery.affectedCount) 1

                    -- POST /api/folders/rename (descendants included) + 400 on descendant target
                    resFolderBad <- sendJsonRequest Http.methodPost "/api/folders/rename" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "from_folder" Aeson..= ("work/old" :: Text)
                        , "to_folder"   Aeson..= ("work/old/nested" :: Text)
                        ]
                    WaiTest.assertStatus 400 resFolderBad

                    resFolderRen <- sendJsonRequest Http.methodPost "/api/folders/rename" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "from_folder" Aeson..= ("work/old" :: Text)
                        , "to_folder"   Aeson..= ("work/new" :: Text)
                        ]
                    WaiTest.assertStatus 200 resFolderRen
                    folderRen <- liftDecode resFolderRen :: WaiTest.Session FolderMutationResponse
                    liftEq (nonNegativeIntValue folderRen.affectedCount) 2

                    -- POST /api/folders/delete (trash_documents) -> batch permanent_delete
                    resFolderDel <- sendJsonRequest Http.methodPost "/api/folders/delete" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "folder" Aeson..= ("work/new" :: Text)
                        , "mode"   Aeson..= ("trash_documents" :: Text)
                        ]
                    WaiTest.assertStatus 200 resFolderDel
                    folderDel <- liftDecode resFolderDel :: WaiTest.Session FolderMutationResponse
                    liftEq (nonNegativeIntValue folderDel.affectedCount) 2

                    resBatchPerm <- sendJsonRequest Http.methodPost "/api/documents/batch" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "document_ids" Aeson..= [toText d1.id, toText d2.id]
                        , "action"       Aeson..= ("permanent_delete" :: Text)
                        ]
                    WaiTest.assertStatus 200 resBatchPerm
                    batchPerm <- liftDecode resBatchPerm :: WaiTest.Session DocumentBatchResponse
                    liftEq batchPerm.affectedCount 2
                )
                app

    it "serves owner-isolated GET /api/documents/{id}/backlinks with wiki-links and /documents/<id> references (M67 Phase 3)" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m67_bl_alice") app
            bob   <- WaiTest.runSession (registerTestUser "m67_bl_bob") app
            let aliceRead :: Http.RequestHeaders
                aliceRead = [(Http.hCookie, alice.cookie)]
                aliceWrite :: Http.RequestHeaders
                aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
                bobRead :: Http.RequestHeaders
                bobRead = [(Http.hCookie, bob.cookie)]
                bobWrite :: Http.RequestHeaders
                bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]
            WaiTest.runSession
                (do
                    -- Unauthenticated request returns 401
                    resUnauth <- sendJsonRequest Http.methodGet "/api/documents/doc-any/backlinks" [] Nothing
                    WaiTest.assertStatus 401 resUnauth

                    resTgt <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("登場人物表" :: Text)
                        , "body"  Aeson..= ("主人公のメモ" :: Text)
                        ]
                    WaiTest.assertStatus 201 resTgt
                    tgt <- liftDecode resTgt :: WaiTest.Session Document

                    resSrc <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("第1話" :: Text)
                        , "body"  Aeson..= ("詳細は[[登場人物表]]を参照。" :: Text)
                        ]
                    WaiTest.assertStatus 201 resSrc
                    src <- liftDecode resSrc :: WaiTest.Session Document

                    -- Bob creates a doc with the same wiki-link (must not appear in Alice's backlinks)
                    resBobSrc <- sendJsonRequest Http.methodPost "/api/documents" bobWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("ボブの第1話" :: Text)
                        , "body"  Aeson..= ("[[登場人物表]]" :: Text)
                        ]
                    WaiTest.assertStatus 201 resBobSrc

                    -- Alice sees her own backlink
                    resBl <- sendJsonRequest Http.methodGet ("/api/documents/" <> TxtEnc.encodeUtf8 (toText tgt.id) <> "/backlinks") aliceRead Nothing
                    WaiTest.assertStatus 200 resBl
                    bl <- liftDecode resBl :: WaiTest.Session BacklinksResponse
                    liftEq (nonNegativeIntValue bl.returnedCount) 1
                    liftEq bl.truncated False
                    liftEq (map (.id) bl.backlinks) [src.id]

                    -- Bob cannot inspect Alice's document backlinks (404)
                    resBobBl <- sendJsonRequest Http.methodGet ("/api/documents/" <> TxtEnc.encodeUtf8 (toText tgt.id) <> "/backlinks") bobRead Nothing
                    WaiTest.assertStatus 404 resBobBl

                    -- Missing document returns 404
                    resMissing <- sendJsonRequest Http.methodGet "/api/documents/nonexistent-id-404/backlinks" aliceRead Nothing
                    WaiTest.assertStatus 404 resMissing
                )
                app

errorHandlingSpec :: Spec
errorHandlingSpec = describe "Structured JSON error handling across status codes" $ do
    it "returns 400 JSON ApiError for invalid IDs, invalid queries, malformed JSON, and missing PUT fields" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "err_user"
                    let readHdrs :: Http.RequestHeaders
                        readHdrs = [(Http.hCookie, sess.cookie)]

                        writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

                    -- 不正パス ID
                    resBadId <- sendJsonRequest Http.methodGet "/api/documents/bad!id" readHdrs Nothing
                    WaiTest.assertStatus 400 resBadId
                    assertJsonContentType resBadId
                    badIdErr <- liftDecode resBadId :: WaiTest.Session ApiError
                    liftEq badIdErr.code ErrValidation
                    liftEq badIdErr.field (Just "id")

                    -- 不正クエリパラメータ (tag の field は "tag")
                    resBadQuery <- sendJsonRequest Http.methodGet "/api/documents?tag=" readHdrs Nothing
                    WaiTest.assertStatus 400 resBadQuery
                    badQueryErr <- liftDecode resBadQuery :: WaiTest.Session ApiError
                    liftEq badQueryErr.code ErrValidation
                    liftEq badQueryErr.field (Just "tag")

                    -- 壊れた JSON
                    resMalformed <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just "{not-json")
                    WaiTest.assertStatus 400 resMalformed
                    assertJsonContentType resMalformed
                    malformedErr <- liftDecode resMalformed :: WaiTest.Session ApiError
                    liftEq malformedErr.code ErrValidation

                    -- 制御文字を含むタイトル
                    resBadTitle <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just "{\"title\":\"a\\nb\"}")
                    WaiTest.assertStatus 400 resBadTitle
                    badTitleErr <- liftDecode resBadTitle :: WaiTest.Session ApiError
                    liftEq badTitleErr.code ErrValidation

                    -- PUT 必須項目欠落
                    resIncompletePut <- sendJsonRequest Http.methodPut "/api/documents/doc-1" writeHdrs (Just "{\"title\":\"only\"}")
                    WaiTest.assertStatus 400 resIncompletePut
                    incompleteErr <- liftDecode resIncompletePut :: WaiTest.Session ApiError
                    liftEq incompleteErr.code ErrValidation
                )
                app

    it "returns 413 JSON ApiError when document body exceeds 5 MiB (POST/PUT) or raw HTTP body exceeds 16 MiB (KnownLength and ChunkedBody)" $
        withTestApp $ \ app -> do
            sess <- WaiTest.runSession (registerTestUser "size_user") app
            let writeHdrs :: Http.RequestHeaders
                writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

            WaiTest.runSession
                ( do
                    let oversizedBodyJson :: LazyBS.ByteString
                        oversizedBodyJson = Aeson.encode $ Aeson.object
                            [ "body" Aeson..= Txt.replicate (maxDocumentBodyBytes + 1) "a"
                            ]
                    resTooLargeDoc <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just oversizedBodyJson)
                    WaiTest.assertStatus 413 resTooLargeDoc
                    assertJsonContentType resTooLargeDoc
                    docErr <- liftDecode resTooLargeDoc :: WaiTest.Session ApiError
                    liftEq docErr.code ErrPayloadTooLarge
                    liftEq docErr.field (Just "body")

                    -- PUT でも 5 MiB 超の本文を 413 として拒否する
                    resSeed <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just "{}")
                    WaiTest.assertStatus 201 resSeed
                    seeded <- liftDecode resSeed :: WaiTest.Session Document
                    let seedPath :: ByteString
                        seedPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText seeded.id)

                        oversizedUpdateJson :: LazyBS.ByteString
                        oversizedUpdateJson = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("" :: Text)
                            , "body"   Aeson..= Txt.replicate (maxDocumentBodyBytes + 1) "a"
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= (Nothing :: Maybe Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]
                    resTooLargePut <- sendJsonRequest Http.methodPut seedPath writeHdrs (Just oversizedUpdateJson)
                    WaiTest.assertStatus 413 resTooLargePut
                    assertJsonContentType resTooLargePut
                    putErr <- liftDecode resTooLargePut :: WaiTest.Session ApiError
                    liftEq putErr.code ErrPayloadTooLarge
                    liftEq putErr.field (Just "body")

                    let oversizedRawReq :: Wai.Request
                        oversizedRawReq =
                            (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                                { Wai.requestMethod     = Http.methodPost
                                , Wai.requestHeaders    = (Http.hContentType, "application/json") : writeHdrs
                                , Wai.requestBodyLength = Wai.KnownLength (fromIntegral (maxRawRequestBodyBytes + 1))
                                }
                    resTooLargeRaw <- WaiTest.srequest (WaiTest.SRequest oversizedRawReq "{}")
                    WaiTest.assertStatus 413 resTooLargeRaw
                    assertJsonContentType resTooLargeRaw
                    liftEq (lookup Http.hCacheControl (WaiTest.simpleHeaders resTooLargeRaw)) (Just "no-store")
                    rawErr <- liftDecode resTooLargeRaw :: WaiTest.Session ApiError
                    liftEq rawErr.code ErrPayloadTooLarge
                )
                app

            -- ChunkedBody (Content-Length 不明) のストリーミング超過が Servant 越しに 413 JSON となることを直接検証
            -- 有効な JSON 文字列の途中をストリーム送信することで、Aeson が 16 MiB 境界を越えて読み込み続けるパスを確実に踏む
            let chunkSize :: Int
                chunkSize = 1024 * 1024

                oneMbChunk :: ByteString
                oneMbChunk = BS8.replicate chunkSize 'a'

                streamChunks :: [ByteString]
                streamChunks =
                    "{\"body\":\""
                        : replicate ((maxRawRequestBodyBytes `div` chunkSize) + 1) oneMbChunk
                        <> ["\"}"]
            remainingChunksRef <- newIORef streamChunks
            let popChunk :: [ByteString] -> ([ByteString], ByteString)
                popChunk []           = ([], BS.empty)
                popChunk (chunk : rs) = (rs, chunk)

                nextChunk :: IO ByteString
                nextChunk = atomicModifyIORef' remainingChunksRef popChunk

                chunkedReq :: Wai.Request
                chunkedReq = Wai.setRequestBodyChunks nextChunk $
                    (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                        { Wai.requestMethod     = Http.methodPost
                        , Wai.requestHeaders    = (Http.hContentType, "application/json") : writeHdrs
                        , Wai.requestBodyLength = Wai.ChunkedBody
                        }
            (chunkStatus, chunkHeaders, chunkBody) <- runRawWaiRequest app chunkedReq
            chunkStatus `shouldBe` Http.status413
            case lookup Http.hContentType chunkHeaders of
                Nothing -> expectationFailure "Missing Content-Type on chunked 413 response"
                Just ct -> Txt.toLower (TxtEnc.decodeUtf8Lenient ct) `shouldSatisfy` Txt.isPrefixOf "application/json"
            case Aeson.eitherDecode chunkBody :: Either String ApiError of
                Left err     -> expectationFailure ("Failed to decode chunked 413 JSON: " <> err)
                Right apiErr -> apiErr.code `shouldBe` ErrPayloadTooLarge

    it "returns 404, 405, 406, and 415 as structured JSON ApiError" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "status_user"
                    let writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

                    -- 404 Not Found (未知パス)
                    res404 <- sendJsonRequest Http.methodGet "/api/unknown" [] Nothing
                    WaiTest.assertStatus 404 res404
                    assertJsonContentType res404
                    err404 <- liftDecode res404 :: WaiTest.Session ApiError
                    liftEq err404.code ErrNotFound

                    -- 405 Method Not Allowed
                    res405Health <- sendJsonRequest Http.methodPost "/api/health" [] (Just "{}")
                    WaiTest.assertStatus 405 res405Health
                    assertJsonContentType res405Health
                    err405Health <- liftDecode res405Health :: WaiTest.Session ApiError
                    liftEq err405Health.code ErrMethodNotAllowed

                    res405Docs <- sendJsonRequest Http.methodDelete "/api/documents" [] Nothing
                    WaiTest.assertStatus 405 res405Docs
                    assertJsonContentType res405Docs
                    err405Docs <- liftDecode res405Docs :: WaiTest.Session ApiError
                    liftEq err405Docs.code ErrMethodNotAllowed

                    res405Restore <- sendJsonRequest Http.methodGet "/api/documents/doc-1/restore" [] Nothing
                    WaiTest.assertStatus 405 res405Restore
                    assertJsonContentType res405Restore
                    err405Restore <- liftDecode res405Restore :: WaiTest.Session ApiError
                    liftEq err405Restore.code ErrMethodNotAllowed

                    -- 406 Not Acceptable
                    let notAcceptableReq :: Wai.Request
                        notAcceptableReq =
                            (WaiTest.setPath WaiTest.defaultRequest "/api/health")
                                { Wai.requestMethod  = Http.methodGet
                                , Wai.requestHeaders = [(Http.hAccept, "text/plain")]
                                }
                    res406 <- WaiTest.request notAcceptableReq
                    WaiTest.assertStatus 406 res406
                    assertJsonContentType res406
                    err406 <- liftDecode res406 :: WaiTest.Session ApiError
                    liftEq err406.code ErrValidation

                    -- 415 Unsupported Media Type
                    let plainReq :: Wai.Request
                        plainReq =
                            (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                                { Wai.requestMethod  = Http.methodPost
                                , Wai.requestHeaders = (Http.hContentType, "text/plain") : writeHdrs
                                }
                    res415 <- WaiTest.srequest (WaiTest.SRequest plainReq "{}")
                    WaiTest.assertStatus 415 res415
                    assertJsonContentType res415
                    err415 <- liftDecode res415 :: WaiTest.Session ApiError
                    liftEq err415.code ErrValidation
                )
                app

    it "returns masked 500 JSON ApiError when storage fails with unsupported schema version" $
        withTempDbPath "unsupported.sqlite3" $ \ dbPath -> do
            -- sqlite-simple の withConnection には OsPath 版がないためテスト準備時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 99"
            let app :: Wai.Application
                app = mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
            WaiTest.runSession
                ( do
                    -- 形式妥当なセッショントークンで SQLite 照合経路へ到達させ、マスクされた 500 JSON を検証する
                    let validFormatCookie :: ByteString
                        validFormatCookie = "tamatsuzura_session=" <> BS8.replicate 43 'a'
                    res <- sendJsonRequest Http.methodGet "/api/documents" [(Http.hCookie, validFormatCookie)] Nothing
                    WaiTest.assertStatus 500 res
                    assertJsonContentType res
                    err500 <- liftDecode res :: WaiTest.Session ApiError
                    liftEq err500.code ErrInternalServer
                    liftEq err500.message "Internal server error"
                    liftEq err500.field Nothing
                )
                app

    it "supports Idempotency-Key on POST /api/documents, base_updated_at conflict on PUT, and deleted_at field on trashed 409" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "m15_api_user"
                    let writeHdrs :: Http.RequestHeaders
                        writeHdrs =
                            [ (Http.hCookie, sess.cookie)
                            , ("X-CSRF-Token", sess.csrf)
                            ]

                    -- 1. Invalid Idempotency-Key returns 400 with field = "Idempotency-Key"
                    resBadKey <- sendJsonRequest
                        Http.methodPost
                        "/api/documents"
                        (("Idempotency-Key", "bad key!") : writeHdrs)
                        (Just (Aeson.encode (Aeson.object ["title" Aeson..= ("NG" :: Text)])))
                    WaiTest.assertStatus 400 resBadKey
                    errBadKey <- liftDecode resBadKey :: WaiTest.Session ApiError
                    liftEq errBadKey.code ErrValidation
                    liftEq errBadKey.field (Just "Idempotency-Key")

                    -- 2. Valid Idempotency-Key deduplicates repeated POST requests
                    let createPayload :: LazyBS.ByteString
                        createPayload = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("冪等API" :: Text)
                            , "body"   Aeson..= ("初回本文" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            ]
                    resCreate1 <- sendJsonRequest
                        Http.methodPost
                        "/api/documents"
                        (("Idempotency-Key", "local-api-1") : writeHdrs)
                        (Just createPayload)
                    WaiTest.assertStatus 201 resCreate1
                    doc1 <- liftDecode resCreate1 :: WaiTest.Session Document

                    resCreate2 <- sendJsonRequest
                        Http.methodPost
                        "/api/documents"
                        (("Idempotency-Key", "local-api-1") : writeHdrs)
                        (Just (Aeson.encode (Aeson.object ["title" Aeson..= ("別タイトル" :: Text), "body" Aeson..= ("再送本文" :: Text)])))
                    WaiTest.assertStatus 200 resCreate2
                    doc2 <- liftDecode resCreate2 :: WaiTest.Session Document
                    liftEq doc2.id doc1.id
                    liftEq doc2.body doc1.body

                    -- Whitespace-only Idempotency-Key is treated as absent (creates a distinct doc)
                    resCreate3 <- sendJsonRequest
                        Http.methodPost
                        "/api/documents"
                        (("Idempotency-Key", "   ") : writeHdrs)
                        (Just createPayload)
                    WaiTest.assertStatus 201 resCreate3
                    doc3 <- liftDecode resCreate3 :: WaiTest.Session Document
                    liftSatisfy (doc3.id /= doc1.id) id

                    -- 3. Metadata-only PUT updates updated_at without bumping revision; stale base_updated_at triggers 409
                    let docPath :: ByteString
                        docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)
                    resMetaUpd <- sendJsonRequest
                        Http.methodPut
                        docPath
                        writeHdrs
                        ( Just $ Aeson.encode $ Aeson.object
                            [ "title"           Aeson..= doc1.title
                            , "body"            Aeson..= doc1.body
                            , "format"          Aeson..= doc1.format
                            , "folder"          Aeson..= ("work/updated" :: Text)
                            , "tags"            Aeson..= (["t1"] :: [Text])
                            , "base_revision"   Aeson..= doc1.revision
                            , "base_updated_at" Aeson..= doc1.updatedAt
                            ]
                        )
                    WaiTest.assertStatus 200 resMetaUpd
                    docMeta <- liftDecode resMetaUpd :: WaiTest.Session Document
                    liftEq docMeta.revision doc1.revision

                    resStaleMeta <- sendJsonRequest
                        Http.methodPut
                        docPath
                        writeHdrs
                        ( Just $ Aeson.encode $ Aeson.object
                            [ "title"           Aeson..= doc1.title
                            , "body"            Aeson..= ("古いタイムスタンプでの本文変更" :: Text)
                            , "format"          Aeson..= doc1.format
                            , "folder"          Aeson..= (Nothing :: Maybe Text)
                            , "tags"            Aeson..= ([] :: [Text])
                            , "base_revision"   Aeson..= doc1.revision
                            , "base_updated_at" Aeson..= doc1.updatedAt
                            ]
                        )
                    WaiTest.assertStatus 409 resStaleMeta
                    errStaleMeta <- liftDecode resStaleMeta :: WaiTest.Session ApiError
                    liftEq errStaleMeta.code ErrConflict

                    -- 4. Editing a trashed document returns 409 with field = "deleted_at"
                    resTrash <- sendJsonRequest Http.methodDelete docPath writeHdrs Nothing
                    WaiTest.assertStatus 200 resTrash
                    resEditTrash <- sendJsonRequest
                        Http.methodPut
                        docPath
                        writeHdrs
                        ( Just $ Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= doc1.title
                            , "body"   Aeson..= ("ゴミ箱編集" :: Text)
                            , "format" Aeson..= doc1.format
                            , "folder" Aeson..= (Nothing :: Maybe Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]
                        )
                    WaiTest.assertStatus 409 resEditTrash
                    errTrash <- liftDecode resEditTrash :: WaiTest.Session ApiError
                    liftEq errTrash.code ErrConflict
                    liftEq errTrash.field (Just "deleted_at")
                )
                app

    it "rejects deeply nested JSON payloads (> 16 levels) with 400 and enforces 16 KiB limit on revision restore" $ do
        -- Pure depth scanner unit assertions (including escaped quotes and brackets inside strings)
        let okDepth16 :: ByteString
            okDepth16 = BS8.replicate maxJsonNestingDepth '[' <> BS8.replicate maxJsonNestingDepth ']'

            badDepth17 :: ByteString
            badDepth17 = BS8.replicate (maxJsonNestingDepth + 1) '[' <> BS8.replicate (maxJsonNestingDepth + 1) ']'

            bracketsInString :: ByteString
            bracketsInString = "{\"body\":\"" <> BS8.replicate 50 '[' <> "\\\"[\\\"\"}"
        validateJsonNestingDepth maxJsonNestingDepth okDepth16 `shouldBe` Right ()
        validateJsonNestingDepth maxJsonNestingDepth badDepth17 `shouldSatisfy` isLeft
        validateJsonNestingDepth maxJsonNestingDepth bracketsInString `shouldBe` Right ()

        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "m32_json_user"
                    let writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

                    -- Deeply nested JSON (> 16) rejected with 400 ErrValidation before Aeson parsing
                    resDeep <- sendJsonRequest
                        Http.methodPost
                        "/api/documents"
                        writeHdrs
                        (Just (LazyBS.fromStrict badDepth17))
                    WaiTest.assertStatus 400 resDeep
                    errDeep <- liftDecode resDeep :: WaiTest.Session ApiError
                    liftEq errDeep.code ErrValidation

                    -- Revision restore, trash restore, permanent delete, and trailing-slash variants all enforce 16 KiB limit (413)
                    let bigSmallBody :: LazyBS.ByteString
                        bigSmallBody = "{\"base_revision\":" <> LazyBS.fromStrict (BS8.replicate 20000 ' ') <> "1}"
                    resRestoreBig <- sendJsonRequest
                        Http.methodPost
                        "/api/documents/doc-1/revisions/1/restore"
                        writeHdrs
                        (Just bigSmallBody)
                    WaiTest.assertStatus 413 resRestoreBig
                    errRestoreBig <- liftDecode resRestoreBig :: WaiTest.Session ApiError
                    liftEq errRestoreBig.code ErrPayloadTooLarge

                    resRestoreTrailBig <- sendJsonRequest
                        Http.methodPost
                        "/api/documents/doc-1/revisions/1/restore/"
                        writeHdrs
                        (Just bigSmallBody)
                    WaiTest.assertStatus 413 resRestoreTrailBig

                    let sendKnownLengthBig :: Http.Method -> ByteString -> WaiTest.Session WaiTest.SResponse
                        sendKnownLengthBig method rawPath =
                            let req :: Wai.Request
                                req =
                                    (WaiTest.setPath WaiTest.defaultRequest rawPath)
                                        { Wai.requestMethod     = method
                                        , Wai.requestBodyLength = Wai.KnownLength (fromIntegral (LazyBS.length bigSmallBody))
                                        , Wai.requestHeaders    =
                                            [ (Http.hContentType, "application/json")
                                            , (Http.hAccept, "application/json")
                                            ] <> writeHdrs
                                        }
                            in  WaiTest.srequest (WaiTest.SRequest req bigSmallBody)

                    resTrashRestoreBig <- sendKnownLengthBig Http.methodPost "/api/documents/doc-1/restore"
                    WaiTest.assertStatus 413 resTrashRestoreBig

                    resPermDelBig <- sendKnownLengthBig Http.methodDelete "/api/documents/doc-1/permanent"
                    WaiTest.assertStatus 413 resPermDelBig
                )
                app

        -- Multi-chunk streaming JSON depth verification (split escape \" across chunks, split >16 nesting, and leading-OWS Content-Type)
        withTestApp $ \ app -> do
            sess <- WaiTest.runSession (registerTestUser "m32_chunk_user") app
            let authHdrs :: Http.RequestHeaders
                authHdrs =
                    [ (Http.hCookie, sess.cookie)
                    , (csrfHeaderName, sess.csrf)
                    , (Http.hAccept, "application/json")
                    ]

                runChunked :: ByteString -> [ByteString] -> IO Http.Status
                runChunked contentType chunks = do
                    chunksRef <- newIORef chunks
                    let popChunk :: [ByteString] -> ([ByteString], ByteString)
                        popChunk []       = ([], BS.empty)
                        popChunk (c : cs) = (cs, c)

                        nextChunk :: IO ByteString
                        nextChunk = atomicModifyIORef' chunksRef popChunk

                        req :: Wai.Request
                        req = Wai.setRequestBodyChunks nextChunk $
                            (WaiTest.setPath WaiTest.defaultRequest "/api/documents")
                                { Wai.requestMethod     = Http.methodPost
                                , Wai.requestBodyLength = Wai.ChunkedBody
                                , Wai.requestHeaders    = (Http.hContentType, contentType) : authHdrs
                                }
                    (st, _, _) <- runRawWaiRequest app req
                    pure st

            -- Escaped quote \" split across chunks inside a string containing 30 '[' must succeed (201)
            stSplitEsc <- runChunked "application/json"
                [ "{\"title\":\"split\",\"body\":\"" <> BS8.replicate 30 '[' <> "\\"
                , "\"still-in-string" <> BS8.replicate 20 '[' <> "\"}"
                ]
            Http.statusCode stSplitEsc `shouldBe` 201

            -- Nesting depth 17 split across chunks with leading OWS on Content-Type must be rejected (400)
            stSplitDeep <- runChunked " \tapplication/json; charset=utf-8"
                [ BS8.replicate 10 '['
                , BS8.replicate 7 '[' <> BS8.replicate 17 ']'
                ]
            Http.statusCode stSplitDeep `shouldBe` 400

    it "supports M65 Phase 1 query params (tags, tag_mode, untagged, format, pinned, multi-term/exclude q) over HTTP" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "m65_api_user"
                    let readHdrs :: Http.RequestHeaders
                        readHdrs = [(Http.hCookie, sess.cookie)]
                        writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]
                        createDoc :: Text -> Text -> Text -> [Text] -> Bool -> WaiTest.Session Document
                        createDoc ttl bdy fmt tgs pin = do
                            let payload :: LazyBS.ByteString
                                payload = Aeson.encode $ Aeson.object
                                    [ "title"     Aeson..= ttl
                                    , "body"      Aeson..= bdy
                                    , "format"    Aeson..= fmt
                                    , "tags"      Aeson..= tgs
                                    , "is_pinned" Aeson..= pin
                                    ]
                            r <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just payload)
                            WaiTest.assertStatus 201 r
                            liftDecode r

                    d1 <- createDoc "Alpha Main" "FTS5 trigram body" "markdown" ["a", "b"] True
                    _  <- createDoc "Alpha Draft" "draft body" "plain_text" ["a"] False
                    d3 <- createDoc "Untagged Note" "plain body" "plain_text" [] True

                    resAnd <- sendJsonRequest Http.methodGet "/api/documents?tags=a,b&tag_mode=and" readHdrs Nothing
                    WaiTest.assertStatus 200 resAnd
                    listAnd <- liftDecode resAnd :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) listAnd.documents) [d1.id]

                    resOr <- sendJsonRequest Http.methodGet "/api/documents?tags=a,b&tag_mode=or" readHdrs Nothing
                    WaiTest.assertStatus 200 resOr
                    listOr <- liftDecode resOr :: WaiTest.Session DocumentListResponse
                    liftEq (length listOr.documents) 2

                    resUntagged <- sendJsonRequest Http.methodGet "/api/documents?untagged=true" readHdrs Nothing
                    WaiTest.assertStatus 200 resUntagged
                    listUntagged <- liftDecode resUntagged :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) listUntagged.documents) [d3.id]

                    resFmtPin <- sendJsonRequest Http.methodGet "/api/documents?format=plain_text&pinned=true" readHdrs Nothing
                    WaiTest.assertStatus 200 resFmtPin
                    listFmtPin <- liftDecode resFmtPin :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) listFmtPin.documents) [d3.id]

                    resExcl <- sendJsonRequest Http.methodGet "/api/documents?q=alpha%20-draft" readHdrs Nothing
                    WaiTest.assertStatus 200 resExcl
                    listExcl <- liftDecode resExcl :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) listExcl.documents) [d1.id]
                    -- M65 Phase 2: positive q includes search_matches with match_count; non-search omits search_matches
                    liftEq (fmap (positiveIntValue . (.matchCount)) (Map.lookup d1.id listExcl.searchMatches)) (Just 1)
                    liftEq (Map.null listAnd.searchMatches) True
                    liftEq (BS.isInfixOf "search_matches" (LazyBS.toStrict (WaiTest.simpleBody resAnd))) False

                    resBodyHit <- sendJsonRequest Http.methodGet "/api/documents?q=trigram" readHdrs Nothing
                    WaiTest.assertStatus 200 resBodyHit
                    listBodyHit <- liftDecode resBodyHit :: WaiTest.Session DocumentListResponse
                    case Map.lookup d1.id listBodyHit.searchMatches of
                        Nothing -> liftIO (expectationFailure "Expected search_matches entry for trigram hit")
                        Just info -> do
                            liftEq (fmap positiveIntValue info.firstHitLine) (Just 1)
                            liftEq (positiveIntValue info.matchCount) 1
                            liftEq (Txt.isInfixOf "trigram" info.snippet) True

                    -- Contradictory untagged + tag must return 400 validation error on field "untagged"
                    resBad <- sendJsonRequest Http.methodGet "/api/documents?untagged=true&tag=a" readHdrs Nothing
                    WaiTest.assertStatus 400 resBad
                    errBad <- liftDecode resBad :: WaiTest.Session ApiError
                    liftEq errBad.code ErrValidation
                    liftEq errBad.field (Just "untagged")
                )
                app

    it "supports M66 Phase 3 /api/templates CRUD, auth/CSRF, owner isolation, and payload limits" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m66_tpl_api_alice") app
            bob <- WaiTest.runSession (registerTestUser "m66_tpl_api_bob") app
            WaiTest.runSession
                ( do
                    -- Unauthenticated GET returns 401
                    resUnauth <- sendJsonRequest Http.methodGet "/api/templates" [] Nothing
                    WaiTest.assertStatus 401 resUnauth

                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]
                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
                        bobWrite :: Http.RequestHeaders
                        bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]

                    -- Missing CSRF on POST returns 403
                    let createPayload :: LazyBS.ByteString
                        createPayload = Aeson.encode $ Aeson.object
                            [ "name"           Aeson..= ("日報テンプレート" :: Text)
                            , "title_template" Aeson..= ("{{date}} 日報 - {{title}}" :: Text)
                            , "body_template"  Aeson..= ("# {{title}}\n日時: {{datetime}}" :: Text)
                            , "format"         Aeson..= ("markdown" :: Text)
                            , "folder"         Aeson..= ("work/daily" :: Text)
                            , "tags"           Aeson..= (["日報", "work"] :: [Text])
                            ]
                    resNoCsrf <- sendJsonRequest Http.methodPost "/api/templates" aliceRead (Just createPayload)
                    WaiTest.assertStatus 403 resNoCsrf

                    -- Create (201) -> List (200) -> Update (200) -> Cross-user isolation (404) -> Delete (204)
                    resCreate <- sendJsonRequest Http.methodPost "/api/templates" aliceWrite (Just createPayload)
                    WaiTest.assertStatus 201 resCreate
                    tpl1 <- liftDecode resCreate :: WaiTest.Session DocumentTemplate
                    liftEq (toText tpl1.tplName) "日報テンプレート"
                    liftEq (fmap toText tpl1.tplFolder) (Just "work/daily")

                    resList <- sendJsonRequest Http.methodGet "/api/templates" aliceRead Nothing
                    WaiTest.assertStatus 200 resList
                    listRes <- liftDecode resList :: WaiTest.Session TemplateListResponse
                    liftEq (map (.tplId) listRes.tplItems) [tpl1.tplId]

                    let tplPath :: ByteString
                        tplPath = "/api/templates/" <> TxtEnc.encodeUtf8 (toText tpl1.tplId)
                        bobRead :: Http.RequestHeaders
                        bobRead = [(Http.hCookie, bob.cookie)]

                    -- M80 RF-API-05: GET /api/templates/{id} (200 + ETag/304 + cross-user 404 + missing 404 + bad id 400)
                    resGetTpl <- sendJsonRequest Http.methodGet tplPath aliceRead Nothing
                    WaiTest.assertStatus 200 resGetTpl
                    fetchedTpl <- liftDecode resGetTpl :: WaiTest.Session DocumentTemplate
                    liftEq fetchedTpl tpl1
                    tplEtag <- case lookup "ETag" (WaiTest.simpleHeaders resGetTpl) of
                        Nothing -> liftIO (expectationFailure "Missing ETag on GET /api/templates/{id}") >> pure ""
                        Just et -> pure et
                    resGetTpl304 <- sendJsonRequest Http.methodGet tplPath (("If-None-Match", tplEtag) : aliceRead) Nothing
                    WaiTest.assertStatus 304 resGetTpl304
                    liftEq (WaiTest.simpleBody resGetTpl304) ""
                    resBobGetTpl <- sendJsonRequest Http.methodGet tplPath bobRead Nothing
                    WaiTest.assertStatus 404 resBobGetTpl
                    resMissingTpl <- sendJsonRequest Http.methodGet "/api/templates/nonexistent-tpl-id" aliceRead Nothing
                    WaiTest.assertStatus 404 resMissingTpl
                    resBadGetTpl <- sendJsonRequest Http.methodGet "/api/templates/bad!id" aliceRead Nothing
                    WaiTest.assertStatus 400 resBadGetTpl

                    let updatePayload :: LazyBS.ByteString
                        updatePayload = Aeson.encode $ Aeson.object
                            [ "name"           Aeson..= ("週報テンプレート" :: Text)
                            , "title_template" Aeson..= ("{{year}}-{{month}} 週報" :: Text)
                            , "body_template"  Aeson..= ("本文更新" :: Text)
                            , "format"         Aeson..= ("plain_text" :: Text)
                            , "folder"         Aeson..= (Nothing :: Maybe Text)
                            , "tags"           Aeson..= ([] :: [Text])
                            ]
                    resBobPut <- sendJsonRequest Http.methodPut tplPath bobWrite (Just updatePayload)
                    WaiTest.assertStatus 404 resBobPut
                    resBobDel <- sendJsonRequest Http.methodDelete tplPath bobWrite Nothing
                    WaiTest.assertStatus 404 resBobDel

                    resPut <- sendJsonRequest Http.methodPut tplPath aliceWrite (Just updatePayload)
                    WaiTest.assertStatus 200 resPut
                    tplUpdated <- liftDecode resPut :: WaiTest.Session DocumentTemplate
                    liftEq (toText tplUpdated.tplName) "週報テンプレート"
                    liftEq tplUpdated.tplFormat FormatPlainText

                    -- Body exceeding 64 KiB returns 413 Payload Too Large
                    let overBodyPayload :: LazyBS.ByteString
                        overBodyPayload = Aeson.encode $ Aeson.object
                            [ "name"          Aeson..= ("大きすぎ" :: Text)
                            , "body_template" Aeson..= Txt.replicate (maxTemplateBodyBytes + 1) "a"
                            ]
                    resOverBody <- sendJsonRequest Http.methodPost "/api/templates" aliceWrite (Just overBodyPayload)
                    WaiTest.assertStatus 413 resOverBody
                    errOverBody <- liftDecode resOverBody :: WaiTest.Session ApiError
                    liftEq errOverBody.code ErrPayloadTooLarge

                    -- Raw body exceeding 256 KiB returns 413 at middleware layer
                    let overRawPayload :: LazyBS.ByteString
                        overRawPayload = "{\"name\":\"raw\",\"body_template\":\"" <> LazyBS.fromStrict (BS8.replicate (260 * 1024) 'x') <> "\"}"
                    resOverRaw <- sendJsonRequest Http.methodPost "/api/templates" aliceWrite (Just overRawPayload)
                    WaiTest.assertStatus 413 resOverRaw

                    -- Invalid path ID returns 400
                    resBadId <- sendJsonRequest Http.methodDelete "/api/templates/bad!id" aliceWrite Nothing
                    WaiTest.assertStatus 400 resBadId

                    -- Delete (204) then second delete returns 404
                    resDel <- sendJsonRequest Http.methodDelete tplPath aliceWrite Nothing
                    WaiTest.assertStatus 204 resDel
                    resDelAgain <- sendJsonRequest Http.methodDelete tplPath aliceWrite Nothing
                    WaiTest.assertStatus 404 resDelAgain
                )
                app

    it "enforces RF-API-01 field accuracy, RF-API-02 ApiError.reason, RF-API-04 workspace bootstrap, batch-fetch 8 MiB cap, and ETag/304 across endpoints" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m77_alice") app
            bob <- WaiTest.runSession (registerTestUser "m77_bob") app

            WaiTest.runSession
                ( do
                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]
                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
                        bobWrite :: Http.RequestHeaders
                        bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]

                    -- RF-API-01: 2-stage JSON body validation returns exact ApiError.field
                    resBadFmt <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite
                        (Just "{\"title\":\"ok\",\"body\":\"\",\"format\":\"rtf\",\"tags\":[]}")
                    WaiTest.assertStatus 400 resBadFmt
                    errBadFmt <- liftDecode resBadFmt :: WaiTest.Session ApiError
                    liftEq errBadFmt.field (Just "format")

                    resBadTitle <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite
                        (Just "{\"title\":\"bad\\ntitle\",\"body\":\"\",\"format\":\"markdown\",\"tags\":[]}")
                    WaiTest.assertStatus 400 resBadTitle
                    errBadTitle <- liftDecode resBadTitle :: WaiTest.Session ApiError
                    liftEq errBadTitle.field (Just "title")

                    resBadBatchAct <- sendJsonRequest Http.methodPost "/api/documents/batch" aliceWrite
                        (Just "{\"document_ids\":[\"doc-1\"],\"action\":\"explode\"}")
                    WaiTest.assertStatus 400 resBadBatchAct
                    errBadBatchAct <- liftDecode resBadBatchAct :: WaiTest.Session ApiError
                    liftEq errBadBatchAct.field (Just "action")

                    resBadReg <- sendJsonRequest Http.methodPost "/api/auth/register" []
                        (Just "{\"username\":\"a\",\"password\":\"valid-password-123\"}")
                    WaiTest.assertStatus 400 resBadReg
                    errBadReg <- liftDecode resBadReg :: WaiTest.Session ApiError
                    liftEq errBadReg.field (Just "username")

                    resEmptyFetch <- sendJsonRequest Http.methodPost "/api/documents/batch-fetch" aliceWrite
                        (Just "{\"document_ids\":[]}")
                    WaiTest.assertStatus 400 resEmptyFetch
                    errEmptyFetch <- liftDecode resEmptyFetch :: WaiTest.Session ApiError
                    liftEq errEmptyFetch.field (Just "document_ids")

                    -- RF-API-02: ApiError.reason on 403/406/415/409/413
                    resNoCsrf <- sendJsonRequest Http.methodPost "/api/documents" aliceRead (Just "{}")
                    WaiTest.assertStatus 403 resNoCsrf
                    errNoCsrf <- liftDecode resNoCsrf :: WaiTest.Session ApiError
                    liftEq errNoCsrf.reason (Just ReasonCsrfInvalid)

                    res406 <- WaiTest.srequest WaiTest.SRequest
                        { WaiTest.simpleRequest = Wai.defaultRequest
                            { Wai.requestMethod  = Http.methodGet
                            , Wai.rawPathInfo    = "/api/documents"
                            , Wai.pathInfo       = ["api", "documents"]
                            , Wai.requestHeaders = [(Http.hAccept, "text/plain"), (Http.hCookie, alice.cookie)]
                            }
                        , WaiTest.simpleRequestBody = ""
                        }
                    WaiTest.assertStatus 406 res406
                    err406 <- liftDecode res406 :: WaiTest.Session ApiError
                    liftEq err406.reason (Just ReasonNotAcceptable)

                    res415 <- WaiTest.srequest WaiTest.SRequest
                        { WaiTest.simpleRequest = Wai.defaultRequest
                            { Wai.requestMethod  = Http.methodPost
                            , Wai.rawPathInfo    = "/api/documents"
                            , Wai.pathInfo       = ["api", "documents"]
                            , Wai.requestHeaders =
                                [ (Http.hAccept, "application/json")
                                , (Http.hContentType, "text/plain")
                                , (Http.hCookie, alice.cookie)
                                , (csrfHeaderName, alice.csrf)
                                ]
                            }
                        , WaiTest.simpleRequestBody = "{}"
                        }
                    WaiTest.assertStatus 415 res415
                    err415 <- liftDecode res415 :: WaiTest.Session ApiError
                    liftEq err415.reason (Just ReasonUnsupportedMediaType)

                    resDupUser <- sendJsonRequest Http.methodPost "/api/auth/register" []
                        (Just "{\"username\":\"m77_alice\",\"password\":\"valid-password-123\"}")
                    WaiTest.assertStatus 409 resDupUser
                    errDupUser <- liftDecode resDupUser :: WaiTest.Session ApiError
                    liftEq errDupUser.reason (Just ReasonUsernameAlreadyExists)

                    -- Create documents for Alice & Bob
                    let mkDocBody :: Text -> Text -> LazyBS.ByteString
                        mkDocBody t b = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= t
                            , "body"   Aeson..= b
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= ("work/m77" :: Text)
                            , "tags"   Aeson..= (["m77"] :: [Text])
                            ]
                    resDoc1 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just (mkDocBody "M77 Doc 1" "Body 1"))
                    WaiTest.assertStatus 201 resDoc1
                    doc1 <- liftDecode resDoc1 :: WaiTest.Session Document

                    resDoc2 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just (mkDocBody "M77 Doc 2" "Body 2"))
                    WaiTest.assertStatus 201 resDoc2
                    doc2 <- liftDecode resDoc2 :: WaiTest.Session Document

                    resBobDoc <- sendJsonRequest Http.methodPost "/api/documents" bobWrite (Just (mkDocBody "Bob Secret" "Private"))
                    WaiTest.assertStatus 201 resBobDoc
                    bobDoc <- liftDecode resBobDoc :: WaiTest.Session Document

                    -- Permanent delete active doc -> 409 ReasonDocumentNotTrashed
                    let doc2Path :: ByteString
                        doc2Path = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc2.id)
                    resPermAct <- sendJsonRequest Http.methodDelete (doc2Path <> "/permanent") aliceWrite Nothing
                    WaiTest.assertStatus 409 resPermAct
                    errPermAct <- liftDecode resPermAct :: WaiTest.Session ApiError
                    liftEq errPermAct.reason (Just ReasonDocumentNotTrashed)

                    -- Invalid base_revision (0) on PUT -> 400 with field = "base_revision"
                    resBadBaseRev <- sendJsonRequest Http.methodPut doc2Path aliceWrite
                        (Just "{\"title\":\"ok\",\"body\":\"ok\",\"format\":\"markdown\",\"tags\":[],\"base_revision\":0}")
                    WaiTest.assertStatus 400 resBadBaseRev
                    errBadBaseRev <- liftDecode resBadBaseRev :: WaiTest.Session ApiError
                    liftEq errBadBaseRev.field (Just "base_revision")

                    -- Share passcode + clear_passcode conflict -> 400 with field = "clear_passcode"
                    resShareConflict <- sendJsonRequest Http.methodPut (doc2Path <> "/share") aliceWrite
                        (Just "{\"passcode\":\"secret123\",\"clear_passcode\":true}")
                    WaiTest.assertStatus 400 resShareConflict
                    errShareConflict <- liftDecode resShareConflict :: WaiTest.Session ApiError
                    liftEq errShareConflict.field (Just "clear_passcode")

                    -- Soft-delete doc2 then attempt PUT -> 409 ReasonDocumentInTrash
                    resTrash2 <- sendJsonRequest Http.methodDelete doc2Path aliceWrite Nothing
                    WaiTest.assertStatus 200 resTrash2
                    resEditTrash <- sendJsonRequest Http.methodPut doc2Path aliceWrite
                        (Just "{\"title\":\"edit\",\"body\":\"x\",\"format\":\"markdown\",\"tags\":[]}")
                    WaiTest.assertStatus 409 resEditTrash
                    errEditTrash <- liftDecode resEditTrash :: WaiTest.Session ApiError
                    liftEq errEditTrash.reason (Just ReasonDocumentInTrash)
                    -- Restore doc2 for batch-fetch tests
                    resRest2 <- sendJsonRequest Http.methodPost (doc2Path <> "/restore") aliceWrite Nothing
                    WaiTest.assertStatus 200 resRest2

                    -- RF-API-04: GET /api/workspace/bootstrap (full, partial, invalid, ETag -> 304 -> cache-bust)
                    resBootFull <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap" aliceRead Nothing
                    WaiTest.assertStatus 200 resBootFull
                    bootFull <- liftDecode resBootFull :: WaiTest.Session WorkspaceBootstrapResponse
                    liftEq (isJust bootFull.documents) True
                    liftEq (isJust bootFull.tags) True
                    liftEq (isJust bootFull.folders) True
                    liftEq (isJust bootFull.templates) True
                    liftEq (isJust bootFull.preferences) True
                    liftEq (isJust bootFull.cursors) True
                    liftEq (isJust bootFull.storageUsage) True
                    bootEtag <- case lookup "ETag" (WaiTest.simpleHeaders resBootFull) of
                        Nothing -> liftIO (expectationFailure "Missing ETag on /api/workspace/bootstrap") >> pure ""
                        Just et -> pure et
                    liftEq (BS.isPrefixOf "W/\"" bootEtag) True

                    -- Revalidate with If-None-Match -> 304 Not Modified + ETag + Cache-Control: no-store + X-TamaTsuzura-User-Id
                    resBoot304 <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap"
                        (("If-None-Match", bootEtag) : aliceRead) Nothing
                    WaiTest.assertStatus 304 resBoot304
                    liftEq (WaiTest.simpleBody resBoot304) ""
                    liftEq (lookup "ETag" (WaiTest.simpleHeaders resBoot304)) (Just bootEtag)
                    liftEq (lookup "Cache-Control" (WaiTest.simpleHeaders resBoot304)) (Just "no-store")
                    liftEq (isJust (lookup "X-TamaTsuzura-User-Id" (WaiTest.simpleHeaders resBoot304))) True

                    -- Partial include returns ONLY requested sections
                    resBootPart <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap?include=documents,tags,folders" aliceRead Nothing
                    WaiTest.assertStatus 200 resBootPart
                    bootPart <- liftDecode resBootPart :: WaiTest.Session WorkspaceBootstrapResponse
                    liftEq (isJust bootPart.documents) True
                    liftEq (isJust bootPart.tags) True
                    liftEq (isJust bootPart.folders) True
                    liftEq (isJust bootPart.templates) False
                    liftEq (isJust bootPart.preferences) False
                    liftEq (isJust bootPart.cursors) False
                    liftEq (isJust bootPart.storageUsage) False

                    -- Invalid include -> 400 with field = "include"
                    resBootBad <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap?include=documents,bogus" aliceRead Nothing
                    WaiTest.assertStatus 400 resBootBad
                    errBootBad <- liftDecode resBootBad :: WaiTest.Session ApiError
                    liftEq errBootBad.field (Just "include")

                    -- Verify ETag + 304 on all other 6 ETag GET endpoints
                    let doc1Path :: ByteString
                        doc1Path = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)
                    mapM_
                        (\ ep -> do
                            r200 <- sendJsonRequest Http.methodGet ep aliceRead Nothing
                            WaiTest.assertStatus 200 r200
                            et <- case lookup "ETag" (WaiTest.simpleHeaders r200) of
                                Nothing -> liftIO (expectationFailure ("Missing ETag on " <> BS8.unpack ep)) >> pure ""
                                Just v  -> pure v
                            r304 <- sendJsonRequest Http.methodGet ep (("If-None-Match", et) : aliceRead) Nothing
                            WaiTest.assertStatus 304 r304
                            liftEq (WaiTest.simpleBody r304) ""
                            liftEq (lookup "Cache-Control" (WaiTest.simpleHeaders r304)) (Just "no-store")
                            liftEq (isJust (lookup "X-TamaTsuzura-User-Id" (WaiTest.simpleHeaders r304))) True
                        )
                        [ "/api/documents"
                        , doc1Path
                        , "/api/tags"
                        , "/api/folders"
                        , "/api/templates"
                        , "/api/me/preferences"
                        ]

                    -- Mutating doc1 invalidates old bootstrap ETag -> returns 200 with a fresh ETag
                    resMut1 <- sendJsonRequest Http.methodPut doc1Path aliceWrite (Just (mkDocBody "M77 Doc 1 Updated" "Body 1b"))
                    WaiTest.assertStatus 200 resMut1
                    resBootAfterMut <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap"
                        (("If-None-Match", bootEtag) : aliceRead) Nothing
                    WaiTest.assertStatus 200 resBootAfterMut
                    let newBootEtag :: Maybe ByteString
                        newBootEtag = lookup "ETag" (WaiTest.simpleHeaders resBootAfterMut)
                    liftEq (newBootEtag /= Just bootEtag) True

                    -- RF-API-04: POST /api/documents/batch-fetch (order, dedup, missing + foreign isolation)
                    let fetchPayload1 :: LazyBS.ByteString
                        fetchPayload1 = Aeson.encode $ Aeson.object
                            [ "document_ids" Aeson..=
                                [ toText doc2.id
                                , toText bobDoc.id
                                , "does-not-exist-99"
                                , toText doc1.id
                                , toText doc2.id
                                ]
                            ]
                    resBatch1 <- sendJsonRequest Http.methodPost "/api/documents/batch-fetch" aliceWrite (Just fetchPayload1)
                    WaiTest.assertStatus 200 resBatch1
                    batch1 <- liftDecode resBatch1 :: WaiTest.Session BatchFetchDocumentsResponse
                    liftEq (map (.id) batch1.documents) [doc2.id, doc1.id]
                    liftEq (map toText batch1.missingIds) [toText bobDoc.id, "does-not-exist-99"]
                    liftEq batch1.truncatedIds []

                    -- RF-API-04: batch-fetch 8 MiB cumulative body cap splits large docs into truncated_ids
                    let bigBody :: Text
                        bigBody = Txt.replicate (3500 * 1024) "a"
                    resBig1 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just (mkDocBody "Big 1" bigBody))
                    WaiTest.assertStatus 201 resBig1
                    big1 <- liftDecode resBig1 :: WaiTest.Session Document
                    resBig2 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just (mkDocBody "Big 2" bigBody))
                    WaiTest.assertStatus 201 resBig2
                    big2 <- liftDecode resBig2 :: WaiTest.Session Document
                    resBig3 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just (mkDocBody "Big 3" bigBody))
                    WaiTest.assertStatus 201 resBig3
                    big3 <- liftDecode resBig3 :: WaiTest.Session Document

                    let bigFetchReq :: LazyBS.ByteString
                        bigFetchReq = Aeson.encode $ Aeson.object
                            [ "document_ids" Aeson..= [toText big1.id, toText big2.id, toText big3.id]
                            ]
                    resBigBatch <- sendJsonRequest Http.methodPost "/api/documents/batch-fetch" aliceWrite (Just bigFetchReq)
                    WaiTest.assertStatus 200 resBigBatch
                    bigBatch <- liftDecode resBigBatch :: WaiTest.Session BatchFetchDocumentsResponse
                    liftEq (map (.id) bigBatch.documents) [big1.id, big2.id]
                    liftEq bigBatch.missingIds []
                    liftEq bigBatch.truncatedIds [big3.id]

                    -- Follow-up fetch of truncated_ids retrieves big3 cleanly
                    let followUpReq :: LazyBS.ByteString
                        followUpReq = Aeson.encode $ Aeson.object
                            [ "document_ids" Aeson..= map toText bigBatch.truncatedIds
                            ]
                    resFollow <- sendJsonRequest Http.methodPost "/api/documents/batch-fetch" aliceWrite (Just followUpReq)
                    WaiTest.assertStatus 200 resFollow
                    followBatch <- liftDecode resFollow :: WaiTest.Session BatchFetchDocumentsResponse
                    liftEq (map (.id) followBatch.documents) [big3.id]
                    liftEq followBatch.truncatedIds []
                )
                app

m80RfApi05Spec :: Spec
m80RfApi05Spec = describe "M80 Phase 1 (RF-API-05): /api/me/* canonical routes, tag/share/template symmetry, repeated ?tag, UVerb 201/200, and 13 legacy aliases" $ do
    it "serves all canonical /api/me/* routes, PUT share, POST /api/tags/delete, GET /api/templates/{id}, repeated ?tag with commas, deduplicated tag/folder JSON, and 201/200 Idempotency-Key" $
        withTempDbPath "m80-canonical.sqlite3" $ \ dbPath -> do
            let app :: Wai.Application
                app = mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
                    { appAuth = defaultAuthSessionConfig { passwordHashParams = fastTestPasswordHashParams }
                    }
            alice <- WaiTest.runSession (registerTestUser "m80_canon_alice") app
            bob   <- WaiTest.runSession (registerTestUser "m80_canon_bob") app

            WaiTest.runSession
                ( do
                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]
                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
                        bobRead :: Http.RequestHeaders
                        bobRead = [(Http.hCookie, bob.cookie)]

                    -- 1. GET /api/me, PUT /api/me/profile, GET /api/me/storage-usage
                    resMe <- sendJsonRequest Http.methodGet "/api/me" aliceRead Nothing
                    WaiTest.assertStatus 200 resMe
                    meAuth <- liftDecode resMe :: WaiTest.Session AuthSessionResponse
                    liftEq (toText meAuth.user.username) "m80_canon_alice"
                    liftEq (lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resMe))
                        (Just (TxtEnc.encodeUtf8 (toText meAuth.user.id)))

                    resProf <- sendJsonRequest Http.methodPut "/api/me/profile" aliceWrite
                        (Just (Aeson.encode (Aeson.object ["display_name" Aeson..= ("アリス M80" :: Text)])))
                    WaiTest.assertStatus 200 resProf
                    prof <- liftDecode resProf :: WaiTest.Session UserProfile
                    liftEq (fmap toText prof.displayName) (Just "アリス M80")

                    resUsage <- sendJsonRequest Http.methodGet "/api/me/storage-usage" aliceRead Nothing
                    WaiTest.assertStatus 200 resUsage
                    usage0 <- liftDecode resUsage :: WaiTest.Session StorageUsageResponse
                    liftEq (nonNegativeIntValue usage0.activeDocuments) 0

                    -- 2. POST /api/documents with Idempotency-Key -> 201 Created, replay -> 200 OK
                    let docPayload1 :: LazyBS.ByteString
                        docPayload1 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("M80 Doc A" :: Text)
                            , "body"   Aeson..= ("body A" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= ("work/m80" :: Text)
                            , "tags"   Aeson..= (["alpha,beta", "gamma", "a/b,c"] :: [Text])
                            ]
                    resDoc1 <- sendJsonRequest Http.methodPost "/api/documents"
                        (("Idempotency-Key", "m80-idem-1") : aliceWrite)
                        (Just docPayload1)
                    WaiTest.assertStatus 201 resDoc1
                    liftEq (lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDoc1))
                        (Just (TxtEnc.encodeUtf8 (toText meAuth.user.id)))
                    doc1 <- liftDecode resDoc1 :: WaiTest.Session Document

                    resDoc1Replay <- sendJsonRequest Http.methodPost "/api/documents"
                        (("Idempotency-Key", "m80-idem-1") : aliceWrite)
                        (Just docPayload1)
                    WaiTest.assertStatus 200 resDoc1Replay
                    liftEq (lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDoc1Replay))
                        (Just (TxtEnc.encodeUtf8 (toText meAuth.user.id)))
                    doc1Replay <- liftDecode resDoc1Replay :: WaiTest.Session Document
                    liftEq doc1Replay doc1

                    let docPayload2 :: LazyBS.ByteString
                        docPayload2 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("M80 Doc B" :: Text)
                            , "body"   Aeson..= ("body B" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "tags"   Aeson..= (["gamma"] :: [Text])
                            ]
                    resDoc2 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just docPayload2)
                    WaiTest.assertStatus 201 resDoc2
                    doc2 <- liftDecode resDoc2 :: WaiTest.Session Document

                    -- 3. Repeated ?tag=... preserves commas without splitting + tag_mode=and/or + >50 field="tag"
                    resAnd <- sendJsonRequest Http.methodGet "/api/documents?tag=alpha%2Cbeta&tag=gamma&tag_mode=and" aliceRead Nothing
                    WaiTest.assertStatus 200 resAnd
                    listAnd <- liftDecode resAnd :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) listAnd.documents) [doc1.id]

                    resOr <- sendJsonRequest Http.methodGet "/api/documents?tag=alpha%2Cbeta&tag=gamma&tag_mode=or" aliceRead Nothing
                    WaiTest.assertStatus 200 resOr
                    listOr <- liftDecode resOr :: WaiTest.Session DocumentListResponse
                    liftEq (Set.fromList (map (.id) listOr.documents)) (Set.fromList [doc1.id, doc2.id])

                    let tooManyTagsQs :: ByteString
                        tooManyTagsQs = "/api/documents?" <> BS.intercalate "&" [ "tag=t" <> BS8.pack (show i) | i <- [1 .. 51 :: Int] ]
                    resTooManyTags <- sendJsonRequest Http.methodGet tooManyTagsQs aliceRead Nothing
                    WaiTest.assertStatus 400 resTooManyTags
                    errTooManyTags <- liftDecode resTooManyTags :: WaiTest.Session ApiError
                    liftEq errTooManyTags.field (Just "tag")

                    -- 4. GET /api/tags & GET /api/folders emit ONLY deduplicated keys (NO "tags" / "folders" arrays)
                    resTagsRaw <- sendJsonRequest Http.methodGet "/api/tags" aliceRead Nothing
                    WaiTest.assertStatus 200 resTagsRaw
                    tagsVal <- liftDecode resTagsRaw :: WaiTest.Session Aeson.Value
                    case tagsVal of
                        Aeson.Object km ->
                            liftEq (Set.fromList (map Key.toText (KeyMap.keys km))) (Set.singleton "tag_counts")
                        other ->
                            liftIO (expectationFailure ("Expected JSON object from /api/tags, got: " <> show other))

                    resFoldersRaw <- sendJsonRequest Http.methodGet "/api/folders" aliceRead Nothing
                    WaiTest.assertStatus 200 resFoldersRaw
                    foldersVal <- liftDecode resFoldersRaw :: WaiTest.Session Aeson.Value
                    case foldersVal of
                        Aeson.Object km ->
                            liftEq (Set.fromList (map Key.toText (KeyMap.keys km))) (Set.fromList ["folder_counts", "root_count", "total_count"])
                        other ->
                            liftIO (expectationFailure ("Expected JSON object from /api/folders, got: " <> show other))

                    -- 5. POST /api/tags/delete removes slash+comma tag "a/b,c" cleanly
                    resDelTag <- sendJsonRequest Http.methodPost "/api/tags/delete" aliceWrite
                        (Just (Aeson.encode (Aeson.object ["tag" Aeson..= ("a/b,c" :: Text)])))
                    WaiTest.assertStatus 200 resDelTag
                    delTagRes <- liftDecode resDelTag :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue delTagRes.affectedCount) 1

                    resDelTagBad <- sendJsonRequest Http.methodPost "/api/tags/delete" aliceWrite
                        (Just "{\"tag\":\"\"}")
                    WaiTest.assertStatus 400 resDelTagBad
                    errDelTagBad <- liftDecode resDelTagBad :: WaiTest.Session ApiError
                    liftEq errDelTagBad.field (Just "tag")

                    -- 6. PUT /api/documents/{id}/share creates/updates share link
                    let sharePath :: ByteString
                        sharePath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id) <> "/share"
                    resPutShare <- sendJsonRequest Http.methodPut sharePath aliceWrite (Just "{}")
                    WaiTest.assertStatus 200 resPutShare
                    shareRes <- liftDecode resPutShare :: WaiTest.Session DocumentShareStatusResponse
                    liftEq shareRes.shared True

                    -- 7. GET /api/templates/{id} returns template with ETag/304 and isolates other users
                    resTplCreate <- sendJsonRequest Http.methodPost "/api/templates" aliceWrite
                        (Just "{\"name\":\"M80 Tpl\",\"body_template\":\"hello\"}")
                    WaiTest.assertStatus 201 resTplCreate
                    tpl <- liftDecode resTplCreate :: WaiTest.Session DocumentTemplate
                    let tplPath :: ByteString
                        tplPath = "/api/templates/" <> TxtEnc.encodeUtf8 (toText tpl.tplId)
                    resTplGet <- sendJsonRequest Http.methodGet tplPath aliceRead Nothing
                    WaiTest.assertStatus 200 resTplGet
                    tplFetched <- liftDecode resTplGet :: WaiTest.Session DocumentTemplate
                    liftEq tplFetched tpl
                    resTplBob <- sendJsonRequest Http.methodGet tplPath bobRead Nothing
                    WaiTest.assertStatus 404 resTplBob

                    -- 8. PUT /api/me/trash-retention returns dedicated TrashRetentionResponse with exact purged_count
                    let doc2Path :: ByteString
                        doc2Path = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc2.id)
                    resTrash2 <- sendJsonRequest Http.methodDelete doc2Path aliceWrite Nothing
                    WaiTest.assertStatus 200 resTrash2
                    dbPathStr <- liftIO (OS.decodeFS dbPath)
                    liftIO $ SQLite.withConnection dbPathStr $ \ conn ->
                        SQLite.execute conn "UPDATE documents SET deleted_at = 1577836800000000 WHERE id = ?" (SQLite.Only (toText doc2.id))
                    resRet <- sendJsonRequest Http.methodPut "/api/me/trash-retention" aliceWrite
                        (Just "{\"trash_retention_days\":7}")
                    WaiTest.assertStatus 200 resRet
                    retRes <- liftDecode resRet :: WaiTest.Session TrashRetentionResponse
                    liftEq (fmap trashRetentionDaysValue retRes.trashRetentionDays) (Just 7)
                    liftEq (nonNegativeIntValue retRes.purgedCount) 1

                    -- 9. GET/PUT /api/me/preferences (including >16 KiB body limit & ETag/304) and GET/PUT /api/me/cursors
                    resPrefGet <- sendJsonRequest Http.methodGet "/api/me/preferences" aliceRead Nothing
                    WaiTest.assertStatus 200 resPrefGet
                    prefEtag <- case lookup "ETag" (WaiTest.simpleHeaders resPrefGet) of
                        Nothing -> liftIO (expectationFailure "Missing ETag on GET /api/me/preferences") >> pure ""
                        Just et -> pure et
                    resPref304 <- sendJsonRequest Http.methodGet "/api/me/preferences" (("If-None-Match", prefEtag) : aliceRead) Nothing
                    WaiTest.assertStatus 304 resPref304

                    let largePrefJson :: LazyBS.ByteString
                        largePrefJson = Aeson.encode $ Aeson.object
                            [ "base_version" Aeson..= (0 :: Int)
                            , "preferences"  Aeson..= Aeson.object
                                [ "extension_params" Aeson..= Aeson.object
                                    [ "ext/cmd" Aeson..= Aeson.object
                                        [ Key.fromText ("k" <> Txt.pack (show i)) Aeson..= Txt.replicate 800 "x"
                                        | i <- [1 .. 25 :: Int]
                                        ]
                                    ]
                                ]
                            ]
                    resPrefPut <- sendJsonRequest Http.methodPut "/api/me/preferences" aliceWrite (Just largePrefJson)
                    WaiTest.assertStatus 200 resPrefPut
                    prefUpdated <- liftDecode resPrefPut :: WaiTest.Session UserPreferencesResponse
                    liftEq (nonNegativeIntValue prefUpdated.version) 1

                    now <- liftIO getCurrentTime
                    let cursorPayload :: LazyBS.ByteString
                        cursorPayload = Aeson.encode $ Aeson.object
                            [ "cursors" Aeson..=
                                [ Aeson.object
                                    [ "document_id"   Aeson..= toText doc1.id
                                    , "cursor_offset" Aeson..= (15 :: Int)
                                    , "scroll_top"    Aeson..= (100 :: Int)
                                    , "updated_at"    Aeson..= now
                                    ]
                                ]
                            ]
                    resCurPut <- sendJsonRequest Http.methodPut "/api/me/cursors" aliceWrite (Just cursorPayload)
                    WaiTest.assertStatus 200 resCurPut
                    curPutRes <- liftDecode resCurPut :: WaiTest.Session BatchUpsertCursorsResponse
                    liftEq (nonNegativeIntValue curPutRes.appliedCount) 1
                    resCurGet <- sendJsonRequest Http.methodGet "/api/me/cursors" aliceRead Nothing
                    WaiTest.assertStatus 200 resCurGet
                    curGetRes <- liftDecode resCurGet :: WaiTest.Session CursorPositionsResponse
                    liftEq (length curGetRes.cursors) 1

                    -- 10. PUT /api/me/password rotates session, then POST /api/me/delete deletes account (204, clears cookie, omits user-id header)
                    resPw <- sendJsonRequest Http.methodPut "/api/me/password" aliceWrite
                        (Just "{\"current_password\":\"valid-test-password\",\"new_password\":\"rotated-m80-password\"}")
                    WaiTest.assertStatus 200 resPw
                    pwAuth <- liftDecode resPw :: WaiTest.Session AuthSessionResponse
                    newCookie <- case lookup Http.hSetCookie (WaiTest.simpleHeaders resPw) of
                        Just sc -> case BS8.split ';' sc of
                            p : _ -> pure p
                            []    -> liftIO (fail "Malformed Set-Cookie on /api/me/password")
                        Nothing -> liftIO (fail "Missing Set-Cookie on /api/me/password")
                    let rotatedWrite :: Http.RequestHeaders
                        rotatedWrite = [(Http.hCookie, newCookie), (csrfHeaderName, TxtEnc.encodeUtf8 (toText pwAuth.csrfToken))]

                    resDelMe <- sendJsonRequest Http.methodPost "/api/me/delete" rotatedWrite
                        (Just "{\"current_password\":\"rotated-m80-password\"}")
                    WaiTest.assertStatus 204 resDelMe
                    liftEq (lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resDelMe)) Nothing
                    resAfterDel <- sendJsonRequest Http.methodGet "/api/me" [(Http.hCookie, newCookie)] Nothing
                    WaiTest.assertStatus 401 resAfterDel
                )
                app

    it "serves all 13 transitional legacy alias routes and legacy ?tags=a,b query end-to-end with auth, CSRF, and body limits" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    -- 1. GET /api/auth/me (auth required — verify before register populates WaiTest cookie jar)
                    WaiTest.assertStatus 401 =<< sendJsonRequest Http.methodGet "/api/auth/me" [] Nothing

                    alice <- registerTestUser "m80_legacy_alice"
                    let readHdrs :: Http.RequestHeaders
                        readHdrs = [(Http.hCookie, alice.cookie)]
                        writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]

                    resLegMe <- sendJsonRequest Http.methodGet "/api/auth/me" readHdrs Nothing
                    WaiTest.assertStatus 200 resLegMe
                    legMe <- liftDecode resLegMe :: WaiTest.Session AuthSessionResponse
                    liftEq (toText legMe.user.username) "m80_legacy_alice"

                    -- 2. PUT /api/auth/profile (CSRF required)
                    WaiTest.assertStatus 403 =<< sendJsonRequest Http.methodPut "/api/auth/profile" readHdrs
                        (Just "{\"display_name\":\"Legacy\"}")
                    resLegProf <- sendJsonRequest Http.methodPut "/api/auth/profile" writeHdrs
                        (Just "{\"display_name\":\"Legacy Name\"}")
                    WaiTest.assertStatus 200 resLegProf
                    legProf <- liftDecode resLegProf :: WaiTest.Session UserProfile
                    liftEq (fmap toText legProf.displayName) (Just "Legacy Name")

                    -- 3. GET /api/auth/storage-usage
                    resLegUsage <- sendJsonRequest Http.methodGet "/api/auth/storage-usage" readHdrs Nothing
                    WaiTest.assertStatus 200 resLegUsage
                    _ <- liftDecode resLegUsage :: WaiTest.Session StorageUsageResponse

                    -- 4. PUT /api/auth/trash-retention (returns legacy StorageUsageResponse!)
                    resLegRet <- sendJsonRequest Http.methodPut "/api/auth/trash-retention" writeHdrs
                        (Just "{\"trash_retention_days\":14}")
                    WaiTest.assertStatus 200 resLegRet
                    legRetUsage <- liftDecode resLegRet :: WaiTest.Session StorageUsageResponse
                    liftEq (fmap trashRetentionDaysValue legRetUsage.trashRetentionDays) (Just 14)

                    -- 5-6. GET/PUT /api/auth/preferences (with ETag/304 & >16 KiB BodyLimitPreferences)
                    resLegPrefGet <- sendJsonRequest Http.methodGet "/api/auth/preferences" readHdrs Nothing
                    WaiTest.assertStatus 200 resLegPrefGet
                    legPrefEtag <- case lookup "ETag" (WaiTest.simpleHeaders resLegPrefGet) of
                        Nothing -> liftIO (expectationFailure "Missing ETag on GET /api/auth/preferences") >> pure ""
                        Just et -> pure et
                    WaiTest.assertStatus 304 =<< sendJsonRequest Http.methodGet "/api/auth/preferences"
                        (("If-None-Match", legPrefEtag) : readHdrs) Nothing
                    let bigPref :: LazyBS.ByteString
                        bigPref = Aeson.encode $ Aeson.object
                            [ "base_version" Aeson..= (0 :: Int)
                            , "preferences"  Aeson..= Aeson.object
                                [ "extension_params" Aeson..= Aeson.object
                                    [ "ext/legacy" Aeson..= Aeson.object
                                        [ Key.fromText ("p" <> Txt.pack (show i)) Aeson..= Txt.replicate 800 "y"
                                        | i <- [1 .. 25 :: Int]
                                        ]
                                    ]
                                ]
                            ]
                    resLegPrefPut <- sendJsonRequest Http.methodPut "/api/auth/preferences" writeHdrs (Just bigPref)
                    WaiTest.assertStatus 200 resLegPrefPut

                    -- Create doc for share, tags, cursors, and legacy ?tags=a,b tests
                    resDoc <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs
                        (Just "{\"title\":\"LegDoc\",\"body\":\"hi\",\"tags\":[\"tagA\",\"tagB\",\"slash/tag\"]}")
                    WaiTest.assertStatus 201 resDoc
                    doc <- liftDecode resDoc :: WaiTest.Session Document
                    let docIdBytes :: ByteString
                        docIdBytes = TxtEnc.encodeUtf8 (toText doc.id)

                    -- Legacy comma-separated ?tags=tagA,tagB query compatibility
                    resLegTagsQ <- sendJsonRequest Http.methodGet "/api/documents?tags=tagA,tagB" readHdrs Nothing
                    WaiTest.assertStatus 200 resLegTagsQ
                    legTagsDocs <- liftDecode resLegTagsQ :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) legTagsDocs.documents) [doc.id]

                    -- 7-8. GET/PUT /api/auth/preferences/cursors (including BodyLimitCursor)
                    now <- liftIO getCurrentTime
                    resLegCurPut <- sendJsonRequest Http.methodPut "/api/auth/preferences/cursors" writeHdrs
                        ( Just $ Aeson.encode $ Aeson.object
                            [ "cursors" Aeson..=
                                [ Aeson.object
                                    [ "document_id"   Aeson..= toText doc.id
                                    , "cursor_offset" Aeson..= (5 :: Int)
                                    , "scroll_top"    Aeson..= (10 :: Int)
                                    , "updated_at"    Aeson..= now
                                    ]
                                ]
                            ]
                        )
                    WaiTest.assertStatus 200 resLegCurPut
                    resLegCurGet <- sendJsonRequest Http.methodGet "/api/auth/preferences/cursors" readHdrs Nothing
                    WaiTest.assertStatus 200 resLegCurGet
                    legCursors <- liftDecode resLegCurGet :: WaiTest.Session CursorPositionsResponse
                    liftEq (length legCursors.cursors) 1

                    -- 9. POST /api/documents/{id}/share
                    WaiTest.assertStatus 403 =<< sendJsonRequest Http.methodPost ("/api/documents/" <> docIdBytes <> "/share") readHdrs (Just "{}")
                    resLegShare <- sendJsonRequest Http.methodPost ("/api/documents/" <> docIdBytes <> "/share") writeHdrs (Just "{}")
                    WaiTest.assertStatus 200 resLegShare
                    legShare <- liftDecode resLegShare :: WaiTest.Session DocumentShareStatusResponse
                    liftEq legShare.shared True

                    -- 10. DELETE /api/tags?tag=...
                    resLegTagQ <- sendJsonRequest Http.methodDelete "/api/tags?tag=slash%2Ftag" writeHdrs Nothing
                    WaiTest.assertStatus 200 resLegTagQ
                    legTagQRes <- liftDecode resLegTagQ :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue legTagQRes.affectedCount) 1

                    -- 11. DELETE /api/tags/{tag}
                    resLegTagP <- sendJsonRequest Http.methodDelete "/api/tags/tagA" writeHdrs Nothing
                    WaiTest.assertStatus 200 resLegTagP
                    legTagPRes <- liftDecode resLegTagP :: WaiTest.Session TagMutationResponse
                    liftEq (nonNegativeIntValue legTagPRes.affectedCount) 1

                    -- 12. PUT /api/auth/password
                    resLegPw <- sendJsonRequest Http.methodPut "/api/auth/password" writeHdrs
                        (Just "{\"current_password\":\"valid-test-password\",\"new_password\":\"legacy-rotated-pass\"}")
                    WaiTest.assertStatus 200 resLegPw
                    legPwAuth <- liftDecode resLegPw :: WaiTest.Session AuthSessionResponse
                    legNewCookie <- case lookup Http.hSetCookie (WaiTest.simpleHeaders resLegPw) of
                        Just sc -> case BS8.split ';' sc of
                            p : _ -> pure p
                            []    -> liftIO (fail "Malformed Set-Cookie on /api/auth/password")
                        Nothing -> liftIO (fail "Missing Set-Cookie on /api/auth/password")
                    let legRotatedWrite :: Http.RequestHeaders
                        legRotatedWrite = [(Http.hCookie, legNewCookie), (csrfHeaderName, TxtEnc.encodeUtf8 (toText legPwAuth.csrfToken))]

                    -- 13. DELETE /api/auth/account (CSRF required, omits X-TamaTsuzura-User-Id on 204)
                    WaiTest.assertStatus 403 =<< sendJsonRequest Http.methodDelete "/api/auth/account" [(Http.hCookie, legNewCookie)]
                        (Just "{\"current_password\":\"legacy-rotated-pass\"}")
                    resLegDel <- sendJsonRequest Http.methodDelete "/api/auth/account" legRotatedWrite
                        (Just "{\"current_password\":\"legacy-rotated-pass\"}")
                    WaiTest.assertStatus 204 resLegDel
                    liftEq (lookup authUserIdResponseHeaderName (WaiTest.simpleHeaders resLegDel)) Nothing
                    WaiTest.assertStatus 401 =<< sendJsonRequest Http.methodGet "/api/auth/me" [(Http.hCookie, legNewCookie)] Nothing
                )
                app

m80RfApi06Spec :: Spec
m80RfApi06Spec = describe "M80 Phase 2 (RF-API-06): HTTP cursor pagination and BacklinksResponse JSON contract" $ do
    it "paginates GET /api/documents via next_cursor with mid-pagination stability, supports bootstrap handoff, and rejects bad/conflicting cursors with 400 field=cursor" $
        withTestApp $ \ app ->
            WaiTest.runSession
                ( do
                    sess <- registerTestUser "m80_cursor_api"
                    let readHdrs :: Http.RequestHeaders
                        readHdrs = [(Http.hCookie, sess.cookie)]
                        writeHdrs :: Http.RequestHeaders
                        writeHdrs = [(Http.hCookie, sess.cookie), (csrfHeaderName, sess.csrf)]

                        createDoc :: Text -> Text -> Bool -> WaiTest.Session Document
                        createDoc rawTitle rawBody pinned = do
                            let payload :: LazyBS.ByteString
                                payload = Aeson.encode $ Aeson.object
                                    [ "title"     Aeson..= rawTitle
                                    , "body"      Aeson..= rawBody
                                    , "is_pinned" Aeson..= pinned
                                    ]
                            res <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs (Just payload)
                            WaiTest.assertStatus 201 res
                            liftDecode res

                    dB <- createDoc "B-doc" "v1" False
                    dC <- createDoc "C-doc" "See [[B-doc]]" False
                    dD <- createDoc "D-doc" "body d" False
                    dE <- createDoc "E-doc" "body e" False
                    dPin <- createDoc "Z-pinned" "pinned body" True

                    -- Add a 2nd revision to dB so GET /revisions?limit=1 emits a valid revision cursor
                    let dBPath :: ByteString
                        dBPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText dB.id)
                    resUpdB <- sendJsonRequest Http.methodPut dBPath writeHdrs
                        (Just "{\"title\":\"B-doc\",\"body\":\"v2\",\"format\":\"markdown\",\"tags\":[]}")
                    WaiTest.assertStatus 200 resUpdB

                    -- Verify GET /api/documents/{id}/backlinks emits returned_count & truncated (never total)
                    resBl <- sendJsonRequest Http.methodGet (dBPath <> "/backlinks") readHdrs Nothing
                    WaiTest.assertStatus 200 resBl
                    blVal <- liftDecode resBl :: WaiTest.Session Aeson.Value
                    case blVal of
                        Aeson.Object km ->
                            liftEq (Set.fromList (map Key.toText (KeyMap.keys km)))
                                (Set.fromList ["backlinks", "returned_count", "truncated"])
                        other ->
                            liftIO (expectationFailure ("Expected BacklinksResponse JSON object, got: " <> show other))
                    bl <- liftDecode resBl :: WaiTest.Session BacklinksResponse
                    liftEq (nonNegativeIntValue bl.returnedCount) 1
                    liftEq bl.truncated False
                    liftEq (map (.id) bl.backlinks) [dC.id]

                    -- 1. Full walk over GET /api/documents?sort=title_asc&limit=2 matches single full fetch
                    resFull <- sendJsonRequest Http.methodGet "/api/documents?sort=title_asc&limit=50" readHdrs Nothing
                    WaiTest.assertStatus 200 resFull
                    fullList <- liftDecode resFull :: WaiTest.Session DocumentListResponse
                    liftEq fullList.nextCursor Nothing
                    liftEq (map (.id) fullList.documents) [dPin.id, dB.id, dC.id, dD.id, dE.id]

                    let walkHttpPages :: ByteString -> Maybe ListCursor -> [[DocumentId]] -> Int -> WaiTest.Session [DocumentId]
                        walkHttpPages basePath mCur accRev expectedTotal = do
                            let url :: ByteString
                                url = case mCur of
                                    Nothing  -> basePath
                                    Just cur -> basePath <> "&cursor=" <> TxtEnc.encodeUtf8 (listCursorValue cur)
                            res <- sendJsonRequest Http.methodGet url readHdrs Nothing
                            WaiTest.assertStatus 200 res
                            page <- liftDecode res :: WaiTest.Session DocumentListResponse
                            liftEq (nonNegativeIntValue page.total) expectedTotal
                            let nextAcc :: [[DocumentId]]
                                nextAcc = map (.id) page.documents : accRev
                            case page.nextCursor of
                                Nothing      -> pure (concat (reverse nextAcc))
                                Just nextCur -> walkHttpPages basePath (Just nextCur) nextAcc expectedTotal

                    walkedTitle <- walkHttpPages "/api/documents?sort=title_asc&limit=2" Nothing [] 5
                    liftEq walkedTitle [dPin.id, dB.id, dC.id, dD.id, dE.id]

                    -- 2. Workspace bootstrap emits next_cursor and hands off cleanly to GET /api/documents?cursor=...
                    resBoot <- sendJsonRequest Http.methodGet "/api/workspace/bootstrap?include=documents&limit=2" readHdrs Nothing
                    WaiTest.assertStatus 200 resBoot
                    boot <- liftDecode resBoot :: WaiTest.Session WorkspaceBootstrapResponse
                    (bootIds, bootCur) <- case boot.documents of
                        Just dl -> case dl.nextCursor of
                            Just c  -> pure (map (.id) dl.documents, c)
                            Nothing -> liftIO (expectationFailure "Expected next_cursor in bootstrap documents") >> liftIO (fail "unreachable")
                        Nothing -> liftIO (expectationFailure "Expected documents section in bootstrap") >> liftIO (fail "unreachable")
                    liftEq (length bootIds) 2
                    bootRestIds <- walkHttpPages "/api/documents?limit=2" (Just bootCur) [] 5
                    liftEq (length (bootIds <> bootRestIds)) 5
                    liftEq (Set.size (Set.fromList (bootIds <> bootRestIds))) 5

                    -- 3. Obtain a valid revision cursor and a valid updated_desc doc cursor for negative tests
                    resRevPage <- sendJsonRequest Http.methodGet (dBPath <> "/revisions?limit=1") readHdrs Nothing
                    WaiTest.assertStatus 200 resRevPage
                    revPage <- liftDecode resRevPage :: WaiTest.Session RevisionListResponse
                    revCur <- case revPage.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Expected revision next_cursor") >> liftIO (fail "unreachable")

                    let bootCurBytes :: ByteString
                        bootCurBytes = TxtEnc.encodeUtf8 (listCursorValue bootCur)

                        badUrls :: [ByteString]
                        badUrls =
                            [ "/api/documents?cursor="
                            , "/api/documents?cursor=a"
                            , "/api/documents?cursor=bm90LWpzb24"
                            , "/api/documents?cursor=WzFd"
                            , "/api/documents?cursor=" <> TxtEnc.encodeUtf8 (listCursorValue revCur)
                            , "/api/documents?sort=updated_asc&cursor=" <> bootCurBytes
                            , "/api/documents?cursor=" <> bootCurBytes <> "&offset=0"
                            ]
                    forM_ badUrls $ \ badUrl -> do
                        resBad <- sendJsonRequest Http.methodGet badUrl readHdrs Nothing
                        WaiTest.assertStatus 400 resBad
                        badErr <- liftDecode resBad :: WaiTest.Session ApiError
                        liftEq badErr.code ErrValidation
                        liftEq badErr.field (Just "cursor")

                    -- 4. Mid-pagination stability over HTTP (sort=title_asc, unpinned docs):
                    --    Page 1 returns [dPin, dB]; insert "A-new" before dB & delete dB (anchor) -> Page 2 still returns [dC, dD]!
                    resStab1 <- sendJsonRequest Http.methodGet "/api/documents?sort=title_asc&limit=2" readHdrs Nothing
                    WaiTest.assertStatus 200 resStab1
                    stab1 <- liftDecode resStab1 :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) stab1.documents) [dPin.id, dB.id]
                    stabCur1 <- case stab1.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Expected next_cursor on stability page 1") >> liftIO (fail "unreachable")

                    _ <- createDoc "A-new" "inserted before anchor" False
                    resDelB <- sendJsonRequest Http.methodDelete dBPath writeHdrs Nothing
                    WaiTest.assertStatus 200 resDelB

                    resStab2 <- sendJsonRequest Http.methodGet
                        ("/api/documents?sort=title_asc&limit=2&cursor=" <> TxtEnc.encodeUtf8 (listCursorValue stabCur1))
                        readHdrs Nothing
                    WaiTest.assertStatus 200 resStab2
                    stab2 <- liftDecode resStab2 :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) stab2.documents) [dC.id, dD.id]
                    liftEq (nonNegativeIntValue stab2.total) 5
                    stabCur2 <- case stab2.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Expected next_cursor on stability page 2") >> liftIO (fail "unreachable")

                    resStab3 <- sendJsonRequest Http.methodGet
                        ("/api/documents?sort=title_asc&limit=2&cursor=" <> TxtEnc.encodeUtf8 (listCursorValue stabCur2))
                        readHdrs Nothing
                    WaiTest.assertStatus 200 resStab3
                    stab3 <- liftDecode resStab3 :: WaiTest.Session DocumentListResponse
                    liftEq (map (.id) stab3.documents) [dE.id]
                    liftEq stab3.nextCursor Nothing
                )
                app

registerTestUser :: Text -> WaiTest.Session SessionHeaders
registerTestUser uname = do
    let payload :: LazyBS.ByteString
        payload = Aeson.encode $ Aeson.object
            [ "username" Aeson..= uname
            , "password" Aeson..= ("valid-test-password" :: Text)
            ]
    res <- sendJsonRequest Http.methodPost "/api/auth/register" [] (Just payload)
    WaiTest.assertStatus 201 res
    authRes <- liftDecode res :: WaiTest.Session AuthSessionResponse
    case lookup "Set-Cookie" (WaiTest.simpleHeaders res) of
        Nothing -> do
            liftIO (expectationFailure "Missing Set-Cookie on register")
            liftIO (fail "Unreachable after expectationFailure")
        Just rawSetCookie ->
            case BS8.split ';' rawSetCookie of
                pair : _ -> pure SessionHeaders
                    { cookie = pair
                    , csrf   = TxtEnc.encodeUtf8 (toText authRes.csrfToken)
                    }
                [] -> do
                    liftIO (expectationFailure "Malformed Set-Cookie header")
                    liftIO (fail "Unreachable after expectationFailure")

sendJsonRequest ::
       Http.Method
    -> ByteString
    -> Http.RequestHeaders
    -> Maybe LazyBS.ByteString
    -> WaiTest.Session WaiTest.SResponse
sendJsonRequest method rawPath extraHeaders mBody =
    let headers :: Http.RequestHeaders
        headers = case mBody of
            Nothing -> (Http.hAccept, "application/json") : extraHeaders
            Just _  ->
                [ (Http.hContentType, "application/json")
                , (Http.hAccept, "application/json")
                ] <> extraHeaders

        bodyBytes :: LazyBS.ByteString
        bodyBytes = fromMaybe "" mBody

        req :: Wai.Request
        req =
            (WaiTest.setPath WaiTest.defaultRequest rawPath)
                { Wai.requestMethod  = method
                , Wai.requestHeaders = headers
                }
    in  WaiTest.srequest (WaiTest.SRequest req bodyBytes)

assertJsonContentType :: WaiTest.SResponse -> WaiTest.Session ()
assertJsonContentType res =
    case lookup Http.hContentType (WaiTest.simpleHeaders res) of
        Just ct ->
            if "application/json" `Txt.isPrefixOf` Txt.toLower (TxtEnc.decodeUtf8Lenient ct)
                then pure ()
                else liftIO (expectationFailure ("Expected application/json Content-Type, got: " <> show ct))
        Nothing ->
            liftIO (expectationFailure "Missing Content-Type header in response")

liftDecode :: Aeson.FromJSON a => WaiTest.SResponse -> WaiTest.Session a
liftDecode res =
    case Aeson.eitherDecode (WaiTest.simpleBody res) of
        Left err  -> do
            liftIO (expectationFailure ("Failed to decode JSON body: " <> err <> " (body=" <> show (WaiTest.simpleBody res) <> ")"))
            liftIO (fail "Unreachable after expectationFailure")
        Right val -> pure val

liftEq :: (Eq a, Show a) => a -> a -> WaiTest.Session ()
liftEq actual expected =
    liftIO (actual `shouldBe` expected)

liftSatisfy :: Show a => a -> (a -> Bool) -> WaiTest.Session ()
liftSatisfy actual predicate =
    liftIO (actual `shouldSatisfy` predicate)

assertFieldError :: Show a => Text -> Either ApiError a -> IO ()
assertFieldError expectedField (Left err) = do
    err.code `shouldBe` ErrValidation
    err.field `shouldBe` Just expectedField
assertFieldError expectedField (Right val) =
    expectationFailure ("Expected validation error on field " <> Txt.unpack expectedField <> ", got Right: " <> show val)

withTestApp :: (Wai.Application -> IO a) -> IO a
withTestApp action =
    withTempDbPath "api.sqlite3" $ \ dbPath ->
        action $ mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
            { appAuth = fastAuthCfg
            }
  where
    fastAuthCfg :: AuthSessionConfig
    fastAuthCfg = defaultAuthSessionConfig { passwordHashParams = fastTestPasswordHashParams }

withTempDbPath :: String -> (OsPath -> IO a) -> IO a
withTempDbPath relFileName action = do
    tmpRoot <- DirOS.getTemporaryDirectory
    rawUuid <- UUID4.nextRandom
    -- UUID 文字列およびテスト用ファイル名から OsPath を生成するため encodeFS を使用する
    dirPart <- OS.encodeFS ("tamatsuzura-api-test-" <> UUID.toString rawUuid)
    filePart <- OS.encodeFS relFileName
    let testDir :: OsPath
        testDir = tmpRoot OS.</> dirPart

        dbPath :: OsPath
        dbPath = testDir OS.</> filePart
    bracket
        (DirOS.createDirectoryIfMissing True testDir >> pure dbPath)
        (const (DirOS.removePathForcibly testDir))
        action

runRawWaiRequest ::
       Wai.Application
    -> Wai.Request
    -> IO (Http.Status, Http.ResponseHeaders, LazyBS.ByteString)
runRawWaiRequest app req = do
    resultRef <- newIORef Nothing
    _ <- app req $ \ res -> do
        let (status, headers, withBody) = Wai.responseToStream res
        chunksRef <- newIORef ([] :: [ByteString])
        withBody $ \ streamingBody ->
            streamingBody
                (\ builder -> modifyIORef' chunksRef (LazyBS.toStrict (Builder.toLazyByteString builder) :))
                (pure ())
        bodyChunks <- reverse <$> readIORef chunksRef
        writeIORef resultRef (Just (status, headers, LazyBS.fromChunks bodyChunks))
        pure WaiInternal.ResponseReceived
    mResult <- readIORef resultRef
    case mResult of
        Just result -> pure result
        Nothing     -> do
            expectationFailure "WAI application did not invoke respond callback"
            fail "Unreachable after expectationFailure"

mustRight :: Show e => Either e a -> IO a
mustRight (Right val) = pure val
mustRight (Left err)  = do
    expectationFailure ("Expected Right, got Left: " <> show err)
    fail "Unreachable after expectationFailure"
