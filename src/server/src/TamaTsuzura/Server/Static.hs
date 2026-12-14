{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Static
    ( CachedStaticRoot
    , cachedCanonicalRoot
    , prepareStaticRoot
    , mkStaticFilesMiddleware
    , staticFilesMiddleware
    , staticFilesMiddlewareWithRoot
    , resolveStaticAssetPath
    , resolveStaticAssetPathFromCanon
    , isDocumentRouteSegments
    , isSharedRouteSegments
    , isContentHashedOsPath
    , isPrecompressibleOsPath
    , PrecompressedEncoding(..)
    , encodingHeaderValue
    , encodingSidecarSuffix
    , negotiateAcceptEncoding
    , contentTypeForOsPath
    , cacheControlForOsPath
    , formatWeakETag
    , formatWeakETagForEncoding
    , matchesIfNoneMatch
    ) where

import           Control.Applicative             ((<|>))
import           Control.Exception               (IOException, try)
import           Data.ByteString                 (ByteString)
import qualified Data.ByteString.Char8           as BS8
import qualified Data.Char                       as Char
import           Data.Either                     (fromRight, isRight)
import           Data.IORef                      (atomicWriteIORef, newIORef, readIORef)
import           Data.List                       (sortBy)
import           Data.Maybe                      (fromMaybe, isJust, mapMaybe)
import           Data.Ord                        (Down(..), comparing)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Data.Time.Clock.POSIX           (utcTimeToPOSIXSeconds)
import qualified Network.HTTP.Types              as Http
import qualified Network.Wai                     as Wai
import qualified System.Directory.OsPath         as Dir
import qualified System.OsPath                   as OS
import           TamaTsuzura.Common.Document     (mkDocumentId)
import           TamaTsuzura.Common.Share        (mkShareToken)

-- | 静的アセット配信時に選択される事前圧縮エンコーディング種別。
data PrecompressedEncoding
    = EncodingIdentity
      -- ^ 非圧縮の原本ファイル
    | EncodingGzip
      -- ^ 事前圧縮 @.gz@ サイドカー
    | EncodingBrotli
      -- ^ 事前圧縮 @.br@ サイドカー
    deriving (Eq, Ord, Show)

-- | 事前圧縮エンコーディングに対応する @Content-Encoding@ ヘッダ値。
-- 非圧縮 ('EncodingIdentity') は 'Nothing' を返す。
encodingHeaderValue :: PrecompressedEncoding -> Maybe ByteString
encodingHeaderValue EncodingIdentity = Nothing
encodingHeaderValue EncodingGzip     = Just "gzip"
encodingHeaderValue EncodingBrotli   = Just "br"

-- | 事前圧縮エンコーディングに対応するサイドカーファイル拡張子。
encodingSidecarSuffix :: PrecompressedEncoding -> Maybe String
encodingSidecarSuffix EncodingIdentity = Nothing
encodingSidecarSuffix EncodingGzip     = Just ".gz"
encodingSidecarSuffix EncodingBrotli   = Just ".br"

-- | ファイル名が 12 桁の小文字 16 進コンテンツハッシュを含むイミュータブル対象アセット
-- （@<name>.<12hex>.{js,mjs,css,wasm}@）かを判定する。
isContentHashedOsPath :: OS.OsPath -> Bool
isContentHashedOsPath path =
    case OS.decodeUtf (OS.takeFileName path) of
        Left _     -> False
        Right name ->
            let txt :: Text
                txt = Txt.pack name

                ext :: Text
                ext = Txt.toLower (Txt.pack (fromRight "" (OS.decodeUtf (OS.takeExtension path))))
            in  ext `elem` [".js", ".mjs", ".css", ".wasm"] && hasHex12Stem txt ext
  where
    hasHex12Stem :: Text -> Text -> Bool
    hasHex12Stem fullName ext =
        let stem :: Text
            stem = Txt.dropEnd (Txt.length ext) fullName

            (prefix, dotHash) = Txt.breakOnEnd "." stem
        in  Txt.length prefix > 1
                && Txt.length dotHash == 12
                && Txt.all isLowerHex dotHash

    isLowerHex :: Char -> Bool
    isLowerHex c = Char.isDigit c || (c >= 'a' && c <= 'f')

-- | 静的アセットが事前圧縮サイドカー（@.br@ / @.gz@）交渉対象かを判定する。
-- @index.html@ や @sw.js@、既圧縮のバイナリ画像等は対象外とする。
isPrecompressibleOsPath :: OS.OsPath -> Bool
isPrecompressibleOsPath path =
    case OS.decodeUtf (OS.takeFileName path) of
        Left _             -> False
        Right "sw.js"      -> False
        Right "index.html" -> False
        Right _            ->
            case OS.decodeUtf (OS.takeExtension path) of
                Left _    -> False
                Right ext -> Txt.toLower (Txt.pack ext) `elem`
                    [ ".wasm"
                    , ".js"
                    , ".mjs"
                    , ".css"
                    , ".svg"
                    , ".webmanifest"
                    ]

-- | RFC 9110 §12.5.3 に従って @Accept-Encoding@ ヘッダを解析し、利用可能な事前圧縮サイドカー
-- （@hasBr@ / @hasGz@）から最適なエンコーディングを選択する。
-- @q=0@ で明示拒否されたエンコーディングは選択せず、明示的な @identity;q=...@ 優先指定を尊重しつつ、
-- 同一品質値では Brotli > Gzip > Identity の順で優先する。
negotiateAcceptEncoding :: Bool -> Bool -> Maybe ByteString -> PrecompressedEncoding
negotiateAcceptEncoding _ _ Nothing = EncodingIdentity
negotiateAcceptEncoding hasBr hasGz (Just rawHeader) =
    let parsed :: [(ByteString, Int)]
        parsed = mapMaybe parseEntry (BS8.split ',' rawHeader)

        lookupExactQ :: ByteString -> Maybe Int
        lookupExactQ name =
            case [q | (tok, q) <- parsed, tok == name] of
                []       -> Nothing
                qs@(_:_) -> Just (minimum qs)

        wildcardQ :: Int
        wildcardQ = fromMaybe 0 (lookupExactQ "*")

        brQ :: Int
        brQ
            | not hasBr = 0
            | otherwise = fromMaybe wildcardQ (lookupExactQ "br")

        gzQ :: Int
        gzQ
            | not hasGz = 0
            | otherwise = fromMaybe wildcardQ (lookupExactQ "gzip" <|> lookupExactQ "x-gzip")

        mIdentityQ :: Maybe Int
        mIdentityQ = lookupExactQ "identity"

        candidates :: [(PrecompressedEncoding, Int, Int)]
        candidates =
            [ (EncodingBrotli, brQ, 2) | brQ > 0 ]
                <> [ (EncodingGzip, gzQ, 1) | gzQ > 0 ]
                <> [ (EncodingIdentity, idQ, 0) | Just idQ <- [mIdentityQ], idQ > 0 ]
    in  case sortBy (comparing (\ (_, q, prio) -> (Down q, Down prio))) candidates of
            ((enc, _, _) : _) -> enc
            []                -> EncodingIdentity
  where
    parseEntry :: ByteString -> Maybe (ByteString, Int)
    parseEntry rawItem =
        case BS8.split ';' rawItem of
            []               -> Nothing
            (rawTok : params) ->
                let tok :: ByteString
                    tok = BS8.map Char.toLower (trimBs rawTok)
                in  if BS8.null tok
                        then Nothing
                        else Just (tok, parseQuality params)

    parseQuality :: [ByteString] -> Int
    parseQuality []       = 1000
    parseQuality (p : ps) =
        let trimmed :: ByteString
            trimmed = trimBs p
        in  case BS8.break (== '=') trimmed of
                (k, rest)
                    | BS8.map Char.toLower (trimBs k) == "q" && not (BS8.null rest) ->
                        parseQValue (trimBs (BS8.drop 1 rest))
                    | otherwise ->
                        parseQuality ps

    -- 0.000〜1.000 を整数 0〜1000 へ変換する（不正値は 0 扱い）。
    parseQValue :: ByteString -> Int
    parseQValue val
        | val `elem` ["1", "1.", "1.0", "1.00", "1.000"] = 1000
        | val == "0" || val == "0."                      = 0
        | BS8.isPrefixOf "0." val =
            let frac :: String
                frac = BS8.unpack (BS8.drop 2 val)
            in  if not (null frac) && length frac <= 3 && all Char.isDigit frac
                    then readMilli frac
                    else 0
        | otherwise = 0

    readMilli :: String -> Int
    readMilli digits =
        let padded :: String
            padded = take 3 (digits <> "000")
        in  foldl' (\ acc ch -> acc * 10 + (Char.ord ch - Char.ord '0')) 0 padded

    trimBs :: ByteString -> ByteString
    trimBs = BS8.dropWhileEnd Char.isSpace . BS8.dropWhile Char.isSpace

-- | 起動時に正規化済みの静的アセット配信ルートおよび事前エンコード済み圧縮サイドカー拡張子。
-- Warp 常駐運用でリクエストごとに @canonicalizePath rootDir@ を再実行する無駄な I/O を排除する。
data CachedStaticRoot = CachedStaticRoot
    { canonicalRoot :: !OS.OsPath
      -- ^ 正規化済み配信ルートディレクトリパス
    , brSuffix      :: !OS.OsPath
      -- ^ 事前エンコード済み @.br@ 拡張子
    , gzSuffix      :: !OS.OsPath
      -- ^ 事前エンコード済み @.gz@ 拡張子
    } deriving (Eq, Show)

-- | 'CachedStaticRoot' が保持する正規化済みルートパスを返す。
cachedCanonicalRoot :: CachedStaticRoot -> OS.OsPath
cachedCanonicalRoot root = root.canonicalRoot

-- | 指定ディレクトリが存在する場合に正規化パスおよび圧縮サイドカー拡張子を事前解決して返す。
-- 非存在ディレクトリ時は 'Nothing' を返し、起動後に生成されたディレクトリの遅延解決を妨げない。
prepareStaticRoot :: OS.OsPath -> IO (Maybe CachedStaticRoot)
prepareStaticRoot rootDir = do
    exists <- Dir.doesDirectoryExist rootDir
    if not exists
        then pure Nothing
        else do
            eRootCanon <- try (Dir.canonicalizePath rootDir) :: IO (Either IOException OS.OsPath)
            eBrSuffix  <- try (OS.encodeFS ".br") :: IO (Either IOException OS.OsPath)
            eGzSuffix  <- try (OS.encodeFS ".gz") :: IO (Either IOException OS.OsPath)
            pure $ case (eRootCanon, eBrSuffix, eGzSuffix) of
                (Right rootCanon, Right brSuf, Right gzSuf) ->
                    Just CachedStaticRoot
                        { canonicalRoot = rootCanon
                        , brSuffix      = brSuf
                        , gzSuffix      = gzSuf
                        }
                _ -> Nothing

-- | 配信ルートの正規化パスを起動時に 1 回キャッシュする Warp 向け静的アセット配信ミドルウェアを構築する。
-- ルートが起動時に未存在だった場合のみ初回アクセス成功時に遅延キャッシュし、以降は
-- リクエストごとの @canonicalizePath rootDir@ をゼロにする (各対象ファイルおよびサイドカーの
-- シンボリックリンク・トラバーサル containment 検証は毎リクエスト厳格に維持する)。
mkStaticFilesMiddleware :: OS.OsPath -> IO Wai.Middleware
mkStaticFilesMiddleware rootDir = do
    mInitial <- prepareStaticRoot rootDir
    cacheRef <- newIORef mInitial
    let loadRoot :: IO (Maybe CachedStaticRoot)
        loadRoot = do
            mCached <- readIORef cacheRef
            case mCached of
                Just cached -> pure (Just cached)
                Nothing     -> do
                    mResolved <- prepareStaticRoot rootDir
                    case mResolved of
                        Just cached -> do
                            atomicWriteIORef cacheRef (Just cached)
                            pure (Just cached)
                        Nothing ->
                            pure Nothing
    pure (staticFilesMiddlewareWithRoot loadRoot)

-- | Warp 開発・スタンドアロン運用時に静的アセット (@dist/web/@ 等) を配信するミドルウェア。
-- @/api@ および @/api/...@ へのリクエストは一切介入せず内側の REST API アプリへ委譲する。
-- パストラバーサルおよびシンボリックリンクによるルート外脱出を厳格に拒否し、
-- @Accept-Encoding@ に応じた事前圧縮サイドカー (@.br@ / @.gz@) 配信、ハッシュ付きアセットの
-- @immutable@ 長期キャッシュ、および @ETag@ / @If-None-Match@ による @304 Not Modified@ に対応する。
-- 起動時キャッシュを有効にする場合は 'mkStaticFilesMiddleware' を用いる。
staticFilesMiddleware :: OS.OsPath -> Wai.Middleware
staticFilesMiddleware rootDir = staticFilesMiddlewareWithRoot (prepareStaticRoot rootDir)

-- | キャッシュ済みルート供給関数を受け取る静的アセット配信ミドルウェア本体。
staticFilesMiddlewareWithRoot :: IO (Maybe CachedStaticRoot) -> Wai.Middleware
staticFilesMiddlewareWithRoot loadStaticRoot apiApp req respond
    | isApiPath (Wai.pathInfo req) = apiApp req respond
    | method /= Http.methodGet && method /= Http.methodHead =
        respond methodNotAllowedResponse
    | otherwise = do
        mRoot <- loadStaticRoot
        case mRoot of
            Nothing ->
                respond notFoundResponse
            Just staticRoot -> do
                mTarget <- resolveStaticAssetPathFromCanon staticRoot.canonicalRoot (Wai.pathInfo req)
                case mTarget of
                    Nothing ->
                        respond notFoundResponse
                    Just filePath -> do
                        let mCombinedAcceptEnc :: Maybe ByteString
                            mCombinedAcceptEnc =
                                case [v | (k, v) <- Wai.requestHeaders req, k == Http.hAcceptEncoding] of
                                    []   -> Nothing
                                    vals -> Just (BS8.intercalate ", " vals)
                        (chosenEnc, servedPath, hasAnyCompressed) <-
                            resolveNegotiatedVariant staticRoot filePath mCombinedAcceptEnc
                        mMeta <- readFileMeta servedPath
                        let mime :: ByteString
                            mime = contentTypeForOsPath filePath

                            cacheControl :: ByteString
                            cacheControl = cacheControlForOsPath filePath

                            mEtag :: Maybe ByteString
                            mEtag = fmap (uncurry (formatWeakETagForEncoding chosenEnc)) mMeta

                            etagHeaders :: Http.ResponseHeaders
                            etagHeaders = case mEtag of
                                Just etag -> [("ETag", etag)]
                                Nothing   -> []

                            encodingHeaders :: Http.ResponseHeaders
                            encodingHeaders = case encodingHeaderValue chosenEnc of
                                Just encVal -> [(Http.hContentEncoding, encVal)]
                                Nothing     -> []

                            varyHeaders :: Http.ResponseHeaders
                            varyHeaders =
                                [ (Http.hVary, "Accept-Encoding")
                                | hasAnyCompressed || isPrecompressibleOsPath filePath
                                ]

                            swScopeHeaders :: Http.ResponseHeaders
                            swScopeHeaders =
                                case OS.decodeUtf (OS.takeFileName filePath) of
                                    Right "sw.js" -> [("Service-Worker-Allowed", "/")]
                                    _             -> []

                            headLengthHeaders :: Http.ResponseHeaders
                            headLengthHeaders = case mMeta of
                                Just (sz, _) -> [(Http.hContentLength, BS8.pack (show sz))]
                                Nothing      -> []

                            robotsHeaders :: Http.ResponseHeaders
                            robotsHeaders
                                | isSharedRouteSegments (Wai.pathInfo req) = [("X-Robots-Tag", "noindex, nofollow")]
                                | otherwise                                = []

                            baseHeaders :: Http.ResponseHeaders
                            baseHeaders =
                                [ (Http.hContentType, mime)
                                , (Http.hCacheControl, cacheControl)
                                , ("X-Content-Type-Options", "nosniff")
                                ] <> encodingHeaders <> varyHeaders <> swScopeHeaders <> robotsHeaders <> etagHeaders

                            notModifiedHeaders :: Http.ResponseHeaders
                            notModifiedHeaders =
                                (Http.hCacheControl, cacheControl) : encodingHeaders <> varyHeaders <> swScopeHeaders <> robotsHeaders <> etagHeaders

                            isNotModified :: Bool
                            isNotModified = case (mEtag, lookup Http.hIfNoneMatch (Wai.requestHeaders req)) of
                                (Just etag, Just inm) -> matchesIfNoneMatch etag inm
                                _                     -> False
                        if isNotModified
                            then respond (Wai.responseLBS Http.status304 notModifiedHeaders "")
                            else if method == Http.methodHead
                                then respond (Wai.responseLBS Http.status200 (baseHeaders <> headLengthHeaders) "")
                                else do
                                    -- Wai.responseFile は String ベースの FilePath のみ受け付けるため境界でデコードする
                                    eFilePath <- try (OS.decodeFS servedPath) :: IO (Either IOException FilePath)
                                    case eFilePath of
                                        Left _        -> respond notFoundResponse
                                        Right rawPath -> respond (Wai.responseFile Http.status200 baseHeaders rawPath Nothing)
  where
    readFileMeta :: OS.OsPath -> IO (Maybe (Integer, Integer))
    readFileMeta path = do
        eMeta <- try ((,) <$> Dir.getFileSize path <*> Dir.getModificationTime path)
            :: IO (Either IOException (Integer, UTCTime))
        pure $ case eMeta of
            Left _            -> Nothing
            Right (sz, mtime) -> Just (sz, floor (utcTimeToPOSIXSeconds mtime * 1000000))

    resolveNegotiatedVariant ::
           CachedStaticRoot
        -> OS.OsPath
        -> Maybe ByteString
        -> IO (PrecompressedEncoding, OS.OsPath, Bool)
    resolveNegotiatedVariant staticRoot basePath mAcceptEnc
        | not (isPrecompressibleOsPath basePath) =
            pure (EncodingIdentity, basePath, False)
        | otherwise = do
            mBrPath <- resolveSafeSidecar staticRoot.canonicalRoot basePath staticRoot.brSuffix
            mGzPath <- resolveSafeSidecar staticRoot.canonicalRoot basePath staticRoot.gzSuffix
            let hasBr :: Bool
                hasBr = isJust mBrPath

                hasGz :: Bool
                hasGz = isJust mGzPath

                chosen :: PrecompressedEncoding
                chosen = negotiateAcceptEncoding hasBr hasGz mAcceptEnc
            pure $ case (chosen, mBrPath, mGzPath) of
                (EncodingBrotli, Just brP, _) -> (EncodingBrotli, brP, True)
                (EncodingGzip, _, Just gzP)   -> (EncodingGzip, gzP, True)
                _                             -> (EncodingIdentity, basePath, hasBr || hasGz)

    resolveSafeSidecar :: OS.OsPath -> OS.OsPath -> OS.OsPath -> IO (Maybe OS.OsPath)
    resolveSafeSidecar rootCanon basePath suffixOs = do
        let candidate :: OS.OsPath
            candidate = basePath <> suffixOs
        exists <- Dir.doesFileExist candidate
        if not exists
            then pure Nothing
            else do
                eCanon <- try (Dir.canonicalizePath candidate) :: IO (Either IOException OS.OsPath)
                pure $ case eCanon of
                    Right canon
                        | isContainedIn rootCanon canon && isSafeCanonicalTarget rootCanon canon ->
                            Just canon
                    _ ->
                        Nothing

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

-- | リクエストのパスセグメント列が読み取り専用公開共有ルート (@/shared/<token>@ または末尾スラッシュ付き) に
-- 一致するかを判定する。トークン検証には 'Common.Share.mkShareToken'（32〜128 文字の URL セーフ ASCII）を用い、
-- Apache @.htaccess@ のフォールバック受理境界と一致させる。
isSharedRouteSegments :: [Text] -> Bool
isSharedRouteSegments ["shared", rawTok]     = isRight (mkShareToken rawTok)
isSharedRouteSegments ["shared", rawTok, ""] = isRight (mkShareToken rawTok)
isSharedRouteSegments _                      = False

-- | リクエストのパスセグメント列を安全に検証し、配信ルート配下の正規化済みファイルパスへ解決する。
-- ルートパス (@[]@) および実在ファイルのない文書ディープリンクルート (@/documents/<docId>@) ならびに
-- 公開共有ルート (@/shared/<token>@) は @index.html@ へマップする。不正セグメント・ディレクトリ外脱出・非存在ファイルは 'Nothing' を返す。
resolveStaticAssetPath :: OS.OsPath -> [Text] -> IO (Maybe OS.OsPath)
resolveStaticAssetPath rootDir rawSegments = do
    eRootCanon <- try (Dir.canonicalizePath rootDir) :: IO (Either IOException OS.OsPath)
    case eRootCanon of
        Left _          -> pure Nothing
        Right rootCanon -> resolveStaticAssetPathFromCanon rootCanon rawSegments

-- | 事前正規化済みの配信ルートパス @rootCanon@ を用いて、リクエストパスセグメント列を安全に解決する。
-- @canonicalizePath rootDir@ の再実行を行わずに、対象ファイルの正規化とルート内包・機密ファイル検証を実施する。
resolveStaticAssetPathFromCanon :: OS.OsPath -> [Text] -> IO (Maybe OS.OsPath)
resolveStaticAssetPathFromCanon rootCanon rawSegments = do
    mDirect <- case sanitizeSegments rawSegments of
        Nothing            -> pure Nothing
        Just cleanSegments -> resolveCleanSegments cleanSegments
    case mDirect of
        Just found -> pure (Just found)
        Nothing
            | isDocumentRouteSegments rawSegments || isSharedRouteSegments rawSegments ->
                resolveCleanSegments ["index.html"]
            | otherwise ->
                pure Nothing
  where
    resolveCleanSegments :: [Text] -> IO (Maybe OS.OsPath)
    resolveCleanSegments cleanSegments = do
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

    isSafeSegment :: Text -> Bool
    isSafeSegment seg =
        not (Txt.null seg)
            && not (Txt.isPrefixOf "." seg)
            && not (Txt.any isForbiddenChar seg)

    isForbiddenChar :: Char -> Bool
    isForbiddenChar ch =
        Char.isControl ch || ch == '/' || ch == '\\'

    -- WAI の pathInfo は Text セグメントで渡されるため、境界で OsPath へエンコードする
    encodeSegment :: Text -> IO (Either IOException OS.OsPath)
    encodeSegment seg = try (OS.encodeFS (Txt.unpack seg))

lastSegment :: [Text] -> Text
lastSegment []       = ""
lastSegment [x]      = x
lastSegment (_ : xs) = lastSegment xs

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
  where
    decodePart :: OS.OsPath -> Maybe Text
    decodePart p = case OS.decodeUtf p of
        Left _  -> Nothing
        Right s -> Just (Txt.dropWhileEnd (\ ch -> ch == '/' || ch == '\\') (Txt.pack s))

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
-- @sw.js@・HTML・Web App Manifest およびハッシュ非付与コードアセットは再検証漏れ防止のため @no-cache@ とし、
-- アイコン画像 (@.png@ / @.ico@ / @.svg@) には 1 日キャッシュ (@public, max-age=86400@)、
-- 12 桁のコンテンツハッシュを含む JS / CSS / Wasm アセットへは長期イミュータブルキャッシュを付与する。
cacheControlForOsPath :: OS.OsPath -> ByteString
cacheControlForOsPath path
    | isContentHashedOsPath path = "public, max-age=31536000, immutable"
    | isCacheableIconOsPath path = "public, max-age=86400"
    | otherwise                  = "no-cache"

isCacheableIconOsPath :: OS.OsPath -> Bool
isCacheableIconOsPath path =
    case OS.decodeUtf (OS.takeExtension path) of
        Left _    -> False
        Right ext -> case Txt.toLower (Txt.pack ext) of
            ".png" -> True
            ".ico" -> True
            ".svg" -> True
            _      -> False

-- | ファイルサイズと更新日時 (マイクロ秒) から Weak @ETag@ ヘッダ値を生成する。
formatWeakETag :: Integer -> Integer -> ByteString
formatWeakETag = formatWeakETagForEncoding EncodingIdentity

-- | エンコーディング表現ごとに一意な Weak @ETag@ ヘッダ値を生成する（RFC 9110 §8.8.3.3 準拠）。
formatWeakETagForEncoding :: PrecompressedEncoding -> Integer -> Integer -> ByteString
formatWeakETagForEncoding enc fileSize mtimeMicros =
    let suffix :: String
        suffix = case enc of
            EncodingIdentity -> ""
            EncodingGzip     -> "-gzip"
            EncodingBrotli   -> "-br"
    in  BS8.pack ("W/\"" <> show fileSize <> "-" <> show mtimeMicros <> suffix <> "\"")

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
