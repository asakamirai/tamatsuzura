{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module Main
    ( main
    ) where

import           Control.Exception          (SomeException, fromException)
import           Control.Monad              (void, when)
import           Data.Aeson                 ((.=))
import           Data.IORef                 (atomicModifyIORef', newIORef)
import           Data.String                (fromString)
import           Data.Text                  (Text)
import qualified Data.Text                  as Txt
import qualified Data.Text.Encoding         as TxtEnc
import qualified Data.Text.IO               as TxtIO
import           Data.Time.Clock            (getCurrentTime)
import qualified Network.Wai                as Wai
import qualified Network.Wai.Handler.Warp   as Warp
import qualified System.Environment         as Env
import qualified System.Exit                as Exit
import qualified System.IO                  as Sys
#ifndef mingw32_HOST_OS
import           System.Posix.Signals       (Handler(..), installHandler, sigINT, sigTERM)
#endif
import           TamaTsuzura.Common.Text    (ToText(..))
import           TamaTsuzura.Server.App
    ( ServerAppOptions(..)
    , StorageBackend(..)
    , mkServerApplicationIO
    , warpBadRequestResponse
    , warpExceptionResponse
    )
import           TamaTsuzura.Server.Config
    ( WarpConfig(..)
    , gracefulShutdownSecondsValue
    , loadWarpConfig
    , poolSizeValue
    , serverPortValue
    , warpUsageText
    )
import           TamaTsuzura.Server.Logging
    ( formatErrorLogLine
    , formatLifecycleLogLine
    , sanitizeLogPath
    , writeLogLineStderr
    )
import           TamaTsuzura.Server.Storage (withStoragePoolWithTimeout)

-- | ローカル開発およびスタンドアロン運用向けの Warp HTTP サーバエントリポイント。
-- SQLite 接続プール・構造化 JSONL アクセス／エラーログ・SIGTERM/SIGINT グレースフルシャットダウンを
-- 統合し、@Server@ レスポンスヘッダ抑止およびフレームワーク層未捕捉例外の JSON 応答化を行う。
main :: IO ()
main = do
    args <- Env.getArgs
    if args == ["--help"] || args == ["-h"]
        then do
            TxtIO.putStrLn warpUsageText
            Exit.exitSuccess
        else do
            eCfg <- loadWarpConfig
            case eCfg of
                Left cfgErr -> do
                    TxtIO.hPutStrLn Sys.stderr (toText cfgErr)
                    Exit.exitFailure
                Right cfg -> do
                    eRun <- withStoragePoolWithTimeout cfg.dbPoolSize cfg.dbPoolAcquireTimeoutMs cfg.storage $ \ pool -> do
                        let onExceptionRes :: SomeException -> Wai.Response
                            onExceptionRes ex = case fromException ex :: Maybe Warp.InvalidRequest of
                                Just _  -> warpBadRequestResponse
                                Nothing -> warpExceptionResponse ex

                            onExceptionLog :: Maybe Wai.Request -> SomeException -> IO ()
                            onExceptionLog mReq ex =
                                when (Warp.defaultShouldDisplayException ex) $ do
                                    now <- getCurrentTime
                                    let mMethod :: Maybe Text
                                        mMethod = fmap (TxtEnc.decodeUtf8Lenient . Wai.requestMethod) mReq

                                        mPath :: Maybe Text
                                        mPath = fmap (sanitizeLogPath . Wai.rawPathInfo) mReq
                                    writeLogLineStderr
                                        (formatErrorLogLine now "http_error" mMethod mPath (Txt.pack (show ex)))

                            onBeforeMainLoop :: IO ()
                            onBeforeMainLoop = do
                                now <- getCurrentTime
                                writeLogLineStderr $
                                    formatLifecycleLogLine
                                        now
                                        "info"
                                        "server_start"
                                        [ "host"                      .= cfg.bindHost
                                        , "port"                      .= serverPortValue cfg.port
                                        , "db_pool_size"              .= poolSizeValue cfg.dbPoolSize
                                        , "graceful_shutdown_seconds" .= gracefulShutdownSecondsValue cfg.gracefulShutdownSeconds
                                        , "access_log"                .= cfg.accessLogEnabled
                                        ]

                            settings :: Warp.Settings
                            settings =
                                Warp.setHost (fromString (Txt.unpack cfg.bindHost))
                                    . Warp.setPort (serverPortValue cfg.port)
                                    . Warp.setServerName ""
                                    . Warp.setGracefulShutdownTimeout (Just (gracefulShutdownSecondsValue cfg.gracefulShutdownSeconds))
                                    . Warp.setInstallShutdownHandler installShutdownSignals
                                    . Warp.setBeforeMainLoop onBeforeMainLoop
                                    . Warp.setOnException onExceptionLog
                                    . Warp.setOnExceptionResponse onExceptionRes
                                    $ Warp.defaultSettings

                            appOpts :: ServerAppOptions
                            appOpts = ServerAppOptions
                                { appStorage          = StoragePooled pool
                                , appAuth             = cfg.auth
                                , appHttpSecurity     = cfg.httpSecurity
                                , appVersionInfo      = cfg.versionInfo
                                , appStaticDir        = cfg.staticDir
                                , appAccessLogEnabled = cfg.accessLogEnabled
                                , appCgiRemoteAddr    = Nothing
                                }
                        app <- mkServerApplicationIO appOpts
                        Warp.runSettings settings app
                        now <- getCurrentTime
                        writeLogLineStderr (formatLifecycleLogLine now "info" "server_shutdown_complete" [])
                        pure (Right ())
                    case eRun of
                        Left storageErr -> do
                            now <- getCurrentTime
                            writeLogLineStderr
                                (formatErrorLogLine now "server_startup_error" Nothing Nothing (toText storageErr))
                            Exit.exitFailure
                        Right () ->
                            pure ()

installShutdownSignals :: IO () -> IO ()
#ifndef mingw32_HOST_OS
installShutdownSignals closeSocket = do
    triggeredRef <- newIORef False
    let triggerOnce :: Text -> IO ()
        triggerOnce sigName = do
            shouldRun <- atomicModifyIORef' triggeredRef (\ already -> (True, not already))
            when shouldRun $ do
                now <- getCurrentTime
                writeLogLineStderr
                    (formatLifecycleLogLine now "info" "server_shutdown_start" ["signal" .= sigName])
                closeSocket
    void (installHandler sigTERM (Catch (triggerOnce "SIGTERM")) Nothing)
    void (installHandler sigINT (Catch (triggerOnce "SIGINT")) Nothing)
#else
installShutdownSignals _ = pure ()
#endif
