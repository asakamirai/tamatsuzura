{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module Main
    ( main
    ) where

import           Control.Applicative            ((<|>))
import           Control.Exception              (IOException, bracket, catch, finally, throwIO)
import qualified Data.ByteString                as BS
import qualified Data.ByteString.Char8          as BS8
import           Data.Text                      (Text)
import qualified Data.Text.Encoding             as TxtEnc
import qualified Data.Text.IO                   as TxtIO
import           System.Environment             (getArgs, lookupEnv)
import           System.Exit                    (exitFailure)
import           System.IO                      (hFlush, hGetEcho, hIsTerminalDevice, hSetEcho, stderr, stdin)
import           System.IO.Error                (isEOFError)
import           TamaTsuzura.Server.Admin       (AdminOptions(..), adminUsageText, parseAdminArgs, runAdminCommandWithPrefix)
import           TamaTsuzura.Server.Auth.Crypto (defaultPasswordHashParams)
import           TamaTsuzura.Server.Config
    ( envDbBusyTimeoutMs
    , envDbPath
    , envRateLimitIpv6PrefixBits
    , envSqliteJournalMode
    , resolveRateLimitIpv6PrefixBits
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
                mEnvIpv6Prefix <- lookupEnv envRateLimitIpv6PrefixBits
                case resolveRateLimitIpv6PrefixBits mEnvIpv6Prefix of
                    Left cfgErr -> do
                        TxtIO.hPutStrLn stderr ("Error: " <> cfgErr)
                        exitFailure
                    Right ipv6PrefixBits -> do
                        eStorageCfg <- resolveStorageConfigWithJournal (opts.dbPathOverride <|> mEnvDb) mEnvTimeout mEnvJournal
                        case eStorageCfg of
                            Left cfgErr -> do
                                TxtIO.hPutStrLn stderr ("Error: " <> cfgErr)
                                exitFailure
                            Right storageCfg -> do
                                eResult <- runAdminCommandWithPrefix storageCfg defaultPasswordHashParams ipv6PrefixBits readPasswordUtf8FromStdin opts.command
                                case eResult of
                                    Left errMsg -> do
                                        TxtIO.hPutStrLn stderr ("Error: " <> errMsg)
                                        exitFailure
                                    Right okMsg ->
                                        TxtIO.putStrLn okMsg

readPasswordUtf8FromStdin :: IO Text
readPasswordUtf8FromStdin = do
    isTty <- hIsTerminalDevice stdin
    rawBytes <-
        if isTty
            then do
                TxtIO.hPutStr stderr "Password: "
                hFlush stderr
                bracket (hGetEcho stdin) (hSetEcho stdin) (\ _ -> hSetEcho stdin False >> readLineOrEmpty)
                    `finally` TxtIO.hPutStrLn stderr ""
            else
                -- パイプ入力時は最大 4096 バイトまでの UTF-8 入力をロケール非依存で安全に読み取る (パスワード上限は 128 バイト)
                BS.hGet stdin 4096
    case TxtEnc.decodeUtf8' rawBytes of
        Left _ -> do
            TxtIO.hPutStrLn stderr "Error: Password from stdin is not valid UTF-8"
            exitFailure
        Right txt -> pure txt
  where
    readLineOrEmpty :: IO BS.ByteString
    readLineOrEmpty = BS8.hGetLine stdin `catch` handleEof

    handleEof :: IOException -> IO BS.ByteString
    handleEof e
        | isEOFError e = pure BS.empty
        | otherwise    = throwIO e
