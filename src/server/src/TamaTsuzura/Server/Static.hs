{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Server.Static
    ( staticFilesMiddleware
    , resolveStaticAssetPath
    , isDocumentRouteSegments
    , contentTypeForOsPath
    , cacheControlForOsPath
    , formatWeakETag
    , matchesIfNoneMatch
    ) where

import           Control.Exception               (IOException, try)
import           Data.ByteString                 (ByteString)
import qualified Data.ByteString.Char8           as BS8
import qualified Data.Char                       as Char
import           Data.Either                     (isRight)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Data.Time.Clock.POSIX           (utcTimeToPOSIXSeconds)
import qualified Network.HTTP.Types              as Http
import qualified Network.Wai                     as Wai
import qualified System.Directory.OsPath         as Dir
import qualified System.OsPath                   as OS
import           TamaTsuzura.Common.Document     (mkDocumentId)

-- | Warp 開発・スタンドアロン運用時に静的アセット (@dist/web/@ 等) を配信するミドルウェア。
-- @/api@ および @/api/...@ へのリクエストは一切介入せず内側の REST API アプリへ委譲する。
-- パストラバーサルおよびシンボリックリンクによるルート外脱出を厳格に拒否し、
-- @ETag@ / @If-None-Match@ による @304 Not Modified@ 条件付き応答に対応する。
staticFilesMiddleware :: OS.OsPath -> Wai.Middleware
staticFilesMiddleware rootDir apiApp req respond
    | isApiPath (Wai.pathInfo req) = apiApp req respond
    | method /= Http.methodGet && method /= Http.methodHead =
        respond methodNotAllowedResponse
    | otherwise = do
        mTarget <- resolveStaticAssetPath rootDir (Wai.pathInfo req)
        case mTarget of
            Nothing ->
                respond notFoundResponse
            Just filePath -> do
                mEtag <- computeFileETag filePath
                let mime :: ByteString
                    mime = contentTypeForOsPath filePath

                    cacheControl :: ByteString
                    cacheControl = cacheControlForOsPath filePath

                    etagHeaders :: Http.ResponseHeaders
                    etagHeaders = case mEtag of
                        Just etag -> [("ETag", etag)]
                        Nothing   -> []

                    swScopeHeaders :: Http.ResponseHeaders
                    swScopeHeaders =
                        case OS.decodeUtf (OS.takeFileName filePath) of
                            Right "sw.js" -> [("Service-Worker-Allowed", "/")]
                            _             -> []

                    headers :: Http.ResponseHeaders
                    headers =
                        [ (Http.hContentType, mime)
                        , (Http.hCacheControl, cacheControl)
                        , ("X-Content-Type-Options", "nosniff")
                        ] <> swScopeHeaders <> etagHeaders

                    isNotModified :: Bool
                    isNotModified = case (mEtag, lookup Http.hIfNoneMatch (Wai.requestHeaders req)) of
                        (Just etag, Just inm) -> matchesIfNoneMatch etag inm
                        _                     -> False
                if isNotModified
                    then respond (Wai.responseLBS Http.status304 ((Http.hCacheControl, cacheControl) : swScopeHeaders <> etagHeaders) "")
                    else if method == Http.methodHead
                        then respond (Wai.responseLBS Http.status200 headers "")
                        else do
                            -- Wai.responseFile は String ベースの FilePath のみ受け付けるため境界でデコードする
                            eFilePath <- try (OS.decodeFS filePath) :: IO (Either IOException FilePath)
                            case eFilePath of
                                Left _        -> respond notFoundResponse
                                Right rawPath -> respond (Wai.responseFile Http.status200 headers rawPath Nothing)
  where
    computeFileETag :: OS.OsPath -> IO (Maybe ByteString)
    computeFileETag path = do
        eMeta <- try ((,) <$> Dir.getFileSize path <*> Dir.getModificationTime path)
            :: IO (Either IOException (Integer, UTCTime))
        pure $ case eMeta of
            Left _            -> Nothing
            Right (sz, mtime) ->
                let micros :: Integer
                    micros = floor (utcTimeToPOSIXSeconds mtime * 1000000)
                in  Just (formatWeakETag sz micros)
    method :: Http.Method
    method = Wai.requestMethod req

    isApiPath :: [Text] -> Bool
    isApiPath ("api" : _) = True
    isApiPath _           = False

    notFoundResponse :: Wai.Response
    notFoundResponse = Wai.responseLBS
        Http.status404
        [ (Http.hContentType, "text/plain; charset=utf-8")
        , ("X-Content-Type-Options", "nosniff")
        ]
        "Not Found"

    methodNotAllowedResponse :: Wai.Response
    methodNotAllowedResponse = Wai.responseLBS
        Http.status405
        [ (Http.hContentType, "text/plain; charset=utf-8")
        , ("Allow", "GET, HEAD")
        , ("X-Content-Type-Options", "nosniff")
        ]
        "Method Not Allowed"

-- | リクエストのパスセグメント列が文書ディープリンクルート (@/documents/<docId>@ または末尾スラッシュ付き) に
-- 一致するかを判定する。ID 検証には 'Common.Document.mkDocumentId'（ASCII 英数字・@-@・@_@、1〜64 文字）を用い、
-- Apache @.htaccess@ のフォールバック受理境界と一致させる。
isDocumentRouteSegments :: [Text] -> Bool
isDocumentRouteSegments ["documents", rawId]     = isRight (mkDocumentId rawId)
isDocumentRouteSegments ["documents", rawId, ""] = isRight (mkDocumentId rawId)
isDocumentRouteSegments _                        = False

-- | リクエストのパスセグメント列を安全に検証し、配信ルート配下の正規化済みファイルパスへ解決する。
-- ルートパス (@[]@) および実在ファイルのない文書ディープリンクルート (@/documents/<docId>@) は
-- @index.html@ へマップする。不正セグメント・ディレクトリ外脱出・非存在ファイルは 'Nothing' を返す。
resolveStaticAssetPath :: OS.OsPath -> [Text] -> IO (Maybe OS.OsPath)
resolveStaticAssetPath rootDir rawSegments = do
    eRootCanon <- try (Dir.canonicalizePath rootDir) :: IO (Either IOException OS.OsPath)
    case eRootCanon of
        Left _          -> pure Nothing
        Right rootCanon -> do
            mDirect <- case sanitizeSegments rawSegments of
                Nothing            -> pure Nothing
                Just cleanSegments -> resolveCleanSegments rootCanon cleanSegments
            case mDirect of
                Just found -> pure (Just found)
                Nothing
                    | isDocumentRouteSegments rawSegments ->
                        resolveCleanSegments rootCanon ["index.html"]
                    | otherwise ->
                        pure Nothing
  where
    resolveCleanSegments :: OS.OsPath -> [Text] -> IO (Maybe OS.OsPath)
    resolveCleanSegments rootCanon cleanSegments = do
        eRelPaths <- traverse encodeSegment cleanSegments
        case sequence eRelPaths of
            Left _        -> pure Nothing
            Right relSegs -> do
                let candidate :: OS.OsPath
                    candidate = foldl' (OS.</>) rootCanon relSegs
                exists <- Dir.doesFileExist candidate
                if not exists
                    then pure Nothing
                    else do
                        eCanon <- try (Dir.canonicalizePath candidate) :: IO (Either IOException OS.OsPath)
                        case eCanon of
                            Left _      -> pure Nothing
                            Right canon ->
                                if isContainedIn rootCanon canon && isSafeCanonicalTarget rootCanon canon
                                    then pure (Just canon)
                                    else pure Nothing

    sanitizeSegments :: [Text] -> Maybe [Text]
    sanitizeSegments []   = Just ["index.html"]
    sanitizeSegments [""] = Just ["index.html"]
    sanitizeSegments segs
        | all isSafeSegment segs && not (isSensitiveFileName (lastSegment segs)) = Just segs
        | otherwise                                                              = Nothing

    lastSegment :: [Text] -> Text
    lastSegment []       = ""
    lastSegment [x]      = x
    lastSegment (_ : xs) = lastSegment xs

    isSafeSegment :: Text -> Bool
    isSafeSegment seg =
        not (Txt.null seg)
            && not (Txt.isPrefixOf "." seg)
            && not (Txt.any isForbiddenChar seg)

    isForbiddenChar :: Char -> Bool
    isForbiddenChar ch =
        Char.isControl ch || ch == '/' || ch == '\\'

    -- 防御的措置として、ドットファイルおよび CGI・SQLite・バックアップ系拡張子の静的配信を拒否する。
    isSensitiveFileName :: Text -> Bool
    isSensitiveFileName rawName =
        let lowerName :: Text
            lowerName = Txt.toLower rawName
        in  Txt.isPrefixOf "." lowerName
                || any (`Txt.isSuffixOf` lowerName) sensitiveFileSuffixes

    sensitiveFileSuffixes :: [Text]
    sensitiveFileSuffixes =
        [ ".cgi"
        , ".sqlite"
        , ".sqlite-wal"
        , ".sqlite-shm"
        , ".sqlite-journal"
        , ".sqlite3"
        , ".sqlite3-wal"
        , ".sqlite3-shm"
        , ".sqlite3-journal"
        , ".db"
        , ".db-wal"
        , ".db-shm"
        , ".db-journal"
        , ".bak"
        , ".swp"
        ]

    -- シンボリックリンク解決後の実ファイル名・相対ディレクトリにもドットファイルや機密拡張子が含まれないことを検証する。
    isSafeCanonicalTarget :: OS.OsPath -> OS.OsPath -> Bool
    isSafeCanonicalTarget base target =
        let baseLen :: Int
            baseLen = length (OS.splitDirectories base)

            relParts :: [OS.OsPath]
            relParts = drop baseLen (OS.splitDirectories target)

            decodedParts :: Maybe [Text]
            decodedParts = traverse decodePart relParts
        in  case decodedParts of
                Nothing    -> False
                Just []    -> False
                Just parts ->
                    not (any (Txt.isPrefixOf ".") parts)
                        && not (isSensitiveFileName (lastSegment parts))

    decodePart :: OS.OsPath -> Maybe Text
    decodePart p = case OS.decodeUtf p of
        Left _  -> Nothing
        Right s -> Just (Txt.dropWhileEnd (\ ch -> ch == '/' || ch == '\\') (Txt.pack s))

    -- WAI の pathInfo は Text セグメントで渡されるため、境界で OsPath へエンコードする
    encodeSegment :: Text -> IO (Either IOException OS.OsPath)
    encodeSegment seg = try (OS.encodeFS (Txt.unpack seg))

    isContainedIn :: OS.OsPath -> OS.OsPath -> Bool
    isContainedIn base target =
        let baseParts :: [OS.OsPath]
            baseParts = OS.splitDirectories base

            targetParts :: [OS.OsPath]
            targetParts = OS.splitDirectories target
        in  length targetParts > length baseParts
                && take (length baseParts) targetParts == baseParts

-- | 静的ファイルの拡張子からブラウザ向けの安全な @Content-Type@ を判定する。
-- WebAssembly ストリーミングコンパイル (@WebAssembly.instantiateStreaming@) に必須な @application/wasm@ を明示する。
contentTypeForOsPath :: OS.OsPath -> ByteString
contentTypeForOsPath path =
    -- 拡張子の大文字・小文字正規化と MIME マップ照合のため UTF-8 デコード境界を経由する
    case OS.decodeUtf (OS.takeExtension path) of
        Left _    -> "application/octet-stream"
        Right ext -> case Txt.toLower (Txt.pack ext) of
            ".html"        -> "text/html; charset=utf-8"
            ".htm"         -> "text/html; charset=utf-8"
            ".js"          -> "text/javascript; charset=utf-8"
            ".mjs"         -> "text/javascript; charset=utf-8"
            ".css"         -> "text/css; charset=utf-8"
            ".wasm"        -> "application/wasm"
            ".json"        -> "application/json; charset=utf-8"
            ".webmanifest" -> "application/manifest+json; charset=utf-8"
            ".svg"         -> "image/svg+xml"
            ".png"         -> "image/png"
            ".ico"         -> "image/x-icon"
            ".txt"         -> "text/plain; charset=utf-8"
            _              -> "application/octet-stream"

-- | 静的アセットに付与する @Cache-Control@ ヘッダ値を返す。
-- @sw.js@・HTML・Web App Manifest はブラウザの再検証を妨げないよう @no-cache@ とする。
-- 現行アセットはファイル名にコンテンツハッシュを含まないため、その他アセットも更新漏れ防止を優先し @no-cache@ を返す（オフライン高速起動は Service Worker のバージョン付きキャッシュが担う）。
cacheControlForOsPath :: OS.OsPath -> ByteString
cacheControlForOsPath path =
    case OS.decodeUtf (OS.takeFileName path) of
        Right "sw.js" -> "no-cache"
        _             -> case OS.decodeUtf (OS.takeExtension path) of
            Right ext -> case Txt.toLower (Txt.pack ext) of
                ".html"        -> "no-cache"
                ".htm"         -> "no-cache"
                ".webmanifest" -> "no-cache"
                _              -> "no-cache"
            Left _    -> "no-cache"

-- | ファイルサイズと更新日時 (マイクロ秒) から Weak @ETag@ ヘッダ値を生成する。
formatWeakETag :: Integer -> Integer -> ByteString
formatWeakETag fileSize mtimeMicros =
    BS8.pack ("W/\"" <> show fileSize <> "-" <> show mtimeMicros <> "\"")

-- | @If-None-Match@ ヘッダ値が指定した @ETag@ と一致するかを RFC 9110 の弱比較で判定する。
matchesIfNoneMatch :: ByteString -> ByteString -> Bool
matchesIfNoneMatch targetEtag rawHeader =
    let normalizedTarget :: ByteString
        normalizedTarget = stripWeakPrefix (trimSpace targetEtag)

        candidates :: [ByteString]
        candidates = map trimSpace (BS8.split ',' rawHeader)
    in  any (\ cand -> cand == "*" || stripWeakPrefix cand == normalizedTarget) candidates
  where
    trimSpace :: ByteString -> ByteString
    trimSpace = BS8.dropWhileEnd Char.isSpace . BS8.dropWhile Char.isSpace

    stripWeakPrefix :: ByteString -> ByteString
    stripWeakPrefix bs
        | BS8.isPrefixOf "W/" bs = BS8.drop 2 bs
        | otherwise              = bs
