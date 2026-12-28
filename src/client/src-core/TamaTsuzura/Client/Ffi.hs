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
    , encodeFetchMetaJson
    , encodeFetchMetaJsonWithOptions
    , decodeFetchEnvelope
      -- * ブラウザ JSFFI エンドポイント
    , fetchRaw
    , fetchRawWithOptions
    , discardBootPrefetch
    , readConfiguredApiBaseUrl
    , readConfiguredAppBasePath
    , readDerivedAppBasePath
    , readLocationPathname
    , readLocationOrigin
    , pushBrowserPath
    , replaceBrowserPath
    , replaceAndArmPwaBackPath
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
    , BootTimingDiagnostics(..)
    , emptyBootTimingDiagnostics
    , RuntimeDiagnostics(..)
    , emptyRuntimeDiagnostics
    , decodeRuntimeDiagnosticsJson
    , formatDiagnosticsMs
    , formatDiagnosticsBytes
    , formatRuntimeDiagnosticsReport
    , readClientBuildInfo
    , readServiceWorkerStatus
    , readRuntimeDiagnostics
    , decodeStoragePersistResultJson
    , ensurePersistentStorage
    , checkServiceWorkerUpdate
    , rebuildAppCache
    ) where

import           Control.Applicative   ((<|>))
import           Control.Monad         (join)
import           Data.Aeson            (FromJSON(..), ToJSON(..))
import qualified Data.Aeson            as Aeson
import qualified Data.Aeson.Key        as AesonKey
import qualified Data.Aeson.Types      as AesonTypes
import           Data.ByteString       (ByteString)
import qualified Data.ByteString.Lazy  as LazyBS
import           Data.Int              (Int64)
import           Data.Maybe            (fromMaybe)
import           Data.Text             (Text)
import qualified Data.Text             as Txt
import qualified Data.Text.Encoding    as TxtEnc
import           Miso.Effect           (Sub)
import           Numeric               (showFFloat)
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

-- | ブラウザ Fetch リクエストの既定タイムアウト時間 (ミリ秒)。
-- Lie-Fi 環境での起動・保存・同期の永久ハングを防止しつつ、数 MB 文書の送受信に十分な猶予を確保する。
defaultFetchTimeoutMs :: Int
defaultFetchTimeoutMs = 30000

-- | ボディを含まない軽量 Fetch メタデータ (二重 JSON エンコード回避用)。
data FetchJsMeta = FetchJsMeta
    { method    :: !Text
    , headers   :: ![(Text, Text)]
    , timeoutMs :: !Int
    , keepalive :: !Bool
    } deriving (Eq)

instance ToJSON FetchJsMeta where
    toJSON meta = Aeson.object $
        [ "method"    Aeson..= meta.method
        , "headers"   Aeson..= Aeson.object
            [ AesonKey.fromText k Aeson..= v
            | (k, v) <- meta.headers
            ]
        , "timeoutMs" Aeson..= meta.timeoutMs
        ] <> [ "keepalive" Aeson..= True | meta.keepalive ]

-- | リクエストボディを除いた HTTP メソッド・ヘッダ・タイムアウト設定のみを軽量 JSON へエンコードする。
-- 数 MB のリクエストボディを JSON 文字列として二重エスケープ・再パースするメモリ負荷を避けるため、
-- ボディ本体は別引数で直接 JS へ渡す。
encodeFetchMetaJson :: Text -> [(Text, Text)] -> Int -> Text
encodeFetchMetaJson methodName reqHeaders timeoutMsVal =
    encodeFetchMetaJsonWithOptions methodName reqHeaders timeoutMsVal False

-- | 離脱時の @keepalive@ 指定有無を含めて軽量 Fetch メタデータ JSON をエンコードする (M85 P-SYNC-02)。
encodeFetchMetaJsonWithOptions :: Text -> [(Text, Text)] -> Int -> Bool -> Text
encodeFetchMetaJsonWithOptions methodName reqHeaders timeoutMsVal useKeepalive =
    TxtEnc.decodeUtf8Lenient $ LazyBS.toStrict $ Aeson.encode FetchJsMeta
        { method    = methodName
        , headers   = reqHeaders
        , timeoutMs = timeoutMsVal
        , keepalive = useKeepalive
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
    "(async () => { const meta = JSON.parse($2); const bp = globalThis.__tamatsuzura && globalThis.__tamatsuzura.bootPrefetch; if (meta.method === 'GET' && !$3 && bp && typeof bp.consume === 'function') { try { const prefetched = await bp.consume($1, meta.method, meta.headers); if (typeof prefetched === 'string') { return prefetched; } } catch (_err) {} } const controller = typeof AbortController !== 'undefined' ? new AbortController() : null; const timeoutMs = typeof meta.timeoutMs === 'number' && meta.timeoutMs > 0 ? meta.timeoutMs : 30000; const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null; try { const init = { method: meta.method, headers: meta.headers, credentials: 'same-origin', cache: 'no-store' }; if (controller) { init.signal = controller.signal; } if ($3) { init.body = $4; } const ka = globalThis.__tamatsuzura && globalThis.__tamatsuzura.keepalive; const res = (meta.keepalive && ka && typeof ka.fetchWithFallback === 'function') ? await ka.fetchWithFallback($1, init, { keepalive: true }) : await fetch($1, init); const bodyText = await res.text(); const authUserId = (res.headers && typeof res.headers.get === 'function' ? (res.headers.get('X-TamaTsuzura-User-Id') || '') : '').replace(/[\\r\\n]/g, ''); const etag = (res.headers && typeof res.headers.get === 'function' ? (res.headers.get('ETag') || '') : '').replace(/[\\r\\n]/g, ''); return 'OK3\\n' + res.status + '\\n' + authUserId + '\\n' + etag + '\\n' + bodyText; } catch (err) { const isTimeout = Boolean(err && (err.name === 'AbortError' || err.name === 'TimeoutError')); const msg = isTimeout ? ('Request timed out after ' + timeoutMs + 'ms') : ((err && err.message) ? String(err.message) : String(err)); return 'ERR\\n' + msg; } finally { if (timer !== null) { clearTimeout(timer); } } })()"
    jsFetchRaw :: JSVal -> JSVal -> Bool -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { try { const ns = globalThis.__tamatsuzura; if (ns) { if (ns.instantShell && typeof ns.instantShell.invalidateForAuthFailure === 'function') { ns.instantShell.invalidateForAuthFailure('ffi-discard'); } if (ns.undoHistory && typeof ns.undoHistory.clearStagedOnly === 'function') { ns.undoHistory.clearStagedOnly(); } if (ns.bootPrefetch && typeof ns.bootPrefetch.discardAll === 'function') { ns.bootPrefetch.discardAll(); ns.bootPrefetch = null; } if (ns.bootIdbPrefetch && typeof ns.bootIdbPrefetch.discardAll === 'function') { ns.bootIdbPrefetch.discardAll(); ns.bootIdbPrefetch = null; } } } catch (_err) {} })()"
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
    "(() => { const pwaNav = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwaNav; if (pwaNav && typeof pwaNav.readBootOrCurrentPathname === 'function') { return pwaNav.readBootOrCurrentPathname(); } if (typeof window !== 'undefined' && window.location && typeof window.location.pathname === 'string') { return window.location.pathname; } return ''; })()"
    jsReadLocationPathname :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof window !== 'undefined' && window.location && typeof window.location.origin === 'string' && window.location.origin !== 'null') { return window.location.origin; } return ''; })()"
    jsReadLocationOrigin :: IO JSVal

foreign import javascript unsafe
    "(() => { try { const pwaNav = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwaNav; if (pwaNav && typeof pwaNav.onHistoryUpdate === 'function') { pwaNav.onHistoryUpdate('push', $1); } if (typeof window !== 'undefined' && window.history && typeof window.history.pushState === 'function' && window.location) { if (window.location.pathname === $1) { return; } window.history.pushState(null, '', $1); } } catch (_err) {} })()"
    jsPushBrowserPath :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { const pwaNav = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwaNav; if (pwaNav && typeof pwaNav.onHistoryUpdate === 'function') { pwaNav.onHistoryUpdate('replace', $1); } if (typeof window !== 'undefined' && window.history && typeof window.history.replaceState === 'function' && window.location) { if (window.location.pathname === $1 && !window.location.search) { return; } window.history.replaceState(null, '', $1); } } catch (_err) {} })()"
    jsReplaceBrowserPath :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { if (typeof window !== 'undefined' && window.history && typeof window.history.replaceState === 'function' && window.location && window.location.pathname !== $2) { window.history.replaceState(null, '', $2); } const pwaNav = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwaNav; if (pwaNav && typeof pwaNav.armDeferredBackToList === 'function') { pwaNav.armDeferredBackToList($1, $2); } } catch (_err) {} })()"
    jsReplaceAndArmPwaBackPath :: JSVal -> JSVal -> IO ()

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
    "(async () => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.readRuntimeDiagnosticsJson === 'function') { return await d.readRuntimeDiagnosticsJson(); } } catch (_err) {} return '{}'; })()"
    jsReadRuntimeDiagnosticsJson :: IO JSVal

foreign import javascript safe
    "(async () => { try { const d = globalThis.__tamatsuzura && globalThis.__tamatsuzura.diagnostics; if (d && typeof d.ensurePersistentStorageJson === 'function') { return await d.ensurePersistentStorageJson(); } } catch (_err) {} return '{\"supported\":false,\"persisted\":null,\"requested\":false}'; })()"
    jsEnsurePersistentStorageJson :: IO JSVal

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
fetchRaw url methodName reqHeaders mBodyBytes =
    fetchRawWithOptions url methodName reqHeaders mBodyBytes False

-- | 離脱時の @keepalive@ 要求有無を指定してブラウザ Fetch API リクエストを実行する (M85 P-SYNC-02)。
-- JS ブリッジ側の合算 64 KiB 枠を超える場合は自動的に通常 @fetch@ へフォールバックする。
fetchRawWithOptions :: Text -> Text -> [(Text, Text)] -> Maybe ByteString -> Bool -> IO RawFetchResult
#ifdef WASM
fetchRawWithOptions url methodName reqHeaders mBodyBytes useKeepalive = do
    let metaJson :: Text
        metaJson = encodeFetchMetaJsonWithOptions methodName reqHeaders defaultFetchTimeoutMs useKeepalive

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
fetchRawWithOptions _url _methodName _reqHeaders _mBodyBytes _useKeepalive =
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

-- | PWA スタンドアロンモードのルート (@/@) からの最終閲覧文書自動復元時に、
-- 現在パスを @targetPath@ へ @history.replaceState@ で置換したうえで、
-- 初回のユーザー操作 (transient user activation) 発生時に @homePath@ + @targetPath@ の
-- 履歴深さ 2 を遅延補完するよう予約する (M85 P-STATE-06)。
replaceAndArmPwaBackPath :: Text -> Text -> IO ()
#ifdef WASM
replaceAndArmPwaBackPath homePath targetPath = do
    homeVal   <- toJSVal homePath
    targetVal <- toJSVal targetPath
    jsReplaceAndArmPwaBackPath homeVal targetVal
#else
replaceAndArmPwaBackPath _homePath _targetPath = pure ()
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

-- | 起動クリティカルパスの区間所要時間 (ミリ秒) および直接ストリーミング経路の診断値 (M83 P-PWA-05)。
data BootTimingDiagnostics = BootTimingDiagnostics
    { wasmInstantiateMs   :: !(Maybe Double)
      -- ^ Wasm 取得・コンパイル・インスタンス化所要時間 (ms)
    , editorBridgeLoadMs  :: !(Maybe Double)
      -- ^ @editor-bridge.js@ 動的インポート所要時間 (ms)
    , wasiInitMs          :: !(Maybe Double)
      -- ^ @wasi.initialize@ 所要時間 (ms)
    , bootIdbPrefetchMs   :: !(Maybe Double)
      -- ^ Wasm 並列単一 Tx IndexedDB プリリード所要時間 (ms; M83 Phase 2)
    , instantShellReadyMs :: !(Maybe Double)
      -- ^ ナビゲーション開始から Wasm 起動前即時閲覧シェル表示までの経過時間 (ms; M86 Phase 1)
    , hsStartAtMs         :: !(Maybe Double)
      -- ^ ナビゲーション開始から @hs_start()@ 到達までの経過時間 (ms)
    , firstEditorReadyMs  :: !(Maybe Double)
      -- ^ ナビゲーション開始から初回 CodeMirror 6 マウント完了までの経過時間 (ms)
    , wasmDirectResponse  :: !(Maybe Bool)
      -- ^ @WebAssembly.instantiateStreaming@ へ実 @Response@ を直接渡せたか ('Just True' で直接渡し)
    } deriving (Eq)

-- | 初期・未取得状態の 'BootTimingDiagnostics'。
emptyBootTimingDiagnostics :: BootTimingDiagnostics
emptyBootTimingDiagnostics = BootTimingDiagnostics
    { wasmInstantiateMs   = Nothing
    , editorBridgeLoadMs  = Nothing
    , wasiInitMs          = Nothing
    , bootIdbPrefetchMs   = Nothing
    , instantShellReadyMs = Nothing
    , hsStartAtMs         = Nothing
    , firstEditorReadyMs  = Nothing
    , wasmDirectResponse  = Nothing
    }

-- | 実機 Android PWA の起動内訳・メモリ水位・ページ破棄復帰・ストレージ永続化状態の診断スナップショット (M83 P-PWA-05)。
-- バイト数は 32-bit Wasm の 'Int' オーバーフロー (2 GiB 超の @jsHeapSizeLimit@) を防ぐため 'Int64' を使用する。
data RuntimeDiagnostics = RuntimeDiagnostics
    { wasmLinearMemoryBytes :: !(Maybe Int64)
      -- ^ Wasm リニアメモリ現在サイズ (@instance.exports.memory.buffer.byteLength@、バイト)
    , jsHeapUsedBytes       :: !(Maybe Int64)
      -- ^ JS ヒープ使用量 (@performance.memory.usedJSHeapSize@、Chromium 補助参考値)
    , jsHeapTotalBytes      :: !(Maybe Int64)
      -- ^ JS ヒープ確保総量 (@performance.memory.totalJSHeapSize@、Chromium 補助参考値)
    , jsHeapLimitBytes      :: !(Maybe Int64)
      -- ^ JS ヒープ上限 (@performance.memory.jsHeapSizeLimit@、Chromium 補助参考値)
    , wasDiscarded          :: !Bool
      -- ^ 今回の起動が @document.wasDiscarded === true@ による破棄復帰か
    , discardCount          :: !Int
      -- ^ 同一 @sessionStorage@ セッション内で観測された破棄復帰回数
    , pwaStandalone         :: !Bool
      -- ^ PWA スタンドアロンモードで起動中か
    , storagePersisted      :: !(Maybe Bool)
      -- ^ @navigator.storage.persisted()@ の結果 ('Nothing' は非対応)
    , bootPhases            :: !BootTimingDiagnostics
      -- ^ 起動タイムラインの各区間計測値
    } deriving (Eq)

-- | 初期・未取得状態の 'RuntimeDiagnostics'。
emptyRuntimeDiagnostics :: RuntimeDiagnostics
emptyRuntimeDiagnostics = RuntimeDiagnostics
    { wasmLinearMemoryBytes = Nothing
    , jsHeapUsedBytes       = Nothing
    , jsHeapTotalBytes      = Nothing
    , jsHeapLimitBytes      = Nothing
    , wasDiscarded          = False
    , discardCount          = 0
    , pwaStandalone         = False
    , storagePersisted      = Nothing
    , bootPhases            = emptyBootTimingDiagnostics
    }

instance FromJSON BootTimingDiagnostics where
    parseJSON = Aeson.withObject "BootTimingDiagnostics" $ \ obj ->
        BootTimingDiagnostics
            <$> (sanitizeNonNegDouble =<< obj Aeson..:? "wasmInstantiateMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "editorBridgeLoadMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "wasiInitMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "bootIdbPrefetchMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "instantShellReadyMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "hsStartAtMs")
            <*> (sanitizeNonNegDouble =<< obj Aeson..:? "firstEditorReadyMs")
            <*> obj Aeson..:? "wasmDirectResponse"
      where
        sanitizeNonNegDouble :: Maybe Double -> AesonTypes.Parser (Maybe Double)
        sanitizeNonNegDouble Nothing  = pure Nothing
        sanitizeNonNegDouble (Just v)
            | isNaN v || isInfinite v || v < 0 = pure Nothing
            | otherwise                        = pure (Just v)

instance FromJSON RuntimeDiagnostics where
    parseJSON = Aeson.withObject "RuntimeDiagnostics" $ \ obj ->
        RuntimeDiagnostics
            <$> (sanitizeNonNegInt64 =<< obj Aeson..:? "wasmLinearMemoryBytes")
            <*> (sanitizeNonNegInt64 =<< obj Aeson..:? "jsHeapUsedBytes")
            <*> (sanitizeNonNegInt64 =<< obj Aeson..:? "jsHeapTotalBytes")
            <*> (sanitizeNonNegInt64 =<< obj Aeson..:? "jsHeapLimitBytes")
            <*> obj Aeson..:? "wasDiscarded" Aeson..!= False
            <*> (max 0 <$> obj Aeson..:? "discardCount" Aeson..!= 0)
            <*> obj Aeson..:? "pwaStandalone" Aeson..!= False
            <*> obj Aeson..:? "storagePersisted"
            <*> obj Aeson..:? "bootPhases" Aeson..!= emptyBootTimingDiagnostics
      where
        sanitizeNonNegInt64 :: Maybe Int64 -> AesonTypes.Parser (Maybe Int64)
        sanitizeNonNegInt64 Nothing  = pure Nothing
        sanitizeNonNegInt64 (Just n)
            | n < 0     = pure Nothing
            | otherwise = pure (Just n)

-- | JS 診断ブリッジが返した JSON 文字列から 'RuntimeDiagnostics' を純粋にデコードする。
decodeRuntimeDiagnosticsJson :: Text -> RuntimeDiagnostics
decodeRuntimeDiagnosticsJson rawJson =
    fromMaybe emptyRuntimeDiagnostics (Aeson.decodeStrict' (TxtEnc.encodeUtf8 rawJson))

-- | ブラウザの実行時パフォーマンス・メモリ・破棄診断スナップショットを取得する。
readRuntimeDiagnostics :: IO RuntimeDiagnostics
#ifdef WASM
readRuntimeDiagnostics = do
    rawVal  <- jsReadRuntimeDiagnosticsJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure (maybe emptyRuntimeDiagnostics decodeRuntimeDiagnosticsJson mRawTxt)
#else
readRuntimeDiagnostics = pure emptyRuntimeDiagnostics
#endif

-- | JS 診断ブリッジが返した @ensurePersistentStorageJson@ 応答から永続化結果 ('Just True' / 'Just False' / 'Nothing') を純粋デコードする (M85 P-SYNC-05)。
decodeStoragePersistResultJson :: Text -> Maybe Bool
decodeStoragePersistResultJson rawJson = do
    val <- Aeson.decodeStrict' (TxtEnc.encodeUtf8 rawJson)
    join (AesonTypes.parseMaybe parsePersisted val)
  where
    parsePersisted :: Aeson.Value -> AesonTypes.Parser (Maybe Bool)
    parsePersisted = Aeson.withObject "StoragePersistResult" $ \ obj ->
        obj Aeson..:? "persisted"

-- | @navigator.storage.persisted()@ を確認し、未保護であれば静かに @navigator.storage.persist()@ を 1 回試行する (M85 P-SYNC-05)。
ensurePersistentStorage :: IO (Maybe Bool)
#ifdef WASM
ensurePersistentStorage = do
    rawVal  <- jsEnsurePersistentStorageJson
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure (mRawTxt >>= decodeStoragePersistResultJson)
#else
ensurePersistentStorage = pure Nothing
#endif

-- | 診断用の所要時間 (ミリ秒) を小数第 1 位までのテキストへ整形する。
formatDiagnosticsMs :: Double -> Text
formatDiagnosticsMs v = Txt.pack (showFFloat (Just 1) v " ms")

-- | 診断用のバイトサイズを 2 進接頭辞 (@MiB@ / @KiB@ / @B@) へ整形する。
formatDiagnosticsBytes :: Int64 -> Text
formatDiagnosticsBytes n
    | n >= 1048576 =
        let mib :: Double
            mib = fromIntegral n / 1048576.0
        in  Txt.pack (showFFloat (Just 2) mib " MiB")
    | n >= 1024 =
        let kib :: Double
            kib = fromIntegral n / 1024.0
        in  Txt.pack (showFFloat (Just 1) kib " KiB")
    | otherwise = Txt.pack (show n) <> " B"

-- | クリップボードコピーおよび実機比較向けに、ビルド・SW・実行時診断を整形テキストへ変換する。
formatRuntimeDiagnosticsReport :: ClientBuildInfo -> ServiceWorkerStatus -> RuntimeDiagnostics -> Text
formatRuntimeDiagnosticsReport buildInfo sw diag =
    Txt.intercalate "\n"
        [ "TamaTsuzura Diagnostics"
        , "commit: " <> fromMaybe "-" buildInfo.commit
        , "cacheVersion: " <> fromMaybe "-" buildInfo.cacheVersion
        , "sw: supported=" <> fmtBool sw.supported
            <> " registered=" <> fmtBool sw.registered
            <> " controller=" <> fmtBool sw.hasController
            <> " caches=" <> Txt.pack (show (length sw.cacheNames))
        , "pwaStandalone: " <> fmtBool diag.pwaStandalone
        , "wasDiscarded: " <> fmtBool diag.wasDiscarded
            <> " (sessionCount=" <> Txt.pack (show diag.discardCount) <> ")"
        , "storagePersisted: " <> maybe "unsupported" fmtBool diag.storagePersisted
        , "wasmDirectResponse: " <> maybe "-" fmtBool bp.wasmDirectResponse
        , "boot.wasmInstantiateMs: " <> maybe "-" formatDiagnosticsMs bp.wasmInstantiateMs
        , "boot.editorBridgeLoadMs: " <> maybe "-" formatDiagnosticsMs bp.editorBridgeLoadMs
        , "boot.wasiInitMs: " <> maybe "-" formatDiagnosticsMs bp.wasiInitMs
        , "boot.bootIdbPrefetchMs: " <> maybe "-" formatDiagnosticsMs bp.bootIdbPrefetchMs
        , "boot.instantShellReadyMs: " <> maybe "-" formatDiagnosticsMs bp.instantShellReadyMs
        , "boot.hsStartAtMs: " <> maybe "-" formatDiagnosticsMs bp.hsStartAtMs
        , "boot.firstEditorReadyMs: " <> maybe "-" formatDiagnosticsMs bp.firstEditorReadyMs
        , "memory.wasmLinear: " <> maybe "-" formatDiagnosticsBytes diag.wasmLinearMemoryBytes
        , "memory.jsHeapUsed: " <> maybe "-" formatDiagnosticsBytes diag.jsHeapUsedBytes
        , "memory.jsHeapTotal: " <> maybe "-" formatDiagnosticsBytes diag.jsHeapTotalBytes
        , "memory.jsHeapLimit: " <> maybe "-" formatDiagnosticsBytes diag.jsHeapLimitBytes
        ]
  where
    bp :: BootTimingDiagnostics
    bp = diag.bootPhases

    fmtBool :: Bool -> Text
    fmtBool True  = "true"
    fmtBool False = "false"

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
deriving instance Show BootTimingDiagnostics
deriving instance Show RuntimeDiagnostics
#endif
