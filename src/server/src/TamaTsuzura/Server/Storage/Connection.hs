{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Storage.Connection
    ( -- * 接続オープン・初期化の一元化
      openConfiguredConnection
    , openConfiguredConnectionWithRestore
    , closeHandleQuietly
    , synchronousPragmaForJournalMode
      -- * ライフサイクル管理 (単発・リクエスト単位共有)
    , withStorage
    , withRequestStorage
      -- * ヘルスチェック・PRAGMA 検査
    , checkStorageHealth
    , inspectStoragePragmas
    , inspectPragmasInTx
    ) where

import           Control.Exception                     (SomeException, catch, finally, mask, onException)
import           Control.Monad                         (forM_, unless)
import           Data.IORef                            (atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Text                             (Text)
import qualified Data.Text                             as Txt
import           Database.SQLite.Simple                (Only(..))
import qualified Database.SQLite.Simple                as SQLite
import qualified System.Directory.OsPath               as DirOS
import           System.OsPath                         (OsPath)
import qualified System.OsPath                         as OS
import           TamaTsuzura.Server.Storage.Error      (StorageError(..))
import           TamaTsuzura.Server.Storage.FileMode   (setOwnerOnlyDirMode, setOwnerOnlyFileMode)
import           TamaTsuzura.Server.Storage.Migrations (checkSchemaCompatibilityReadOnly, initializeSchema)
import           TamaTsuzura.Server.Storage.Schema     (currentSchemaVersion, minSupportedSchemaVersion)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageRunner(..)
    , StorageTx
    , catchSqliteErrors
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Types
    ( JournalMode(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageTarget(..)
    , busyTimeoutMsValue
    , journalModeToSql
    )

-- | 設定に従って SQLite 接続を開き、新規作成ファイルへの @0600@ 権限付与・PRAGMA 設定・
-- スキーマ初期化を完了した 'StorageHandle' を返す単一エントリポイント (M77 RF-SRV-01)。
-- 失敗時・例外時は接続を確実にクローズしてリークを残さない。
openConfiguredConnection :: StorageConfig -> IO (Either StorageError StorageHandle)
openConfiguredConnection cfg =
    mask $ \ restore -> openConfiguredConnectionWithRestore restore cfg

-- | 外側の 'mask' 領域から渡された @restore@ 関数を用いて接続オープン・初期化を実行する。
-- 'StoragePool' および 'withRequestStorage' / 'withStorage' が共通利用する。
openConfiguredConnectionWithRestore ::
       (forall x. IO x -> IO x)
    -> StorageConfig
    -> IO (Either StorageError StorageHandle)
openConfiguredConnectionWithRestore restore cfg = catchSqliteErrors $ do
    (dbTargetStr, existedBefore) <- restore (prepareTargetPath cfg.target)
    conn <- SQLite.open dbTargetStr
    unless existedBefore $
        restore (setOwnerOnlyFileMode dbTargetStr) `onException` closeConnectionQuietly conn
    eRes <- restore (initConn conn) `onException` closeConnectionQuietly conn
    case eRes of
        Left err -> do
            closeConnectionQuietly conn
            pure (Left err)
        Right handle ->
            pure (Right handle)
  where
    initConn :: SQLite.Connection -> IO (Either StorageError StorageHandle)
    initConn conn = do
        -- 1. 接続ローカルな非破壊 PRAGMA のみ先行設定し、旧世代 DB を 1 バイトも書き換える前に互換性検査する
        eLocal <- configureConnectionLocal cfg conn
        case eLocal of
            Left err -> pure (Left err)
            Right () -> do
                eCompat <- checkSchemaCompatibilityReadOnly conn
                case eCompat of
                    Left err -> pure (Left err)
                    Right () -> do
                        eJournal <- configureJournalMode cfg conn
                        case eJournal of
                            Left err -> pure (Left err)
                            Right () -> do
                                eInitialized <- initializeSchema conn
                                case eInitialized of
                                    Left err -> pure (Left err)
                                    Right () -> pure $ Right StorageHandle
                                        { connection = conn
                                        , quotas     = cfg.quotas
                                        }

-- | 例外を送出せず安全に 'StorageHandle' の接続を閉じる。
closeHandleQuietly :: StorageHandle -> IO ()
closeHandleQuietly handle = closeConnectionQuietly handle.connection

-- | 例外を送出せず安全に生の 'SQLite.Connection' を閉じる。
closeConnectionQuietly :: SQLite.Connection -> IO ()
closeConnectionQuietly conn =
    SQLite.close conn `catch` (\ (_ :: SomeException) -> pure ())

-- | 設定に従って SQLite 接続を開き、PRAGMA 設定およびスキーマ初期化を行った上で
-- アクションを実行し、終了時に必ず接続を閉じる。
withStorage ::
       StorageConfig
    -> (StorageHandle -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withStorage cfg action =
    mask $ \ restore -> do
        eHandle <- openConfiguredConnectionWithRestore restore cfg
        case eHandle of
            Left err -> pure (Left err)
            Right handle ->
                restore (action handle) `finally` closeHandleQuietly handle

-- | 1 HTTP リクエストのスコープで 'StorageRunner' を提供し、リクエスト終了時 (正常・例外問わず) に
-- 遅延オープンされた SQLite 接続があれば確実に閉じる。
withRequestStorage :: StorageConfig -> (StorageRunner -> IO b) -> IO b
withRequestStorage cfg body = do
    handleRef <- newIORef (Nothing :: Maybe StorageHandle)
    let closeIfOpen :: IO ()
        closeIfOpen = do
            mHandle <- atomicModifyIORef' handleRef (Nothing,)
            forM_ mHandle closeHandleQuietly

        openAndCache :: IO (Either StorageError StorageHandle)
        openAndCache = mask $ \ restore -> do
            eHandle <- openConfiguredConnectionWithRestore restore cfg
            case eHandle of
                Left err -> pure (Left err)
                Right handle -> do
                    writeIORef handleRef (Just handle)
                    pure (Right handle)

        runner :: StorageRunner
        runner = StorageRunner $ \ action -> do
            mExisting <- readIORef handleRef
            case mExisting of
                Just handle -> action handle
                Nothing -> do
                    eOpened <- openAndCache
                    case eOpened of
                        Left err     -> pure (Left err)
                        Right handle -> action handle
    body runner `finally` closeIfOpen

-- | 'StorageTarget' に対応する SQLite 接続先文字列を準備し、
-- 新規作成する親ディレクトリへ @0700@ 権限を設定した上で既存の有無と併せて返す。
prepareTargetPath :: StorageTarget -> IO (String, Bool)
prepareTargetPath StorageMemory      = pure (":memory:", True)
prepareTargetPath (StorageFile path) = do
    let parentDir :: OsPath
        parentDir = OS.takeDirectory path
    unless (parentDir == mempty) $ do
        missingDirs <- collectMissingDirs parentDir
        DirOS.createDirectoryIfMissing True parentDir
        forM_ missingDirs $ \ createdDir -> do
            -- FileMode.setOwnerOnlyDirMode は POSIX/Windows ポータビリティのため FilePath を受け取る境界関数
            dirStr <- OS.decodeFS createdDir
            setOwnerOnlyDirMode dirStr
    existedBefore <- DirOS.doesFileExist path
    -- sqlite-simple の open には OsPath 版が存在しないため、境界でのみ String へ変換する
    decoded <- OS.decodeFS path
    pure (decoded, existedBefore)
  where
    collectMissingDirs :: OsPath -> IO [OsPath]
    collectMissingDirs dir
        | dir == mempty = pure []
        | otherwise = do
            exists <- DirOS.doesDirectoryExist dir
            if exists
                then pure []
                else do
                    let up :: OsPath
                        up = OS.takeDirectory dir
                    rest <-
                        if up == dir || up == mempty
                            then pure []
                            else collectMissingDirs up
                    pure (dir : rest)

-- | 実効 SQLite ジャーナルモードに応じた安全な @PRAGMA synchronous@ 文を選択する。
synchronousPragmaForJournalMode :: Text -> SQLite.Query
synchronousPragmaForJournalMode effectiveMode
    | Txt.toLower effectiveMode == "wal" = "PRAGMA synchronous = NORMAL"
    | otherwise                          = "PRAGMA synchronous = FULL"

-- | 新規に開いた SQLite 接続へディスク書き込みを伴わない接続ローカル PRAGMA のみを適用する。
-- 旧世代 DB 互換性検査の前に実行し、ファイルヘッダや WAL サイドカーを一切変更しない。
configureConnectionLocal :: StorageConfig -> SQLite.Connection -> IO (Either StorageError ())
configureConnectionLocal cfg conn = catchSqliteErrors $ do
    -- SQLite の PRAGMA 構文はバインドパラメータを受け付けないため、
    -- BusyTimeoutMs のスマートコンストラクタで範囲検証済みの整数値のみを埋め込む。
    let timeoutQuery :: SQLite.Query
        timeoutQuery = SQLite.Query ("PRAGMA busy_timeout = " <> Txt.pack (show (busyTimeoutMsValue cfg.busyTimeoutMs)))
    SQLite.execute_ conn timeoutQuery
    SQLite.execute_ conn "PRAGMA foreign_keys = ON"
    pure (Right ())

-- | スキーマ互換性確認済みの接続へジャーナルモードおよび連動する @PRAGMA synchronous@ を適用する。
configureJournalMode :: StorageConfig -> SQLite.Connection -> IO (Either StorageError ())
configureJournalMode cfg conn = catchSqliteErrors $
    case cfg.target of
        StorageFile{} -> do
            eCurrentMode <- readSingleTextPragma conn "PRAGMA journal_mode"
            case eCurrentMode of
                Left err -> pure (Left err)
                Right currentMode -> do
                    let desiredMode :: Text
                        desiredMode = journalModeToSql cfg.journalMode

                        modePragma :: SQLite.Query
                        modePragma = case cfg.journalMode of
                            JournalWal    -> "PRAGMA journal_mode = WAL"
                            JournalDelete -> "PRAGMA journal_mode = DELETE"
                    eEffectiveMode <-
                        if Txt.toLower currentMode /= desiredMode
                            then readSingleTextPragma conn modePragma
                            else pure (Right currentMode)
                    case eEffectiveMode of
                        Left err -> pure (Left err)
                        Right effectiveMode -> do
                            SQLite.execute_ conn (synchronousPragmaForJournalMode effectiveMode)
                            pure (Right ())
        StorageMemory ->
            pure (Right ())

-- | @GET /api/health@ 向けの軽量 SQLite 疎通およびスキーマバージョン互換性検査を行う。
checkStorageHealth :: StorageHandle -> IO (Either StorageError ())
checkStorageHealth handle = catchSqliteErrors $ do
    rows <- SQLite.query_ handle.connection "SELECT 1" :: IO [Only Int]
    case rows of
        [Only 1] -> do
            eVer <- readSingleIntPragma handle.connection "PRAGMA user_version"
            case eVer of
                Left err -> pure (Left err)
                Right ver
                    | ver == currentSchemaVersion -> pure (Right ())
                    | ver >= 1 && ver < minSupportedSchemaVersion ->
                        pure (Left (LegacySchemaVersion ver currentSchemaVersion))
                    | otherwise ->
                        pure (Left (UnsupportedSchemaVersion ver currentSchemaVersion))
        _ ->
            pure (Left (SqliteOperationError "SQLite health probe query returned unexpected result"))

-- | 接続中の 'StorageHandle' における主要 PRAGMA 設定値を取得する。
inspectStoragePragmas :: StorageHandle -> IO (Either StorageError SqlitePragmas)
inspectStoragePragmas handle = inspectPragmas handle.connection

-- | 接続中の SQLite における主要 PRAGMA 設定値を読み取る。
inspectPragmas :: SQLite.Connection -> IO (Either StorageError SqlitePragmas)
inspectPragmas conn = catchSqliteErrors $ do
    eJournal <- readSingleTextPragma conn "PRAGMA journal_mode"
    eTimeout <- readSingleIntPragma conn "PRAGMA busy_timeout"
    eForeign <- readSingleIntPragma conn "PRAGMA foreign_keys"
    eVersion <- readSingleIntPragma conn "PRAGMA user_version"
    pure $ do
        journal    <- eJournal
        timeout    <- eTimeout
        foreignVal <- eForeign
        version    <- eVersion
        Right SqlitePragmas
            { journalMode   = Txt.toLower journal
            , busyTimeoutMs = timeout
            , foreignKeys   = foreignVal /= 0
            , userVersion   = version
            }

-- | トランザクション内で主要 PRAGMA 設定値を読み取る。
inspectPragmasInTx :: StorageTx m SqlitePragmas
inspectPragmasInTx = do
    journal    <- readTextPragmaInTx "PRAGMA journal_mode"
    timeout    <- readIntPragmaInTx "PRAGMA busy_timeout"
    foreignVal <- readIntPragmaInTx "PRAGMA foreign_keys"
    version    <- readIntPragmaInTx "PRAGMA user_version"
    pure SqlitePragmas
        { journalMode   = Txt.toLower journal
        , busyTimeoutMs = timeout
        , foreignKeys   = foreignVal /= 0
        , userVersion   = version
        }
  where
    readTextPragmaInTx :: SQLite.Query -> StorageTx m Text
    readTextPragmaInTx sql = do
        rows <- txQuery_ sql :: StorageTx m [Only Text]
        case rows of
            [Only v] -> pure v
            _        -> txThrowError (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery sql))

    readIntPragmaInTx :: SQLite.Query -> StorageTx m Int
    readIntPragmaInTx sql = do
        rows <- txQuery_ sql :: StorageTx m [Only Int]
        case rows of
            [Only v] -> pure v
            _        -> txThrowError (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery sql))

readSingleIntPragma :: SQLite.Connection -> SQLite.Query -> IO (Either StorageError Int)
readSingleIntPragma conn pragmaSql = do
    rows <- SQLite.query_ conn pragmaSql :: IO [Only Int]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery pragmaSql))

readSingleTextPragma :: SQLite.Connection -> SQLite.Query -> IO (Either StorageError Text)
readSingleTextPragma conn pragmaSql = do
    rows <- SQLite.query_ conn pragmaSql :: IO [Only Text]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery pragmaSql))
