{-# LANGUAGE OverloadedStrings #-}

module TamaTsuzura.Server.Logging
    ( -- * 内部ヘッダ定数
      clientIpInternalHeaderName
      -- * 構造化 JSONL ログ生成 (純粋関数)
    , sanitizeLogPath
    , sanitizeLogMessage
    , formatAccessLogLine
    , formatErrorLogLine
    , formatLifecycleLogLine
      -- * WAI アクセスログミドルウェア・標準エラー出力
    , writeLogLineStderr
    , structuredAccessLogMiddleware
    ) where

import           Data.Aeson                          ((.=))
import qualified Data.Aeson                          as Aeson
import           Data.ByteString                     (ByteString)
import qualified Data.ByteString                     as BS
import qualified Data.ByteString.Lazy                as LBS
import qualified Data.Char                           as Char
import           Data.Int                            (Int64)
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import qualified Data.Text.Encoding                  as TxtEnc
import           Data.Time.Clock                     (UTCTime, getCurrentTime)
import           Data.Word                           (Word64)
import           GHC.Clock                           (getMonotonicTimeNSec)
import qualified Network.HTTP.Types                  as Http
import qualified Network.Wai                         as Wai
import qualified System.IO                           as Sys
import           TamaTsuzura.Server.Storage.Schema   (formatSqliteUtcTime)

-- | ミドルウェアで正規化したクライアント IP を Servant ハンドラおよびアクセスログへ渡すための内部ヘッダ名。
-- 'TamaTsuzura.Server.Auth.Middleware.normalizeRequestSecurityMiddleware' がクライアント送信値を必ず除去して上書きするため、スプーフィング不可。
clientIpInternalHeaderName :: Http.HeaderName
clientIpInternalHeaderName = "X-TamaTsuzura-Client-IP"

-- | HTTP リクエストパスをログ出力向けに正規化・秘匿化する。
-- クエリ文字列および制御文字を除去し、公開共有リンクの秘匿トークンを含むルート
-- (@/api/public/shared/<token>@ / @/shared/<token>@) は @<redacted>@ へマスクする。
sanitizeLogPath :: ByteString -> Text
sanitizeLogPath rawPath =
    let decoded :: Text
        decoded = Txt.filter (not . Char.isControl) (Txt.takeWhile (/= '?') (TxtEnc.decodeUtf8Lenient rawPath))

        redacted :: Text
        redacted = redactSharedTokens decoded
    in  if Txt.null redacted
            then "/"
            else Txt.take 256 redacted
  where
    redactSharedTokens :: Text -> Text
    redactSharedTokens pathTxt =
        case Txt.stripPrefix "/api/public/shared/" pathTxt of
            Just rest -> redactAfterPrefix "/api/public/shared/" rest
            Nothing -> case Txt.stripPrefix "/shared/" pathTxt of
                Just rest -> redactAfterPrefix "/shared/" rest
                Nothing   -> pathTxt

    redactAfterPrefix :: Text -> Text -> Text
    redactAfterPrefix prefix rest =
        let (tokSeg, remainder) = Txt.breakOn "/" rest
        in  if Txt.null tokSeg
                then prefix
                else prefix <> "<redacted>" <> remainder

-- | 例外・エラーメッセージを単一行 JSON ログ向けに制御文字除去＋長さ制限する。
sanitizeLogMessage :: Text -> Text
sanitizeLogMessage rawMsg =
    let cleaned :: Text
        cleaned = Txt.map (\ ch -> if Char.isControl ch then ' ' else ch) rawMsg
    in  Txt.take 512 (Txt.strip cleaned)

-- | HTTP アクセスログ 1 行分の JSONL バイト列を生成する (末尾改行なし)。
-- Cookie・Authorization・CSRF トークン・クエリ文字列・公開共有トークンは一切含めない。
formatAccessLogLine ::
       UTCTime
    -> Text
    -> Text
    -> Int
    -> Double
    -> Maybe Text
    -> ByteString
formatAccessLogLine ts method pathTxt statusCode durationMs mClientIp =
    LBS.toStrict $ Aeson.encode $ Aeson.object $
        [ "ts"          .= formatSqliteUtcTime ts
        , "level"       .= ("info" :: Text)
        , "event"       .= ("http_access" :: Text)
        , "method"      .= method
        , "path"        .= pathTxt
        , "status"      .= statusCode
        , "duration_ms" .= roundTwoDecimals durationMs
        ] <> maybe [] (\ ip -> ["client_ip" .= ip]) mClientIp

-- | HTTP / サーバエラーログ 1 行分の JSONL バイト列を生成する (末尾改行なし)。
formatErrorLogLine ::
       UTCTime
    -> Text
    -> Maybe Text
    -> Maybe Text
    -> Text
    -> ByteString
formatErrorLogLine ts eventName mMethod mPath errMsg =
    LBS.toStrict $ Aeson.encode $ Aeson.object $
        [ "ts"    .= formatSqliteUtcTime ts
        , "level" .= ("error" :: Text)
        , "event" .= eventName
        ]
            <> maybe [] (\ m -> ["method" .= m]) mMethod
            <> maybe [] (\ p -> ["path" .= p]) mPath
            <> ["error" .= sanitizeLogMessage errMsg]

-- | サーバ起動・シャットダウン等のライフサイクルイベント JSONL 1 行分を生成する (末尾改行なし)。
formatLifecycleLogLine ::
       UTCTime
    -> Text
    -> Text
    -> [(Aeson.Key, Aeson.Value)]
    -> ByteString
formatLifecycleLogLine ts levelTxt eventName extraFields =
    LBS.toStrict $ Aeson.encode $ Aeson.object $
        [ "ts"    .= formatSqliteUtcTime ts
        , "level" .= levelTxt
        , "event" .= eventName
        ] <> extraFields

-- | JSONL ログ 1 行を単一の書き込み操作で標準エラー出力へ出力する。
writeLogLineStderr :: ByteString -> IO ()
writeLogLineStderr line = do
    BS.hPut Sys.stderr (line <> "\n")
    Sys.hFlush Sys.stderr

-- | Warp 常駐モード向けの構造化 JSONL アクセスログミドルウェア。
-- モノトニック時刻で処理時間を計測し、応答送信完了後にパス秘匿化済み JSONL を出力する。
structuredAccessLogMiddleware :: (ByteString -> IO ()) -> Wai.Middleware
structuredAccessLogMiddleware emitLine app req respond = do
    startNs <- getMonotonicTimeNSec
    app req $ \ res -> do
        received <- respond res
        endNs <- getMonotonicTimeNSec
        now <- getCurrentTime
        let elapsedNs :: Word64
            elapsedNs = if endNs >= startNs then endNs - startNs else 0

            durationMs :: Double
            durationMs = fromIntegral elapsedNs / 1000000.0

            methodTxt :: Text
            methodTxt = TxtEnc.decodeUtf8Lenient (Wai.requestMethod req)

            pathTxt :: Text
            pathTxt = sanitizeLogPath (Wai.rawPathInfo req)

            statusCode :: Int
            statusCode = Http.statusCode (Wai.responseStatus res)

            mClientIp :: Maybe Text
            mClientIp = fmap TxtEnc.decodeUtf8Lenient (lookup clientIpInternalHeaderName (Wai.requestHeaders req))
        emitLine (formatAccessLogLine now methodTxt pathTxt statusCode durationMs mClientIp)
        pure received

roundTwoDecimals :: Double -> Double
roundTwoDecimals val =
    let scaled :: Int64
        scaled = round (max 0 val * 100.0)
    in  fromIntegral scaled / 100.0
