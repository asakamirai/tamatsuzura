{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Ffi
    ( -- * Fetch JSFFI 型・純粋エンコード/デコード
      RawFetchResult(..)
    , defaultFetchTimeoutMs
    , encodeFetchOptionsJson
    , encodeFetchMetaJson
    , decodeFetchResultJson
    , decodeFetchEnvelope
      -- * ブラウザ JSFFI エンドポイント
    , fetchRaw
    , readConfiguredApiBaseUrl
    , readConfiguredAppBasePath
    , readDerivedAppBasePath
    , readLocationPathname
    , pushBrowserPath
    , replaceBrowserPath
    , delayMs
    , scrollElementIntoViewById
      -- * 通知トースト自動消去タイマー JSFFI
    , startNoticeTimer
    , pauseNoticeTimer
    , resumeNoticeTimer
    , cancelNoticeTimer
    , noticeEventsSub
    ) where

import           Data.Aeson            (FromJSON(..), ToJSON(..))
import qualified Data.Aeson            as Aeson
import qualified Data.Aeson.Key        as AesonKey
import           Data.ByteString       (ByteString)
import qualified Data.ByteString.Lazy  as LazyBS
import           Data.Maybe            (fromMaybe)
import           Data.Text             (Text)
import qualified Data.Text             as Txt
import qualified Data.Text.Encoding    as TxtEnc
import           Miso.Effect           (Sub)
import           Text.Read             (readMaybe)
#ifdef WASM
import           GHC.Wasm.Prim         (JSVal)
import           Miso.DSL              (fromJSVal, toJSVal)
import           Miso.FFI              (asyncCallback1)
#endif

-- | ブラウザの Fetch API 呼び出しから返却される低レベル結果。
-- HTTP 4xx/5xx も含めてサーバが返したレスポンス本文を失わずに上位 API クライアント層へ渡すため、
-- ネットワーク失敗と HTTP レスポンス受信を明確に分離して表現する。
data RawFetchResult
    = RawFetchOk !Int !(Maybe Text) !ByteString
      -- ^ HTTP レスポンスを受信した (HTTP ステータスコード, 任意の @X-TamaTsuzura-User-Id@ ヘッダ値, UTF-8 レスポンス本文)
    | RawFetchFailed !Text
      -- ^ ネットワーク切断・CORS/TLS 失敗・JS 実行時エラー等によりレスポンスを得られなかった
    deriving (Eq, Show)

-- | JSFFI 経由でブラウザ @fetch@ へ渡すシリアライズ済みリクエスト設定。
data FetchJsOptions = FetchJsOptions
    { method  :: !Text
    , headers :: ![(Text, Text)]
    , body    :: !(Maybe Text)
    } deriving (Eq, Show)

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
    , body       :: !(Maybe Text)
    , errMsg     :: !(Maybe Text)
    } deriving (Eq, Show)

instance FromJSON FetchJsPayload where
    parseJSON = Aeson.withObject "FetchJsPayload" $ \ obj ->
        FetchJsPayload
            <$> obj Aeson..:  "ok"
            <*> obj Aeson..:? "status"
            <*> obj Aeson..:? "authUserId"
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
                        mAuthUid = normalizeAuthUserIdHeader payload.authUserId
                    in  RawFetchOk sc mAuthUid (TxtEnc.encodeUtf8 bodyText)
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
    } deriving (Eq, Show)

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
-- (@OK2\\n<status>\\n<authUserId>\\n<body>@ / 後方互換 @OK\\n<status>\\n<body>@ / @ERR\\n<message>@) を
-- 'RawFetchResult' へ純粋にデコードする。
-- レスポンス本文全体を @JSON.stringify@ で二重エスケープせずに受け渡すことで、32-bit Wasm のピークメモリを削減する。
decodeFetchEnvelope :: Text -> RawFetchResult
decodeFetchEnvelope rawText
    | Just rest <- Txt.stripPrefix "OK2\n" rawText =
        let (statusLine, afterStatus) = Txt.breakOn "\n" rest
        in  case (readMaybe (Txt.unpack statusLine), Txt.stripPrefix "\n" afterStatus) of
                (Just sc, Just afterStatusLine) ->
                    let (uidLine, afterUid) = Txt.breakOn "\n" afterStatusLine
                    in  case Txt.stripPrefix "\n" afterUid of
                            Just bodyText ->
                                RawFetchOk sc (normalizeAuthUserIdHeader (Just uidLine)) (TxtEnc.encodeUtf8 bodyText)
                            Nothing ->
                                RawFetchFailed "Malformed JSFFI fetch auth header envelope"
                _ ->
                    RawFetchFailed "Malformed JSFFI fetch status envelope"
    | Just rest <- Txt.stripPrefix "OK\n" rawText =
        let (statusLine, afterStatus) = Txt.breakOn "\n" rest
        in  case (readMaybe (Txt.unpack statusLine), Txt.stripPrefix "\n" afterStatus) of
                (Just sc, Just bodyText) ->
                    RawFetchOk sc Nothing (TxtEnc.encodeUtf8 bodyText)
                _ ->
                    RawFetchFailed "Malformed JSFFI fetch status envelope"
    | Just errText <- Txt.stripPrefix "ERR\n" rawText =
        RawFetchFailed (if Txt.null errText then "Network request failed" else errText)
    | otherwise =
        RawFetchFailed "Malformed JSFFI fetch envelope"

normalizeAuthUserIdHeader :: Maybe Text -> Maybe Text
normalizeAuthUserIdHeader mRaw = case fmap Txt.strip mRaw of
    Just trimmed | not (Txt.null trimmed) -> Just trimmed
    _                                     -> Nothing

#ifdef WASM
foreign import javascript safe
    "(async () => { const meta = JSON.parse($2); const controller = typeof AbortController !== 'undefined' ? new AbortController() : null; const timeoutMs = typeof meta.timeoutMs === 'number' && meta.timeoutMs > 0 ? meta.timeoutMs : 30000; const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null; try { const init = { method: meta.method, headers: meta.headers, credentials: 'same-origin', cache: 'no-store' }; if (controller) { init.signal = controller.signal; } if ($3) { init.body = $4; } const res = await fetch($1, init); const bodyText = await res.text(); const authUserId = (res.headers && typeof res.headers.get === 'function' ? (res.headers.get('X-TamaTsuzura-User-Id') || '') : '').replace(/[\\r\\n]/g, ''); return 'OK2\\n' + res.status + '\\n' + authUserId + '\\n' + bodyText; } catch (err) { const isTimeout = Boolean(err && (err.name === 'AbortError' || err.name === 'TimeoutError')); const msg = isTimeout ? ('Request timed out after ' + timeoutMs + 'ms') : ((err && err.message) ? String(err.message) : String(err)); return 'ERR\\n' + msg; } finally { if (timer !== null) { clearTimeout(timer); } } })()"
    jsFetchRaw :: JSVal -> JSVal -> Bool -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof globalThis.__TAMATSUZURA_API_BASE__ === 'string') { return globalThis.__TAMATSUZURA_API_BASE__; } if (typeof document !== 'undefined' && document.querySelector) { const meta = document.querySelector('meta[name=\"tamatsuzura-api-base\"]'); if (meta && typeof meta.content === 'string') { return meta.content; } } return ''; })()"
    jsReadApiBaseUrl :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof globalThis.__TAMATSUZURA_APP_BASE__ === 'string') { return globalThis.__TAMATSUZURA_APP_BASE__; } if (typeof document !== 'undefined' && document.querySelector) { const meta = document.querySelector('meta[name=\"tamatsuzura-app-base\"]'); if (meta && typeof meta.content === 'string') { return meta.content; } } return ''; })()"
    jsReadAppBasePath :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof globalThis.__TAMATSUZURA_DERIVED_APP_BASE__ === 'string') { return globalThis.__TAMATSUZURA_DERIVED_APP_BASE__; } return ''; })()"
    jsReadDerivedAppBasePath :: IO JSVal

foreign import javascript unsafe
    "(() => { if (typeof window !== 'undefined' && window.location && typeof window.location.pathname === 'string') { return window.location.pathname; } return ''; })()"
    jsReadLocationPathname :: IO JSVal

foreign import javascript unsafe
    "(() => { try { if (typeof window !== 'undefined' && window.history && typeof window.history.pushState === 'function' && window.location) { if (window.location.pathname === $1) { return; } window.history.pushState(null, '', $1); } } catch (_err) {} })()"
    jsPushBrowserPath :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { try { if (typeof window !== 'undefined' && window.history && typeof window.history.replaceState === 'function' && window.location) { if (window.location.pathname === $1) { return; } window.history.replaceState(null, '', $1); } } catch (_err) {} })()"
    jsReplaceBrowserPath :: JSVal -> IO ()

foreign import javascript safe
    "new Promise((resolve) => setTimeout(resolve, Math.max(0, $1)))"
    jsDelayMs :: Int -> IO ()

foreign import javascript unsafe
    "(() => { if (typeof document !== 'undefined' && typeof document.getElementById === 'function') { const el = document.getElementById($1); if (el && typeof el.scrollIntoView === 'function') { el.scrollIntoView({ behavior: 'smooth', block: 'center' }); } } })()"
    jsScrollElementIntoViewById :: JSVal -> IO ()

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraToast && typeof globalThis.__tamatsuzuraToast.start === 'function') { globalThis.__tamatsuzuraToast.start($1, $2); }"
    jsStartNoticeTimer :: Int -> Int -> IO ()

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraToast && typeof globalThis.__tamatsuzuraToast.pause === 'function') { globalThis.__tamatsuzuraToast.pause($1); }"
    jsPauseNoticeTimer :: Int -> IO ()

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraToast && typeof globalThis.__tamatsuzuraToast.resume === 'function') { globalThis.__tamatsuzuraToast.resume($1); }"
    jsResumeNoticeTimer :: Int -> IO ()

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraToast && typeof globalThis.__tamatsuzuraToast.cancel === 'function') { globalThis.__tamatsuzuraToast.cancel(); }"
    jsCancelNoticeTimer :: IO ()

foreign import javascript unsafe
    "if (globalThis.__tamatsuzuraToast && typeof globalThis.__tamatsuzuraToast.subscribe === 'function') { globalThis.__tamatsuzuraToast.subscribe($1); }"
    jsSubscribeNoticeExpired :: JSVal -> IO ()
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

-- | HTML の @\<meta name="tamatsuzura-api-base"\>@ または @globalThis.__TAMATSUZURA_API_BASE__@ から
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

-- | HTML の @\<meta name="tamatsuzura-app-base"\>@ または @globalThis.__TAMATSUZURA_APP_BASE__@ から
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

-- | @index.js@ が @import.meta.url@ から自動導出して公開した @globalThis.__TAMATSUZURA_DERIVED_APP_BASE__@ を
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

-- | 指定ミリ秒だけ待機する (ブラウザ Wasm 実行時は @setTimeout@ による非同期待機)。
-- ネイティブテスト環境ではデバウンス動作の単体テストを遅延なく検証できるよう即座に完了する。
delayMs :: Int -> IO ()
#ifdef WASM
delayMs = jsDelayMs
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
