{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Middleware.BodyLimit
    ( -- * リクエストボディ・JSON ネスト上限定数
      maxRawRequestBodyBytes
    , maxAuthRequestBodyBytes
    , maxPreferencesRequestBodyBytes
    , maxCursorRequestBodyBytes
    , maxBatchRequestBodyBytes
    , maxTemplateRequestBodyBytes
    , maxJsonNestingDepth
      -- * JSON ネスト深度検証・ボディ制限ミドルウェア
    , validateJsonNestingDepth
    , limitRequestBodyMiddleware
    ) where

import           Control.Exception           (Exception, catch, throwIO)
import qualified Data.Aeson                  as Aeson
import           Data.ByteString             (ByteString)
import qualified Data.ByteString             as BS
import qualified Data.ByteString.Char8       as BS8
import           Data.IORef                  (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           Data.Word                   (Word8)
import qualified Network.HTTP.Types          as Http
import qualified Network.Wai                 as Wai
import           TamaTsuzura.Common.Api      (ApiError(..), ApiErrorCode(..))
import           TamaTsuzura.Server.Api
    ( ApiRoutePolicy(..)
    , RouteBodyLimitClass(..)
    , jsonContentType
    , normalizedRequestPathSegments
    , resolveApiRoutePolicy
    )
import           TamaTsuzura.Server.TextUtil (asciiLowerBS)

-- | 生の HTTP リクエストボディに対するハード上限 (16 MiB)。
maxRawRequestBodyBytes :: Int
maxRawRequestBodyBytes = 16 * 1024 * 1024

-- | 認証系エンドポイント (@/api/auth/*@) に対するリクエストボディ上限 (16 KiB)。
maxAuthRequestBodyBytes :: Int
maxAuthRequestBodyBytes = 16 * 1024

-- | ユーザー設定同期 (@PUT /api/auth/preferences@) に対する生リクエストボディ上限 (512 KiB)。
maxPreferencesRequestBodyBytes :: Int
maxPreferencesRequestBodyBytes = 512 * 1024

-- | カーソル位置バッチ同期 (@PUT /api/auth/preferences/cursors@) に対する生リクエストボディ上限 (64 KiB)。
maxCursorRequestBodyBytes :: Int
maxCursorRequestBodyBytes = 64 * 1024

-- | 文書一括操作 (@POST /api/documents/batch@) に対する生リクエストボディ上限 (64 KiB)。
maxBatchRequestBodyBytes :: Int
maxBatchRequestBodyBytes = 64 * 1024

-- | 文書テンプレート作成・更新に対する生リクエストボディ上限 (256 KiB)。
maxTemplateRequestBodyBytes :: Int
maxTemplateRequestBodyBytes = 256 * 1024

-- | JSON リクエストボディの最大ネスト深度上限 (16 階層)。
maxJsonNestingDepth :: Int
maxJsonNestingDepth = 16

data JsonDepthScanState = JsonDepthScanState
    { inString :: !Bool
    , escaped  :: !Bool
    , depth    :: !Int
    }

initialJsonDepthScanState :: JsonDepthScanState
initialJsonDepthScanState = JsonDepthScanState
    { inString = False
    , escaped  = False
    , depth    = 0
    }

data RequestBodyTooLarge = RequestBodyTooLarge
    deriving (Show)

instance Exception RequestBodyTooLarge

newtype JsonNestingTooDeep = JsonNestingTooDeep Text
    deriving (Show)

instance Exception JsonNestingTooDeep

-- | JSON バイト列のネスト深度が @maxDepth@ 以下であることを軽量スキャナで事前検証する。
validateJsonNestingDepth :: Int -> ByteString -> Either Text ()
validateJsonNestingDepth maxDepth bs =
    case stepJsonDepthChunk maxDepth initialJsonDepthScanState bs of
        Left err -> Left err
        Right _  -> Right ()

-- | ルート属性表 ('resolveApiRoutePolicy') に基づき、リクエストボディサイズ上限と
-- JSON ネスト深度上限をチャンク読み込み段階で強制する WAI ミドルウェア。
limitRequestBodyMiddleware :: Int -> Int -> Int -> Wai.Middleware
limitRequestBodyMiddleware defaultMaxBytes smallMaxBytes maxNestDepth app req respond =
    let policy :: ApiRoutePolicy
        policy = resolveApiRoutePolicy (Wai.requestMethod req) (normalizedRequestPathSegments req)

        maxBytes :: Int
        maxBytes = resolveBodyLimitBytes policy.bodyLimitClass

        scanJsonDepth :: Bool
        scanJsonDepth = isJsonContentTypeHeader (Wai.requestHeaders req)
    in  case Wai.requestBodyLength req of
            Wai.KnownLength len
                | len > fromIntegral maxBytes ->
                    respond (payloadTooLargeResponse maxBytes)
            _ -> do
                bytesReadRef <- newIORef (0 :: Int)
                depthStateRef <- newIORef initialJsonDepthScanState
                let guardedReq :: Wai.Request
                    guardedReq = Wai.setRequestBodyChunks (readLimitedChunk maxBytes scanJsonDepth bytesReadRef depthStateRef) req
                (app guardedReq respond `catch` handleTooLarge maxBytes) `catch` handleTooDeep
  where
    resolveBodyLimitBytes :: RouteBodyLimitClass -> Int
    resolveBodyLimitBytes BodyLimitDocument    = defaultMaxBytes
    resolveBodyLimitBytes BodyLimitBatch       = min defaultMaxBytes maxBatchRequestBodyBytes
    resolveBodyLimitBytes BodyLimitTemplate    = min defaultMaxBytes maxTemplateRequestBodyBytes
    resolveBodyLimitBytes BodyLimitPreferences = min defaultMaxBytes maxPreferencesRequestBodyBytes
    resolveBodyLimitBytes BodyLimitCursor      = min defaultMaxBytes maxCursorRequestBodyBytes
    resolveBodyLimitBytes BodyLimitDefault     = smallMaxBytes

    isJsonContentTypeHeader :: Http.RequestHeaders -> Bool
    isJsonContentTypeHeader hdrs = case lookup Http.hContentType hdrs of
        Nothing -> False
        Just ct ->
            let trimmed :: ByteString
                trimmed = BS8.dropWhile (\ ch -> ch == ' ' || ch == '\t') ct
            in  BS8.isPrefixOf "application/json" (asciiLowerBS trimmed)

    readLimitedChunk :: Int -> Bool -> IORef Int -> IORef JsonDepthScanState -> IO ByteString
    readLimitedChunk maxBytes scanJsonDepth bytesReadRef depthStateRef = do
        chunk <- Wai.getRequestBodyChunk req
        if BS.null chunk
            then pure chunk
            else do
                exceeded <- atomicModifyIORef' bytesReadRef $ \ acc ->
                    let next :: Int
                        next = acc + BS.length chunk
                    in  (next, next > maxBytes)
                if exceeded
                    then throwIO RequestBodyTooLarge
                    else if scanJsonDepth
                        then do
                            curState <- readIORef depthStateRef
                            case stepJsonDepthChunk maxNestDepth curState chunk of
                                Left errMsg -> throwIO (JsonNestingTooDeep errMsg)
                                Right nextState -> do
                                    writeIORef depthStateRef nextState
                                    pure chunk
                        else pure chunk

    handleTooLarge :: Int -> RequestBodyTooLarge -> IO Wai.ResponseReceived
    handleTooLarge maxBytes RequestBodyTooLarge = respond (payloadTooLargeResponse maxBytes)

    handleTooDeep :: JsonNestingTooDeep -> IO Wai.ResponseReceived
    handleTooDeep (JsonNestingTooDeep errMsg) =
        respond $
            Wai.responseLBS
                Http.status400
                [(Http.hContentType, jsonContentType)]
                ( Aeson.encode ApiError
                    { code    = ErrValidation
                    , message = errMsg
                    , field   = Nothing
                    }
                )

    payloadTooLargeResponse :: Int -> Wai.Response
    payloadTooLargeResponse maxBytes =
        Wai.responseLBS
            Http.status413
            [(Http.hContentType, jsonContentType)]
            ( Aeson.encode ApiError
                { code    = ErrPayloadTooLarge
                , message = "Request body exceeds maximum allowed size (" <> Txt.pack (show maxBytes) <> " bytes)"
                , field   = Nothing
                }
            )

stepJsonDepthChunk :: Int -> JsonDepthScanState -> ByteString -> Either Text JsonDepthScanState
stepJsonDepthChunk maxDepth initState bs =
    go initState 0
  where
    len :: Int
    len = BS.length bs

    go :: JsonDepthScanState -> Int -> Either Text JsonDepthScanState
    go !st !idx
        | idx >= len = Right st
        | otherwise  =
            let byte :: Word8
                byte = BS.index bs idx
            in  if st.inString
                    then
                        if st.escaped
                            then go st { escaped = False } (idx + 1)
                            else case byte of
                                92 -> go st { escaped = True } (idx + 1)
                                34 -> go st { inString = False } (idx + 1)
                                _  -> go st (idx + 1)
                    else case byte of
                        34  -> go st { inString = True } (idx + 1)
                        91  -> enterContainer st (idx + 1)
                        123 -> enterContainer st (idx + 1)
                        93  -> go st { depth = max 0 (st.depth - 1) } (idx + 1)
                        125 -> go st { depth = max 0 (st.depth - 1) } (idx + 1)
                        _   -> go st (idx + 1)

    enterContainer :: JsonDepthScanState -> Int -> Either Text JsonDepthScanState
    enterContainer st nextIdx =
        let nextDepth :: Int
            nextDepth = st.depth + 1
        in  if nextDepth > maxDepth
                then Left ("JSON nesting depth exceeds maximum allowed limit (" <> Txt.pack (show maxDepth) <> ")")
                else go st { depth = nextDepth } nextIdx
