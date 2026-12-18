{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Middleware.ErrorNormalize
    ( -- * 未捕捉例外保護・エラー応答正規化
      catchUncaughtExceptionsMiddleware
    , normalizeErrorResponseMiddleware
    , jsonErrorResponse
    , warpBadRequestResponse
    , warpExceptionResponse
    , internalServerError
    ) where

import           Control.Exception                      (SomeAsyncException, SomeException, catch, fromException, throwIO)
import qualified Data.Aeson                             as Aeson
import qualified Data.ByteString.Char8                  as BS8
import           Data.IORef                             (newIORef, readIORef, writeIORef)
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import qualified Data.Text.Encoding                     as TxtEnc
import           Data.Time.Clock                        (getCurrentTime)
import qualified Network.HTTP.Types                     as Http
import qualified Network.Wai                            as Wai
import           TamaTsuzura.Common.Api                 (ApiError(..), ApiErrorCode(..))
import           TamaTsuzura.Server.Api                 (jsonContentType)
import           TamaTsuzura.Server.Logging             (formatErrorLogLine, sanitizeLogPath, writeLogLineStderr)
import           TamaTsuzura.Server.Middleware.Security
    ( defaultApiContentSecurityPolicy
    , defaultCrossOriginOpenerPolicy
    , defaultCrossOriginResourcePolicy
    , defaultPermissionsPolicy
    )
import           TamaTsuzura.Server.TextUtil            (asciiLowerBS)

-- | 汎用 500 Internal Server Error 応答 (クライアントへの内部情報漏洩を遮断)。
internalServerError :: ApiError
internalServerError = ApiError
    { code    = ErrInternalServer
    , message = "Internal server error"
    , field   = Nothing
    }

-- | リクエスト処理中の未捕捉同期例外を WAI ミドルウェア層で捕捉し、
-- ヘッダ未送出時のみ stderr へ構造化 JSONL 記録したうえで JSON HTTP 500 を返却する。
catchUncaughtExceptionsMiddleware :: Wai.Middleware
catchUncaughtExceptionsMiddleware app req respond = do
    responseStartedRef <- newIORef False
    let trackedRespond :: Wai.Response -> IO Wai.ResponseReceived
        trackedRespond res = do
            writeIORef responseStartedRef True
            respond res
    app req trackedRespond `catch` \ (ex :: SomeException) ->
        case fromException ex :: Maybe SomeAsyncException of
            Just asyncEx -> throwIO asyncEx
            Nothing -> do
                now <- getCurrentTime
                let methodTxt :: Text
                    methodTxt = TxtEnc.decodeUtf8Lenient (Wai.requestMethod req)

                    pathTxt :: Text
                    pathTxt = sanitizeLogPath (Wai.rawPathInfo req)
                writeLogLineStderr
                    (formatErrorLogLine now "http_uncaught_exception" (Just methodTxt) (Just pathTxt) (Txt.pack (show ex)))
                alreadyStarted <- readIORef responseStartedRef
                if alreadyStarted
                    then throwIO ex
                    else respond (jsonErrorResponse Http.status500 internalServerError)

-- | Servant が空ボディやプレーンテキストで返すフレームワーク標準エラー (405 / 415 等) を
-- OpenAPI 仕様に準拠した JSON 'ApiError' レスポンスへ統一するミドルウェア。
normalizeErrorResponseMiddleware :: Wai.Middleware
normalizeErrorResponseMiddleware app req respond =
    app req $ \ res ->
        let status :: Http.Status
            status = Wai.responseStatus res

            headers :: Http.ResponseHeaders
            headers = Wai.responseHeaders res
        in  if Http.statusCode status >= 400 && not (hasJsonContentType headers)
                then respond (buildFallbackErrorResponse status headers)
                else respond res
  where
    hasJsonContentType :: Http.ResponseHeaders -> Bool
    hasJsonContentType headers = case lookup Http.hContentType headers of
        Nothing -> False
        Just ct -> BS8.isPrefixOf "application/json" (asciiLowerBS ct)

    buildFallbackErrorResponse :: Http.Status -> Http.ResponseHeaders -> Wai.Response
    buildFallbackErrorResponse status origHeaders =
        let apiErr :: ApiError
            apiErr = statusToFallbackApiError status

            preservedHeaders :: Http.ResponseHeaders
            preservedHeaders = filter (\ (name, _) -> name == "Allow") origHeaders
        in  Wai.responseLBS
                status
                ((Http.hContentType, jsonContentType) : preservedHeaders)
                (Aeson.encode apiErr)

    statusToFallbackApiError :: Http.Status -> ApiError
    statusToFallbackApiError status = case Http.statusCode status of
        401 -> ApiError { code = ErrUnauthorized,       message = "Authentication required",                             field = Nothing }
        403 -> ApiError { code = ErrForbidden,          message = "Forbidden",                                           field = Nothing }
        404 -> ApiError { code = ErrNotFound,           message = "Endpoint not found",                                  field = Nothing }
        405 -> ApiError { code = ErrMethodNotAllowed,   message = "Method not allowed",                                  field = Nothing }
        406 -> ApiError { code = ErrValidation,         message = "Not acceptable (only application/json is supported)", field = Nothing }
        413 -> ApiError { code = ErrPayloadTooLarge,    message = "Request payload too large",                           field = Nothing }
        415 -> ApiError { code = ErrValidation,         message = "Unsupported media type (expected application/json)",  field = Nothing }
        503 -> ApiError { code = ErrServiceUnavailable, message = "Service temporarily unavailable",                     field = Nothing }
        code
            | code >= 500 -> internalServerError
            | otherwise   -> ApiError { code = ErrValidation, message = "Bad request", field = Nothing }

-- | 構造化 'ApiError' の JSON レスポンスを生成する。
jsonErrorResponse :: Http.Status -> ApiError -> Wai.Response
jsonErrorResponse status apiErr =
    Wai.responseLBS
        status
        [(Http.hContentType, jsonContentType)]
        (Aeson.encode apiErr)

-- | Warp の @setOnExceptionResponse@ で使用する構造化 JSON HTTP 400 レスポンス。
warpBadRequestResponse :: Wai.Response
warpBadRequestResponse =
    Wai.responseLBS
        Http.status400
        hardenedErrorHeaders
        ( Aeson.encode ApiError
            { code    = ErrValidation
            , message = "Bad request"
            , field   = Nothing
            }
        )

-- | Warp の @setOnExceptionResponse@ で使用する構造化 JSON HTTP 500 レスポンス。
warpExceptionResponse :: SomeException -> Wai.Response
warpExceptionResponse _ =
    Wai.responseLBS
        Http.status500
        hardenedErrorHeaders
        (Aeson.encode internalServerError)

hardenedErrorHeaders :: Http.ResponseHeaders
hardenedErrorHeaders =
    [ (Http.hContentType, jsonContentType)
    , ("Cache-Control", "no-store")
    , ("Content-Security-Policy", defaultApiContentSecurityPolicy)
    , ("Permissions-Policy", defaultPermissionsPolicy)
    , ("Cross-Origin-Opener-Policy", defaultCrossOriginOpenerPolicy)
    , ("Cross-Origin-Resource-Policy", defaultCrossOriginResourcePolicy)
    , ("X-Content-Type-Options", "nosniff")
    , ("X-Frame-Options", "DENY")
    , ("Referrer-Policy", "no-referrer")
    ]
