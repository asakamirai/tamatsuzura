{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module StaticSpec
    ( staticSpec
    ) where

import           Control.Exception         (bracket)
import           Control.Monad             (when)
import qualified Data.Aeson                as Aeson
import qualified Data.ByteString           as BS
import qualified Data.ByteString.Lazy      as LazyBS
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import qualified Data.UUID                 as UUID
import qualified Data.UUID.V4              as UUID4
import qualified Network.HTTP.Types        as Http
import qualified Network.Wai               as Wai
import qualified Network.Wai.Test          as WaiTest
import qualified System.Directory.OsPath   as DirOS
import           System.OsPath             (OsPath)
import qualified System.OsPath             as OS
import           TamaTsuzura.Common.Api                 (HealthStatus(..), healthOk)
import           TamaTsuzura.Common.Text                (ToText(..))
import           TamaTsuzura.Server.App
    ( ServerAppOptions(..)
    , defaultServerAppOptions
    , mkServerApplication
    , mkServerApplicationIO
    )
import           TamaTsuzura.Server.Config
    ( ConfigError(..)
    , WarpConfig(..)
    , envStaticDir
    , resolveWarpConfig
    )
import           TamaTsuzura.Server.Middleware.Security
    ( defaultApiContentSecurityPolicy
    , defaultContentSecurityPolicy
    , defaultPermissionsPolicy
    )
import           TamaTsuzura.Server.Static
    ( PrecompressedEncoding(..)
    , cacheControlForOsPath
    , cachedCanonicalRoot
    , contentTypeForOsPath
    , encodingSidecarSuffix
    , formatWeakETagForEncoding
    , isContentHashedOsPath
    , isDocumentRouteSegments
    , isPrecompressibleOsPath
    , isSharedRouteSegments
    , negotiateAcceptEncoding
    , prepareStaticRoot
    , resolveStaticAssetPath
    )
import           TamaTsuzura.Server.Storage (defaultStorageConfig)
import           Test.Hspec                (Spec, describe, expectationFailure, it, shouldBe)

mkStaticTestApp :: OsPath -> OsPath -> Wai.Application
mkStaticTestApp rootDir dbPath =
    mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath)) { appStaticDir = Just rootDir }

mkStaticTestAppIO :: OsPath -> OsPath -> IO Wai.Application
mkStaticTestAppIO rootDir dbPath =
    mkServerApplicationIO (defaultServerAppOptions (defaultStorageConfig dbPath)) { appStaticDir = Just rootDir }

staticSpec :: Spec
staticSpec = describe "Warp development static asset serving" $ do
    it "resolves --static-dir and TAMATSUZURA_STATIC_DIR with CLI precedence" $ do
        eFromEnv <- resolveWarpConfig [] [(envStaticDir, "dist/web")]
        case eFromEnv of
            Left err  -> expectationFailure (Txt.unpack (toText err))
            Right cfg -> do
                expected <- OS.encodeFS "dist/web"
                cfg.staticDir `shouldBe` Just expected

        eFromCli <- resolveWarpConfig ["--static-dir", "custom/web"] [(envStaticDir, "dist/web")]
        case eFromCli of
            Left err  -> expectationFailure (Txt.unpack (toText err))
            Right cfg -> do
                expected <- OS.encodeFS "custom/web"
                cfg.staticDir `shouldBe` Just expected

        eEmpty <- resolveWarpConfig ["--static-dir", "   "] []
        eEmpty `shouldBe` Left (ConfigInvalidPath "static directory path" "must not be empty")

    it "assigns accurate Content-Type and Cache-Control headers for Wasm and PWA assets" $ do
        wasmPath     <- OS.encodeFS "tamatsuzura-client.wasm"
        htmlPath     <- OS.encodeFS "index.html"
        jsPath       <- OS.encodeFS "index.js"
        swPath       <- OS.encodeFS "sw.js"
        cssPath      <- OS.encodeFS "styles.css"
        manifestPath <- OS.encodeFS "manifest.webmanifest"
        contentTypeForOsPath wasmPath     `shouldBe` "application/wasm"
        contentTypeForOsPath htmlPath     `shouldBe` "text/html; charset=utf-8"
        contentTypeForOsPath jsPath       `shouldBe` "text/javascript; charset=utf-8"
        contentTypeForOsPath swPath       `shouldBe` "text/javascript; charset=utf-8"
        contentTypeForOsPath cssPath      `shouldBe` "text/css; charset=utf-8"
        contentTypeForOsPath manifestPath `shouldBe` "application/manifest+json; charset=utf-8"
        cacheControlForOsPath swPath       `shouldBe` "no-cache"
        cacheControlForOsPath htmlPath     `shouldBe` "no-cache"
        cacheControlForOsPath manifestPath `shouldBe` "no-cache"
        cacheControlForOsPath wasmPath     `shouldBe` "no-cache"

    it "serves index.html, PWA manifest, sw.js, and Wasm assets while forwarding /api/* and blocking traversal" $
        withTempStaticDir $ \ rootDir dbPath -> do
            writeStaticFile rootDir "index.html" "<html><body>TamaTsuzura</body></html>"
            writeStaticFile rootDir "app.wasm" "\0asm\1\0\0\0"
            writeStaticFile rootDir "index.js" "export const ok = true;"
            writeStaticFile rootDir "manifest.webmanifest" "{\"name\":\"TamaTsuzura\"}"
            writeStaticFile rootDir "sw.js" "self.addEventListener('fetch', () => {});"
            iconsSeg <- OS.encodeFS "icons"
            let iconsDir :: OsPath
                iconsDir = rootDir OS.</> iconsSeg
            DirOS.createDirectoryIfMissing True iconsDir
            writeStaticFile iconsDir "icon.svg" "<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"
            writeStaticFile iconsDir "icon-192.png" "\x89PNG\r\n\x1a\n"

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

            -- 1. Root path serves index.html with no-cache
            resRoot <- runWaiRequest app Http.methodGet "/"
            WaiTest.simpleStatus resRoot `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resRoot)
                `shouldBe` Just "text/html; charset=utf-8"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resRoot)
                `shouldBe` Just "no-cache"
            WaiTest.simpleBody resRoot `shouldBe` "<html><body>TamaTsuzura</body></html>"

            -- 2. Wasm binary served with application/wasm
            resWasm <- runWaiRequest app Http.methodGet "/app.wasm"
            WaiTest.simpleStatus resWasm `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resWasm)
                `shouldBe` Just "application/wasm"
            WaiTest.simpleBody resWasm `shouldBe` "\0asm\1\0\0\0"

            -- 2b. PWA manifest and Service Worker served with appropriate headers
            resManifest <- runWaiRequest app Http.methodGet "/manifest.webmanifest"
            WaiTest.simpleStatus resManifest `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resManifest)
                `shouldBe` Just "application/manifest+json; charset=utf-8"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resManifest)
                `shouldBe` Just "no-cache"

            resSw <- runWaiRequest app Http.methodGet "/sw.js"
            WaiTest.simpleStatus resSw `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resSw)
                `shouldBe` Just "text/javascript; charset=utf-8"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resSw)
                `shouldBe` Just "no-cache"

            resSvg <- runWaiRequest app Http.methodGet "/icons/icon.svg"
            WaiTest.simpleStatus resSvg `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resSvg)
                `shouldBe` Just "image/svg+xml"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resSvg)
                `shouldBe` Just "public, max-age=86400"
            lookup "Cross-Origin-Opener-Policy" (WaiTest.simpleHeaders resSvg)
                `shouldBe` Just "same-origin"
            lookup "Cross-Origin-Resource-Policy" (WaiTest.simpleHeaders resSvg)
                `shouldBe` Just "same-origin"

            resPng <- runWaiRequest app Http.methodGet "/icons/icon-192.png"
            WaiTest.simpleStatus resPng `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resPng)
                `shouldBe` Just "image/png"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resPng)
                `shouldBe` Just "public, max-age=86400"

            -- 3. HEAD returns headers with empty body, plus ETag / If-None-Match 304 and security headers
            resHead <- runWaiRequest app Http.methodHead "/index.js"
            WaiTest.simpleStatus resHead `shouldBe` Http.status200
            WaiTest.simpleBody resHead `shouldBe` LazyBS.empty
            lookup "X-Frame-Options" (WaiTest.simpleHeaders resHead) `shouldBe` Just "DENY"
            case lookup "ETag" (WaiTest.simpleHeaders resHead) of
                Nothing -> expectationFailure "Expected ETag header on static asset"
                Just etagVal -> do
                    let req304 :: Wai.Request
                        req304 = (WaiTest.setPath WaiTest.defaultRequest "/index.js")
                            { Wai.requestMethod  = Http.methodGet
                            , Wai.requestHeaders = [(Http.hIfNoneMatch, etagVal)]
                            }
                    res304 <- WaiTest.runSession (WaiTest.request req304) app
                    WaiTest.simpleStatus res304 `shouldBe` Http.status304
                    WaiTest.simpleBody res304 `shouldBe` LazyBS.empty
                    lookup Http.hCacheControl (WaiTest.simpleHeaders res304) `shouldBe` Just "no-cache"

            -- 4. /api/health passes through untouched to REST API
            resApi <- runWaiRequest app Http.methodGet "/api/health"
            WaiTest.simpleStatus resApi `shouldBe` Http.status200
            (Aeson.decode (WaiTest.simpleBody resApi) :: Maybe HealthStatus) `shouldBe` Just healthOk

            -- 5. Traversal attempts are rejected
            mTraversal <- resolveStaticAssetPath rootDir ["..", "etc", "passwd"]
            mTraversal `shouldBe` Nothing
            resTraversal <- runWaiRequest app Http.methodGet "/../etc/passwd"
            WaiTest.simpleStatus resTraversal `shouldBe` Http.status404

            -- 6. Non-GET/HEAD on static paths returns 405
            resPost <- runWaiRequest app Http.methodPost "/index.html"
            WaiTest.simpleStatus resPost `shouldBe` Http.status405

    it "serves nested subdirectory assets, rejects directory requests, and blocks symlink escapes" $
        withTempStaticDir $ \ rootDir dbPath -> do
            subSeg <- OS.encodeFS "sub"
            let subDir :: OsPath
                subDir = rootDir OS.</> subSeg
            DirOS.createDirectoryIfMissing True subDir
            writeStaticFile subDir "nested.js" "export const nested = 1;"

            -- Create a file outside rootDir and point a symlink inside rootDir to it
            outsideSeg <- OS.encodeFS "outside-secret.txt"
            escapeSeg  <- OS.encodeFS "escape-link.txt"
            let parentDir :: OsPath
                parentDir = OS.takeDirectory rootDir

                outsideFile :: OsPath
                outsideFile = parentDir OS.</> outsideSeg

                escapeLink :: OsPath
                escapeLink = rootDir OS.</> escapeSeg
            writeStaticFile parentDir "outside-secret.txt" "TOP_SECRET"
            DirOS.createFileLink outsideFile escapeLink

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

            -- Nested asset is served normally
            resNested <- runWaiRequest app Http.methodGet "/sub/nested.js"
            WaiTest.simpleStatus resNested `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resNested)
                `shouldBe` Just "text/javascript; charset=utf-8"
            WaiTest.simpleBody resNested `shouldBe` "export const nested = 1;"

            -- Directory path itself returns 404
            mSubDir <- resolveStaticAssetPath rootDir ["sub"]
            mSubDir `shouldBe` Nothing
            resSubDir <- runWaiRequest app Http.methodGet "/sub"
            WaiTest.simpleStatus resSubDir `shouldBe` Http.status404

            -- Symlink pointing outside rootDir is rejected
            mEscape <- resolveStaticAssetPath rootDir ["escape-link.txt"]
            mEscape `shouldBe` Nothing
            resEscape <- runWaiRequest app Http.methodGet "/escape-link.txt"
            WaiTest.simpleStatus resEscape `shouldBe` Http.status404

    it "serves index.html for valid /documents/<docId> deep-link routes while preserving 404/405 boundaries" $
        withTempStaticDir $ \ rootDir dbPath -> do
            writeStaticFile rootDir "index.html" "<html><body>DeepLinkShell</body></html>"

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

                maxId :: Text
                maxId = Txt.replicate 64 "a"

                overMaxId :: Text
                overMaxId = Txt.replicate 65 "a"

            -- Pure segment predicate matches Common.Document.mkDocumentId (1..64 URL-safe chars)
            isDocumentRouteSegments ["documents", "550e8400-e29b-41d4-a716-446655440000"] `shouldBe` True
            isDocumentRouteSegments ["documents", "doc_1", ""] `shouldBe` True
            isDocumentRouteSegments ["documents", maxId] `shouldBe` True
            isDocumentRouteSegments ["documents", overMaxId] `shouldBe` False
            isDocumentRouteSegments ["documents", ""] `shouldBe` False
            isDocumentRouteSegments ["documents"] `shouldBe` False
            isDocumentRouteSegments ["documents", "bad.js"] `shouldBe` False
            isDocumentRouteSegments ["documents", "doc-1", "extra"] `shouldBe` False

            -- Valid GET / HEAD (with or without trailing slash) serve index.html
            resDoc <- runWaiRequest app Http.methodGet "/documents/550e8400-e29b-41d4-a716-446655440000"
            WaiTest.simpleStatus resDoc `shouldBe` Http.status200
            lookup Http.hContentType (WaiTest.simpleHeaders resDoc)
                `shouldBe` Just "text/html; charset=utf-8"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resDoc)
                `shouldBe` Just "no-cache"
            WaiTest.simpleBody resDoc `shouldBe` "<html><body>DeepLinkShell</body></html>"

            resDocSlash <- runWaiRequest app Http.methodGet "/documents/doc_123/"
            WaiTest.simpleStatus resDocSlash `shouldBe` Http.status200
            WaiTest.simpleBody resDocSlash `shouldBe` "<html><body>DeepLinkShell</body></html>"

            resDocMax <- runWaiRequest app Http.methodGet ("/documents/" <> BS.replicate 64 97)
            WaiTest.simpleStatus resDocMax `shouldBe` Http.status200
            WaiTest.simpleBody resDocMax `shouldBe` "<html><body>DeepLinkShell</body></html>"

            resDocHead <- runWaiRequest app Http.methodHead "/documents/doc_123"
            WaiTest.simpleStatus resDocHead `shouldBe` Http.status200
            WaiTest.simpleBody resDocHead `shouldBe` LazyBS.empty

            -- Non-GET/HEAD returns 405
            resDocPost <- runWaiRequest app Http.methodPost "/documents/doc_123"
            WaiTest.simpleStatus resDocPost `shouldBe` Http.status405

            -- Invalid IDs, missing assets under /documents/, and extra path segments return 404
            resBare <- runWaiRequest app Http.methodGet "/documents"
            WaiTest.simpleStatus resBare `shouldBe` Http.status404

            resEmpty <- runWaiRequest app Http.methodGet "/documents/"
            WaiTest.simpleStatus resEmpty `shouldBe` Http.status404

            resDoubleSlash <- runWaiRequest app Http.methodGet "/documents/doc_123//"
            WaiTest.simpleStatus resDoubleSlash `shouldBe` Http.status404

            resTooLong <- runWaiRequest app Http.methodGet ("/documents/" <> BS.replicate 65 97)
            WaiTest.simpleStatus resTooLong `shouldBe` Http.status404

            resAssetLike <- runWaiRequest app Http.methodGet "/documents/index.js"
            WaiTest.simpleStatus resAssetLike `shouldBe` Http.status404

            resExtraSeg <- runWaiRequest app Http.methodGet "/documents/doc_123/edit"
            WaiTest.simpleStatus resExtraSeg `shouldBe` Http.status404

            -- /api/documents/<id> still reaches the REST API (returns 401 unauthenticated, not index.html)
            resApiDoc <- runWaiRequest app Http.methodGet "/api/documents/doc_123"
            WaiTest.simpleStatus resApiDoc `shouldBe` Http.status401

    it "M32 Phase 3: blocks dotfiles and sensitive extensions (including symlinks) and applies distinct Web App vs strict API CSP + Permissions-Policy" $
        withTempStaticDir $ \ rootDir dbPath -> do
            writeStaticFile rootDir "index.html" "<html><body>OK</body></html>"
            writeStaticFile rootDir ".htaccess" "RewriteEngine On"
            writeStaticFile rootDir ".env" "SECRET=1"
            writeStaticFile rootDir "api.cgi" "#!/bin/sh"
            writeStaticFile rootDir "data.sqlite3" "SQLite"
            writeStaticFile rootDir "data.sqlite3-wal" "WAL"
            writeStaticFile rootDir "data.db-shm" "SHM"
            writeStaticFile rootDir "data.SQLITE-journal" "JRN"
            writeStaticFile rootDir "index.html.bak" "BAK"
            writeStaticFile rootDir "index.js.swp" "SWP"
            hiddenSeg <- OS.encodeFS ".hidden"
            let hiddenDir :: OsPath
                hiddenDir = rootDir OS.</> hiddenSeg
            DirOS.createDirectoryIfMissing True hiddenDir
            writeStaticFile hiddenDir "secret.txt" "HIDDEN"
            -- Symlink with benign public name pointing to .env, .hidden/secret.txt, or data.sqlite3 inside rootDir
            envSeg <- OS.encodeFS ".env"
            dbFileSeg <- OS.encodeFS "data.sqlite3"
            secretSeg <- OS.encodeFS "secret.txt"
            linkEnvSeg <- OS.encodeFS "benign-env.txt"
            linkDbSeg <- OS.encodeFS "benign-db.txt"
            linkHiddenSeg <- OS.encodeFS "benign-hidden.txt"
            DirOS.createFileLink (rootDir OS.</> envSeg) (rootDir OS.</> linkEnvSeg)
            DirOS.createFileLink (rootDir OS.</> dbFileSeg) (rootDir OS.</> linkDbSeg)
            DirOS.createFileLink (hiddenDir OS.</> secretSeg) (rootDir OS.</> linkHiddenSeg)

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

                blockedPaths :: [BS.ByteString]
                blockedPaths =
                    [ "/.htaccess"
                    , "/.env"
                    , "/.hidden/secret.txt"
                    , "/api.cgi"
                    , "/data.sqlite3"
                    , "/data.sqlite3-wal"
                    , "/data.db-shm"
                    , "/data.SQLITE-journal"
                    , "/index.html.bak"
                    , "/index.js.swp"
                    , "/benign-env.txt"
                    , "/benign-db.txt"
                    , "/benign-hidden.txt"
                    ]
            mapM_ (\ p -> do
                res <- runWaiRequest app Http.methodGet p
                WaiTest.simpleStatus res `shouldBe` Http.status404
                ) blockedPaths

            -- Static Web App response gets single Web App CSP (with frame-src 'none'; script-src-attr 'none'; Trusted Types) + Permissions-Policy
            resIndex <- runWaiRequest app Http.methodGet "/"
            WaiTest.simpleStatus resIndex `shouldBe` Http.status200
            let indexHdrs :: Http.ResponseHeaders
                indexHdrs = WaiTest.simpleHeaders resIndex
            filter ((== "Content-Security-Policy") . fst) indexHdrs
                `shouldBe` [("Content-Security-Policy", defaultContentSecurityPolicy)]
            BS.isInfixOf "require-trusted-types-for 'script'" defaultContentSecurityPolicy `shouldBe` True
            BS.isInfixOf "trusted-types tamatsuzura-sw" defaultContentSecurityPolicy `shouldBe` True
            filter ((== "Permissions-Policy") . fst) indexHdrs
                `shouldBe` [("Permissions-Policy", defaultPermissionsPolicy)]

            -- /api/* response gets single strict API CSP (default-src 'none'; frame-ancestors 'none') + Permissions-Policy
            resHealth <- runWaiRequest app Http.methodGet "/api/health"
            WaiTest.simpleStatus resHealth `shouldBe` Http.status200
            let healthHdrs :: Http.ResponseHeaders
                healthHdrs = WaiTest.simpleHeaders resHealth
            filter ((== "Content-Security-Policy") . fst) healthHdrs
                `shouldBe` [("Content-Security-Policy", defaultApiContentSecurityPolicy)]
            filter ((== "Permissions-Policy") . fst) healthHdrs
                `shouldBe` [("Permissions-Policy", defaultPermissionsPolicy)]

    it "M55 Phase 2: detects content-hashed immutable assets and negotiates Accept-Encoding (.br / .gz / identity) per RFC 9110" $ do
        hashedWasm <- OS.encodeFS "tamatsuzura-client.a842dcb1004a.wasm"
        hashedCss  <- OS.encodeFS "styles.4ac8a3b918bd.css"
        hashedJs   <- OS.encodeFS "index.33dc41fbe3b9.js"
        upperHash  <- OS.encodeFS "styles.4AC8A3B918BD.css"
        shortHash  <- OS.encodeFS "styles.4ac8a3.css"
        dotHash    <- OS.encodeFS ".4ac8a3b918bd.css"
        plainHtml  <- OS.encodeFS "index.html"
        swFile     <- OS.encodeFS "sw.js"
        pngFile    <- OS.encodeFS "icon-192.png"

        isContentHashedOsPath hashedWasm `shouldBe` True
        isContentHashedOsPath hashedCss  `shouldBe` True
        isContentHashedOsPath hashedJs   `shouldBe` True
        isContentHashedOsPath upperHash  `shouldBe` False
        isContentHashedOsPath shortHash  `shouldBe` False
        isContentHashedOsPath dotHash    `shouldBe` False
        isContentHashedOsPath plainHtml  `shouldBe` False
        isContentHashedOsPath swFile     `shouldBe` False

        cacheControlForOsPath hashedWasm `shouldBe` "public, max-age=31536000, immutable"
        cacheControlForOsPath hashedCss  `shouldBe` "public, max-age=31536000, immutable"
        cacheControlForOsPath hashedJs   `shouldBe` "public, max-age=31536000, immutable"
        cacheControlForOsPath plainHtml  `shouldBe` "no-cache"
        cacheControlForOsPath swFile     `shouldBe` "no-cache"

        isPrecompressibleOsPath hashedWasm `shouldBe` True
        isPrecompressibleOsPath plainHtml  `shouldBe` False
        isPrecompressibleOsPath swFile     `shouldBe` False
        isPrecompressibleOsPath pngFile    `shouldBe` False

        -- Accept-Encoding negotiation with q-weights and q=0 rejection
        negotiateAcceptEncoding True True Nothing `shouldBe` EncodingIdentity
        negotiateAcceptEncoding True True (Just "gzip, deflate, br, zstd") `shouldBe` EncodingBrotli
        negotiateAcceptEncoding False True (Just "gzip, deflate, br") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True True (Just "br;q=0, gzip;q=1") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True True (Just "br;q=0.5, gzip;q=0.9") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True True (Just "br;q=0.8, gzip;q=0.8") `shouldBe` EncodingBrotli
        negotiateAcceptEncoding True True (Just "br;q=0, gzip;q=0") `shouldBe` EncodingIdentity
        negotiateAcceptEncoding True True (Just "x-gzip") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True True (Just "x-gzip;q=0, gzip;q=1") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True True (Just "br;q=1, br;q=0") `shouldBe` EncodingIdentity
        negotiateAcceptEncoding True True (Just "identity;q=1.0, gzip;q=0.5") `shouldBe` EncodingIdentity
        negotiateAcceptEncoding True True (Just "identity;q=0.5, gzip;q=0.5") `shouldBe` EncodingGzip
        negotiateAcceptEncoding True False (Just "*") `shouldBe` EncodingBrotli

        encodingSidecarSuffix EncodingIdentity `shouldBe` Nothing
        encodingSidecarSuffix EncodingGzip     `shouldBe` Just ".gz"
        encodingSidecarSuffix EncodingBrotli   `shouldBe` Just ".br"

        -- Representation-distinct ETags
        formatWeakETagForEncoding EncodingIdentity 100 1 `shouldBe` "W/\"100-1\""
        formatWeakETagForEncoding EncodingGzip 40 1 `shouldBe` "W/\"40-1-gzip\""
        formatWeakETagForEncoding EncodingBrotli 25 1 `shouldBe` "W/\"25-1-br\""

    it "M55 Phase 2: serves pre-compressed .br/.gz sidecars with immutable Cache-Control, Vary, distinct ETags, and symlink escape protection" $
        withTempStaticDir $ \ rootDir dbPath -> do
            writeStaticFile rootDir "index.html" "<html><body>OK</body></html>"
            writeStaticFile rootDir "index.html.br" "SHOULD_NEVER_BE_SERVED"
            writeStaticFile rootDir "sw.js" "self.addEventListener('fetch', () => {});"
            writeStaticFile rootDir "sw.js.br" "SHOULD_NEVER_BE_SERVED"
            writeStaticFile rootDir "tamatsuzura-client.a842dcb1004a.wasm" "RAW_WASM_BYTES"
            writeStaticFile rootDir "tamatsuzura-client.a842dcb1004a.wasm.br" "BR_WASM"
            writeStaticFile rootDir "tamatsuzura-client.a842dcb1004a.wasm.gz" "GZ_WASM_1"
            -- Sidecar symlink pointing outside rootDir or to a sensitive file (.sqlite3 / .env) inside rootDir must be ignored
            writeStaticFile rootDir "styles.4ac8a3b918bd.css" "body{margin:0}"
            writeStaticFile rootDir "data.sqlite3" "SQLITE_SECRET"
            writeStaticFile rootDir ".env" "ENV_SECRET"
            writeStaticFile rootDir "app.111122223333.js" "export const safe = 1;"
            let parentDir :: OsPath
                parentDir = OS.takeDirectory rootDir
            writeStaticFile parentDir "outside-sidecar.br" "SECRET_BR"
            outSidecarSeg <- OS.encodeFS "outside-sidecar.br"
            cssBrSeg      <- OS.encodeFS "styles.4ac8a3b918bd.css.br"
            sqliteSeg     <- OS.encodeFS "data.sqlite3"
            envSeg        <- OS.encodeFS ".env"
            appBrSeg      <- OS.encodeFS "app.111122223333.js.br"
            appGzSeg      <- OS.encodeFS "app.111122223333.js.gz"
            DirOS.createFileLink (parentDir OS.</> outSidecarSeg) (rootDir OS.</> cssBrSeg)
            DirOS.createFileLink (rootDir OS.</> sqliteSeg) (rootDir OS.</> appBrSeg)
            DirOS.createFileLink (rootDir OS.</> envSeg) (rootDir OS.</> appGzSeg)

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

                runWithHeaders :: Http.Method -> BS.ByteString -> Http.RequestHeaders -> IO WaiTest.SResponse
                runWithHeaders m rawPath hdrs =
                    WaiTest.runSession
                        (WaiTest.request
                            (WaiTest.setPath WaiTest.defaultRequest rawPath)
                                { Wai.requestMethod  = m
                                , Wai.requestHeaders = hdrs
                                }
                        )
                        app

            -- 1. Brotli preferred when client sends br + gzip
            resBr <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm" [(Http.hAcceptEncoding, "gzip, deflate, br")]
            WaiTest.simpleStatus resBr `shouldBe` Http.status200
            WaiTest.simpleBody resBr `shouldBe` "BR_WASM"
            lookup Http.hContentType (WaiTest.simpleHeaders resBr) `shouldBe` Just "application/wasm"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resBr) `shouldBe` Just "br"
            lookup Http.hVary (WaiTest.simpleHeaders resBr) `shouldBe` Just "Accept-Encoding"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resBr) `shouldBe` Just "public, max-age=31536000, immutable"

            -- 2. Gzip selected when br is forbidden (br;q=0)
            resGz <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm" [(Http.hAcceptEncoding, "br;q=0, gzip")]
            WaiTest.simpleStatus resGz `shouldBe` Http.status200
            WaiTest.simpleBody resGz `shouldBe` "GZ_WASM_1"
            lookup Http.hContentType (WaiTest.simpleHeaders resGz) `shouldBe` Just "application/wasm"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resGz) `shouldBe` Just "gzip"
            lookup Http.hVary (WaiTest.simpleHeaders resGz) `shouldBe` Just "Accept-Encoding"

            -- 3. Identity served when no Accept-Encoding, STILL carries Vary: Accept-Encoding
            resId <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm" []
            WaiTest.simpleStatus resId `shouldBe` Http.status200
            WaiTest.simpleBody resId `shouldBe` "RAW_WASM_BYTES"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resId) `shouldBe` Nothing
            lookup Http.hVary (WaiTest.simpleHeaders resId) `shouldBe` Just "Accept-Encoding"

            -- 4. Representation-distinct ETags: Brotli ETag yields 304 for br, 200 for gzip
            case (lookup "ETag" (WaiTest.simpleHeaders resBr), lookup "ETag" (WaiTest.simpleHeaders resGz)) of
                (Just etagBr, Just etagGz) -> do
                    (etagBr == etagGz) `shouldBe` False
                    res304Br <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm"
                        [ (Http.hAcceptEncoding, "br")
                        , (Http.hIfNoneMatch, etagBr)
                        ]
                    WaiTest.simpleStatus res304Br `shouldBe` Http.status304
                    lookup Http.hVary (WaiTest.simpleHeaders res304Br) `shouldBe` Just "Accept-Encoding"
                    lookup Http.hContentEncoding (WaiTest.simpleHeaders res304Br) `shouldBe` Just "br"

                    res200Gz <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm"
                        [ (Http.hAcceptEncoding, "gzip")
                        , (Http.hIfNoneMatch, etagBr)
                        ]
                    WaiTest.simpleStatus res200Gz `shouldBe` Http.status200
                    WaiTest.simpleBody res200Gz `shouldBe` "GZ_WASM_1"
                _ -> expectationFailure "Expected ETag headers on both br and gzip responses"

            -- 5. HEAD reports compressed Content-Length for Brotli variant
            resHeadBr <- runWithHeaders Http.methodHead "/tamatsuzura-client.a842dcb1004a.wasm" [(Http.hAcceptEncoding, "br")]
            WaiTest.simpleStatus resHeadBr `shouldBe` Http.status200
            WaiTest.simpleBody resHeadBr `shouldBe` LazyBS.empty
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resHeadBr) `shouldBe` Just "br"
            lookup Http.hContentLength (WaiTest.simpleHeaders resHeadBr) `shouldBe` Just "7"

            -- 6. Escaping .br symlink and in-root sensitive (.sqlite3 / .env) sidecar symlinks fall back to identity
            resCss <- runWithHeaders Http.methodGet "/styles.4ac8a3b918bd.css" [(Http.hAcceptEncoding, "br")]
            WaiTest.simpleStatus resCss `shouldBe` Http.status200
            WaiTest.simpleBody resCss `shouldBe` "body{margin:0}"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resCss) `shouldBe` Nothing

            resSensBr <- runWithHeaders Http.methodGet "/app.111122223333.js" [(Http.hAcceptEncoding, "br, gzip")]
            WaiTest.simpleStatus resSensBr `shouldBe` Http.status200
            WaiTest.simpleBody resSensBr `shouldBe` "export const safe = 1;"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resSensBr) `shouldBe` Nothing

            -- 6b. Multiple Accept-Encoding headers are combined per RFC 9110 §5.3
            resMultiHdr <- runWithHeaders Http.methodGet "/tamatsuzura-client.a842dcb1004a.wasm"
                [ (Http.hAcceptEncoding, "gzip")
                , (Http.hAcceptEncoding, "br")
                ]
            WaiTest.simpleStatus resMultiHdr `shouldBe` Http.status200
            WaiTest.simpleBody resMultiHdr `shouldBe` "BR_WASM"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resMultiHdr) `shouldBe` Just "br"

            -- 7. index.html and sw.js never serve .br sidecars and remain no-cache
            resHtml <- runWithHeaders Http.methodGet "/" [(Http.hAcceptEncoding, "br")]
            WaiTest.simpleBody resHtml `shouldBe` "<html><body>OK</body></html>"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resHtml) `shouldBe` Nothing
            lookup Http.hCacheControl (WaiTest.simpleHeaders resHtml) `shouldBe` Just "no-cache"

            resSw <- runWithHeaders Http.methodGet "/sw.js" [(Http.hAcceptEncoding, "br")]
            WaiTest.simpleBody resSw `shouldBe` "self.addEventListener('fetch', () => {});"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resSw) `shouldBe` Nothing
            lookup Http.hCacheControl (WaiTest.simpleHeaders resSw) `shouldBe` Just "no-cache"

    it "M64 Phase 3: caches canonical static root in mkWarpApplicationIO with symlink support, lazy init, and escape protection" $
        withTempStaticDir $ \ rootDir dbPath -> do
            let baseDir :: OsPath
                baseDir = OS.takeDirectory rootDir
            writeStaticFile rootDir "index.html" "<html><body>CachedRoot</body></html>"
            writeStaticFile rootDir "bundle.aabbccddeeff.js" "export const raw = 1;"
            writeStaticFile rootDir "bundle.aabbccddeeff.js.br" "BR_CACHED"
            writeStaticFile baseDir "outside.txt" "OUTSIDE_SECRET"

            -- Symlinked rootDir pointing to rootDir + escaping symlink inside rootDir
            linkRootSeg <- OS.encodeFS "web-link"
            outsideSeg <- OS.encodeFS "outside.txt"
            escapeSeg <- OS.encodeFS "escape.txt"
            let linkRootDir :: OsPath
                linkRootDir = baseDir OS.</> linkRootSeg
            DirOS.createDirectoryLink rootDir linkRootDir
            DirOS.createFileLink (baseDir OS.</> outsideSeg) (rootDir OS.</> escapeSeg)

            -- prepareStaticRoot resolves symlinked root to the real canonical rootDir
            expectedCanon <- DirOS.canonicalizePath rootDir
            mCached <- prepareStaticRoot linkRootDir
            fmap cachedCanonicalRoot mCached `shouldBe` Just expectedCanon

            -- mkWarpApplicationIO serves assets + .br sidecars through the cached root and still blocks escapes
            app <- mkStaticTestAppIO linkRootDir dbPath
            resRoot <- runWaiRequest app Http.methodGet "/"
            WaiTest.simpleStatus resRoot `shouldBe` Http.status200
            WaiTest.simpleBody resRoot `shouldBe` "<html><body>CachedRoot</body></html>"

            resBr <- WaiTest.runSession
                (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/bundle.aabbccddeeff.js")
                    { Wai.requestMethod  = Http.methodGet
                    , Wai.requestHeaders = [(Http.hAcceptEncoding, "br")]
                    })
                app
            WaiTest.simpleStatus resBr `shouldBe` Http.status200
            WaiTest.simpleBody resBr `shouldBe` "BR_CACHED"
            lookup Http.hContentEncoding (WaiTest.simpleHeaders resBr) `shouldBe` Just "br"

            resEscape <- runWaiRequest app Http.methodGet "/escape.txt"
            WaiTest.simpleStatus resEscape `shouldBe` Http.status404

            -- Nonexistent rootDir at startup returns Nothing from prepareStaticRoot (no premature caching),
            -- returns 404 initially, and lazily resolves & serves once the directory is created later
            delayedSeg <- OS.encodeFS "delayed-web"
            let delayedDir :: OsPath
                delayedDir = baseDir OS.</> delayedSeg
            mMissing <- prepareStaticRoot delayedDir
            fmap cachedCanonicalRoot mMissing `shouldBe` Nothing

            delayedApp <- mkStaticTestAppIO delayedDir dbPath
            resBefore <- runWaiRequest delayedApp Http.methodGet "/"
            WaiTest.simpleStatus resBefore `shouldBe` Http.status404

            DirOS.createDirectoryIfMissing True delayedDir
            writeStaticFile delayedDir "index.html" "<html><body>LazyReady</body></html>"
            resAfter <- runWaiRequest delayedApp Http.methodGet "/"
            WaiTest.simpleStatus resAfter `shouldBe` Http.status200
            WaiTest.simpleBody resAfter `shouldBe` "<html><body>LazyReady</body></html>"

    it "M71 Phase 3: serves index.html with X-Robots-Tag noindex, nofollow for /shared/<validToken> and 404 for malformed /shared paths" $
        withTempStaticDir $ \ rootDir dbPath -> do
            writeStaticFile rootDir "index.html" "<html><body>PublicShareShell</body></html>"
            let validTok :: Text
                validTok = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde"
            isSharedRouteSegments ["shared", validTok] `shouldBe` True
            isSharedRouteSegments ["shared", validTok, ""] `shouldBe` True
            isSharedRouteSegments ["shared", "too-short"] `shouldBe` False
            isSharedRouteSegments ["shared", validTok, "extra"] `shouldBe` False
            isSharedRouteSegments ["shared", "bad!char" <> validTok] `shouldBe` False

            let app :: Wai.Application
                app = mkStaticTestApp rootDir dbPath

            resShare <- runWaiRequest app Http.methodGet "/shared/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde"
            WaiTest.simpleStatus resShare `shouldBe` Http.status200
            WaiTest.simpleBody resShare `shouldBe` "<html><body>PublicShareShell</body></html>"
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resShare) `shouldBe` Just "noindex, nofollow"
            lookup Http.hCacheControl (WaiTest.simpleHeaders resShare) `shouldBe` Just "no-cache"

            resShareSlash <- runWaiRequest app Http.methodGet "/shared/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde/"
            WaiTest.simpleStatus resShareSlash `shouldBe` Http.status200
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resShareSlash) `shouldBe` Just "noindex, nofollow"

            -- Root HTML does not receive X-Robots-Tag
            resRoot <- runWaiRequest app Http.methodGet "/"
            WaiTest.simpleStatus resRoot `shouldBe` Http.status200
            lookup "X-Robots-Tag" (WaiTest.simpleHeaders resRoot) `shouldBe` Nothing

            -- Short or malformed share paths return 404
            resShort <- runWaiRequest app Http.methodGet "/shared/short-token"
            WaiTest.simpleStatus resShort `shouldBe` Http.status404
            resExtra <- runWaiRequest app Http.methodGet "/shared/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde/sub"
            WaiTest.simpleStatus resExtra `shouldBe` Http.status404

withTempStaticDir :: (OsPath -> OsPath -> IO a) -> IO a
withTempStaticDir action = bracket acquire release (uncurry action)
  where
    acquire :: IO (OsPath, OsPath)
    acquire = do
        tmpBase <- DirOS.getTemporaryDirectory
        token <- UUID.toString <$> UUID4.nextRandom
        dirSeg <- OS.encodeFS ("tamatsuzura-static-spec-" <> token)
        webSeg <- OS.encodeFS "web"
        dbSeg  <- OS.encodeFS "spec.sqlite3"
        let baseDir :: OsPath
            baseDir = tmpBase OS.</> dirSeg

            webDir :: OsPath
            webDir = baseDir OS.</> webSeg

            dbPath :: OsPath
            dbPath = baseDir OS.</> dbSeg
        DirOS.createDirectoryIfMissing True webDir
        pure (webDir, dbPath)

    release :: (OsPath, OsPath) -> IO ()
    release (webDir, _) = do
        let baseDir :: OsPath
            baseDir = OS.takeDirectory webDir
        exists <- DirOS.doesDirectoryExist baseDir
        when exists $ DirOS.removeDirectoryRecursive baseDir

writeStaticFile :: OsPath -> Text -> BS.ByteString -> IO ()
writeStaticFile rootDir fileName content = do
    seg <- OS.encodeFS (Txt.unpack fileName)
    -- bytestring の writeFile は FilePath のみ受け付けるため境界でデコードする
    rawPath <- OS.decodeFS (rootDir OS.</> seg)
    BS.writeFile rawPath content

runWaiRequest :: Wai.Application -> Http.Method -> BS.ByteString -> IO WaiTest.SResponse
runWaiRequest app method rawPath =
    WaiTest.runSession
        (WaiTest.request (WaiTest.setPath Wai.defaultRequest { Wai.requestMethod = method } rawPath))
        app
