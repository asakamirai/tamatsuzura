{-# LANGUAGE OverloadedRecordDot #-}

module Main
    ( main
    ) where

import           Data.String               (fromString)
import qualified Data.Text                 as Txt
import qualified Data.Text.IO              as TxtIO
import qualified Network.Wai.Handler.Warp  as Warp
import qualified System.Exit               as Exit
import qualified System.IO                 as Sys
import           TamaTsuzura.Server.App    (mkWarpApplicationWithAuth)
import           TamaTsuzura.Server.Config (WarpConfig(..), loadWarpConfig, serverPortValue)

-- | ローカル開発およびスタンドアロン運用向けの Warp HTTP サーバエントリポイント。
main :: IO ()
main = do
    eCfg <- loadWarpConfig
    case eCfg of
        Left errMsg -> do
            TxtIO.hPutStrLn Sys.stderr errMsg
            Exit.exitFailure
        Right cfg ->
            let settings :: Warp.Settings
                settings =
                    Warp.setHost (fromString (Txt.unpack cfg.bindHost))
                        . Warp.setPort (serverPortValue cfg.port)
                        $ Warp.defaultSettings
            in  Warp.runSettings settings (mkWarpApplicationWithAuth cfg.staticDir cfg.auth cfg.storage)
