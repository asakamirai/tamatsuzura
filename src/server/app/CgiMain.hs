{-# LANGUAGE OverloadedStrings #-}

module Main
    ( main
    ) where

import           Control.Exception         (SomeAsyncException, SomeException, catch, fromException, throwIO)
import qualified Data.Text                 as Txt
import qualified Data.Text.IO              as TxtIO
import qualified Network.Wai.Handler.CGI   as CGI
import qualified System.IO                 as Sys
import           TamaTsuzura.Server.App    (configErrorApplication, mkCgiApplication)
import           TamaTsuzura.Server.Config (loadCgiConfig)

-- | レンタルサーバ等の CGI 環境向けエントリポイント。
-- 1 リクエスト 1 プロセスで起動され、環境変数からストレージ設定を読み込んだ上で
-- 共通の WAI アプリケーションへ委譲する。
-- 未捕捉の同期例外が発生した場合でも生のスタックトレースを HTTP 応答へ漏洩させず、
-- 標準エラー出力へ記録したうえで構造化 JSON HTTP 500 を返却する。
main :: IO ()
main =
    runCgi `catch` handleUncaughtException
  where
    runCgi :: IO ()
    runCgi = do
        eCfg <- loadCgiConfig
        case eCfg of
            Left errMsg -> do
                TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura-cgi] Configuration error: " <> errMsg)
                CGI.run configErrorApplication
            Right cfg ->
                CGI.run (mkCgiApplication cfg)

    handleUncaughtException :: SomeException -> IO ()
    handleUncaughtException ex =
        case fromException ex :: Maybe SomeAsyncException of
            Just asyncEx -> throwIO asyncEx
            Nothing -> do
                TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura-cgi] Uncaught exception: " <> Txt.pack (show ex))
                CGI.run configErrorApplication
