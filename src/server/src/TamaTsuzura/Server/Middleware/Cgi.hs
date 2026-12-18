{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Server.Middleware.Cgi
    ( -- * CGI リクエスト正規化
      normalizeCgiRequest
    , cgiRequestMiddleware
    ) where

import           Data.ByteString       (ByteString)
import qualified Data.ByteString       as BS
import qualified Data.ByteString.Char8 as BS8
import           Data.Text             (Text)
import qualified Data.Text             as Txt
import qualified Network.Wai           as Wai

-- | Apache の @ScriptAlias /api /path/to/tamatsuzura-cgi@ 等のように
-- @SCRIPT_NAME@ 側が @/api@ を消費し @PATH_INFO@ が @/documents@ となる配置でも
-- Servant ルーティング (@/api/...@) と一致するようリクエストパスを正規化する。
normalizeCgiRequest :: Maybe Text -> Wai.Request -> Wai.Request
normalizeCgiRequest Nothing req = req
normalizeCgiRequest (Just scriptName) req
    | scriptEndsWithApi && not pathStartsWithApi =
        req
            { Wai.pathInfo    = "api" : Wai.pathInfo req
            , Wai.rawPathInfo = prependApiRawPath (Wai.rawPathInfo req)
            }
    | otherwise = req
  where
    trimmedScript :: Text
    trimmedScript = Txt.dropWhileEnd (== '/') scriptName

    scriptEndsWithApi :: Bool
    scriptEndsWithApi = trimmedScript == "/api" || Txt.isSuffixOf "/api" trimmedScript

    pathStartsWithApi :: Bool
    pathStartsWithApi = case Wai.pathInfo req of
        "api" : _ -> True
        _         -> False

    prependApiRawPath :: ByteString -> ByteString
    prependApiRawPath raw
        | BS.null raw            = "/api"
        | BS8.isPrefixOf "/" raw = "/api" <> raw
        | otherwise              = "/api/" <> raw

-- | CGI 環境 (@SCRIPT_NAME@ によるパス補正および @HTTPS@ / @REQUEST_SCHEME@ の反映) を
-- 'Wai.Request' へ適用するミドルウェア。
cgiRequestMiddleware :: Maybe Text -> Bool -> Wai.Middleware
cgiRequestMiddleware mScriptName cgiHttps app req =
    let normalizedPath :: Wai.Request
        normalizedPath = normalizeCgiRequest mScriptName req

        normalizedReq :: Wai.Request
        normalizedReq = normalizedPath
            { Wai.isSecure = Wai.isSecure normalizedPath || cgiHttps
            }
    in  app normalizedReq
