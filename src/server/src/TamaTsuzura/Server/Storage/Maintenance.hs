{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Maintenance
    ( -- * データベース保守・バックアップ・運用診断
      backupDatabase
    , walCheckpointDatabase
    , vacuumDatabase
    , checkDatabaseIntegrity
    , inspectDatabaseInfo
    , inspectDatabaseInfoAt
    ) where

import           Control.Exception                     (IOException, finally, try)
import           Data.Either                           (fromRight)
import           Data.Int                              (Int64)
import           Data.Text                             (Text)
import qualified Data.Text                             as Txt
import           Data.Time.Clock                       (UTCTime, getCurrentTime)
import qualified Data.UUID                             as UUID
import qualified Data.UUID.V4                          as UUID4
import           Database.SQLite.Simple                (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple                as SQLite
import qualified System.Directory.OsPath               as DirOS
import           System.OsPath                         (OsPath, (</>))
import qualified System.OsPath                         as OS
import           TamaTsuzura.Server.Storage.Connection (inspectPragmasInTx)
import           TamaTsuzura.Server.Storage.Error      (StorageError(..))
import           TamaTsuzura.Server.Storage.FileMode   (setOwnerOnlyDirMode, setOwnerOnlyFileMode)
import           TamaTsuzura.Server.Storage.Time       (truncateToMicros, utcTimeToUnixMicros)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runReadTx
    , runUntrackedOnHandle
    , txQuery
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Types
    ( DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , StorageTarget(..)
    , UserDbInfoRow(..)
    , UserStorageUsage(..)
    , WalCheckpointMode(..)
    , WalCheckpointReport(..)
    , walCheckpointModeToSql
    )

data WalCheckpointDbRow = WalCheckpointDbRow
    { busy               :: !Int
    , logFrames          :: !Int
    , checkpointedFrames :: !Int
    }

instance FromRow WalCheckpointDbRow where
    fromRow = WalCheckpointDbRow <$> field <*> field <*> field

data TwoCountRow = TwoCountRow
    { firstCount  :: !Int
    , secondCount :: !Int
    }

instance FromRow TwoCountRow where
    fromRow = TwoCountRow <$> field <*> field

data UserDbStatsRow = UserDbStatsRow
    { username         :: !Text
    , activeDocuments  :: !Int
    , trashedDocuments :: !Int
    , activeBytes      :: !Int64
    , trashedBytes     :: !Int64
    , preferencesBytes :: !Int64
    , templatesBytes   :: !Int64
    }

instance FromRow UserDbStatsRow where
    fromRow = UserDbStatsRow <$> field <*> field <*> field <*> field <*> field <*> field <*> field

-- | SQLite の @VACUUM INTO ?@ を用いて、稼働中の WAL DB から一貫したスナップショットを
-- 指定先のファイルへ安全にオンラインバックアップする。既存パスの上書きは行わない。
backupDatabase :: StorageHandle -> OsPath -> IO (Either StorageError ())
backupDatabase handle destPath = do
    exists <- DirOS.doesPathExist destPath
    if exists
        then pure (Left (SqliteOperationError "Backup destination path already exists"))
        else runUntrackedOnHandle handle $ \ conn -> do
            let parentDir :: OsPath
                parentDir = OS.takeDirectory destPath
            rawUuid <- UUID4.nextRandom
            stageDirName <- OS.encodeFS (".tamatsuzura-backup-" <> UUID.toString rawUuid)
            stageFileName <- OS.encodeFS "snapshot.sqlite3"
            let stageDir :: OsPath
                stageDir =
                    if parentDir == mempty
                        then stageDirName
                        else parentDir </> stageDirName

                stageFile :: OsPath
                stageFile = stageDir </> stageFileName
            stageDirStr <- OS.decodeFS stageDir
            stageFileStr <- OS.decodeFS stageFile
            DirOS.createDirectory stageDir
            setOwnerOnlyDirMode stageDirStr
            let cleanup :: IO ()
                cleanup = do
                    _ <- try (DirOS.removePathForcibly stageDir) :: IO (Either IOException ())
                    pure ()
            (`finally` cleanup) $ do
                SQLite.execute conn "VACUUM INTO ?" (Only (Txt.pack stageFileStr))
                setOwnerOnlyFileMode stageFileStr
                existsNow <- DirOS.doesPathExist destPath
                if existsNow
                    then pure (Left (SqliteOperationError "Backup destination path already exists"))
                    else do
                        DirOS.renameFile stageFile destPath
                        pure (Right ())

-- | @PRAGMA wal_checkpoint(...)@ を実行して WAL フレームを本体データベースへ書き戻す (管理 CLI 向け)。
walCheckpointDatabase :: StorageHandle -> WalCheckpointMode -> IO (Either StorageError WalCheckpointReport)
walCheckpointDatabase handle cpMode =
    runUntrackedOnHandle handle $ \ conn -> do
        let pragmaSql :: SQLite.Query
            pragmaSql = SQLite.Query ("PRAGMA wal_checkpoint(" <> walCheckpointModeToSql cpMode <> ")")
        rows <- SQLite.query_ conn pragmaSql :: IO [WalCheckpointDbRow]
        pure $ case rows of
            [row] ->
                Right WalCheckpointReport
                    { mode               = cpMode
                    , busy               = row.busy
                    , logFrames          = row.logFrames
                    , checkpointedFrames = row.checkpointedFrames
                    }
            _ ->
                Left (SqliteOperationError "PRAGMA wal_checkpoint returned unexpected result")

-- | SQLite の @VACUUM@ を実行して削除済みページの領域回収および断片化解消を行う (管理 CLI 向け)。
-- @VACUUM@ はトランザクション外で実行する必要がある。
vacuumDatabase :: StorageHandle -> IO (Either StorageError ())
vacuumDatabase handle =
    runUntrackedOnHandle handle $ \ conn -> do
        SQLite.execute_ conn "VACUUM"
        pure (Right ())

-- | SQLite の @PRAGMA integrity_check@ および外部コンテンツ FTS5 の @'integrity-check'@ を実行し、
-- データベースの物理・索引整合性を検証する (管理 CLI 向け、M77 RF-DB-04)。
checkDatabaseIntegrity :: StorageHandle -> IO (Either StorageError DatabaseIntegrityReport)
checkDatabaseIntegrity handle =
    runUntrackedOnHandle handle $ \ conn -> do
        rows <- SQLite.query_ conn "PRAGMA integrity_check" :: IO [Only Text]
        let pragmaMsgs :: [Text]
            pragmaMsgs = map (\ (Only m) -> m) rows

            pragmaOk :: Bool
            pragmaOk = case pragmaMsgs of
                [single] -> Txt.toLower (Txt.strip single) == "ok"
                _        -> False
        eFtsCheck <- try
            (SQLite.execute_ conn "INSERT INTO documents_fts (documents_fts, rank) VALUES ('integrity-check', 1)")
            :: IO (Either SQLite.SQLError ())
        pure $ case eFtsCheck of
            Right () ->
                Right DatabaseIntegrityReport
                    { isOk     = pragmaOk
                    , messages = pragmaMsgs
                    }
            Left sqlErr
                | SQLite.sqlError sqlErr == SQLite.ErrorCorrupt ->
                    let ftsErrMsg :: Text
                        ftsErrMsg = "documents_fts integrity-check failed: " <> Txt.pack (show sqlErr)

                        allMsgs :: [Text]
                        allMsgs = if pragmaOk then [ftsErrMsg] else pragmaMsgs <> [ftsErrMsg]
                    in  Right DatabaseIntegrityReport
                            { isOk     = False
                            , messages = allMsgs
                            }
                | otherwise ->
                    Left (SqliteOperationError ("SQLite error during documents_fts integrity-check: " <> Txt.pack (show sqlErr)))

-- | 現在時刻基準で SQLite のファイルサイズ・PRAGMA・ユーザー別使用量・セッション数等の運用診断サマリを取得する。
inspectDatabaseInfo :: StorageHandle -> StorageTarget -> IO (Either StorageError DatabaseInfoReport)
inspectDatabaseInfo handle target = do
    now <- getCurrentTime
    inspectDatabaseInfoAt handle target now

-- | 明示的な基準時刻で SQLite 運用診断サマリを取得する (決定論テスト向け)。
inspectDatabaseInfoAt ::
       StorageHandle
    -> StorageTarget
    -> UTCTime
    -> IO (Either StorageError DatabaseInfoReport)
inspectDatabaseInfoAt handle target now = do
    (mDbBytes, mWalBytes, mShmBytes) <- inspectTargetFileSizes target
    let nowUs :: Int64
        nowUs = utcTimeToUnixMicros (truncateToMicros now)
    runReadTx handle $ do
        pragmasVal  <- inspectPragmasInTx
        pagesVal    <- readInt64PragmaInTx "PRAGMA page_count"
        pageSizeVal <- readInt64PragmaInTx "PRAGMA page_size"
        freelistVal <- readInt64PragmaInTx "PRAGMA freelist_count"
        userCountRows <- txQuery_ "SELECT COUNT(*) FROM users" :: StorageTx 'ReadOnly [Only Int]
        docCountRows <- txQuery_
            "SELECT COUNT(*), COALESCE(SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END), 0) FROM documents"
            :: StorageTx 'ReadOnly [TwoCountRow]
        sessCountRows <- txQuery
            "SELECT COALESCE(SUM(CASE WHEN expires_at > ? THEN 1 ELSE 0 END), 0),\
            \       COALESCE(SUM(CASE WHEN expires_at <= ? THEN 1 ELSE 0 END), 0)\
            \ FROM sessions"
            (nowUs, nowUs)
            :: StorageTx 'ReadOnly [TwoCountRow]
        shareCountRows <- txQuery
            "SELECT COUNT(*)\
            \ FROM document_shares s\
            \ INNER JOIN documents d ON d.id = s.document_id\
            \ WHERE d.deleted_at IS NULL\
            \   AND (s.expires_at IS NULL OR s.expires_at > ?)"
            (Only nowUs)
            :: StorageTx 'ReadOnly [Only Int]
        perUserRows <- txQuery_
            "SELECT u.username,\
            \       COALESCE((SELECT COUNT(*) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0),\
            \       COALESCE((SELECT COUNT(*) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0),\
            \       COALESCE(s.active_bytes, 0),\
            \       COALESCE(s.trashed_bytes, 0),\
            \       COALESCE(s.preferences_bytes, 0),\
            \       COALESCE(s.templates_bytes, 0)\
            \ FROM users u\
            \ LEFT JOIN user_storage_usage s ON s.user_id = u.id\
            \ ORDER BY u.username ASC"
            :: StorageTx 'ReadOnly [UserDbStatsRow]
        let totalUsers :: Int
            totalUsers = case userCountRows of
                [Only n] -> n
                _        -> 0

            (totalDocs, trashedDocs) = case docCountRows of
                [row] -> (row.firstCount, row.secondCount)
                _     -> (0, 0)

            (activeSessions, expiredSessions) = case sessCountRows of
                [row] -> (row.firstCount, row.secondCount)
                _     -> (0, 0)

            activeShares :: Int
            activeShares = case shareCountRows of
                [Only n] -> n
                _        -> 0
        pure DatabaseInfoReport
            { pragmas              = pragmasVal
            , dbFileBytes          = mDbBytes
            , walFileBytes         = mWalBytes
            , shmFileBytes         = mShmBytes
            , pageCount            = pagesVal
            , pageSize             = pageSizeVal
            , freelistCount        = freelistVal
            , userCount            = totalUsers
            , documentCount        = totalDocs
            , trashedDocumentCount = trashedDocs
            , activeSessionCount   = activeSessions
            , expiredSessionCount  = expiredSessions
            , activeShareCount     = activeShares
            , users                = map toUserRow perUserRows
            }
  where
    readInt64PragmaInTx :: SQLite.Query -> StorageTx m Int64
    readInt64PragmaInTx sql = do
        rows <- txQuery_ sql :: StorageTx m [Only Int64]
        case rows of
            [Only v] -> pure v
            _        -> txThrowError (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery sql))

    inspectTargetFileSizes :: StorageTarget -> IO (Maybe Int64, Maybe Int64, Maybe Int64)
    inspectTargetFileSizes StorageMemory = pure (Nothing, Nothing, Nothing)
    inspectTargetFileSizes (StorageFile dbPath) = do
        eWalSuffix <- try (OS.encodeFS "-wal") :: IO (Either IOException OsPath)
        eShmSuffix <- try (OS.encodeFS "-shm") :: IO (Either IOException OsPath)
        mDb  <- readOptionalFileSize dbPath
        mWal <- either (const (pure Nothing)) (\ suf -> readOptionalFileSize (dbPath <> suf)) eWalSuffix
        mShm <- either (const (pure Nothing)) (\ suf -> readOptionalFileSize (dbPath <> suf)) eShmSuffix
        pure (mDb, mWal, mShm)

    readOptionalFileSize :: OsPath -> IO (Maybe Int64)
    readOptionalFileSize p = do
        eSize <- try $ do
            exists <- DirOS.doesFileExist p
            if exists
                then Just . fromIntegral <$> DirOS.getFileSize p
                else pure Nothing
            :: IO (Either IOException (Maybe Int64))
        pure (fromRight Nothing eSize)

    toUserRow :: UserDbStatsRow -> UserDbInfoRow
    toUserRow row = UserDbInfoRow
        { username         = row.username
        , activeDocuments  = row.activeDocuments
        , trashedDocuments = row.trashedDocuments
        , usage            = UserStorageUsage
            { activeBytes      = row.activeBytes
            , trashedBytes     = row.trashedBytes
            , preferencesBytes = row.preferencesBytes
            , templatesBytes   = row.templatesBytes
            }
        }
