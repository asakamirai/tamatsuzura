{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Ffi
    ( -- * 統一 JSFFI 結果エンベロープ
      FfiError(..)
    , decodeFfiEnvelope
    , decodeFfiEnvelopeWithLegacy
    , decodeFfiUnit
      -- * Fetch JSFFI 型・純粋エンコード/デコード
    , RawFetchResult(..)
    , defaultFetchTimeoutMs
    , encodeFetchOptionsJson
    , encodeFetchMetaJson
    , decodeFetchResultJson
    , decodeFetchEnvelope
      -- * ブラウザ JSFFI エンドポイント
    , fetchRaw
    , discardBootPrefetch
    , readConfiguredApiBaseUrl
    , readConfiguredAppBasePath
    , readDerivedAppBasePath
    , readLocationPathname
    , readLocationOrigin
    , pushBrowserPath
    , replaceBrowserPath
    , setDocumentTitle
    , delayMs
    , scrollElementIntoViewById
      -- * 通知トースト自動消去タイマー JSFFI
    , startNoticeTimer
    , pauseNoticeTimer
    , resumeNoticeTimer
    , cancelNoticeTimer
    , noticeEventsSub
      -- * ビルド・デプロイ診断・Service Worker 稼働状態 JSFFI
    , ClientBuildInfo(..)
    , emptyClientBuildInfo
    , decodeClientBuildInfoJson
    , ServiceWorkerStatus(..)
    , emptyServiceWorkerStatus
    , decodeServiceWorkerStatusJson
    , SwUpdateOutcome(..)
    , SwUpdateCheckResult(..)
    , decodeSwUpdateCheckResultJson
    , CacheRebuildOutcome(..)
    , CacheRebuildResult(..)
    , decodeCacheRebuildResultJson
    , readClientBuildInfo
    , readServiceWorkerStatus
    , checkServiceWorkerUpdate
    , rebuildAppCache
    ) where

import           Control.Applicative   ((<|>))
import           Data.Aeson            (FromJSON(..), ToJSON(..))
import qualified Data.Aeson            as Aeson
import qualified Data.Aeson.Key        as AesonKey
import qualified Data.Aeson.Types      as AesonTypes
import           Data.ByteString       (ByteString)
import qualified Data.ByteString.Lazy  as LazyBS
import           Data.Maybe            (fromMaybe)
import           Data.Text             (Text)
import qualified Data.Text             as Txt
import qualified Data.Text.Encoding    as TxtEnc
import           Miso.Effect           (Sub)
import           Text.Read             (readMaybe)
#ifdef WASM
import           Control.Exception     (evaluate)
import           GHC.Wasm.Prim         (JSVal)
import           Miso.DSL              (fromJSVal, toJSVal)
import           Miso.FFI              (asyncCallback1)
#endif

-- | 統一 JSFFI 結果エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) の失敗詳細。
data FfiError = FfiError
    { code    :: !Text
      -- ^ 機械判読用のエラーコード
    , message :: !Text
      -- ^ エラー詳細メッセージ
    } deriving (Eq)

-- | 統一 JSFFI 結果エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) を純粋にデコードする。
decodeFfiEnvelope :: FromJSON a => Text -> Either FfiError a
decodeFfiEnvelope rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            Left FfiError
                { code    = "malformed_payload"
                , message = Txt.pack parseErr
                }
        Right val ->
            case AesonTypes.parseEither parseEnvelope val of
                Left parseErr ->
                    Left FfiError
                        { code    = "malformed_payload"
                        , message = Txt.pack parseErr
                        }
                Right res -> res
  where
    parseEnvelope :: FromJSON a => Aeson.Value -> AesonTypes.Parser (Either FfiError a)
    parseEnvelope = Aeson.withObject "FfiEnvelope" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then Right <$> (obj Aeson..: "data")
            else do
                errCode <- obj Aeson..:? "code" Aeson..!= "unknown_error"
                mMsg    <- obj Aeson..:? "message"
                mLegacy <- obj Aeson..:? "error"
                let detail :: Text
                    detail = fromMaybe "Unknown JSFFI error" (mMsg <|> mLegacy)
                pure (Left FfiError { code = errCode, message = detail })

-- | 統一 JSFFI 結果エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@) を優先してデコードしつつ、
-- 既存のレガシーキー形式 (@{ ok: true, <legacyKey>: ... }@ / @{ ok: false, error: ... }@) も透過受容する。
decodeFfiEnvelopeWithLegacy ::
       FromJSON a
    => Text
    -> AesonKey.Key
    -> Text
    -> Text
    -> Either Text a
decodeFfiEnvelopeWithLegacy label legacyKey defaultErr rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            Left ("Malformed JSFFI " <> label <> " payload: " <> Txt.pack parseErr)
        Right val ->
            case AesonTypes.parseEither parseCompat val of
                Left parseErr ->
                    Left ("Malformed JSFFI " <> label <> " payload: " <> Txt.pack parseErr)
                Right res -> res
  where
    parseCompat :: FromJSON a => Aeson.Value -> AesonTypes.Parser (Either Text a)
    parseCompat = Aeson.withObject "FfiCompatEnvelope" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:! "data"
                case mData of
                    Just dVal -> Right <$> parseJSON dVal
                    Nothing   -> Right <$> (obj Aeson..: legacyKey)
            else do
                mMsg    <- obj Aeson..:? "message"
                mLegacy <- obj Aeson..:? "error"
                pure (Left (fromMaybe defaultErr (mMsg <|> mLegacy)))

-- | 戻り値データを持たない統一 JSFFI 結果エンベロープ (@{ ok: true, data: null }@ / @{ ok: false, code, message }@) をデコードする。
decodeFfiUnit :: Text -> Text -> Text -> Either Text ()
decodeFfiUnit label defaultErr rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            Left ("Malformed JSFFI " <> label <> " payload: " <> Txt.pack parseErr)
        Right val ->
            case AesonTypes.parseEither parseUnit val of
                Left parseErr ->
                    Left ("Malformed JSFFI " <> label <> " payload: " <> Txt.pack parseErr)
                Right res -> res
  where
    parseUnit :: Aeson.Value -> AesonTypes.Parser (Either Text ())
    parseUnit = Aeson.withObject "FfiUnitEnvelope" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then pure (Right ())
            else do
                mMsg    <- obj Aeson..:? "message"
                mLegacy <- obj Aeson..:? "error"
                pure (Left (fromMaybe defaultErr (mMsg <|> mLegacy)))

-- | ブラウザの Fetch API 呼び出しから返却される低レベル結果。
-- HTTP 4xx/5xx も含めてサーバが返したレスポンス本文を失わずに上位 API クライアント層へ渡すため、
-- ネットワーク失敗と HTTP レスポンス受信を明確に分離して表現する。
data RawFetchResult
    = RawFetchOk !Int !(Maybe Text) !(Maybe Text) !ByteString
      -- ^ HTTP レスポンスを受信した (HTTP ステータスコード, 任意の @X-TamaTsuzura-User-Id@ ヘッダ値, 任意の @ETag@ ヘッダ値, UTF-8 レスポンス本文)
    | RawFetchFailed !Text
      -- ^ ネットワーク切断・CORS/TLS 失敗・JS 実行時エラー等によりレスポンスを得られなかった
    deriving (Eq)

-- | JSFFI 経由でブラウザ @fetch@ へ渡すシリアライズ済みリクエスト設定。
data FetchJsOptions = FetchJsOptions
    { method  :: !Text
    , headers :: ![(Text, Text)]
    , body    :: !(Maybe Text)
    } deriving (Eq)

instance ToJSON FetchJsOptions where
    toJSON opts = Aeson.object
        [ "method"  Aeson..= opts.method
        , "headers" Aeson..= Aeson.object
            [ AesonKey.fromText k Aeson..= v
            | (k, v) <- opts.headers
            ]
        , "body"    Aeson..= opts.body
        ]

-- | JSFFI 側の @fetch@ 実行結果を安全に Haskell 側へ戻すための JSON ラッパー。
data FetchJsPayload = FetchJsPayload
    { ok         :: !Bool
    , status     :: !(Maybe Int)
    , authUserId :: !(Maybe Text)
    , etag       :: !(Maybe Text)
    , body       :: !(Maybe Text)
    , errMsg     :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON FetchJsPayload where
    parseJSON = Aeson.withObject "FetchJsPayload" $ \ obj ->
        FetchJsPayload
            <$> obj Aeson..:  "ok"
            <*> obj Aeson..:? "status"
            <*> obj Aeson..:? "authUserId"
            <*> obj Aeson..:? "etag"
            <*> obj Aeson..:? "body"
            <*> obj Aeson..:? "error"

-- | HTTP リクエスト設定を JSFFI 受け渡し用の JSON テキストへ純粋にエンコードする。
-- 空文字列ボディ (@Just ""@) とボディなし (@Nothing@) を JSON の @""@ と @null@ で厳密に区別する。
encodeFetchOptionsJson :: Text -> [(Text, Text)] -> Maybe ByteString -> Text
encodeFetchOptionsJson methodName reqHeaders mBodyBytes =
    let mBodyText :: Maybe Text
        mBodyText = fmap TxtEnc.decodeUtf8Lenient mBodyBytes

        opts :: FetchJsOptions
        opts = FetchJsOptions
            { method  = methodName
            , headers = reqHeaders
            , body    = mBodyText
            }
    in  TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (Aeson.encode opts))

-- | JSFFI から返却された JSON テキストを 'RawFetchResult' へ純粋にデコードする。
decodeFetchResultJson :: Text -> RawFetchResult
decodeFetchResultJson rawJson =
    case ePayload of
        Left parseErr ->
            RawFetchFailed ("Malformed JSFFI fetch response: " <> Txt.pack parseErr)
        Right payload
            | payload.ok -> case payload.status of
                Nothing -> RawFetchFailed "Missing HTTP status in JSFFI fetch response"
                Just sc ->
                    let bodyText :: Text
                        bodyText = fromMaybe "" payload.body

                        mAuthUid :: Maybe Text
                        mAuthUid = normalizeHeaderValue payload.authUserId

                        mEtag :: Maybe Text
                        mEtag = normalizeHeaderValue payload.etag
                    in  RawFetchOk sc mAuthUid mEtag (TxtEnc.encodeUtf8 bodyText)
            | otherwise ->
                let detail :: Text
                    detail = fromMaybe "Network request failed" payload.errMsg
                in  RawFetchFailed detail
  where
    ePayload :: Either String FetchJsPayload
    ePayload = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

-- | ブラウザ Fetch リクエストの既定タイムアウト時間 (ミリ秒)。
-- Lie-Fi 環境での起動・保存・同期の永久ハングを防止しつつ、数 MB 文書の送受信に十分な猶予を確保する。
defaultFetchTimeoutMs :: Int
defaultFetchTimeoutMs = 30000

-- | ボディを含まない軽量 Fetch メタデータ (二重 JSON エンコード回避用)。
data FetchJsMeta = FetchJsMeta
    { method    :: !Text
    , headers   :: ![(Text, Text)]
    , timeoutMs :: !Int
    } deriving (Eq)

instance ToJSON FetchJsMeta where
    toJSON meta = Aeson.object
        [ "method"    Aeson..= meta.method
        , "headers"   Aeson..= Aeson.object
            [ AesonKey.fromText k Aeson..= v
            | (k, v) <- meta.headers
            ]
        , "timeoutMs" Aeson..= meta.timeoutMs
        ]

-- | リクエストボディを除いた HTTP メソッド・ヘッダ・タイムアウト設定のみを軽量 JSON へエンコードする。
-- 数 MB のリクエストボディを JSON 文字列として二重エスケープ・再パースするメモリ負荷を避けるため、
-- ボディ本体は別引数で直接 JS へ渡す。
encodeFetchMetaJson :: Text -> [(Text, Text)] -> Int -> Text
encodeFetchMetaJson methodName reqHeaders timeoutMsVal =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode FetchJsMeta
        { method    = methodName
        , headers   = reqHeaders
        , timeoutMs = timeoutMsVal
        }

-- | JSFFI から返却される軽量テキストエンベロープ
-- (@OK3\\n<status>\\n<authUserId>\\n<etag>\\n<body>@ / 後方互換 @OK2\\n...@ / @OK\\n...@ / @ERR\\n<message>@) を
-- 'RawFetchResult' へ純粋にデコードする。
-- レスポンス本文全体を @JSON.stringify@ で二重エスケープせずに受け渡すことで、32-bit Wasm のピークメモリを削減する。
decodeFetchEnvelope :: Text -> RawFetchResult
decodeFetchEnvelope rawText
    | Just rest <- Txt.stripPrefix "OK3\n" rawText =
        let (statusLine, afterStatus) = Txt.breakOn "\n" rest
        in  case (readMaybe (Txt.unpack statusLine), Txt.stripPrefix "\n" afterStatus) of
                (Just sc, Just afterStatusLine) ->
                    let (uidLine, afterUid) = Txt.breakOn "\n" afterStatusLine
                    in  case Txt.stripPrefix "\n" afterUid of
                            Just afterUidLine ->
                                let (etagLine, afterEtag) = Txt.breakOn "\n" afterUidLine
                                in  case Txt.stripPrefix "\n" afterEtag of
                                        Just bodyText ->
                                            RawFetchOk
                                                sc
                                                (normalizeHeaderValue (Just uidLine))
                                                (normalizeHeaderValue (Just etagLine))
                                                (TxtEnc.encodeUtf8 bodyText)
                                        Nothing ->
                                            RawFetchFailed "Malformed JSFFI fetch etag header envelope"
                            Nothing ->
                                RawFetchFailed "Malformed JSFFI fetch auth header envelope"
                _ ->
                    RawFetchFailed "Malformed JSFFI fetch status envelope"
    | Just rest <- Txt.stripPrefix "OK2\n" rawText =
        let (statusLine, afterStatus) = Txt.breakOn "\n" rest
        in  case (readMaybe (Txt.unpack statusLine), Txt.stripPrefix "\n" afterStatus) of
                (Just sc, Just afterStatusLine) ->
                    let (uidLine, afterUid) = Txt.breakOn "\n" afterStatusLine
                    in  case Txt.stripPrefix "\n" afterUid of
                            Just bodyText ->
                                RawFetchOk sc (normalizeHeaderValue (Just uidLine)) Nothing (TxtEnc.encodeUtf8 bodyText)
                            Nothing ->
                                RawFetchFailed "Malformed JSFFI fetch auth header envelope"
                _ ->
                    RawFetchFailed "Malformed JSFFI fetch status envelope"
    | Just rest <- Txt.stripPrefix "OK\n" rawText =
        let (statusLine, afterStatus) = Txt.breakOn "\n" rest
        in  case (readMaybe (Txt.unpack statusLine), Txt.stripPrefix "\n" afterStatus) of
                (Just sc, Just bodyText) ->
                    RawFetchOk sc Nothing Nothing (TxtEnc.encodeUtf8 bodyText)
                _ ->
                    RawFetchFailed "Malformed JSFFI fetch status envelope"
    | Just errText <- Txt.stripPrefix "ERR\n" rawText =
        RawFetchFailed (if Txt.null errText then "Network request failed" else errText)
    | otherwise =
        RawFetchFailed "Malformed JSFFI fetch envelope"

normalizeHeaderValue :: Maybe Text -> Maybe Text
normalizeHeaderValue mRaw = case fmap Txt.strip mRaw of
    Just trimmed | not (Txt.null trimmed) -> Just trimmed
    _                                     -> Nothing

#ifdef WASM
foreign import javascript safe
    "(async () => { const meta = JSON.parse($2); const bp = globalThis.__tamatsuzura && globalThis.__tamatsuzura.bootPrefetch; if (meta.method === 'GET' && !$3 && bp && typeof bp.consume === 'function') { try { const prefetched = await bp.consume($1, meta.method, meta.headers); if (typeof prefetched === 'string') { return prefetched; } } catch (_err) {} } const controller = typeof AbortController !== 'undefined' ? new AbortController() : null; const timeoutMs = typeof meta.timeoutMs === 'number' && meta.timeoutMs > 0 ? meta.timeoutMs : 30000; const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null; try { const init = { method: meta.method, headers: meta.headers, credentials: 'same-origin', cache: 'no-store' }; if (controller) { init.signal = controller.signal; } if ($3) { init.body = $4; } const res = await fetch($1, init); const bodyText = await res.text(); const authUserId = (res.headers && typeof res.headers.get === 'function' ? (res.headers.get('X-TamaTsuzura-User-Id') || '') : '').replace(/[\\r\\n]/g, ''); const etag = (res.headers && typeof res.headers.get === 'function' ? (res.headers.get('ETag') || '') : '').replace(/[\\r\\n]/g, ''); return 'OK3\\n' + res.status + '\\n' + authUserId + '\\n' + etag + '\\n' + bodyText; } catch (err) { const isTimeout = Boolean(err && (err.name === 'AbortError' || err.name === 'TimeoutError')); const msg = isTimeout ? ('Request timed out after ' + timeoutMs + 'ms') : ((err && err.message) ? String(err.message) : String(err)); return 'ERR\\n' + msg; } finally { if (timer !== null) { clearTimeout(timer); } } })()"
    jsFetchRaw :: JSVal -> JSVal -> Bool -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { try { const ns = globalThis.__tamatsuzura; if (ns && ns.bootPrefetch && typeof ns.bootPrefetch.discardAll === 'function') { ns.bootPrefetch.discardAll(); ns.bootPrefetch = null; } } catch (_err) {} })()"
    jsDiscardBootPrefetch :: IO ()

foreign import javascript unsafe
    "(() => { const cfg = globalThis.__tamatsuzura && globalThis.__tamatsuzura.config; if (cfg && typeof cfg.apiBase === 'string') { return cfg.apiBase; } if (typeof globalThis.__TAMATSUZURA_API_BASE__ === 'string') { return globalThis.__TAMATSUZURA_API_BASE__; } if (typeof document !== 'undefined' && document.querySelector) { const meta = document.querySelector('meta[name=\"tamatsuzura-api-base\"]'); if (meta && typeof meta.content === 'string') { return meta.content; } } return ''; })()"
    jsReadApiBaseUrl :: IO JSVal

foreign import javascript unsafe
    "(() => { const cfg = globalThis.__tamatsuzura && globalThis.__tamatsuzura.config; if (cfg && typeof cfg.appBase === 'string') { return cfg.appBase; } if (typeof globalThis.__TAMATSUZURA_APP_BASE__ === 'string') { return globalThis.__TAMATSUZURA_APP_BASE__; } if (typeof document !== 'undefined' && document.querySelector) { const meta = document.querySelector('meta[name=\"tamatsuzura-app-base\"]'); if (meta && typeof meta.content === 'string') { return meta.content; } } return ''; })()"
    jsReadAppBasePath :: IO JSVal

foreign import javascript unsafe
    "(() => { const cfg = globalThis.__tamatsuzura && globalThis.__tamatsuzura.config; if (cfg && typeof cfg.derivedAppBase === 'string') { return cfg.derivedAppBase; } if (typeof globalThis.__TAMATSUZURA_DERIVED_APP_BASE__ === 'string') { return globalThis.__TAMATSUZURA_DERIVED_APP_BASE__; } return ''; })()"
    jsReadDerivedAppBasePath :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof window !== 'undefined' && window.location && typeof window.location.pathname === 'string') { return window.location.pathname; } return ''; })()"
    jsReadLocationPathname :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof window !== 'undefined' && window.location && typeof window.location.origin === 'string' && window.location.origin !== 'null') { return window.location.origin; } return ''; })()"
    jsReadLocationOrigin :: IO JSVal

foreign import javascript unsafe
    "(() => { try { if (typeof window !== 'undefined' && window.history && typeof window.history.pushState === 'function' && window.location) { if (window.location.pathname === $1) { return; } window.history.pushState(null, '', $1); } } catch (_err) {} })()"
    jsPushBrowserPath :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { if (typeof window !== 'undefined' && window.history && typeof window.history.replaceState === 'function' && window.location) { if (window.location.pathname === $1) { return; } window.history.replaceState(null, '', $1); } } catch (_err) {} })()"
    jsReplaceBrowserPath :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { if (typeof document !== 'undefined' && document.title !== $1) { document.title = $1; } } catch (_err) {} })()"
    jsSetDocumentTitle :: JSVal -> IO ()

foreign import javascript safe
    "new Promise((resolve) => setTimeout(resolve, Math.max(0, $1)))"
    jsDelayMs :: Int -> IO ()

foreign import javascript unsafe
    "(() => { const ui = globalThis.__tamatsuzura && globalThis.__tamatsuzura.ui; if (ui && typeof ui.scrollElementIntoViewById === 'function') { ui.scrollElementIntoViewById($1); return; } if (typeof document !== 'undefined' && typeof document.getElementById === 'function') { const el = document.getElementById($1); if (el && typeof el.scrollIntoView === 'function') { el.scrollIntoView({ behavior: 'smooth', block: 'center' }); } } })()"
    jsScrollElementIntoViewById :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const t = globalThis.__tamatsuzura && globalThis.__tamatsuzura.toast; if (t && typeof t.start === 'function') { t.start($1, $2); } })()"
    jsStartNoticeTimer :: Int -> Int -> IO ()

foreign import javascript unsafe
    "(() => { const t = globalThis.__tamatsuzura && globalThis.__tamatsuzura.toast; if (t && typeof t.pause === 'function') { t.pause($1); } })()"
    jsPauseNoticeTimer :: Int -> IO ()

foreign import javascript unsafe
    "(() => { const t = globalThis.__tamatsuzura && globalThis.__tamatsuzura.toast; if (t && typeof t.resume === 'function') { t.resume($1); } })()"
    jsResumeNoticeTimer :: Int -> IO ()

foreign import javascript unsafe
    "(() => { const t = globalThis.__tamatsuzura && globalThis.__tamatsuzura.toast; if (t && typeof t.cancel === 'function') { t.cancel(); } })()"
    jsCancelNoticeTimer :: IO ()

foreign import javascript unsafe
    "(() => { const t = globalThis.__tamatsuzura && globalThis.__tamatsuzura.toast; if (t && typeof t.subscribe === 'function') { t.subscribe($1); } })()"
    jsSubscribeNoticeExpired :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.readClientBuildInfoJson === 'function') { return d.readClientBuildInfoJson(); } } catch (_err) {} return '{}'; })()"
    jsReadClientBuildInfoJson :: IO JSVal

foreign import javascript safe
    "(async () => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.readServiceWorkerStatusJson === 'function') { return await d.readServiceWorkerStatusJson(); } } catch (_err) {} return '{}'; })()"
    jsReadServiceWorkerStatusJson :: IO JSVal

foreign import javascript safe
    "(async () => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.checkServiceWorkerUpdateJson === 'function') { return await d.checkServiceWorkerUpdateJson(); } return '{\"outcome\":\"unsupported\"}'; } catch (err) { const msg = err && err.message ? String(err.message) : String(err || 'Service Worker update check failed'); return JSON.stringify({ outcome: 'error', detail: msg }); } })()"
    jsCheckServiceWorkerUpdateJson :: IO JSVal

foreign import javascript safe
    "(async () => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.rebuildAppCacheJson === 'function') { return await d.rebuildAppCacheJson(); } return '{\"outcome\":\"error\",\"unregisteredCount\":0,\"deletedCaches\":[],\"detail\":\"Diagnostics bridge unavailable\"}'; } catch (err) { const msg = err && err.message ? String(err.message) : String(err || 'App cache rebuild failed'); return JSON.stringify({ outcome: 'error', unregisteredCount: 0, deletedCaches: [], detail: msg }); } })()"
    jsRebuildAppCacheJson :: IO JSVal
#endif

-- | ブラウザの Fetch API 経由で生 HTTP リクエストを実行する。
-- @credentials: 'same-origin'@ を付与して CGI 互換 Cookie セッション認証に対応するとともに、
-- @cache: 'no-store'@ を明示指定して REST API 応答のブラウザ HTTP キャッシュ残留を防ぐ。
-- ネイティブ GHC ビルド時 (非 Wasm) はテスト用のトランスポート注入を前提とし、明示的な失敗結果を返す。
fetchRaw :: Text -> Text -> [(Text, Text)] -> Maybe ByteString -> IO RawFetchResult
#ifdef WASM
fetchRaw url methodName reqHeaders mBodyBytes = do
    let metaJson :: Text
        metaJson = encodeFetchMetaJson methodName reqHeaders defaultFetchTimeoutMs

        hasBody :: Bool
        hasBody = case mBodyBytes of
            Nothing -> False
            Just _  -> True

        bodyText :: Text
        bodyText = maybe "" TxtEnc.decodeUtf8Lenient mBodyBytes
    urlVal  <- toJSVal url
    metaVal <- toJSVal metaJson
    bodyVal <- toJSVal bodyText
    rawVal  <- jsFetchRaw urlVal metaVal hasBody bodyVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> RawFetchFailed "JSFFI fetch returned a non-string value"
        Just rawTxt -> decodeFetchEnvelope rawTxt
#else
fetchRaw _url _methodName _reqHeaders _mBodyBytes =
    pure (RawFetchFailed "Browser Fetch API is only available in the WebAssembly runtime")
#endif

-- | Wasm 起動中の JS 先行プリフェッチ応答の未消費キャッシュを即座に破棄・中断する (M73 Phase 2)。
-- 認証失敗 (401)・別ユーザー検知・ログアウト・新規ログイン切替時に古いプリフェッチ残留を防ぐ。
discardBootPrefetch :: IO ()
#ifdef WASM
discardBootPrefetch = jsDiscardBootPrefetch
#else
discardBootPrefetch = pure ()
#endif

-- | HTML の @\<meta name="tamatsuzura-api-base"\>@・@globalThis.__tamatsuzura.config.apiBase@
-- または後方互換の @globalThis.__TAMATSUZURA_API_BASE__@ から
-- API ベース URL 設定を読み取る。未指定またはネイティブビルド時は空文字 (同一オリジン) を返す。
readConfiguredApiBaseUrl :: IO Text
#ifdef WASM
readConfiguredApiBaseUrl = do
    rawVal  <- jsReadApiBaseUrl
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing  -> ""
        Just txt -> txt
#else
readConfiguredApiBaseUrl = pure ""
#endif

-- | HTML の @\<meta name="tamatsuzura-app-base"\>@・@globalThis.__tamatsuzura.config.appBase@
-- または後方互換の @globalThis.__TAMATSUZURA_APP_BASE__@ から
-- 同一オリジンルーティング用のアプリベースパス設定を読み取る。未指定またはネイティブビルド時は空文字を返す。
readConfiguredAppBasePath :: IO Text
#ifdef WASM
readConfiguredAppBasePath = do
    rawVal  <- jsReadAppBasePath
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing  -> ""
        Just txt -> txt
#else
readConfiguredAppBasePath = pure ""
#endif

-- | @index.js@ が @import.meta.url@ から自動導出して公開した @globalThis.__tamatsuzura.config.derivedAppBase@
-- （および後方互換の @globalThis.__TAMATSUZURA_DERIVED_APP_BASE__@）を
-- 読み取る。未設定またはネイティブビルド時は空文字を返す。
readDerivedAppBasePath :: IO Text
#ifdef WASM
readDerivedAppBasePath = do
    rawVal  <- jsReadDerivedAppBasePath
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing  -> ""
        Just txt -> txt
#else
readDerivedAppBasePath = pure ""
#endif

-- | ブラウザの現在パス (@window.location.pathname@) を読み取る。
-- サブディレクトリ配置時の API ベース URL 自動解決に使用し、ネイティブビルド時は空文字を返す。
readLocationPathname :: IO Text
#ifdef WASM
readLocationPathname = do
    rawVal  <- jsReadLocationPathname
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing  -> ""
        Just txt -> txt
#else
readLocationPathname = pure ""
#endif

-- | ブラウザの現在オリジン (@window.location.origin@、例: @\"https://example.com\"@) を読み取る。
-- 公開共有リンクの完全 URL 表示・コピーに使用し、ネイティブビルド時は空文字を返す。
readLocationOrigin :: IO Text
#ifdef WASM
readLocationOrigin = do
    rawVal  <- jsReadLocationOrigin
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing  -> ""
        Just txt -> Txt.dropWhileEnd (== '/') txt
#else
readLocationOrigin = pure ""
#endif

-- | ブラウザの URL を @history.pushState@ で更新する。
-- 現在パスと一致する場合は何もしないため、同一文書への重複履歴追加やページ内 @#heading@ フラグメント破壊を防ぐ。
pushBrowserPath :: Text -> IO ()
#ifdef WASM
pushBrowserPath targetPath = do
    pathVal <- toJSVal targetPath
    jsPushBrowserPath pathVal
#else
pushBrowserPath _targetPath = pure ()
#endif

-- | ブラウザの URL を @history.replaceState@ で置換する。
-- 現在パスと一致する場合は何もしないため、ページ内 @#heading@ フラグメントを保持する。
replaceBrowserPath :: Text -> IO ()
#ifdef WASM
replaceBrowserPath targetPath = do
    pathVal <- toJSVal targetPath
    jsReplaceBrowserPath pathVal
#else
replaceBrowserPath _targetPath = pure ()
#endif

-- | ブラウザのタブタイトル (@document.title@) を更新する。
-- 現在の @document.title@ と一致する場合は不要な DOM 書き換えを抑止し、
-- ネイティブビルド時 (非 Wasm) は副作用を行わない。
setDocumentTitle :: Text -> IO ()
#ifdef WASM
setDocumentTitle titleText = do
    titleVal <- toJSVal titleText
    jsSetDocumentTitle titleVal
#else
setDocumentTitle _titleText = pure ()
#endif

-- | 指定ミリ秒だけ待機する (ブラウザ Wasm 実行時は @setTimeout@ による非同期待機)。
-- GHC Wasm JSFFI の @safe@ import は戻り値サンクを WHNF へ評価した時点で Promise 完了を待機するため、
-- 'evaluate' で確実に @()@ を強制して待機完了を保証する。
-- ネイティブテスト環境ではデバウンス動作の単体テストを遅延なく検証できるよう即座に完了する。
delayMs :: Int -> IO ()
#ifdef WASM
delayMs ms = jsDelayMs ms >>= evaluate
#else
delayMs _ms = pure ()
#endif

-- | 指定 ID の DOM 要素を画面中央付近へスムーズスクロールする (3-way マージの次競合ジャンプ等)。
scrollElementIntoViewById :: Text -> IO ()
#ifdef WASM
scrollElementIntoViewById elemId = do
    idVal <- toJSVal elemId
    jsScrollElementIntoViewById idVal
#else
scrollElementIntoViewById _elemId = pure ()
#endif

-- | 自動消去トーストのタイマーを開始またはリセットする。
startNoticeTimer :: Int -> Int -> IO ()
#ifdef WASM
startNoticeTimer = jsStartNoticeTimer
#else
startNoticeTimer _seqNo _durationMs = pure ()
#endif

-- | 指定世代の自動消去トーストのタイマーを一時停止する。
pauseNoticeTimer :: Int -> IO ()
#ifdef WASM
pauseNoticeTimer = jsPauseNoticeTimer
#else
pauseNoticeTimer _seqNo = pure ()
#endif

-- | 一時停止中の自動消去トーストのタイマーを再開する。
resumeNoticeTimer :: Int -> IO ()
#ifdef WASM
resumeNoticeTimer = jsResumeNoticeTimer
#else
resumeNoticeTimer _seqNo = pure ()
#endif

-- | 稼働中の自動消去トーストのタイマーを破棄する。
cancelNoticeTimer :: IO ()
#ifdef WASM
cancelNoticeTimer = jsCancelNoticeTimer
#else
cancelNoticeTimer = pure ()
#endif

-- | JS トーストタイマー満了イベント (通知世代番号) を購読する Miso Subscription。
noticeEventsSub :: (Int -> action) -> Sub model action
#ifdef WASM
noticeEventsSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt >>= (readMaybe . Txt.unpack) of
            Nothing    -> pure ()
            Just seqNo -> sink (toAction seqNo)
    jsSubscribeNoticeExpired cb
#else
noticeEventsSub _toAction _sink _getModel = pure ()
#endif

-- | HTML @\<meta\>@ タグから読み取ったクライアント側のビルド・デプロイ・SW キャッシュ世代情報。
data ClientBuildInfo = ClientBuildInfo
    { commit       :: !(Maybe Text)
      -- ^ ビルド時の Git 短縮コミットハッシュ
    , commitDate   :: !(Maybe Text)
      -- ^ 最終コミット日時 (ISO 8601)
    , builtAt      :: !(Maybe Text)
      -- ^ クライアントビルド日時 (UTC ISO 8601)
    , cacheVersion :: !(Maybe Text)
      -- ^ @sw.js@ と一致する 12 桁アセットハッシュ世代
    , deployedAt   :: !(Maybe Text)
      -- ^ @setup.sh@ が埋め込んだデプロイ日時 (UTC ISO 8601、ローカル起動時は @Nothing@)
    } deriving (Eq)

instance FromJSON ClientBuildInfo where
    parseJSON = Aeson.withObject "ClientBuildInfo" $ \ obj -> do
        mCommit       <- obj Aeson..:? "commit"
        mCommitDate   <- obj Aeson..:? "commitDate"
        mBuiltAt      <- obj Aeson..:? "builtAt"
        mCacheVersion <- obj Aeson..:? "cacheVersion"
        mDeployedAt   <- obj Aeson..:? "deployedAt"
        pure ClientBuildInfo
            { commit       = normalizeOptionalMeta mCommit
            , commitDate   = normalizeOptionalMeta mCommitDate
            , builtAt      = normalizeOptionalMeta mBuiltAt
            , cacheVersion = normalizeOptionalMeta mCacheVersion
            , deployedAt   = normalizeOptionalMeta mDeployedAt
            }

-- | 全項目未設定の 'ClientBuildInfo'。
emptyClientBuildInfo :: ClientBuildInfo
emptyClientBuildInfo = ClientBuildInfo
    { commit       = Nothing
    , commitDate   = Nothing
    , builtAt      = Nothing
    , cacheVersion = Nothing
    , deployedAt   = Nothing
    }

-- | JS 診断ブリッジが返した JSON 文字列から 'ClientBuildInfo' を純粋にデコードする。
decodeClientBuildInfoJson :: Text -> ClientBuildInfo
decodeClientBuildInfoJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left _     -> emptyClientBuildInfo
        Right info -> info

-- | ブラウザの Service Worker 登録・制御・キャッシュ稼働状態。
data ServiceWorkerStatus = ServiceWorkerStatus
    { supported           :: !Bool
      -- ^ ブラウザおよびセキュアコンテキストが Service Worker に対応しているか
    , registered          :: !Bool
      -- ^ 対象スコープの Service Worker が登録済みか
    , scope               :: !(Maybe Text)
      -- ^ 登録済み Service Worker のスコープ URL
    , hasController       :: !Bool
      -- ^ 現在のページが Service Worker によって制御されているか
    , hasWaitingUpdate    :: !Bool
      -- ^ 適用待ち (@waiting@) の新しい Service Worker があるか
    , hasInstallingUpdate :: !Bool
      -- ^ インストール中 (@installing@) の新しい Service Worker があるか
    , cacheNames          :: ![Text]
      -- ^ 利用中の App Shell Cache Storage 名一覧
    } deriving (Eq)

instance FromJSON ServiceWorkerStatus where
    parseJSON = Aeson.withObject "ServiceWorkerStatus" $ \ obj ->
        ServiceWorkerStatus
            <$> obj Aeson..:? "supported" Aeson..!= False
            <*> obj Aeson..:? "registered" Aeson..!= False
            <*> (normalizeOptionalMeta <$> obj Aeson..:? "scope")
            <*> obj Aeson..:? "hasController" Aeson..!= False
            <*> obj Aeson..:? "hasWaitingUpdate" Aeson..!= False
            <*> obj Aeson..:? "hasInstallingUpdate" Aeson..!= False
            <*> obj Aeson..:? "cacheNames" Aeson..!= []

-- | 未対応・未登録状態の 'ServiceWorkerStatus'。
emptyServiceWorkerStatus :: ServiceWorkerStatus
emptyServiceWorkerStatus = ServiceWorkerStatus
    { supported           = False
    , registered          = False
    , scope               = Nothing
    , hasController       = False
    , hasWaitingUpdate    = False
    , hasInstallingUpdate = False
    , cacheNames          = []
    }

-- | JS 診断ブリッジが返した JSON 文字列から 'ServiceWorkerStatus' を純粋にデコードする。
decodeServiceWorkerStatusJson :: Text -> ServiceWorkerStatus
decodeServiceWorkerStatusJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left _   -> emptyServiceWorkerStatus
        Right st -> st

-- | 手動 Service Worker 更新確認 (@registration.update()@) の結果分類。
data SwUpdateOutcome
    = SwUpdateUpToDate
      -- ^ 更新確認が完了し、現在のバージョンが最新だった
    | SwUpdateAvailable
      -- ^ 新しい Service Worker の待機中またはインストール中を検知した
    | SwUpdateOffline
      -- ^ オフラインのため更新確認を実行できなかった
    | SwUpdateNotRegistered
      -- ^ Service Worker が未登録だった
    | SwUpdateUnsupported
      -- ^ ブラウザまたは非セキュアコンテキストのため Service Worker が利用不可
    | SwUpdateFailed !Text
      -- ^ @registration.update()@ 実行時にエラーが発生した (例: @SecurityError@ / ネットワーク障害)
    deriving (Eq)

-- | 手動 Service Worker 更新確認の実行結果と更新後の稼働状態スナップショット。
data SwUpdateCheckResult = SwUpdateCheckResult
    { outcome :: !SwUpdateOutcome
      -- ^ 更新確認の判定結果
    , status  :: !ServiceWorkerStatus
      -- ^ 更新確認後に再取得した Service Worker 状態
    } deriving (Eq)

data RawSwUpdateCheckPayload = RawSwUpdateCheckPayload
    { outcome :: !Text
    , detail  :: !(Maybe Text)
    , status  :: !(Maybe ServiceWorkerStatus)
    }

instance FromJSON RawSwUpdateCheckPayload where
    parseJSON = Aeson.withObject "RawSwUpdateCheckPayload" $ \ obj ->
        RawSwUpdateCheckPayload
            <$> obj Aeson..:? "outcome" Aeson..!= "error"
            <*> (normalizeOptionalMeta <$> obj Aeson..:? "detail")
            <*> obj Aeson..:? "status"

-- | JS 診断ブリッジが返した JSON 文字列から 'SwUpdateCheckResult' を純粋にデコードする。
decodeSwUpdateCheckResultJson :: Text -> SwUpdateCheckResult
decodeSwUpdateCheckResultJson rawJson =
    case eRaw of
        Left parseErr -> SwUpdateCheckResult
            { outcome = SwUpdateFailed ("Malformed SW update response: " <> Txt.pack parseErr)
            , status  = emptyServiceWorkerStatus
            }
        Right raw -> SwUpdateCheckResult
            { outcome = parseOutcome raw.outcome raw.detail
            , status  = fromMaybe emptyServiceWorkerStatus raw.status
            }
  where
    eRaw :: Either String RawSwUpdateCheckPayload
    eRaw = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

    parseOutcome :: Text -> Maybe Text -> SwUpdateOutcome
    parseOutcome tag mDetail = case tag of
        "up_to_date"       -> SwUpdateUpToDate
        "update_available" -> SwUpdateAvailable
        "offline"          -> SwUpdateOffline
        "not_registered"   -> SwUpdateNotRegistered
        "unsupported"      -> SwUpdateUnsupported
        _                  -> SwUpdateFailed (fromMaybe "Service Worker update check failed" mDetail)

normalizeOptionalMeta :: Maybe Text -> Maybe Text
normalizeOptionalMeta Nothing    = Nothing
normalizeOptionalMeta (Just raw) =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed then Nothing else Just trimmed

-- | HTML @\<meta\>@ タグからクライアント側のビルド・デプロイ情報を読み取る。
readClientBuildInfo :: IO ClientBuildInfo
#ifdef WASM
readClientBuildInfo = do
    rawVal  <- jsReadClientBuildInfoJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure (maybe emptyClientBuildInfo decodeClientBuildInfoJson mRawTxt)
#else
readClientBuildInfo = pure emptyClientBuildInfo
#endif

-- | ブラウザの Service Worker 稼働状態およびキャッシュ名一覧を取得する。
readServiceWorkerStatus :: IO ServiceWorkerStatus
#ifdef WASM
readServiceWorkerStatus = do
    rawVal  <- jsReadServiceWorkerStatusJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure (maybe emptyServiceWorkerStatus decodeServiceWorkerStatusJson mRawTxt)
#else
readServiceWorkerStatus = pure emptyServiceWorkerStatus
#endif

-- | アプリキャッシュ再構築（Service Worker 解除 + App Shell Cache 消去 + 再読み込み）の結果分類。
data CacheRebuildOutcome
    = CacheRebuildReloaded
      -- ^ キャッシュ消去および SW 解除が完了し、ページ再読み込みを開始した
    | CacheRebuildOffline
      -- ^ オフラインのためキャッシュ消去を中断した (オフライン起動手段の保護)
    | CacheRebuildFailed !Text
      -- ^ SW 解除・Cache Storage 消去・再読み込みのいずれかでエラーが発生した
    deriving (Eq)

-- | アプリキャッシュ再構築の実行結果。
data CacheRebuildResult = CacheRebuildResult
    { outcome           :: !CacheRebuildOutcome
      -- ^ 再構築処理の成否・中断理由
    , unregisteredCount :: !Int
      -- ^ 登録解除した Service Worker 数
    , deletedCaches     :: ![Text]
      -- ^ 削除した App Shell Cache Storage 名一覧
    } deriving (Eq)

data RawCacheRebuildPayload = RawCacheRebuildPayload
    { outcome           :: !Text
    , unregisteredCount :: !Int
    , deletedCaches     :: ![Text]
    , detail            :: !(Maybe Text)
    }

instance FromJSON RawCacheRebuildPayload where
    parseJSON = Aeson.withObject "RawCacheRebuildPayload" $ \ obj ->
        RawCacheRebuildPayload
            <$> obj Aeson..:? "outcome" Aeson..!= "error"
            <*> obj Aeson..:? "unregisteredCount" Aeson..!= 0
            <*> obj Aeson..:? "deletedCaches" Aeson..!= []
            <*> (normalizeOptionalMeta <$> obj Aeson..:? "detail")

-- | JS 診断ブリッジが返した JSON 文字列から 'CacheRebuildResult' を純粋にデコードする。
decodeCacheRebuildResultJson :: Text -> CacheRebuildResult
decodeCacheRebuildResultJson rawJson =
    case eRaw of
        Left parseErr -> CacheRebuildResult
            { outcome           = CacheRebuildFailed ("Malformed cache rebuild response: " <> Txt.pack parseErr)
            , unregisteredCount = 0
            , deletedCaches     = []
            }
        Right raw -> CacheRebuildResult
            { outcome           = parseOutcome raw.outcome raw.detail
            , unregisteredCount = max 0 raw.unregisteredCount
            , deletedCaches     = raw.deletedCaches
            }
  where
    eRaw :: Either String RawCacheRebuildPayload
    eRaw = Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson)

    parseOutcome :: Text -> Maybe Text -> CacheRebuildOutcome
    parseOutcome tag mDetail = case tag of
        "reloaded" -> CacheRebuildReloaded
        "offline"  -> CacheRebuildOffline
        _          -> CacheRebuildFailed (fromMaybe "App cache rebuild failed" mDetail)

-- | 手動で @registration.update()@ を実行して Service Worker 更新を確認する。
checkServiceWorkerUpdate :: IO SwUpdateCheckResult
#ifdef WASM
checkServiceWorkerUpdate = do
    rawVal  <- jsCheckServiceWorkerUpdateJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> SwUpdateCheckResult { outcome = SwUpdateUnsupported, status = emptyServiceWorkerStatus }
        Just rawTxt -> decodeSwUpdateCheckResultJson rawTxt
#else
checkServiceWorkerUpdate =
    pure SwUpdateCheckResult { outcome = SwUpdateUnsupported, status = emptyServiceWorkerStatus }
#endif

-- | Service Worker 登録解除および App Shell キャッシュ消去を実行してページを再読み込みする。
-- ローカル IndexedDB のドラフト・オフラインデータは一切消去しない。
rebuildAppCache :: IO CacheRebuildResult
#ifdef WASM
rebuildAppCache = do
    rawVal  <- jsRebuildAppCacheJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> CacheRebuildResult
            { outcome           = CacheRebuildFailed "JSFFI cache rebuild returned a non-string value"
            , unregisteredCount = 0
            , deletedCaches     = []
            }
        Just rawTxt -> decodeCacheRebuildResultJson rawTxt
#else
rebuildAppCache =
    pure CacheRebuildResult
        { outcome           = CacheRebuildFailed "Browser Cache API is only available in the WebAssembly runtime"
        , unregisteredCount = 0
        , deletedCaches     = []
        }
#endif

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show FfiError
deriving instance Show RawFetchResult
deriving instance Show ClientBuildInfo
deriving instance Show ServiceWorkerStatus
deriving instance Show SwUpdateOutcome
deriving instance Show SwUpdateCheckResult
deriving instance Show CacheRebuildOutcome
deriving instance Show CacheRebuildResult
#endif
