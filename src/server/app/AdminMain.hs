{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module Main
    ( main
    ) where

import           Control.Applicative            ((<|>))
import qualified Data.ByteString                as BS
import           Data.Text                      (Text)
import qualified Data.Text.Encoding             as TxtEnc
import qualified Data.Text.IO                   as TxtIO
import           System.Environment             (getArgs, lookupEnv)
import           System.Exit                    (exitFailure)
import           System.IO                      (stderr, stdin)
import           TamaTsuzura.Server.Admin       (AdminOptions(..), adminUsageText, parseAdminArgs, runAdminCommand)
import           TamaTsuzura.Server.Auth.Crypto (defaultPasswordHashParams)
import           TamaTsuzura.Server.Config
    ( envDbBusyTimeoutMs
    , envDbPath
    , envSqliteJournalMode
    , resolveStorageConfigWithJournal
    )

main :: IO ()
main = do
    args <- getArgs
    if args == ["--help"] || args == ["-h"]
        then TxtIO.putStr adminUsageText
        else case parseAdminArgs args of
            Left errMsg -> do
                TxtIO.hPutStrLn stderr errMsg
                exitFailure
            Right opts -> do
                mEnvDb <- lookupEnv envDbPath
                mEnvTimeout <- lookupEnv envDbBusyTimeoutMs
                mEnvJournal <- lookupEnv envSqliteJournalMode
                eStorageCfg <- resolveStorageConfigWithJournal (opts.dbPathOverride <|> mEnvDb) mEnvTimeout mEnvJournal
                case eStorageCfg of
                    Left cfgErr -> do
                        TxtIO.hPutStrLn stderr ("Error: " <> cfgErr)
                        exitFailure
                    Right storageCfg -> do
                        eResult <- runAdminCommand storageCfg defaultPasswordHashParams readPasswordUtf8FromStdin opts.command
                        case eResult of
                            Left errMsg -> do
                                TxtIO.hPutStrLn stderr ("Error: " <> errMsg)
                                exitFailure
                            Right okMsg ->
                                TxtIO.putStrLn okMsg

readPasswordUtf8FromStdin :: IO Text
readPasswordUtf8FromStdin = do
    -- 最大 4096 バイトまでの UTF-8 入力をロケール非依存で安全に読み取る (パスワード上限は 128 バイト)
    rawBytes <- BS.hGet stdin 4096
    case TxtEnc.decodeUtf8' rawBytes of
        Left _ -> do
            TxtIO.hPutStrLn stderr "Error: Password from stdin is not valid UTF-8"
            exitFailure
        Right txt -> pure txt
