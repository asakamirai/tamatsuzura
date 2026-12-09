{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module Main
    ( main
    ) where

import           Control.Exception         (SomeException, fromException)
import           Data.String               (fromString)
import qualified Data.Text                 as Txt
import qualified Data.Text.IO              as TxtIO
import qualified Network.Wai               as Wai
import qualified Network.Wai.Handler.Warp  as Warp
import qualified System.Environment        as Env
import qualified System.Exit               as Exit
import qualified System.IO                 as Sys
import           TamaTsuzura.Server.App
    ( mkWarpApplicationWithAuthAndVersionIO
    , warpBadRequestResponse
    , warpExceptionResponse
    )
import           TamaTsuzura.Server.Config (WarpConfig(..), loadWarpConfig, serverPortValue, warpUsageText)

-- | ローカル開発およびスタンドアロン運用向けの Warp HTTP サーバエントリポイント。
-- @Server@ レスポンスヘッダを抑止し、フレームワークレベルの未捕捉例外でも
-- 構造化 JSON エラーレスポンスを返却するよう Warp 設定を堅牢化する。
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
                Left errMsg -> do
                    TxtIO.hPutStrLn Sys.stderr errMsg
                    Exit.exitFailure
                Right cfg -> do
                    let onExceptionRes :: SomeException -> Wai.Response
                        onExceptionRes ex = case fromException ex :: Maybe Warp.InvalidRequest of
                            Just _  -> warpBadRequestResponse
                            Nothing -> warpExceptionResponse ex

                        settings :: Warp.Settings
                        settings =
                            Warp.setHost (fromString (Txt.unpack cfg.bindHost))
                                . Warp.setPort (serverPortValue cfg.port)
                                . Warp.setServerName ""
                                . Warp.setOnExceptionResponse onExceptionRes
                                $ Warp.defaultSettings
                    app <- mkWarpApplicationWithAuthAndVersionIO cfg.staticDir cfg.versionInfo cfg.auth cfg.storage
                    Warp.runSettings settings app
