{-# LANGUAGE OverloadedStrings #-}

module Main
    ( main
    ) where

import           Control.Exception          (SomeAsyncException, SomeException, catch, fromException, throwIO)
import           Data.Text                  (Text)
import qualified Data.Text                  as Txt
import           Data.Time.Clock            (getCurrentTime)
import qualified Network.Wai.Handler.CGI    as CGI
import qualified System.Exit                as Exit
import           TamaTsuzura.Common.Text    (ToText(..))
import           TamaTsuzura.Server.App     (configErrorApplication, mkCgiApplication)
import           TamaTsuzura.Server.Config  (CgiConfig, loadCgiConfig)
import           TamaTsuzura.Server.Logging (formatErrorLogLine, writeLogLineStderr)

-- | レンタルサーバ等の CGI 環境向けエントリポイント。
-- 1 リクエスト 1 プロセスで起動され、環境変数からストレージ設定を読み込んだ上で
-- 共通の WAI アプリケーションへ委譲する。
-- 設定エラー・起動時例外・ヘッダ送出後例外の診断ログはすべて 'formatErrorLogLine' 経由で
-- stderr へ構造化 JSONL として出力し、Warp 常駐サーバとログ形式を統一する (M77 RF-SRV-06)。
main :: IO ()
main = do
    eCfgResult <- loadConfigSafely
    case eCfgResult of
        Nothing ->
            CGI.run configErrorApplication
        Just cfg ->
            CGI.run (mkCgiApplication cfg) `catch` handlePostResponseException
  where
    loadConfigSafely :: IO (Maybe CgiConfig)
    loadConfigSafely =
        ( do
            eCfg <- loadCgiConfig
            case eCfg of
                Left cfgErr -> do
                    logCgiError "cgi_config_error" (toText cfgErr)
                    pure Nothing
                Right cfg ->
                    pure (Just cfg)
        )
            `catch` \ (ex :: SomeException) ->
                case fromException ex :: Maybe SomeAsyncException of
                    Just asyncEx -> throwIO asyncEx
                    Nothing -> do
                        logCgiError "cgi_startup_exception" (Txt.pack (show ex))
                        pure Nothing

    handlePostResponseException :: SomeException -> IO ()
    handlePostResponseException ex =
        case fromException ex :: Maybe SomeAsyncException of
            Just asyncEx -> throwIO asyncEx
            Nothing -> do
                logCgiError "cgi_post_response_exception" (Txt.pack (show ex))
                Exit.exitFailure

    logCgiError :: Text -> Text -> IO ()
    logCgiError eventName msg = do
        now <- getCurrentTime
        writeLogLineStderr (formatErrorLogLine now eventName Nothing Nothing msg)
