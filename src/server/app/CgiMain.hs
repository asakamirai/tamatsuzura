{-# LANGUAGE OverloadedStrings #-}

module Main
    ( main
    ) where

import           Control.Exception         (SomeAsyncException, SomeException, catch, fromException, throwIO)
import qualified Data.Text                 as Txt
import qualified Data.Text.IO              as TxtIO
import qualified Network.Wai.Handler.CGI   as CGI
import qualified System.Exit               as Exit
import qualified System.IO                 as Sys
import           TamaTsuzura.Server.App    (configErrorApplication, mkCgiApplication)
import           TamaTsuzura.Server.Config (CgiConfig, loadCgiConfig)

-- | レンタルサーバ等の CGI 環境向けエントリポイント。
-- 1 リクエスト 1 プロセスで起動され、環境変数からストレージ設定を読み込んだ上で
-- 共通の WAI アプリケーションへ委譲する。
-- 設定読み込み段階での未捕捉同期例外は stdout 未送出のため 'configErrorApplication' で
-- 構造化 JSON HTTP 500 を返却する。一方リクエスト処理中の未捕捉例外は WAI ミドルウェア
-- ('catchUncaughtExceptionsMiddleware') がヘッダ送出前に捕捉し、ヘッダ送出後に例外が
-- 発生した場合は二重 HTTP 出力を防ぐため stderr 記録のみで異常終了する。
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
                Left errMsg -> do
                    TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura-cgi] Configuration error: " <> errMsg)
                    pure Nothing
                Right cfg ->
                    pure (Just cfg)
        )
            `catch` \ (ex :: SomeException) ->
                case fromException ex :: Maybe SomeAsyncException of
                    Just asyncEx -> throwIO asyncEx
                    Nothing -> do
                        TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura-cgi] Uncaught startup exception: " <> Txt.pack (show ex))
                        pure Nothing

    handlePostResponseException :: SomeException -> IO ()
    handlePostResponseException ex =
        case fromException ex :: Maybe SomeAsyncException of
            Just asyncEx -> throwIO asyncEx
            Nothing -> do
                TxtIO.hPutStrLn Sys.stderr ("[tamatsuzura-cgi] Exception after response started: " <> Txt.pack (show ex))
                Exit.exitFailure
