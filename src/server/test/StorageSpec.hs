{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module StorageSpec
    ( storageSpec
    ) where

import           Control.Concurrent                (forkIO, newEmptyMVar, putMVar, takeMVar, threadDelay, tryPutMVar)
import           Control.Exception                 (SomeException, bracket, finally, throwIO, try)
import           Control.Monad                     (forM_, when)
import           Control.Monad.IO.Class            (liftIO)
import qualified Data.ByteString                   as BS
import           Data.IORef                        (atomicModifyIORef', newIORef, readIORef)
import           Data.Int                          (Int64)
import qualified Data.Map.Strict                   as Map
import           Data.Maybe                        (isJust)
import           Data.Set                          (Set)
import qualified Data.Set                          as Set
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import           Data.Time.Calendar                (fromGregorian)
import           Data.Time.Clock                   (UTCTime(..), picosecondsToDiffTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import qualified System.Directory.OsPath           as DirOS
import           System.OsPath                     (OsPath)
import qualified System.OsPath                     as OS
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DeleteFolderRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , ListCursor
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , SearchQuery
    , TagCountEntry(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , emptyFolderListResponse
    , emptyTagListResponse
    , mkListCursor
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserId
    , UserProfile(..)
    , mkPassword
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.DocLink        (BacklinkItem(..), BacklinksResponse(..), maxBacklinksPerQuery)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , revisionNumberValue
    , tagSetToList
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , EditorFontFamily(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , ThemeMode(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    , UserPreferencesResponse(..)
    , defaultSyncedDisplaySettings
    , emptyUserPreferencesPayload
    , maxStoredUserCursors
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , mkTrashRetentionDays
    , nonNegativeInt64Value
    , nonNegativeIntValue
    , onePositiveInt
    , positiveInt64Value
    , positiveIntValue
    , trashRetentionDaysValue
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RevisionDetail(..)
    , UpdateRevisionMetadataRequest(..)
    , defaultRestoreRevisionRequest
    , mkRevisionNote
    , mkSnapshotLabel
    )
import           TamaTsuzura.Common.Search         (SearchMatchInfo(..))
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , emptyTemplateBody
    , emptyTemplateTitlePattern
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , QueryValidationError(..)
    , ValidationError(..)
    , maxDocumentBodyBytes
    , maxTagsPerDocument
    , maxTemplateBodyBytes
    , maxTemplatesPerUser
    )
import           TamaTsuzura.Server.Admin          (AdminCommand(..), runAdminCommand)
import           TamaTsuzura.Server.Auth.Crypto
    ( fastTestPasswordHashParams
    , hashPasswordWithSalt
    )
import           TamaTsuzura.Server.Storage
    ( DatabaseIntegrityReport(..)
    , JournalMode(..)
    , QuotaKind(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageHandle
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , UserStorageQuotas(..)
    , UserStorageUsage(..)
    , busyTimeoutMsValue
    , batchMutateDocumentsAt
    , checkDatabaseIntegrity
    , checkStorageHealth
    , createDocument
    , createDocumentAt
    , createDocumentWithIdempotency
    , createDocumentWithIdempotencyStatus
    , createTemplateAt
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultStorageConfig
    , defaultUserStorageQuotas
    , deleteFolderAt
    , deleteTag
    , deleteTemplate
    , getDocument
    , getDocumentRevision
    , getTemplate
    , getUserPreferences
    , getUserStorageUsage
    , getUserStorageUsageSummaryAt
    , inMemoryStorageConfig
    , inspectStoragePragmas
    , isInternalStorageError
    , listDocumentBacklinks
    , listDocuments
    , listDocumentsAt
    , listFolders
    , listTags
    , listTagsWithStatus
    , listTemplates
    , listUserCursorPositions
    , maxBusyTimeoutMs
    , mkBusyTimeoutMs
    , mkUserStorageQuotas
    , permanentDeleteDocument
    , pruneDocumentRevisions
    , purgeExpiredTrashForUserAt
    , purgeTrashedDocumentsAt
    , purgeTrashedDocumentsByUserRetentionAt
    , recalculateStorageUsage
    , restoreDocument
    , restoreDocumentRevisionAt
    , runStorageWith
    , setDocumentPinned
    , softDeleteDocument
    , softDeleteDocumentAt
    , renameFolder
    , renameTag
    , storageErrorToApiError
    , totalStorageBytes
    , updateDocument
    , updateDocumentAt
    , updateRevisionMetadata
    , updateTemplateAt
    , updateUserTrashRetentionAt
    , updateUserTrashRetentionResultAt
    , upsertUserCursorPositionsAt
    , upsertUserPreferencesAt
    , withRequestStorage
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth       (StoredUser(..), createUserAt, deleteUserById)
import           TamaTsuzura.Server.Storage.Connection (synchronousPragmaForJournalMode)
import           TamaTsuzura.Server.Storage.Cursor
    ( DocumentCursorKey(..)
    , decodeDocumentCursor
    , decodeRevisionCursor
    , encodeDocumentCursor
    , encodeRevisionCursor
    )
import           TamaTsuzura.Server.Storage.FileMode   (getPosixPermissionBits, setPosixPermissionBits)
import           TamaTsuzura.Server.Storage.IndexSync  (rebuildFtsIndexInTx)
import           TamaTsuzura.Server.Storage.Migrations (initializeSchema, schemaMigrations)
import           TamaTsuzura.Server.Storage.Schema     (SchemaVersion(..), currentSchemaVersion, minSupportedSchemaVersion)
import           TamaTsuzura.Server.Storage.Time
    ( formatSqliteUtcTime
    , maxValidUnixMicros
    , minValidUnixMicros
    , truncateToMicros
    , unixMicrosToUtcTime
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runImmediateTxOnConn
    , runReadTx
    , txExecute
    , txQueryOptional
    , txThrowError
    , withOptimisticRetry
    )
import           TamaTsuzura.Server.Storage.Usage      (computeExactUserStorageBytesInTx, userStorageBytesInTx)
import           TamaTsuzura.Server.TextUtil           (asciiToLower, escapeLikePattern)
import           Test.Hspec                        (Spec, describe, expectationFailure, it, shouldBe, shouldNotBe, shouldSatisfy)

storageSpec :: Spec
storageSpec = do
    configAndUtilSpec
    schemaAndConcurrencySpec
    transactionRollbackSpec
    documentCrudSpec
    trashLifecycleSpec
    listQueryAndMetadataSpec
    m51PinAndFoldersSpec
    ownerIsolationSpec
    m64StorageCountersSpec
    m65SearchAndFiltersSpec
    m66BatchAndFolderTagSpec
    m66TemplatesSpec
    m67BacklinksSpec
    m71StorageUsageAndTrashRetentionSpec
    m75MigrationAndSetBasedSqlSpec
    m77SchemaOverhaulSpec
    m80CursorPaginationAndBacklinksSpec
    corruptedDataSpec

configAndUtilSpec :: Spec
configAndUtilSpec = describe "Storage config and utilities" $ do
    it "validates BusyTimeoutMs boundaries" $ do
        fmap busyTimeoutMsValue (mkBusyTimeoutMs 0) `shouldBe` Right 0
        fmap busyTimeoutMsValue (mkBusyTimeoutMs 5000) `shouldBe` Right 5000
        fmap busyTimeoutMsValue (mkBusyTimeoutMs maxBusyTimeoutMs) `shouldBe` Right maxBusyTimeoutMs
        mkBusyTimeoutMs (-1) `shouldSatisfy` isLeft
        mkBusyTimeoutMs (maxBusyTimeoutMs + 1) `shouldSatisfy` isLeft
        busyTimeoutMsValue defaultBusyTimeoutMs `shouldBe` 5000

    it "formats and parses UTC timestamps with microsecond precision and monotonic lexical order" $ do
        let t0 :: UTCTime
            t0 = utcAt 2026 11 20 5 0 0 0

            t1 :: UTCTime
            t1 = utcAt 2026 11 20 5 0 0 5

            t2 :: UTCTime
            t2 = utcAt 2026 11 20 5 0 0 500000

            tEarlyYear :: UTCTime
            tEarlyYear = utcAt 999 1 2 3 4 5 6

            tWithPicos :: UTCTime
            tWithPicos = UTCTime (fromGregorian 2026 11 20) (picosecondsToDiffTime 123456789012)

            s0 :: Text
            s0 = formatSqliteUtcTime t0

            s1 :: Text
            s1 = formatSqliteUtcTime t1

            s2 :: Text
            s2 = formatSqliteUtcTime t2
        s0 `shouldBe` "2026-11-20T05:00:00.000000Z"
        s1 `shouldBe` "2026-11-20T05:00:00.000005Z"
        s2 `shouldBe` "2026-11-20T05:00:00.500000Z"
        formatSqliteUtcTime tEarlyYear `shouldBe` "0999-01-02T03:04:05.000006Z"
        (s0 < s1 && s1 < s2) `shouldBe` True
        formatSqliteUtcTime tWithPicos `shouldBe` formatSqliteUtcTime (truncateToMicros tWithPicos)

        -- M77 RF-DB-06: Unix microsecond INTEGER conversion round-trip, monotonicity, negative pre-1970, and bounds
        let u0 :: Int64
            u0 = utcTimeToUnixMicros t0

            u1 :: Int64
            u1 = utcTimeToUnixMicros t1

            u2 :: Int64
            u2 = utcTimeToUnixMicros t2

            tEpoch :: UTCTime
            tEpoch = utcAt 1970 1 1 0 0 0 0

            tMax :: UTCTime
            tMax = utcAt 9999 12 31 23 59 59 999999
        utcTimeToUnixMicros tEpoch `shouldBe` 0
        (u0 < u1 && u1 < u2) `shouldBe` True
        (utcTimeToUnixMicros tEarlyYear < 0) `shouldBe` True
        utcTimeToUnixMicros tMax `shouldBe` maxValidUnixMicros
        unixMicrosToUtcTime u0 `shouldBe` Right t0
        unixMicrosToUtcTime u1 `shouldBe` Right t1
        unixMicrosToUtcTime u2 `shouldBe` Right t2
        unixMicrosToUtcTime (utcTimeToUnixMicros tEarlyYear) `shouldBe` Right tEarlyYear
        unixMicrosToUtcTime (utcTimeToUnixMicros tWithPicos) `shouldBe` Right (truncateToMicros tWithPicos)
        unixMicrosToUtcTime minValidUnixMicros `shouldBe` Right (utcAt 1 1 1 0 0 0 0)
        unixMicrosToUtcTime maxValidUnixMicros `shouldBe` Right tMax
        unixMicrosToUtcTime (minValidUnixMicros - 1) `shouldSatisfy` isCorruptedData
        unixMicrosToUtcTime (maxValidUnixMicros + 1) `shouldSatisfy` isCorruptedData

    it "lowercases ASCII characters only to match SQLite built-in lower() and escapes LIKE metacharacters" $ do
        asciiToLower "AbC-123 第Ａ章 Éclair ＰＤＦ" `shouldBe` "abc-123 第Ａ章 Éclair ＰＤＦ"
        escapeLikePattern "hello" `shouldBe` "%hello%"
        escapeLikePattern "100%_a\\b" `shouldBe` "%100\\%\\_a\\\\b%"

    it "maps StorageError to ApiError without leaking internal details" $ do
        docId <- mustRight (mkDocumentId "doc-1")
        uid <- mustRight (mkUserId "user-1")
        uname <- mustRight (mkUsername "alice")
        (storageErrorToApiError (DocumentNotFound docId)).code `shouldBe` ErrNotFound
        (storageErrorToApiError (DocumentInTrash docId)).code `shouldBe` ErrConflict
        (storageErrorToApiError (DocumentNotTrashed docId)).code `shouldBe` ErrConflict
        (storageErrorToApiError (DocumentIdAlreadyExists docId)).code `shouldBe` ErrConflict
        let dupUserErr :: ApiError
            dupUserErr = storageErrorToApiError (UsernameAlreadyExists uname)
        dupUserErr.code `shouldBe` ErrConflict
        dupUserErr.field `shouldBe` Just "username"
        (storageErrorToApiError (UserIdAlreadyExists uid)).code `shouldBe` ErrConflict
        (storageErrorToApiError (UserNotFound uid)).code `shouldBe` ErrNotFound
        (storageErrorToApiError SessionNotFound).code `shouldBe` ErrUnauthorized
        (storageErrorToApiError (StorageValidationError (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)))).code
            `shouldBe` ErrPayloadTooLarge
        let internalErr :: ApiError
            internalErr = storageErrorToApiError (SqliteOperationError "secret path /var/private.db")
        internalErr.code `shouldBe` ErrInternalServer
        internalErr.message `shouldBe` "Internal server error"
        internalErr.field `shouldBe` Nothing

schemaAndConcurrencySpec :: Spec
schemaAndConcurrencySpec = describe "SQLite schema initialization, WAL, and busy_timeout" $ do
    it "enables WAL, busy_timeout, foreign_keys, and user_version on file-backed DB (creating parent dirs)" $
        withTempDbPath "nested/data/tamatsuzura.sqlite3" $ \ dbPath -> do
            let dataDir :: OsPath
                dataDir = OS.takeDirectory dbPath

                nestedDir :: OsPath
                nestedDir = OS.takeDirectory dataDir

                existingRootDir :: OsPath
                existingRootDir = OS.takeDirectory nestedDir
            existingRootStr <- OS.decodeFS existingRootDir
            setPosixPermissionBits existingRootStr 0o755
            customTimeout <- mustRight (mkBusyTimeoutMs 3210)
            let cfg :: StorageConfig
                cfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = customTimeout
                    , journalMode   = defaultJournalMode
                    , quotas        = defaultUserStorageQuotas
                    }
            pragmas <- mustRight =<< withStorage cfg inspectStoragePragmas
            pragmas.journalMode `shouldBe` "wal"
            pragmas.busyTimeoutMs `shouldBe` 3210
            pragmas.foreignKeys `shouldBe` True
            pragmas.userVersion `shouldBe` currentSchemaVersion
            -- M32 Phase 3: newly auto-created parent directories get 0700 while pre-existing ancestor keeps its mode
            dataDirStr <- OS.decodeFS dataDir
            nestedDirStr <- OS.decodeFS nestedDir
            mDataMode <- getPosixPermissionBits dataDirStr
            mNestedMode <- getPosixPermissionBits nestedDirStr
            mExistingMode <- getPosixPermissionBits existingRootStr
            case mDataMode of
                Nothing   -> pure ()
                Just mode -> mode `shouldBe` 0o700
            case mNestedMode of
                Nothing   -> pure ()
                Just mode -> mode `shouldBe` 0o700
            case mExistingMode of
                Nothing   -> pure ()
                Just mode -> mode `shouldBe` 0o755

    it "selects synchronous = NORMAL only when effective journal_mode is wal, and FULL otherwise" $
        withTempDbPath "sync-mode.sqlite3" $ \ dbPath -> do
            synchronousPragmaForJournalMode "wal" `shouldBe` "PRAGMA synchronous = NORMAL"
            synchronousPragmaForJournalMode "WAL" `shouldBe` "PRAGMA synchronous = NORMAL"
            synchronousPragmaForJournalMode "delete" `shouldBe` "PRAGMA synchronous = FULL"
            synchronousPragmaForJournalMode "memory" `shouldBe` "PRAGMA synchronous = FULL"
            synchronousPragmaForJournalMode "truncate" `shouldBe` "PRAGMA synchronous = FULL"

            let walCfg :: StorageConfig
                walCfg = defaultStorageConfig dbPath

                delCfg :: StorageConfig
                delCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = JournalDelete
                    , quotas        = defaultUserStorageQuotas
                    }
            walSync <- mustRight =<< withStorage walCfg (\ h -> do
                rows <- SQLite.query_ h.connection "PRAGMA synchronous" :: IO [Only Int]
                pure (Right rows))
            walSync `shouldBe` [Only 1]

            delSync <- mustRight =<< withStorage delCfg (\ h -> do
                rows <- SQLite.query_ h.connection "PRAGMA synchronous" :: IO [Only Int]
                pure (Right rows))
            delSync `shouldBe` [Only 2]

    it "lazily opens at most one SQLite connection per request in withRequestStorage and reuses it across calls" $
        withTempDbPath "request-runner.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath

            -- Unused runner must not create or open the DB file
            withRequestStorage cfg (\ _ -> pure ())
            DirOS.doesFileExist dbPath >>= (`shouldBe` False)

            -- Multiple runStorageWith calls share the exact same SQLite connection (verified via TEMP TABLE)
            withRequestStorage cfg $ \ runner -> do
                () <- mustRight =<< runStorageWith runner (\ h -> do
                    SQLite.execute_ h.connection "CREATE TEMP TABLE req_conn_marker (v INTEGER)"
                    SQLite.execute_ h.connection "INSERT INTO req_conn_marker (v) VALUES (42)"
                    pure (Right ()))
                rows <- mustRight =<< runStorageWith runner (\ h -> do
                    r <- SQLite.query_ h.connection "SELECT v FROM req_conn_marker" :: IO [Only Int]
                    pure (Right r))
                rows `shouldBe` [Only 42]

    it "initializes schema idempotently and persists documents across reopens" $
        withTempDbPath "persist.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-persist" "persist_user")
            docId <- mustRight (mkDocumentId "persisted-doc")
            title <- mustRight (mkDocumentTitle "永続化テスト")
            folder <- mustRight (mkFolderPath "work/notes")
            tags <- mustRight (mkTagSetFromTexts ["tagA", "tagB"])
            let createdTime :: UTCTime
                createdTime = utcAt 2026 11 20 6 0 0 123456

                req :: CreateDocumentRequest
                req = CreateDocumentRequest
                    { title    = title
                    , body     = DocumentBody "# 内容"
                    , format   = FormatMarkdown
                    , folder   = Just folder
                    , tags     = tags
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
            created <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h ownerId docId createdTime req)
            fetched <- mustRight =<< withStorage cfg (\ h -> getDocument h ownerId docId)
            fetched `shouldBe` created

    it "rejects databases with future/negative user_version and safely guards legacy v1..v18 and unversioned non-empty DBs without mutation" $ do
        withTempDbPath "future.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 99"
            eRes <- withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
            eRes `shouldBe` Left (UnsupportedSchemaVersion 99 currentSchemaVersion)

        withTempDbPath "negative.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = -1"
            eRes <- withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
            eRes `shouldBe` Left (UnsupportedSchemaVersion (-1) currentSchemaVersion)

        -- Legacy v1..v18 DBs are rejected byte-for-byte non-destructively (no journal_mode change, no -wal/-shm creation)
        mapM_ (\ legacyVer ->
            withTempDbPath ("legacy-v" <> show legacyVer <> ".sqlite3") $ \ dbPath -> do
                dbStr <- OS.decodeFS dbPath
                SQLite.withConnection dbStr $ \ conn -> do
                    SQLite.execute_ conn "CREATE TABLE legacy_marker (id INTEGER PRIMARY KEY, val TEXT)"
                    SQLite.execute_ conn "INSERT INTO legacy_marker (id, val) VALUES (1, 'untouched')"
                    SQLite.execute_ conn (SQLite.Query ("PRAGMA user_version = " <> Txt.pack (show legacyVer)))
                bytesBefore <- BS.readFile dbStr
                -- Opening a DELETE-mode legacy DB with default JournalWal must NOT modify file bytes or create -wal/-shm
                eRes <- withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
                eRes `shouldBe` Left (LegacySchemaVersion legacyVer currentSchemaVersion)
                case eRes of
                    Left err -> do
                        isInternalStorageError err `shouldBe` True
                        (storageErrorToApiError err).code `shouldBe` ErrInternalServer
                        toText err `shouldSatisfy` Txt.isInfixOf "Export your documents"
                        toText err `shouldSatisfy` Txt.isInfixOf "docs/DEPLOY.md"
                    Right _ -> fail "Expected LegacySchemaVersion"
                -- Admin CLI prints human-readable guidance and leaves DB untouched
                eCli <- runAdminCommand (defaultStorageConfig dbPath) fastTestPasswordHashParams (pure "") AdminDbInfo
                case eCli of
                    Left msg -> msg `shouldSatisfy` Txt.isInfixOf ("Legacy database schema version " <> Txt.pack (show legacyVer))
                    Right _  -> fail "Expected CLI error for legacy DB"
                bytesAfter <- BS.readFile dbStr
                bytesAfter `shouldBe` bytesBefore
                walSuffix <- OS.encodeFS "-wal"
                shmSuffix <- OS.encodeFS "-shm"
                DirOS.doesPathExist (dbPath <> walSuffix) >>= (`shouldBe` False)
                DirOS.doesPathExist (dbPath <> shmSuffix) >>= (`shouldBe` False)
                -- Verify journal_mode, user_version, and rows are completely unchanged
                (jmRows, verRows, markerRows) <- SQLite.withConnection dbStr $ \ conn -> do
                    jm <- SQLite.query_ conn "PRAGMA journal_mode" :: IO [Only Text]
                    v <- SQLite.query_ conn "PRAGMA user_version" :: IO [Only Int]
                    m <- SQLite.query_ conn "SELECT val FROM legacy_marker WHERE id = 1" :: IO [Only Text]
                    pure (jm, v, m)
                jmRows `shouldBe` [Only "delete"]
                verRows `shouldBe` [Only legacyVer]
                markerRows `shouldBe` [Only "untouched"]
            ) ([1, 3, 4, 14, 18] :: [Int])

        -- WAL-mode legacy DB opened with JournalDelete (CGI config) must ALSO remain byte-for-byte untouched in WAL mode
        withTempDbPath "legacy-wal-v18.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                _ <- SQLite.query_ conn "PRAGMA journal_mode = WAL" :: IO [Only Text]
                SQLite.execute_ conn "CREATE TABLE legacy_marker (id INTEGER PRIMARY KEY)"
                SQLite.execute_ conn "PRAGMA user_version = 18"
            bytesBefore <- BS.readFile dbStr
            let delCfg :: StorageConfig
                delCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = JournalDelete
                    , quotas        = defaultUserStorageQuotas
                    }
            eRes <- withStorage delCfg inspectStoragePragmas
            eRes `shouldBe` Left (LegacySchemaVersion 18 currentSchemaVersion)
            bytesAfter <- BS.readFile dbStr
            bytesAfter `shouldBe` bytesBefore
            jmRows <- SQLite.withConnection dbStr (\ conn -> SQLite.query_ conn "PRAGMA journal_mode" :: IO [Only Text])
            jmRows `shouldBe` [Only "wal"]

        -- Unversioned (user_version = 0) DB that already contains tables is rejected without opening a write transaction
        -- (verified byte-for-byte AND on a read-only 0400 file!)
        withTempDbPath "legacy-unversioned.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "CREATE TABLE users (id TEXT PRIMARY KEY)"
                SQLite.execute_ conn "INSERT INTO users (id) VALUES ('keep-me')"
            bytesBefore <- BS.readFile dbStr
            setPosixPermissionBits dbStr 0o400
            eRes <- withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
                `finally` setPosixPermissionBits dbStr 0o600
            eRes `shouldBe` Left (LegacySchemaVersion 0 currentSchemaVersion)
            bytesAfter <- BS.readFile dbStr
            bytesAfter `shouldBe` bytesBefore
            kept <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query_ conn "SELECT id FROM users" :: IO [Only Text]
            kept `shouldBe` [Only "keep-me"]

    it "allows non-blocking WAL reads during active write locks while writers wait up to busy_timeout" $
        withTempDbPath "lock.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage baseCfg (\ h -> Right <$> seedUser h "user-lock" "lock_user")
            seeded <- mustRight =<< withStorage baseCfg (\ h -> createDocument h ownerId defaultCreateDocumentRequest)
            -- sqlite-simple の withConnection には OsPath 版がないためテスト準備時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath

            -- busy_timeout = 2000ms の書き込み接続は短時間のロック解放を待って成功する
            lockAcquired <- newEmptyMVar
            lockReleased <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired (Right ())
                        threadDelay 150000
                        SQLite.execute_ conn "COMMIT"
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired (Left ("Lock thread exited early" :: Text))
                        _ <- tryPutMVar lockReleased ()
                        pure ()
                    )
            _ <- mustRight =<< takeMVar lockAcquired
            waitTimeout <- mustRight (mkBusyTimeoutMs 2000)
            let waitCfg :: StorageConfig
                waitCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = waitTimeout
                    , journalMode   = defaultJournalMode
                    , quotas        = defaultUserStorageQuotas
                    }
            waitedDoc <- mustRight =<< withStorage waitCfg (\ h -> createDocument h ownerId defaultCreateDocumentRequest)
            takeMVar lockReleased
            waitedDoc.title `shouldBe` emptyDocumentTitle

            -- 書き込みロック保持中でも、busy_timeout = 0ms の読み取りは WAL によりブロックせず即座に成功し、
            -- 一方で同じ busy_timeout = 0ms の書き込みは即座に SqliteOperationError となる
            lockAcquired2 <- newEmptyMVar
            releaseSignal <- newEmptyMVar
            lockDone2 <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired2 (Right ())
                        takeMVar releaseSignal
                        _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
                        pure ()
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired2 (Left ("Lock thread 2 exited early" :: Text))
                        _ <- tryPutMVar lockDone2 ()
                        pure ()
                    )
            _ <- mustRight =<< takeMVar lockAcquired2
            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let noWaitCfg :: StorageConfig
                noWaitCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = zeroTimeout
                    , journalMode   = defaultJournalMode
                    , quotas        = defaultUserStorageQuotas
                    }
            readDuringLock <- withStorage noWaitCfg (\ h -> getDocument h ownerId seeded.id)
            listDuringLock <- withStorage noWaitCfg (\ h -> listDocuments h ownerId defaultDocumentListQuery)
            writeDuringLock <- withStorage noWaitCfg (\ h -> createDocument h ownerId defaultCreateDocumentRequest)
            putMVar releaseSignal ()
            takeMVar lockDone2

            readDuringLock `shouldBe` Right seeded
            fmap (nonNegativeIntValue . (.total)) listDuringLock `shouldBe` Right 2
            writeDuringLock `shouldSatisfy` isSqliteOperationError

transactionRollbackSpec :: Spec
transactionRollbackSpec = describe "Transaction rollback atomicity" $ do
    it "rolls back partial writes on Left result and on thrown exception without leaving an active transaction" $
        SQLite.withConnection ":memory:" $ \ conn -> do
            SQLite.execute_ conn "PRAGMA foreign_keys = ON"
            _ <- mustRight =<< initializeSchema conn
            docId <- mustRight (mkDocumentId "rollback-doc")
            let tsUs :: Int64
                tsUs = utcTimeToUnixMicros (utcAt 2026 11 20 10 0 0 0)
            SQLite.execute
                conn
                "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                \ VALUES ('user-rb', 'rb_user', NULL, '$argon2id$v=19$m=64,t=1,p=1$c2FsdHNhbHRzYWx0c2FsdA$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', ?, ?)"
                (tsUs, tsUs)

            let insertRowTx :: StorageTx 'ReadWrite ()
                insertRowTx =
                    txExecute
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, created_at, updated_at, deleted_at)\
                        \ VALUES (?, 'user-rb', 't', 'b', 'markdown', NULL, ?, ?, NULL)"
                        (toText docId, tsUs, tsUs)

            -- txThrowError (Left 返却) 時は途中までの書き込みがロールバックされる
            eLeft <- runImmediateTxOnConn conn $ do
                insertRowTx
                txThrowError (DocumentNotFound docId)
            (eLeft :: Either StorageError ()) `shouldBe` Left (DocumentNotFound docId)
            countAfterLeft <- SQLite.query_ conn "SELECT COUNT(*) FROM documents" :: IO [Only Int]
            countAfterLeft `shouldBe` [Only 0]

            -- 例外送出時もロールバックされ、接続上で後続のトランザクションが正常に開始できる
            eThrown <- try $ runImmediateTxOnConn conn $ do
                insertRowTx
                _ <- liftIO (throwIO (DocumentNotFound docId))
                pure ()
            (eThrown :: Either SomeException (Either StorageError ())) `shouldSatisfy` isLeft
            countAfterEx <- SQLite.query_ conn "SELECT COUNT(*) FROM documents" :: IO [Only Int]
            countAfterEx `shouldBe` [Only 0]

            -- 後続トランザクションが正常にコミットできる (未終了トランザクション残留なし)
            eOk <- runImmediateTxOnConn conn insertRowTx
            eOk `shouldBe` Right ()
            countAfterCommit <- SQLite.query_ conn "SELECT COUNT(*) FROM documents" :: IO [Only Int]
            countAfterCommit `shouldBe` [Only 1]

documentCrudSpec :: Spec
documentCrudSpec = describe "Document CRUD operations" $ do
    it "creates a default blank Markdown document with UUIDv4 ID and retrieves it identically" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            created <- mustRight =<< createDocument storage ownerId defaultCreateDocumentRequest
            created.title `shouldBe` emptyDocumentTitle
            created.body `shouldBe` emptyDocumentBody
            created.format `shouldBe` FormatMarkdown
            created.folder `shouldBe` Nothing
            created.tags `shouldBe` emptyTagSet
            created.deletedAt `shouldBe` Nothing
            created.createdAt `shouldBe` created.updatedAt
            fetched <- mustRight =<< getDocument storage ownerId created.id
            fetched `shouldBe` created

    it "rejects creating a document for a non-existent owner with UserNotFound" $
        withInMemory $ \ storage -> do
            missingOwner <- mustRight (mkUserId "missing-owner")
            eRes <- createDocument storage missingOwner defaultCreateDocumentRequest
            eRes `shouldBe` Left (UserNotFound missingOwner)

    it "creates a full document and rejects duplicate IDs" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            docId <- mustRight (mkDocumentId "doc_001")
            title <- mustRight (mkDocumentTitle "仕様メモ")
            folder <- mustRight (mkFolderPath "projects/tama")
            tags <- mustRight (mkTagSetFromTexts ["haskell", "設計"])
            let t1 :: UTCTime
                t1 = utcAt 2026 11 20 8 0 0 0

                req :: CreateDocumentRequest
                req = CreateDocumentRequest
                    { title    = title
                    , body     = DocumentBody "本文テキスト"
                    , format   = FormatPlainText
                    , folder   = Just folder
                    , tags     = tags
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
            created <- mustRight =<< createDocumentAt storage ownerId docId t1 req
            created.id `shouldBe` docId
            created.format `shouldBe` FormatPlainText
            created.folder `shouldBe` Just folder
            created.tags `shouldBe` tags

            dupRes <- createDocumentAt storage ownerId docId t1 req
            dupRes `shouldBe` Left (DocumentIdAlreadyExists docId)

    it "rejects oversized document bodies (> 5 MiB) on create and update without modifying storage" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            let oversizedBody :: DocumentBody
                oversizedBody = DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "a")

                badCreate :: CreateDocumentRequest
                badCreate = CreateDocumentRequest
                    { title    = emptyDocumentTitle
                    , body     = oversizedBody
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
            eCreate <- createDocument storage ownerId badCreate
            eCreate `shouldBe`
                Left (StorageValidationError (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)))

            created <- mustRight =<< createDocument storage ownerId defaultCreateDocumentRequest
            let badUpdate :: UpdateDocumentRequest
                badUpdate = UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = oversizedBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            eUpdate <- updateDocumentAt storage ownerId created.id (utcAt 2026 11 20 9 0 0 0) badUpdate
            eUpdate `shouldBe`
                Left (StorageValidationError (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)))
            stillOriginal <- mustRight =<< getDocument storage ownerId created.id
            stillOriginal `shouldBe` created

    it "returns DocumentNotFound when getting or updating a non-existent document" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            missingId <- mustRight (mkDocumentId "missing-id")
            getDocument storage ownerId missingId `shouldReturnEq` Left (DocumentNotFound missingId)
            let req :: UpdateDocumentRequest
                req = UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = emptyDocumentBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            updateDocumentAt storage ownerId missingId (utcAt 2026 11 20 9 0 0 0) req
                `shouldReturnEq` Left (DocumentNotFound missingId)

    it "updates title, body, format, folder (including moving to root), tags, and updatedAt while preserving createdAt" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            docId <- mustRight (mkDocumentId "doc-update")
            title1 <- mustRight (mkDocumentTitle "初版")
            title2 <- mustRight (mkDocumentTitle "改訂版")
            folder1 <- mustRight (mkFolderPath "drafts")
            tags1 <- mustRight (mkTagSetFromTexts ["old", "keep"])
            tags2 <- mustRight (mkTagSetFromTexts ["keep", "new"])
            let t1 :: UTCTime
                t1 = utcAt 2026 11 20 10 0 0 0

                t2 :: UTCTime
                t2 = utcAt 2026 11 20 11 30 0 500000
            _ <- mustRight =<< createDocumentAt storage ownerId docId t1 CreateDocumentRequest
                { title    = title1
                , body     = DocumentBody "before"
                , format   = FormatMarkdown
                , folder   = Just folder1
                , tags     = tags1
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            updated <- mustRight =<< updateDocumentAt storage ownerId docId t2 UpdateDocumentRequest
                { title         = title2
                , body          = DocumentBody "after"
                , format        = FormatPlainText
                , folder        = Nothing
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            updated.title `shouldBe` title2
            updated.body `shouldBe` DocumentBody "after"
            updated.format `shouldBe` FormatPlainText
            updated.folder `shouldBe` Nothing
            updated.tags `shouldBe` tags2
            updated.createdAt `shouldBe` t1
            updated.updatedAt `shouldBe` t2
            updated.deletedAt `shouldBe` Nothing

            fetched <- mustRight =<< getDocument storage ownerId docId
            fetched `shouldBe` updated

            -- getCurrentTime を使う updateDocument ラッパーの疎通検証
            title3 <- mustRight (mkDocumentTitle "現在時刻更新")
            updatedNow <- mustRight =<< updateDocument storage ownerId docId UpdateDocumentRequest
                { title         = title3
                , body          = DocumentBody "after-now"
                , format        = FormatMarkdown
                , folder        = Just folder1
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            updatedNow.title `shouldBe` title3
            updatedNow.createdAt `shouldBe` t1

trashLifecycleSpec :: Spec
trashLifecycleSpec = describe "Trash, restore, and permanent delete lifecycle" $ do
    it "supports idempotent soft-delete and restore while preserving updatedAt and allowing preview via getDocument" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            docId <- mustRight (mkDocumentId "doc-trash")
            let tCreate :: UTCTime
                tCreate = utcAt 2026 11 20 12 0 0 0

                tDelete1 :: UTCTime
                tDelete1 = utcAt 2026 11 20 13 0 0 0

                tDelete2 :: UTCTime
                tDelete2 = utcAt 2026 11 20 14 0 0 0
            created <- mustRight =<< createDocumentAt storage ownerId docId tCreate defaultCreateDocumentRequest

            -- ゴミ箱移動
            trashed1 <- mustRight =<< softDeleteDocumentAt storage ownerId docId tDelete1
            trashed1.deletedAt `shouldBe` Just tDelete1
            trashed1.updatedAt `shouldBe` tCreate

            -- ゴミ箱移動の冪等性 (既存の deleted_at を保持)
            trashed2 <- mustRight =<< softDeleteDocumentAt storage ownerId docId tDelete2
            trashed2 `shouldBe` trashed1

            -- ゴミ箱内文書も getDocument でプレビュー可能
            previewed <- mustRight =<< getDocument storage ownerId docId
            previewed `shouldBe` trashed1

            -- ゴミ箱内文書の更新は DocumentInTrash (409 Conflict)
            eUpdate <- updateDocumentAt storage ownerId docId tDelete2 UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody "cannot edit"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            eUpdate `shouldBe` Left (DocumentInTrash docId)

            -- 復元
            restored1 <- mustRight =<< restoreDocument storage ownerId docId
            restored1 `shouldBe` created

            -- 復元の冪等性
            restored2 <- mustRight =<< restoreDocument storage ownerId docId
            restored2 `shouldBe` created

            -- getCurrentTime を使う softDeleteDocument ラッパーの疎通検証
            trashedNow <- mustRight =<< softDeleteDocument storage ownerId docId
            trashedNow.deletedAt `shouldSatisfy` isJust
            trashedNow.updatedAt `shouldBe` tCreate

    it "rejects permanent deletion of active documents and deletes trashed documents including cascaded tags" $
        withTempDbPath "cascade.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-1" "alice")
            docId <- mustRight (mkDocumentId "doc-perm")
            tags <- mustRight (mkTagSetFromTexts ["cleanup", "temp"])
            let tCreate :: UTCTime
                tCreate = utcAt 2026 11 20 12 0 0 0

                tDelete :: UTCTime
                tDelete = utcAt 2026 11 20 12 30 0 0
            _ <- mustRight =<< withStorage cfg (\ h ->
                createDocumentAt h ownerId docId tCreate CreateDocumentRequest
                    { title    = emptyDocumentTitle
                    , body     = DocumentBody "bye"
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = tags
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    })

            -- 稼働中文書の完全削除は DocumentNotTrashed (409 Conflict)
            ePermActive <- withStorage cfg (\ h -> permanentDeleteDocument h ownerId docId)
            ePermActive `shouldBe` Left (DocumentNotTrashed docId)

            -- ゴミ箱移動後は完全削除できる
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h ownerId docId tDelete)
            _ <- mustRight =<< withStorage cfg (\ h -> permanentDeleteDocument h ownerId docId)

            -- 文書自体も document_tags 行も消えていることを検証
            eGet <- withStorage cfg (\ h -> getDocument h ownerId docId)
            eGet `shouldBe` Left (DocumentNotFound docId)

            -- sqlite-simple の withConnection には OsPath 版がないため検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            tagCountRows <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query
                    conn
                    "SELECT COUNT(*) FROM document_tags WHERE document_id = ?"
                    (Only (toText docId))
                    :: IO [Only Int]
            tagCountRows `shouldBe` [Only 0]

    it "returns DocumentNotFound on soft-delete, restore, and permanent-delete for missing IDs" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            missingId <- mustRight (mkDocumentId "nope")
            softDeleteDocumentAt storage ownerId missingId (utcAt 2026 11 20 12 0 0 0)
                `shouldReturnEq` Left (DocumentNotFound missingId)
            restoreDocument storage ownerId missingId
                `shouldReturnEq` Left (DocumentNotFound missingId)
            permanentDeleteDocument storage ownerId missingId
                `shouldReturnEq` Left (DocumentNotFound missingId)

listQueryAndMetadataSpec :: Spec
listQueryAndMetadataSpec = describe "Document listing, filtering, search, pagination, and metadata lists" $ do
    it "returns empty results on an empty database" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            emptyList <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
            emptyList `shouldBe` DocumentListResponse
                { documents     = []
                , total         = zeroNonNegativeInt
                , searchMatches = Map.empty
                , nextCursor    = Nothing
                }
            emptyTags <- mustRight =<< listTags storage ownerId
            emptyTags `shouldBe` emptyTagListResponse
            emptyFolders <- mustRight =<< listFolders storage ownerId StatusActive
            emptyFolders `shouldBe` emptyFolderListResponse

    it "sorts by updated_at DESC then id ASC and filters by status, tag, folder/subfolders, search, combined filters, and pagination" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            d1 <- seedDoc storage ownerId "doc-a" (utcAt 2026 11 20 10 0 0 0) "Alpha Note" "Body with 100% match" (Just "work") ["haskell", "memo"]
            d2 <- seedDoc storage ownerId "doc-b" (utcAt 2026 11 20 12 0 0 0) "Beta Guide" "Subfolder _underscore_ text" (Just "work/notes") ["haskell"]
            d3 <- seedDoc storage ownerId "doc-c" (utcAt 2026 11 20 12 0 0 0) "Gamma Memo" "Path C:\\temp\\file" (Just "work/notes/deep") ["ops"]
            d4 <- seedDoc storage ownerId "doc-d" (utcAt 2026 11 20 11 0 0 0) "Similar Prefix" "Should not match work/" (Just "work-2/sub") ["memo"]
            d5 <- seedDoc storage ownerId "doc-e" (utcAt 2026 11 20 11 30 0 0) "Zero Suffix" "Boundary char 0 after /" (Just "work0/sub") ["memo"]
            d6 <- seedDoc storage ownerId "doc-f" (utcAt 2026 11 20 9 0 0 0) "Case Folder" "Case sensitive folder check" (Just "Work/notes") ["memo"]
            d7 <- seedDoc storage ownerId "doc-g" (utcAt 2026 11 20 15 0 0 0) "Trashed Alpha" "Deleted doc body" (Just "archive") ["trash-only", "haskell"]
            d8 <- seedDoc storage ownerId "doc-h" (utcAt 2026 11 20 14 0 0 0) "日本語メモ 第Ａ章" "ルート直下の本文 Éclair ＰＤＦ" Nothing ["日本語"]
            d7Trashed <- mustRight =<< softDeleteDocumentAt storage ownerId d7.id (utcAt 2026 11 20 16 0 0 0)

            -- デフォルト一覧: 稼働中のみ、updated_at DESC、同一時刻は id ASC (doc-b < doc-c)
            activeRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
            nonNegativeIntValue activeRes.total `shouldBe` 7
            map (\ s -> s.id) activeRes.documents `shouldBe`
                [d8.id, d2.id, d3.id, d5.id, d4.id, d1.id, d6.id]
            activeRes.documents `shouldBe`
                map toDocumentSummary [d8, d2, d3, d5, d4, d1, d6]

            -- status = trashed / all
            trashedRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { status = StatusTrashed }
            nonNegativeIntValue trashedRes.total `shouldBe` 1
            trashedRes.documents `shouldBe` [toDocumentSummary d7Trashed]

            allRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { status = StatusAll }
            nonNegativeIntValue allRes.total `shouldBe` 8
            map (\ s -> s.id) allRes.documents `shouldBe`
                [d7Trashed.id, d8.id, d2.id, d3.id, d5.id, d4.id, d1.id, d6.id]

            -- tag フィルタ (ゴミ箱文書 d7 は active では除外)
            tagHaskell <- mustRight (mkTag "haskell")
            tagSetHaskell <- mustRight (mkTagSet [tagHaskell])
            tagRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { tagFilter = TagFilterTags tagSetHaskell TagModeAnd
                }
            nonNegativeIntValue tagRes.total `shouldBe` 2
            map (\ s -> s.id) tagRes.documents `shouldBe` [d2.id, d1.id]

            -- folder 完全一致 (includeSubfolders = False)
            folderWork <- mustRight (mkFolderPath "work")
            exactFolderRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { folderFilter = FolderFilterPath folderWork False
                }
            nonNegativeIntValue exactFolderRes.total `shouldBe` 1
            map (\ s -> s.id) exactFolderRes.documents `shouldBe` [d1.id]

            -- folder 配下含む (includeSubfolders = True): work-2, work0, Work/notes を誤一致させない
            subFolderRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { folderFilter = FolderFilterPath folderWork True
                }
            nonNegativeIntValue subFolderRes.total `shouldBe` 3
            map (\ s -> s.id) subFolderRes.documents `shouldBe` [d2.id, d3.id, d1.id]

            -- FolderFilterAll は全件対象、FolderFilterRoot は folder IS NULL のみ対象
            allFolderRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { folderFilter = FolderFilterAll
                }
            nonNegativeIntValue allFolderRes.total `shouldBe` 7
            rootFolderRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { folderFilter = FolderFilterRoot
                }
            nonNegativeIntValue rootFolderRes.total `shouldBe` 1
            map (\ s -> s.id) rootFolderRes.documents `shouldBe` [d8.id]

            -- 検索: ASCII case-insensitive (タイトル・本文)
            qAlpha <- mustSearchQuery "aLpHa"
            searchAlpha <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qAlpha }
            map (\ s -> s.id) searchAlpha.documents `shouldBe` [d1.id]

            -- 検索: 日本語・全角英大文字・アクセント付き大文字の部分一致
            qJa <- mustSearchQuery "ルート直下"
            searchJa <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qJa }
            map (\ s -> s.id) searchJa.documents `shouldBe` [d8.id]

            qFullWidth <- mustSearchQuery "第Ａ章"
            searchFullWidth <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qFullWidth }
            map (\ s -> s.id) searchFullWidth.documents `shouldBe` [d8.id]

            qAccented <- mustSearchQuery "Éclair"
            searchAccented <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qAccented }
            map (\ s -> s.id) searchAccented.documents `shouldBe` [d8.id]

            -- 検索: LIKE メタ文字 (%, _, \) がワイルドカード誤爆しない
            qPercent <- mustSearchQuery "100%"
            searchPercent <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qPercent }
            map (\ s -> s.id) searchPercent.documents `shouldBe` [d1.id]

            qUnderscore <- mustSearchQuery "_underscore_"
            searchUnderscore <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qUnderscore }
            map (\ s -> s.id) searchUnderscore.documents `shouldBe` [d2.id]

            qBackslash <- mustSearchQuery "c:\\temp\\"
            searchBackslash <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qBackslash }
            map (\ s -> s.id) searchBackslash.documents `shouldBe` [d3.id]

            -- 複合フィルタ (status + tag + folder + includeSubfolders + search の同時 AND 条件)
            qGuide <- mustSearchQuery "guide"
            combinedRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { status       = StatusActive
                , tagFilter    = TagFilterTags tagSetHaskell TagModeAnd
                , folderFilter = FolderFilterPath folderWork True
                , search       = Just qGuide
                }
            nonNegativeIntValue combinedRes.total `shouldBe` 1
            map (\ s -> s.id) combinedRes.documents `shouldBe` [d2.id]

            -- ページネーション (limit / offset と total の分離、offset >= total の境界)
            lim2 <- mustRight (mkListLimit 2)
            off2 <- mustRight (mkListOffset 2)
            pageRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { limit  = lim2
                , offset = off2
                }
            nonNegativeIntValue pageRes.total `shouldBe` 7
            map (\ s -> s.id) pageRes.documents `shouldBe` [d3.id, d5.id]

            offPastEnd <- mustRight (mkListOffset 100)
            pastEndRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { limit  = lim2
                , offset = offPastEnd
                }
            nonNegativeIntValue pastEndRes.total `shouldBe` 7
            pastEndRes.documents `shouldBe` []

            -- ソート順切替 (updated_asc / created_desc / created_asc / title_asc / title_desc)
            updAscRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = SortUpdatedAsc }
            map (\ s -> s.updatedAt) updAscRes.documents `shouldBe` reverse (map (\ s -> s.updatedAt) activeRes.documents)
            titleAscRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = SortTitleAsc }
            titleDescRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = SortTitleDesc }
            map (\ s -> Txt.toCaseFold (toText s.title)) titleAscRes.documents
                `shouldBe` reverse (map (\ s -> Txt.toCaseFold (toText s.title)) titleDescRes.documents)
            createdDescRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = SortCreatedDesc }
            createdAscRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = SortCreatedAsc }
            length createdDescRes.documents `shouldBe` 7
            length createdAscRes.documents `shouldBe` 7

            -- 整理メタデータ一覧 (稼働中文書のみ・重複なし昇順・ルート除外)
            tagList <- mustRight =<< listTags storage ownerId
            map toText tagList.tags `shouldBe` ["haskell", "memo", "ops", "日本語"]

            folderList <- mustRight =<< listFolders storage ownerId StatusActive
            map toText folderList.folders `shouldBe`
                ["Work/notes", "work", "work-2/sub", "work/notes", "work/notes/deep", "work0/sub"]
            nonNegativeIntValue folderList.rootCount `shouldBe` 1
            nonNegativeIntValue folderList.totalCount `shouldBe` 7

            -- ゴミ箱から復元するとゴミ箱専用だったタグ・フォルダが再び現れる
            _ <- mustRight =<< restoreDocument storage ownerId d7.id
            tagListAfterRestore <- mustRight =<< listTags storage ownerId
            map toText tagListAfterRestore.tags `shouldBe` ["haskell", "memo", "ops", "trash-only", "日本語"]
            folderListAfterRestore <- mustRight =<< listFolders storage ownerId StatusActive
            map toText folderListAfterRestore.folders `shouldBe`
                ["Work/notes", "archive", "work", "work-2/sub", "work/notes", "work/notes/deep", "work0/sub"]
            nonNegativeIntValue folderListAfterRestore.rootCount `shouldBe` 1
            nonNegativeIntValue folderListAfterRestore.totalCount `shouldBe` 8

    it "sorts deterministically across all 6 DocumentSortOrder values with distinct created_at/updated_at and pagination" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-sort" "sorter"
            -- c1: created 10:00, updated 15:00, title "Charlie"
            c1 <- seedDoc storage ownerId "doc-s1" (utcAt 2026 11 20 10 0 0 0) "Charlie" "body" Nothing []
            -- c2: created 11:00, updated 12:00 (after update), title "alpha"
            c2 <- seedDoc storage ownerId "doc-s2" (utcAt 2026 11 20 11 0 0 0) "alpha" "body" Nothing []
            -- c3: created 12:00, updated 12:00 (tie with c2 -> id ASC: doc-s2 < doc-s3), title "Bravo"
            c3 <- seedDoc storage ownerId "doc-s3" (utcAt 2026 11 20 12 0 0 0) "Bravo" "body" Nothing []
            _  <- mustRight =<< updateDocumentAt storage ownerId c1.id (utcAt 2026 11 20 15 0 0 0) UpdateDocumentRequest
                { title         = c1.title
                , body          = DocumentBody "updated body c1"
                , format        = c1.format
                , folder        = c1.folder
                , tags          = c1.tags
                , isPinned      = Nothing
                , baseRevision  = Just c1.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            _  <- mustRight =<< updateDocumentAt storage ownerId c2.id (utcAt 2026 11 20 12 0 0 0) UpdateDocumentRequest
                { title         = c2.title
                , body          = DocumentBody "updated body c2"
                , format        = c2.format
                , folder        = c2.folder
                , tags          = c2.tags
                , isPinned      = Nothing
                , baseRevision  = Just c2.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }

            let listIds :: DocumentSortOrder -> IO [DocumentId]
                listIds s = do
                    res <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = s }
                    pure (map (.id) res.documents)

            listIds SortUpdatedDesc >>= (`shouldBe` [c1.id, c2.id, c3.id])
            listIds SortUpdatedAsc  >>= (`shouldBe` [c2.id, c3.id, c1.id])
            listIds SortCreatedDesc >>= (`shouldBe` [c3.id, c2.id, c1.id])
            listIds SortCreatedAsc  >>= (`shouldBe` [c1.id, c2.id, c3.id])
            listIds SortTitleAsc    >>= (`shouldBe` [c2.id, c3.id, c1.id])
            listIds SortTitleDesc   >>= (`shouldBe` [c1.id, c3.id, c2.id])

            lim2 <- mustRight (mkListLimit 2)
            off1 <- mustRight (mkListOffset 1)
            pagedTitle <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { sort   = SortTitleAsc
                , limit  = lim2
                , offset = off1
                }
            nonNegativeIntValue pagedTitle.total `shouldBe` 3
            map (.id) pagedTitle.documents `shouldBe` [c3.id, c1.id]

m51PinAndFoldersSpec :: Spec
m51PinAndFoldersSpec = describe "M51 pinning, pinned-first sorting, root filter, and folder counts" $ do
    it "toggles is_pinned without altering revision or updated_at, enforces trash/owner guards, and preserves pin during concurrent updates" $
        withInMemory $ \ storage -> do
            aliceId <- seedUser storage "user-pin-alice" "pin_alice"
            bobId <- seedUser storage "user-pin-bob" "pin_bob"
            let tCreate :: UTCTime
                tCreate = utcAt 2026 11 25 9 0 0 0

                tEdit :: UTCTime
                tEdit = utcAt 2026 11 25 10 0 0 0

                tEdit2 :: UTCTime
                tEdit2 = utcAt 2026 11 25 10 30 0 0

                tTrash :: UTCTime
                tTrash = utcAt 2026 11 25 11 0 0 0

            -- Direct creation with isPinned = True
            pinnedOnCreateId <- mustRight (mkDocumentId "doc-pinned-create")
            pinnedCreated <- mustRight =<< createDocumentAt storage aliceId pinnedOnCreateId tCreate CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = emptyDocumentBody
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = True
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            pinnedCreated.isPinned `shouldBe` True

            -- Normal doc starts unpinned, pin toggle preserves revision & updatedAt
            doc <- seedDoc storage aliceId "doc-pin-1" tCreate "Pinned Target" "body v1" (Just "work") ["tag1"]
            doc.isPinned `shouldBe` False

            sumPinned <- mustRight =<< setDocumentPinned storage aliceId doc.id True
            sumPinned.isPinned `shouldBe` True
            sumPinned.revision `shouldBe` doc.revision
            sumPinned.updatedAt `shouldBe` tCreate

            -- Idempotent re-pin keeps revision and updatedAt untouched
            sumPinnedAgain <- mustRight =<< setDocumentPinned storage aliceId doc.id True
            sumPinnedAgain `shouldBe` sumPinned

            -- Bob cannot pin Alice's doc; missing doc also returns DocumentNotFound
            setDocumentPinned storage bobId doc.id False `shouldReturnEq` Left (DocumentNotFound doc.id)
            missingId <- mustRight (mkDocumentId "doc-pin-missing")
            setDocumentPinned storage aliceId missingId True `shouldReturnEq` Left (DocumentNotFound missingId)

            -- Concurrent update with isPinned = Nothing preserves server is_pinned = True
            updatedPreserve <- mustRight =<< updateDocumentAt storage aliceId doc.id tEdit UpdateDocumentRequest
                { title         = doc.title
                , body          = DocumentBody "body v2"
                , format        = doc.format
                , folder        = doc.folder
                , tags          = doc.tags
                , isPinned      = Nothing
                , baseRevision  = Just doc.revision
                , baseUpdatedAt = Just tCreate
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            updatedPreserve.isPinned `shouldBe` True
            revisionNumberValue updatedPreserve.revision `shouldBe` 2

            -- Explicit isPinned = Just False without title/format/body change clears pin without incrementing revision
            updatedUnpin <- mustRight =<< updateDocumentAt storage aliceId doc.id tEdit2 UpdateDocumentRequest
                { title         = updatedPreserve.title
                , body          = updatedPreserve.body
                , format        = updatedPreserve.format
                , folder        = updatedPreserve.folder
                , tags          = updatedPreserve.tags
                , isPinned      = Just False
                , baseRevision  = Just updatedPreserve.revision
                , baseUpdatedAt = Just tEdit
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            updatedUnpin.isPinned `shouldBe` False
            updatedUnpin.revision `shouldBe` updatedPreserve.revision

            -- Re-pin then soft-delete: soft-delete clears is_pinned = False while preserving updatedAt, and stays False on restore
            _ <- mustRight =<< setDocumentPinned storage aliceId doc.id True
            trashed <- mustRight =<< softDeleteDocumentAt storage aliceId doc.id tTrash
            trashed.isPinned `shouldBe` False
            trashed.updatedAt `shouldBe` updatedUnpin.updatedAt

            -- Pinning a trashed document fails with DocumentInTrash (409)
            setDocumentPinned storage aliceId doc.id True `shouldReturnEq` Left (DocumentInTrash doc.id)

            restored <- mustRight =<< restoreDocument storage aliceId doc.id
            restored.isPinned `shouldBe` False

    it "orders pinned documents strictly before unpinned documents across all 6 DocumentSortOrder values" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-pin-sort" "pin_sorter"
            -- Pinned pair: pOld (created 09:00, updated 09:00, title "Zulu"), pNew (created 10:00, updated 10:00, title "Delta")
            pOld <- seedDoc storage ownerId "doc-p1" (utcAt 2026 11 25 9 0 0 0) "Zulu" "b" Nothing []
            pNew <- seedDoc storage ownerId "doc-p2" (utcAt 2026 11 25 10 0 0 0) "Delta" "b" Nothing []
            -- Unpinned pair: uOld (created 11:00, updated 11:00, title "Alpha"), uNew (created 12:00, updated 12:00, title "Yankee")
            uOld <- seedDoc storage ownerId "doc-u1" (utcAt 2026 11 25 11 0 0 0) "Alpha" "b" Nothing []
            uNew <- seedDoc storage ownerId "doc-u2" (utcAt 2026 11 25 12 0 0 0) "Yankee" "b" Nothing []
            _ <- mustRight =<< setDocumentPinned storage ownerId pOld.id True
            _ <- mustRight =<< setDocumentPinned storage ownerId pNew.id True

            let listIds :: DocumentSortOrder -> IO [DocumentId]
                listIds s = do
                    res <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { sort = s }
                    pure (map (.id) res.documents)

            listIds SortUpdatedDesc >>= (`shouldBe` [pNew.id, pOld.id, uNew.id, uOld.id])
            listIds SortUpdatedAsc  >>= (`shouldBe` [pOld.id, pNew.id, uOld.id, uNew.id])
            listIds SortCreatedDesc >>= (`shouldBe` [pNew.id, pOld.id, uNew.id, uOld.id])
            listIds SortCreatedAsc  >>= (`shouldBe` [pOld.id, pNew.id, uOld.id, uNew.id])
            listIds SortTitleAsc    >>= (`shouldBe` [pNew.id, pOld.id, uOld.id, uNew.id])
            listIds SortTitleDesc   >>= (`shouldBe` [pOld.id, pNew.id, uNew.id, uOld.id])

            -- M63 Phase 2: listTagsWithStatus (active/trashed/all) and SortDeletedDesc / SortDeletedAsc
            t1 <- seedDoc storage ownerId "doc-del-1" (utcAt 2026 11 25 13 0 0 0) "DelOld" "b" Nothing ["shared", "trash-only"]
            t2 <- seedDoc storage ownerId "doc-del-2" (utcAt 2026 11 25 14 0 0 0) "DelNew" "b" Nothing ["trash-late"]
            _ <- seedDoc storage ownerId "doc-act-tag" (utcAt 2026 11 25 15 0 0 0) "ActTag" "b" Nothing ["shared", "active-only"]
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId t1.id (utcAt 2026 11 25 16 0 0 0)
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId t2.id (utcAt 2026 11 25 17 0 0 0)

            activeTagsRes <- mustRight =<< listTagsWithStatus storage ownerId StatusActive
            map toText activeTagsRes.tags `shouldBe` ["active-only", "shared"]
            trashedTagsRes <- mustRight =<< listTagsWithStatus storage ownerId StatusTrashed
            map toText trashedTagsRes.tags `shouldBe` ["shared", "trash-late", "trash-only"]
            allTagsRes <- mustRight =<< listTagsWithStatus storage ownerId StatusAll
            map toText allTagsRes.tags `shouldBe` ["active-only", "shared", "trash-late", "trash-only"]

            delDescRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { status = StatusTrashed, sort = SortDeletedDesc }
            map (.id) delDescRes.documents `shouldBe` [t2.id, t1.id]
            delAscRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { status = StatusTrashed, sort = SortDeletedAsc }
            map (.id) delAscRes.documents `shouldBe` [t1.id, t2.id]

    it "computes accurate folder_counts, root_count, and total_count across active, trashed, and all statuses per owner" $
        withInMemory $ \ storage -> do
            aliceId <- seedUser storage "user-fc-alice" "fc_alice"
            bobId <- seedUser storage "user-fc-bob" "fc_bob"
            _ <- seedDoc storage aliceId "a-root-1" (utcAt 2026 11 25 1 0 0 0) "R1" "b" Nothing []
            _ <- seedDoc storage aliceId "a-root-2" (utcAt 2026 11 25 2 0 0 0) "R2" "b" Nothing []
            _ <- seedDoc storage aliceId "a-novel-1" (utcAt 2026 11 25 3 0 0 0) "N1" "b" (Just "novel") []
            _ <- seedDoc storage aliceId "a-novel-ch1" (utcAt 2026 11 25 4 0 0 0) "N2" "b" (Just "novel/ch1") []
            _ <- seedDoc storage aliceId "a-novel-ch1-b" (utcAt 2026 11 25 5 0 0 0) "N3" "b" (Just "novel/ch1") []
            tRoot <- seedDoc storage aliceId "a-trash-root" (utcAt 2026 11 25 6 0 0 0) "TR" "b" Nothing []
            tFold <- seedDoc storage aliceId "a-trash-fold" (utcAt 2026 11 25 7 0 0 0) "TF" "b" (Just "archive/old") []
            _ <- mustRight =<< softDeleteDocumentAt storage aliceId tRoot.id (utcAt 2026 11 25 8 0 0 0)
            _ <- mustRight =<< softDeleteDocumentAt storage aliceId tFold.id (utcAt 2026 11 25 8 0 0 0)
            -- Bob's doc must not leak into Alice's counts
            _ <- seedDoc storage bobId "b-novel" (utcAt 2026 11 25 9 0 0 0) "B1" "b" (Just "novel") []

            fpNovel <- mustRight (mkFolderPath "novel")
            fpNovelCh1 <- mustRight (mkFolderPath "novel/ch1")
            fpArchiveOld <- mustRight (mkFolderPath "archive/old")

            activeFolders <- mustRight =<< listFolders storage aliceId StatusActive
            activeFolders `shouldBe` FolderListResponse
                { folderCounts =
                    [ FolderCountEntry { folder = fpNovel, count = clampNonNegativeInt 1 }
                    , FolderCountEntry { folder = fpNovelCh1, count = clampNonNegativeInt 2 }
                    ]
                , rootCount    = clampNonNegativeInt 2
                , totalCount   = clampNonNegativeInt 5
                }

            trashedFolders <- mustRight =<< listFolders storage aliceId StatusTrashed
            trashedFolders `shouldBe` FolderListResponse
                { folderCounts = [FolderCountEntry { folder = fpArchiveOld, count = clampNonNegativeInt 1 }]
                , rootCount    = clampNonNegativeInt 1
                , totalCount   = clampNonNegativeInt 2
                }

            allFolders <- mustRight =<< listFolders storage aliceId StatusAll
            allFolders `shouldBe` FolderListResponse
                { folderCounts =
                    [ FolderCountEntry { folder = fpArchiveOld, count = clampNonNegativeInt 1 }
                    , FolderCountEntry { folder = fpNovel, count = clampNonNegativeInt 1 }
                    , FolderCountEntry { folder = fpNovelCh1, count = clampNonNegativeInt 2 }
                    ]
                , rootCount    = clampNonNegativeInt 3
                , totalCount   = clampNonNegativeInt 7
                }

            -- Root filter matches exactly Alice's 2 active root docs and 1 trashed root doc
            rootActive <- mustRight =<< listDocuments storage aliceId defaultDocumentListQuery { folderFilter = FolderFilterRoot }
            nonNegativeIntValue rootActive.total `shouldBe` 2
            rootTrashed <- mustRight =<< listDocuments storage aliceId defaultDocumentListQuery
                { status       = StatusTrashed
                , folderFilter = FolderFilterRoot
                }
            nonNegativeIntValue rootTrashed.total `shouldBe` 1
            map (.id) rootTrashed.documents `shouldBe` [tRoot.id]

ownerIsolationSpec :: Spec
ownerIsolationSpec = describe "Multi-user document and metadata owner isolation" $ do
    it "isolates documents, tags, folders, and mutations strictly per owner and cascades on user deletion" $
        withTempDbPath "owner-isolation.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (aliceId, bobId) <- mustRight =<< withStorage cfg (\ h -> do
                a <- seedUser h "user-alice" "alice"
                b <- seedUser h "user-bob" "bob"
                pure (Right (a, b)))

            aliceActive <- mustRight =<< withStorage cfg (\ h ->
                Right <$> seedDoc h aliceId "alice-active" (utcAt 2026 11 20 10 0 0 0) "Alice Active" "secret a" (Just "alice/private") ["alice-tag"])
            aliceTrashed <- mustRight =<< withStorage cfg (\ h -> do
                d <- seedDoc h aliceId "alice-trashed" (utcAt 2026 11 20 11 0 0 0) "Alice Trashed" "secret t" (Just "alice/trash") ["alice-trash-tag"]
                softDeleteDocumentAt h aliceId d.id (utcAt 2026 11 20 12 0 0 0))
            bobDoc <- mustRight =<< withStorage cfg (\ h ->
                Right <$> seedDoc h bobId "bob-doc" (utcAt 2026 11 20 13 0 0 0) "Bob Note" "bob body" (Just "bob/notes") ["bob-tag"])

            -- 一覧・タグ・フォルダは所有者ごとに完全分離される
            aliceList <- mustRight =<< withStorage cfg (\ h -> listDocuments h aliceId defaultDocumentListQuery { status = StatusAll })
            nonNegativeIntValue aliceList.total `shouldBe` 2
            map (\ s -> s.id) aliceList.documents `shouldBe` [aliceTrashed.id, aliceActive.id]

            bobList <- mustRight =<< withStorage cfg (\ h -> listDocuments h bobId defaultDocumentListQuery { status = StatusAll })
            nonNegativeIntValue bobList.total `shouldBe` 1
            map (\ s -> s.id) bobList.documents `shouldBe` [bobDoc.id]

            aliceTags <- mustRight =<< withStorage cfg (`listTags` aliceId)
            map toText aliceTags.tags `shouldBe` ["alice-tag"]
            bobTags <- mustRight =<< withStorage cfg (`listTags` bobId)
            map toText bobTags.tags `shouldBe` ["bob-tag"]

            aliceFolders <- mustRight =<< withStorage cfg (\ h -> listFolders h aliceId StatusActive)
            map toText aliceFolders.folders `shouldBe` ["alice/private"]
            bobFolders <- mustRight =<< withStorage cfg (\ h -> listFolders h bobId StatusActive)
            map toText bobFolders.folders `shouldBe` ["bob/notes"]

            -- Bob から Alice の文書 (稼働中/ゴミ箱双方) への全操作は存在・状態を漏らさず DocumentNotFound を返す
            let dummyUpdate :: UpdateDocumentRequest
                dummyUpdate = UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody "hijack"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            withStorage cfg (\ h -> getDocument h bobId aliceActive.id) `shouldReturnEq` Left (DocumentNotFound aliceActive.id)
            withStorage cfg (\ h -> getDocument h bobId aliceTrashed.id) `shouldReturnEq` Left (DocumentNotFound aliceTrashed.id)
            withStorage cfg (\ h -> updateDocumentAt h bobId aliceActive.id (utcAt 2026 11 20 14 0 0 0) dummyUpdate)
                `shouldReturnEq` Left (DocumentNotFound aliceActive.id)
            withStorage cfg (\ h -> updateDocumentAt h bobId aliceTrashed.id (utcAt 2026 11 20 14 0 0 0) dummyUpdate)
                `shouldReturnEq` Left (DocumentNotFound aliceTrashed.id)
            withStorage cfg (\ h -> softDeleteDocumentAt h bobId aliceActive.id (utcAt 2026 11 20 14 0 0 0))
                `shouldReturnEq` Left (DocumentNotFound aliceActive.id)
            withStorage cfg (\ h -> restoreDocument h bobId aliceTrashed.id)
                `shouldReturnEq` Left (DocumentNotFound aliceTrashed.id)
            withStorage cfg (\ h -> permanentDeleteDocument h bobId aliceActive.id)
                `shouldReturnEq` Left (DocumentNotFound aliceActive.id)
            withStorage cfg (\ h -> permanentDeleteDocument h bobId aliceTrashed.id)
                `shouldReturnEq` Left (DocumentNotFound aliceTrashed.id)

            -- Alice の文書が一切改変されていないこと
            aliceStillIntact <- mustRight =<< withStorage cfg (\ h -> getDocument h aliceId aliceActive.id)
            aliceStillIntact `shouldBe` aliceActive

            -- Alice ユーザー削除時は ON DELETE CASCADE で Alice の文書・タグ・リビジョンのみが削除され Bob の文書は残る
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute conn "DELETE FROM users WHERE id = ?" (Only (toText aliceId))
                docCount <- SQLite.query_ conn "SELECT COUNT(*) FROM documents" :: IO [Only Int]
                tagCount <- SQLite.query_ conn "SELECT COUNT(*) FROM document_tags" :: IO [Only Int]
                revCount <- SQLite.query_ conn "SELECT COUNT(*) FROM document_revisions" :: IO [Only Int]
                docCount `shouldBe` [Only 1]
                tagCount `shouldBe` [Only 1]
                revCount `shouldBe` [Only 1]
            bobStillIntact <- mustRight =<< withStorage cfg (\ h -> getDocument h bobId bobDoc.id)
            bobStillIntact `shouldBe` bobDoc

m66BatchAndFolderTagSpec :: Spec
m66BatchAndFolderTagSpec = describe "M66 Phase 1: Batch document operations, folder rename/delete, and tag counts/rename/delete" $ do
    it "executes all 7 batch actions atomically with owner isolation, status guards, maxTagsPerDocument rollback, and zero storage counter drift" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "user-alice" "alice"
            bob   <- seedUser storage "user-bob"   "bob"
            d1 <- seedDoc storage alice "doc-b-1" (utcAt 2026 12 1 10 0 0 0) "Doc 1" "body one" (Just "a/old") ["keep", "oldtag"]
            d2 <- seedDoc storage alice "doc-b-2" (utcAt 2026 12 1 10 1 0 0) "Doc 2" "body two" Nothing ["oldtag"]
            dTrashed <- seedDoc storage alice "doc-b-trash" (utcAt 2026 12 1 10 2 0 0) "Doc Trashed" "trashed body" (Just "a/old") ["oldtag"]
            _ <- mustRight =<< softDeleteDocumentAt storage alice dTrashed.id (utcAt 2026 12 1 10 3 0 0)
            bobDoc <- seedDoc storage bob "doc-b-bob" (utcAt 2026 12 1 10 4 0 0) "Bob Doc" "secret" (Just "bob") ["bobtag"]
            missingId <- mustRight (mkDocumentId "doc-b-missing")

            -- 1. BatchSetFolder moves active owned docs, skips trashed/foreign/missing, updates FTS5
            destFolder <- mustRight (mkFolderPath "projects/m66")
            rMove <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 5 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id, d1.id, dTrashed.id, bobDoc.id, missingId]
                , action      = BatchSetFolder (Just destFolder)
                }
            rMove.affectedCount `shouldBe` 2
            rMove.affectedIds `shouldBe` [d1.id, d2.id]
            rMove.skippedIds `shouldBe` [dTrashed.id, bobDoc.id, missingId]
            (mustRight =<< getDocument storage alice d1.id) >>= \ doc -> doc.folder `shouldBe` Just destFolder
            (mustRight =<< getDocument storage alice d2.id) >>= \ doc -> doc.folder `shouldBe` Just destFolder
            (mustRight =<< getDocument storage bob bobDoc.id) >>= \ doc -> fmap toText doc.folder `shouldBe` Just "bob"
            qFts <- mustSearchQuery "projects/m66"
            ftsRes <- mustRight =<< listDocuments storage alice (defaultDocumentListQuery { search = Just qFts })
            map (.id) ftsRes.documents `shouldBe` [d2.id, d1.id]

            -- 2. BatchAddTags / BatchRemoveTags + atomic rollback on maxTagsPerDocument overflow
            addSet <- mustRight (mkTagSetFromTexts ["batch-new", "keep"])
            rAdd <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 6 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id]
                , action      = BatchAddTags addSet
                }
            rAdd.affectedCount `shouldBe` 2
            (mustRight =<< getDocument storage alice d2.id) >>= \ doc ->
                map toText (tagSetToList doc.tags) `shouldBe` ["batch-new", "keep", "oldtag"]

            -- Fill d1 to 49 tags then try adding 2 new tags across [d2, d1] -> entire tx must roll back (d2 unchanged!)
            fillTags <- mustRight (mkTagSetFromTexts ["fill-" <> Txt.pack (show i) | i <- [1 .. 46 :: Int]])
            _ <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 7 0 0) DocumentBatchRequest
                { documentIds = [d1.id]
                , action      = BatchAddTags fillTags
                }
            overflowTags <- mustRight (mkTagSetFromTexts ["overflow-1", "overflow-2"])
            eOverflow <- batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 8 0 0) DocumentBatchRequest
                { documentIds = [d2.id, d1.id]
                , action      = BatchAddTags overflowTags
                }
            eOverflow `shouldBe` Left (StorageValidationError (DocumentValError (TooManyTags (maxTagsPerDocument + 1) maxTagsPerDocument)))
            (mustRight =<< getDocument storage alice d2.id) >>= \ doc ->
                map toText (tagSetToList doc.tags) `shouldBe` ["batch-new", "keep", "oldtag"]

            remSet <- mustRight (mkTagSetFromTexts ["oldtag"])
            rRem <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 9 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id]
                , action      = BatchRemoveTags remSet
                }
            rRem.affectedCount `shouldBe` 2
            (mustRight =<< getDocument storage alice d2.id) >>= \ doc ->
                map toText (tagSetToList doc.tags) `shouldBe` ["batch-new", "keep"]

            -- 3. BatchSetPinned (preserves revision & updated_at)
            rPin <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 10 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id, dTrashed.id]
                , action      = BatchSetPinned True
                }
            rPin.affectedIds `shouldBe` [d1.id, d2.id]
            rPin.skippedIds `shouldBe` [dTrashed.id]
            (mustRight =<< getDocument storage alice d1.id) >>= \ doc -> do
                doc.isPinned `shouldBe` True
                doc.updatedAt `shouldBe` d1.updatedAt

            -- 4. BatchSoftDelete -> BatchRestore -> BatchPermanentDelete (skips active docs!) + 0 storage drift
            rSoft <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 11 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id, dTrashed.id]
                , action      = BatchSoftDelete
                }
            rSoft.affectedIds `shouldBe` [d1.id, d2.id]
            rSoft.skippedIds `shouldBe` [dTrashed.id]
            (mustRight =<< getDocument storage alice d1.id) >>= \ doc -> do
                isJust doc.deletedAt `shouldBe` True
                doc.isPinned `shouldBe` False

            rRest <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 12 0 0) DocumentBatchRequest
                { documentIds = [d1.id, d2.id]
                , action      = BatchRestore
                }
            rRest.affectedIds `shouldBe` [d1.id, d2.id]

            rPerm <- mustRight =<< batchMutateDocumentsAt storage alice (utcAt 2026 12 1 10 13 0 0) DocumentBatchRequest
                { documentIds = [d1.id, dTrashed.id, bobDoc.id]
                , action      = BatchPermanentDelete
                }
            -- Active d1 and foreign bobDoc skipped; trashed dTrashed permanently deleted
            rPerm.affectedIds `shouldBe` [dTrashed.id]
            rPerm.skippedIds `shouldBe` [d1.id, bobDoc.id]
            getDocument storage alice dTrashed.id `shouldReturnEq` Left (DocumentNotFound dTrashed.id)

            recalc <- mustRight =<< recalculateStorageUsage storage
            recalc.driftedUserCount `shouldBe` 0
            recalc.driftedDocumentCount `shouldBe` 0

    it "renames folders atomically (including moving up into parent without double-rename), validates depth/length limits, and deletes folders in both modes" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "user-alice" "alice"
            bob   <- seedUser storage "user-bob"   "bob"
            dParent <- seedDoc storage alice "doc-f-1" (utcAt 2026 12 1 11 0 0 0) "Parent" "p" (Just "a/sub") []
            dNested <- seedDoc storage alice "doc-f-2" (utcAt 2026 12 1 11 1 0 0) "Nested" "n" (Just "a/sub/sub") []
            dSibling <- seedDoc storage alice "doc-f-3" (utcAt 2026 12 1 11 2 0 0) "Sibling" "s" (Just "a/sub-2") []
            dBob <- seedDoc storage bob "doc-f-bob" (utcAt 2026 12 1 11 3 0 0) "Bob" "b" (Just "a/sub") []

            -- Rename a/sub -> a (moving UP into parent): a/sub -> a, a/sub/sub -> a/sub (NO double rename!), a/sub-2 untouched!
            fpFrom <- mustRight (mkFolderPath "a/sub")
            fpTo   <- mustRight (mkFolderPath "a")
            rRen <- mustRight =<< renameFolder storage alice RenameFolderRequest { fromFolder = fpFrom, toFolder = fpTo }
            nonNegativeIntValue rRen.affectedCount `shouldBe` 2
            (mustRight =<< getDocument storage alice dParent.id) >>= \ d -> fmap toText d.folder `shouldBe` Just "a"
            (mustRight =<< getDocument storage alice dNested.id) >>= \ d -> fmap toText d.folder `shouldBe` Just "a/sub"
            (mustRight =<< getDocument storage alice dSibling.id) >>= \ d -> fmap toText d.folder `shouldBe` Just "a/sub-2"
            (mustRight =<< getDocument storage bob dBob.id) >>= \ d -> fmap toText d.folder `shouldBe` Just "a/sub"

            -- Reject renaming into descendant & depth overflow (>10 segments) atomically
            fpDesc <- mustRight (mkFolderPath "a/child")
            renameFolder storage alice RenameFolderRequest { fromFolder = fpTo, toFolder = fpDesc }
                `shouldReturnEq` Left (StorageValidationError (QueryValError (FolderRenameIntoDescendant "a" "a/child")))
            fpDeepTarget <- mustRight (mkFolderPath "x1/x2/x3/x4/x5/x6/x7/x8/x9/x10")
            eDepth <- renameFolder storage alice RenameFolderRequest { fromFolder = fpTo, toFolder = fpDeepTarget }
            eDepth `shouldSatisfy` isLeft
            (mustRight =<< getDocument storage alice dParent.id) >>= \ d -> fmap toText d.folder `shouldBe` Just "a"

            -- Delete folder: move_to_root clears folder to Nothing on exact + descendants
            dTrashTarget <- seedDoc storage alice "doc-f-4" (utcAt 2026 12 1 11 4 0 0) "TrashMe" "t" (Just "delme/child") []
            fpA <- mustRight (mkFolderPath "a")
            rRoot <- mustRight =<< deleteFolderAt storage alice (utcAt 2026 12 1 11 5 0 0) DeleteFolderRequest
                { folder = fpA
                , mode   = FolderDeleteMoveToRoot
                }
            nonNegativeIntValue rRoot.affectedCount `shouldBe` 3
            (mustRight =<< getDocument storage alice dParent.id) >>= \ d -> d.folder `shouldBe` Nothing
            (mustRight =<< getDocument storage alice dNested.id) >>= \ d -> d.folder `shouldBe` Nothing
            (mustRight =<< getDocument storage alice dSibling.id) >>= \ d -> d.folder `shouldBe` Nothing

            -- Delete folder: trash_documents moves active docs under folder to trash & updates O(1) storage counters
            fpDel <- mustRight (mkFolderPath "delme")
            rTrash <- mustRight =<< deleteFolderAt storage alice (utcAt 2026 12 1 11 6 0 0) DeleteFolderRequest
                { folder = fpDel
                , mode   = FolderDeleteTrashDocuments
                }
            nonNegativeIntValue rTrash.affectedCount `shouldBe` 1
            (mustRight =<< getDocument storage alice dTrashTarget.id) >>= \ d -> isJust d.deletedAt `shouldBe` True
            recalc <- mustRight =<< recalculateStorageUsage storage
            recalc.driftedUserCount `shouldBe` 0
            recalc.driftedDocumentCount `shouldBe` 0

    it "returns tag_counts, merges tags cleanly on renameTag, and deletes tags with owner isolation" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "user-alice" "alice"
            bob   <- seedUser storage "user-bob"   "bob"
            d1 <- seedDoc storage alice "doc-t-1" (utcAt 2026 12 1 12 0 0 0) "T1" "b1" Nothing ["alpha", "beta"]
            d2 <- seedDoc storage alice "doc-t-2" (utcAt 2026 12 1 12 1 0 0) "T2" "b2" Nothing ["alpha"]
            dBob <- seedDoc storage bob "doc-t-bob" (utcAt 2026 12 1 12 2 0 0) "TB" "bb" Nothing ["alpha"]

            tagList1 <- mustRight =<< listTags storage alice
            map (\ e -> (toText e.tag, nonNegativeIntValue e.count)) tagList1.tagCounts `shouldBe` [("alpha", 2), ("beta", 1)]

            -- Rename alpha -> beta merges cleanly on d1 (which already has beta) without duplicate errors!
            tAlpha <- mustRight (mkTag "alpha")
            tBeta  <- mustRight (mkTag "beta")
            rRen <- mustRight =<< renameTag storage alice RenameTagRequest { fromTag = tAlpha, toTag = tBeta }
            nonNegativeIntValue rRen.affectedCount `shouldBe` 2
            (mustRight =<< getDocument storage alice d1.id) >>= \ d -> map toText (tagSetToList d.tags) `shouldBe` ["beta"]
            (mustRight =<< getDocument storage alice d2.id) >>= \ d -> map toText (tagSetToList d.tags) `shouldBe` ["beta"]
            (mustRight =<< getDocument storage bob dBob.id) >>= \ d -> map toText (tagSetToList d.tags) `shouldBe` ["alpha"]

            tagList2 <- mustRight =<< listTags storage alice
            map (\ e -> (toText e.tag, nonNegativeIntValue e.count)) tagList2.tagCounts `shouldBe` [("beta", 2)]

            -- Delete beta removes it from alice's docs only
            rDel <- mustRight =<< deleteTag storage alice tBeta
            nonNegativeIntValue rDel.affectedCount `shouldBe` 2
            (mustRight =<< listTags storage alice) `shouldReturnEq` emptyTagListResponse
            (mustRight =<< getDocument storage bob dBob.id) >>= \ d -> map toText (tagSetToList d.tags) `shouldBe` ["alpha"]

corruptedDataSpec :: Spec
corruptedDataSpec = describe "Corrupted stored data detection" $ do
    it "returns CorruptedData instead of crashing when DB contains invalid timestamps, tags, or folder paths" $
        withTempDbPath "corrupted.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-corrupt" "corrupt_owner")
            docId <- mustRight (mkDocumentId "corrupt-doc")
            _ <- mustRight =<< withStorage cfg (\ h ->
                createDocumentAt h ownerId docId (utcAt 2026 11 20 12 0 0 0) defaultCreateDocumentRequest)
            -- sqlite-simple の withConnection には OsPath 版がないため破損データ注入時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA ignore_check_constraints = ON"
                SQLite.execute
                    conn
                    "UPDATE documents SET created_at = ?, folder = '../escape' WHERE id = ?"
                    (maxValidUnixMicros + 1, toText docId)
                SQLite.execute
                    conn
                    "INSERT INTO document_tags (document_id, owner_id, tag) VALUES (?, ?, '')"
                    (toText docId, toText ownerId)
            eDoc <- withStorage cfg (\ h -> getDocument h ownerId docId)
            eDoc `shouldSatisfy` isCorruptedData
            eTags <- withStorage cfg (`listTags` ownerId)
            eTags `shouldSatisfy` isCorruptedData
            eFolders <- withStorage cfg (\ h -> listFolders h ownerId StatusActive)
            eFolders `shouldSatisfy` isCorruptedData

            -- Out-of-range is_pinned (e.g. 2) is detected as CorruptedData across get/list/pin paths
            badPinId <- mustRight (mkDocumentId "corrupt-pin-doc")
            _ <- mustRight =<< withStorage cfg (\ h ->
                createDocumentAt h ownerId badPinId (utcAt 2026 11 20 12 1 0 0) defaultCreateDocumentRequest)
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA ignore_check_constraints = ON"
                SQLite.execute
                    conn
                    "UPDATE documents SET is_pinned = 2 WHERE id = ?"
                    (Only (toText badPinId))
            eBadPinGet <- withStorage cfg (\ h -> getDocument h ownerId badPinId)
            eBadPinGet `shouldSatisfy` isCorruptedData
            eBadPinList <- withStorage cfg (\ h -> listDocuments h ownerId defaultDocumentListQuery)
            eBadPinList `shouldSatisfy` isCorruptedData
            eBadPinToggle <- withStorage cfg (\ h -> setDocumentPinned h ownerId badPinId True)
            eBadPinToggle `shouldSatisfy` isCorruptedData

    it "enforces idempotent creation per owner, detects stale metadata-only updates via base_updated_at, and marks DocumentInTrash field" $
        withInMemory $ \ storage -> do
            aliceId <- seedUser storage "user-m15-alice" "m15_alice"
            bobId <- seedUser storage "user-m15-bob" "m15_bob"
            let t1 :: UTCTime
                t1 = utcAt 2026 11 23 10 0 0 0

                t2 :: UTCTime
                t2 = utcAt 2026 11 23 10 1 0 0

                t3 :: UTCTime
                t3 = utcAt 2026 11 23 10 2 0 0
            title1 <- mustRight (mkDocumentTitle "冪等テスト")
            folder1 <- mustRight (mkFolderPath "work/a")
            folder2 <- mustRight (mkFolderPath "work/b")
            tags1 <- mustRight (mkTagSetFromTexts ["t1"])
            tags2 <- mustRight (mkTagSetFromTexts ["t1", "t2"])

            -- 1. Idempotency-Key deduplicates per owner without blocking other owners
            created1 <- mustRight =<< createDocumentWithIdempotency storage aliceId (Just "local-12345-1") CreateDocumentRequest
                { title    = title1
                , body     = DocumentBody "初稿"
                , format   = FormatMarkdown
                , folder   = Just folder1
                , tags     = tags1
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            replayed <- mustRight =<< createDocumentWithIdempotency storage aliceId (Just "local-12345-1") CreateDocumentRequest
                { title    = title1
                , body     = DocumentBody "再送"
                , format   = FormatMarkdown
                , folder   = Just folder1
                , tags     = tags1
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            replayed.id `shouldBe` created1.id
            replayed.body `shouldBe` DocumentBody "初稿"

            bobCreated <- mustRight =<< createDocumentWithIdempotency storage bobId (Just "local-12345-1") CreateDocumentRequest
                { title    = title1
                , body     = DocumentBody "Bob文書"
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            (bobCreated.id /= created1.id) `shouldBe` True

            -- 2. Metadata-only update keeps revision at r1 while advancing updated_at; stale base_updated_at returns UpdatedAtConflict
            doc0 <- seedDoc storage aliceId "doc-meta-lock" t1 "メタロック" "本文" (Just "work/a") ["t1"]
            docMetaUpdated <- mustRight =<< updateDocumentAt storage aliceId doc0.id t2 UpdateDocumentRequest
                { title         = doc0.title
                , body          = doc0.body
                , format        = doc0.format
                , folder        = Just folder2
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Just doc0.revision
                , baseUpdatedAt = Just doc0.updatedAt
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            docMetaUpdated.revision `shouldBe` doc0.revision
            docMetaUpdated.updatedAt `shouldBe` t2
            eStaleMeta <- updateDocumentAt storage aliceId doc0.id t3 UpdateDocumentRequest
                { title         = doc0.title
                , body          = DocumentBody "他端末からの本文編集"
                , format        = doc0.format
                , folder        = Just folder1
                , tags          = tags1
                , isPinned      = Nothing
                , baseRevision  = Just doc0.revision
                , baseUpdatedAt = Just doc0.updatedAt
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            eStaleMeta `shouldBe` Left (UpdatedAtConflict doc0.id doc0.updatedAt docMetaUpdated.updatedAt)
            (storageErrorToApiError (UpdatedAtConflict doc0.id doc0.updatedAt docMetaUpdated.updatedAt)).field
                `shouldBe` Just "base_updated_at"

            -- base_revision-only update succeeds even after a metadata-only update advanced updated_at
            docRevOnly <- mustRight =<< updateDocumentAt storage aliceId doc0.id t3 UpdateDocumentRequest
                { title         = doc0.title
                , body          = DocumentBody "base_revision のみ指定の本文更新"
                , format        = doc0.format
                , folder        = Just folder2
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Just doc0.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            revisionNumberValue docRevOnly.revision `shouldBe` 2

            -- 3. DocumentInTrash maps to ApiError with field = Just "deleted_at"
            (storageErrorToApiError (DocumentInTrash doc0.id)).field `shouldBe` Just "deleted_at"

    it "verifies SQLite health and rejects incompatible PRAGMA user_version via checkStorageHealth" $
        withTempDbPath "health.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            eOk <- withStorage cfg checkStorageHealth
            eOk `shouldBe` Right ()

            -- Simulate future/incompatible schema version on disk
            dbPathStr <- OS.decodeFS dbPath
            SQLite.withConnection dbPathStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 99"
            eMismatch <- withStorage cfg checkStorageHealth
            eMismatch `shouldBe` Left (UnsupportedSchemaVersion 99 currentSchemaVersion)

    it "enforces per-user document count, revision count, and total storage byte quotas atomically" $
        withTempDbPath "quotas.sqlite3" $ \ dbPath -> do
            quotasCfg <- mustRight (mkUserStorageQuotas 2 3 2048)
            let cfg :: StorageConfig
                cfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = defaultJournalMode
                    , quotas        = quotasCfg
                    }
            alice <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "quota-alice" "quota_alice")
            bob <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "quota-bob" "quota_bob")

            -- Create 2 documents for Alice (2nd with Idempotency-Key) -> succeeds; 3rd exceeds maxDocumentsPerUser=2
            doc1 <- mustRight =<< withStorage cfg (\ h -> createDocument h alice defaultCreateDocumentRequest)
            doc2 <- mustRight =<< withStorage cfg (\ h -> createDocumentWithIdempotency h alice (Just "quota-idem-2") defaultCreateDocumentRequest)
            -- Idempotent replay at document count limit returns existing doc instead of UserQuotaExceeded
            doc2Replay <- mustRight =<< withStorage cfg (\ h -> createDocumentWithIdempotency h alice (Just "quota-idem-2") defaultCreateDocumentRequest)
            doc2Replay.id `shouldBe` doc2.id
            eDoc3 <- withStorage cfg (\ h -> createDocument h alice defaultCreateDocumentRequest)
            eDoc3 `shouldSatisfy` isUserQuotaExceeded
            case eDoc3 of
                Left err -> (storageErrorToApiError err).code `shouldBe` ErrPayloadTooLarge
                Right _  -> fail "Expected UserQuotaExceeded"

            -- Bob has an independent quota
            bobDoc <- mustRight =<< withStorage cfg (\ h -> createDocument h bob defaultCreateDocumentRequest)
            bobDoc.body `shouldBe` emptyDocumentBody

            -- Alice updates doc1 to rev 2 and rev 3 -> succeeds; rev 4 (update or revision restore) exceeds maxRevisionsPerDocument=3
            let mkUpd :: Text -> UpdateDocumentRequest
                mkUpd b = UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody b
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice doc1.id (utcAt 2026 11 20 12 0 1 0) (mkUpd "rev2"))
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice doc1.id (utcAt 2026 11 20 12 0 2 0) (mkUpd "rev3"))
            eRev4 <- withStorage cfg (\ h -> updateDocumentAt h alice doc1.id (utcAt 2026 11 20 12 0 3 0) (mkUpd "rev4"))
            eRev4 `shouldSatisfy` isUserQuotaExceeded
            rev1 <- mustRight (mkRevisionNumber 1)
            eRestoreRev4 <- withStorage cfg (\ h -> restoreDocumentRevisionAt h alice doc1.id rev1 (utcAt 2026 11 20 12 0 3 500000) defaultRestoreRevisionRequest)
            eRestoreRev4 `shouldSatisfy` isUserQuotaExceeded

            -- Metadata-only update (folder/tags) does not create a revision and succeeds even at revision cap
            metaFolder <- mustRight (mkFolderPath "work/meta-only")
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice doc1.id (utcAt 2026 11 20 12 0 4 0) UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody "rev3"
                , format        = FormatMarkdown
                , folder        = Just metaFolder
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })

            -- Total byte quota: store ~1400 bytes under 2048-byte quota, then tighten quota to 1024 bytes
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h bob bobDoc.id (utcAt 2026 11 20 12 1 0 0) (mkUpd (Txt.replicate 700 "y")))
            tightByteQuotas <- mustRight (mkUserStorageQuotas 10 10 1024)
            let tightCfg :: StorageConfig
                tightCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = defaultJournalMode
                    , quotas        = tightByteQuotas
                    }
            -- While over tightened byte quota, content update and revision restore are blocked with UserQuotaExceeded
            eOverGrow <- withStorage tightCfg (\ h -> updateDocumentAt h bob bobDoc.id (utcAt 2026 11 20 12 1 1 0) (mkUpd (Txt.replicate 750 "z")))
            eOverGrow `shouldSatisfy` isUserQuotaExceeded
            eOverRestore <- withStorage tightCfg (\ h -> restoreDocumentRevisionAt h bob bobDoc.id rev1 (utcAt 2026 11 20 12 1 1 500000) defaultRestoreRevisionRequest)
            eOverRestore `shouldSatisfy` isUserQuotaExceeded
            -- Metadata-only update (deltaBytes == 0) is still allowed even when over tightened quota
            _ <- mustRight =<< withStorage tightCfg (\ h -> updateDocumentAt h bob bobDoc.id (utcAt 2026 11 20 12 1 2 0) UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody (Txt.replicate 700 "y")
                , format        = FormatMarkdown
                , folder        = Just metaFolder
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            -- Trashing and permanently deleting frees storage quota so Bob can create a new document again
            _ <- mustRight =<< withStorage tightCfg (\ h -> softDeleteDocumentAt h bob bobDoc.id (utcAt 2026 11 20 12 1 3 0))
            _ <- mustRight =<< withStorage tightCfg (\ h -> permanentDeleteDocument h bob bobDoc.id)
            _ <- mustRight =<< withStorage tightCfg (\ h -> createDocument h bob defaultCreateDocumentRequest)
            defaultUserStorageQuotas.maxDocumentsPerUser `shouldBe` 5000
            mkUserStorageQuotas 0 10 2048 `shouldSatisfy` isLeft
            mkUserStorageQuotas 10 10 512 `shouldSatisfy` isLeft

    it "persists user preferences with optimistic locking, quota enforcement, LWW cursors, 500 LRU pruning, and ON DELETE CASCADE" $
        withTempDbPath "m54-prefs-cursors.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            (alice, bob, aliceDoc1, aliceDoc2, bobDoc) <- mustRight =<< withStorage baseCfg (\ h -> do
                a <- seedUser h "user-m54-a" "m54_alice"
                b <- seedUser h "user-m54-b" "m54_bob"
                d1 <- seedDoc h a "doc-m54-a1" (utcAt 2026 12 8 9 0 0 0) "Alice 1" "body1" Nothing []
                d2 <- seedDoc h a "doc-m54-a2" (utcAt 2026 12 8 9 0 1 0) "Alice 2" "body2" Nothing []
                db <- seedDoc h b "doc-m54-b1" (utcAt 2026 12 8 9 0 2 0) "Bob 1" "bodyb" Nothing []
                pure (Right (a, b, d1, d2, db)))

            -- 1. Preferences default version=0, upsert increments version, stale base_version returns PreferencesVersionConflict
            p0 <- mustRight =<< withStorage baseCfg (`getUserPreferences` alice)
            nonNegativeIntValue p0.version `shouldBe` 0
            p0.updatedAt `shouldBe` Nothing
            p0.preferences `shouldBe` emptyUserPreferencesPayload

            let payload1 :: UserPreferencesPayload
                payload1 = emptyUserPreferencesPayload
                    { display           = Just defaultSyncedDisplaySettings { theme = ThemeDark, fontFamily = FontFamilySerif }
                    , enabledExtensions = ["markdown-formatter"]
                    , writingGoals      = Map.singleton aliceDoc1.id 2000
                    }
            p1 <- mustRight =<< withStorage baseCfg (\ h ->
                upsertUserPreferencesAt h alice (utcAt 2026 12 8 10 0 0 0)
                    (UpdateUserPreferencesRequest (Just 0) payload1))
            nonNegativeIntValue p1.version `shouldBe` 1
            eConflict <- withStorage baseCfg (\ h ->
                upsertUserPreferencesAt h alice (utcAt 2026 12 8 10 0 1 0)
                    (UpdateUserPreferencesRequest (Just 0) emptyUserPreferencesPayload))
            eConflict `shouldBe` Left (PreferencesVersionConflict 0 1)

            -- Tight user storage quota rejects oversized preferences growth
            tightQuotas <- mustRight (mkUserStorageQuotas 100 100 1024)
            let tightCfg :: StorageConfig
                tightCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = defaultJournalMode
                    , quotas        = tightQuotas
                    }
                heavyPayload :: UserPreferencesPayload
                heavyPayload = payload1
                    { extensionParams = Map.singleton "ext/cmd" (Map.fromList
                        [ ("k1", Txt.replicate 600 "x")
                        , ("k2", Txt.replicate 600 "y")
                        ])
                    }
            eQuota <- withStorage tightCfg (\ h ->
                upsertUserPreferencesAt h alice (utcAt 2026 12 8 10 0 2 0)
                    (UpdateUserPreferencesRequest (Just 1) heavyPayload))
            eQuota `shouldSatisfy` isUserQuotaExceeded

            -- 2. Cursor LWW, future-skew clamping, foreign-doc silent skip, and document permanent-delete CASCADE
            let tNow :: UTCTime
                tNow = utcAt 2026 12 8 11 0 0 0
                tOlder :: UTCTime
                tOlder = utcAt 2026 12 8 10 50 0 0
                tWayFuture :: UTCTime
                tWayFuture = utcAt 2027 1 1 0 0 0 0
                tClamped :: UTCTime
                tClamped = utcAt 2026 12 8 11 5 0 0
            b1 <- mustRight =<< withStorage baseCfg (\ h ->
                upsertUserCursorPositionsAt h alice tNow $ BatchUpsertCursorsRequest
                    [ SyncedCursorPosition aliceDoc1.id 50 120 tWayFuture
                    , SyncedCursorPosition aliceDoc2.id 15 30 tNow
                    , SyncedCursorPosition bobDoc.id 999 999 tNow
                    ])
            b1 `shouldBe` BatchUpsertCursorsResponse { appliedCount = clampNonNegativeInt 2, skippedCount = clampNonNegativeInt 1 }

            -- Older timestamp must be skipped (LWW), future timestamp was clamped to now + 300s
            b2 <- mustRight =<< withStorage baseCfg (\ h ->
                upsertUserCursorPositionsAt h alice tNow $ BatchUpsertCursorsRequest
                    [ SyncedCursorPosition aliceDoc1.id 1 1 tOlder
                    ])
            b2 `shouldBe` BatchUpsertCursorsResponse { appliedCount = zeroNonNegativeInt, skippedCount = clampNonNegativeInt 1 }

            cList <- mustRight =<< withStorage baseCfg (`listUserCursorPositions` alice)
            cList.cursors `shouldBe`
                [ SyncedCursorPosition aliceDoc1.id 50 120 tClamped
                , SyncedCursorPosition aliceDoc2.id 15 30 tNow
                ]

            -- Permanently deleting aliceDoc2 cascades removal of its cursor row
            _ <- mustRight =<< withStorage baseCfg (\ h -> softDeleteDocumentAt h alice aliceDoc2.id (utcAt 2026 12 8 11 1 0 0))
            _ <- mustRight =<< withStorage baseCfg (\ h -> permanentDeleteDocument h alice aliceDoc2.id)
            cListAfterDocDel <- mustRight =<< withStorage baseCfg (`listUserCursorPositions` alice)
            map (.documentId) cListAfterDocDel.cursors `shouldBe` [aliceDoc1.id]

            -- 3. Deleting user cascades removal of both user_preferences and user_cursor_positions
            _ <- mustRight =<< withStorage baseCfg (`deleteUserById` alice)
            dbStr <- OS.decodeFS dbPath
            (prefCnt, curCnt) <- SQLite.withConnection dbStr $ \ conn -> do
                [Only pc] <- SQLite.query conn "SELECT COUNT(*) FROM user_preferences WHERE user_id = ?" (Only (toText alice)) :: IO [Only Int]
                [Only cc] <- SQLite.query conn "SELECT COUNT(*) FROM user_cursor_positions WHERE user_id = ?" (Only (toText alice)) :: IO [Only Int]
                pure (pc, cc)
            prefCnt `shouldBe` 0
            curCnt `shouldBe` 0

            -- 4. LRU pruning caps stored cursors at maxStoredUserCursors (500)
            let extraCount :: Int
                extraCount = maxStoredUserCursors + 5
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "BEGIN IMMEDIATE"
                mapM_ (\ i -> do
                    let did :: Text
                        did = "doc-lru-" <> Txt.pack (show i)
                        tsUs :: Int64
                        tsUs = utcTimeToUnixMicros (utcAt 2026 12 8 12 (i `div` 60) (i `mod` 60) 0)
                    SQLite.execute conn
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at)\
                        \ VALUES (?, ?, 'T', '', 'markdown', NULL, 0, 1, ?, ?)"
                        (did, toText bob, tsUs, tsUs)
                    SQLite.execute conn
                        "INSERT INTO user_cursor_positions (user_id, document_id, cursor_offset, scroll_top, updated_at)\
                        \ VALUES (?, ?, ?, 0, ?)"
                        (toText bob, did, i, tsUs)
                    ) [1 .. extraCount]
                SQLite.execute_ conn "COMMIT"
            -- Applying one more cursor triggers LRU prune down to 500
            _ <- mustRight =<< withStorage baseCfg (\ h ->
                upsertUserCursorPositionsAt h bob (utcAt 2026 12 8 14 0 0 0)
                    (BatchUpsertCursorsRequest [SyncedCursorPosition bobDoc.id 7 8 (utcAt 2026 12 8 14 0 0 0)]))
            bobCursors <- mustRight =<< withStorage baseCfg (`listUserCursorPositions` bob)
            length bobCursors.cursors `shouldBe` maxStoredUserCursors
            case bobCursors.cursors of
                (firstCur : _) -> firstCur.documentId `shouldBe` bobDoc.id
                []             -> fail "Expected non-empty cursor list after LRU prune"

m64StorageCountersSpec :: Spec
m64StorageCountersSpec = describe "M64 Phase 3: O(1) storage usage counters and drift recalculation" $ do
    it "maintains exact O(1) storage counter parity across full document, revision, trash, purge, preferences, and user delete lifecycles" $
        withTempDbPath "m64-counter-parity.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
                assertParity :: StorageHandle -> UserId -> IO UserStorageUsage
                assertParity h uid = do
                    usage <- mustRight =<< getUserStorageUsage h uid
                    fastTotal <- mustRight =<< runReadTx h (userStorageBytesInTx uid)
                    exactTotal <- mustRight =<< runReadTx h (computeExactUserStorageBytesInTx uid)
                    totalStorageBytes usage `shouldBe` exactTotal
                    fastTotal `shouldBe` exactTotal
                    pure usage

            mustRight =<< withStorage cfg (\ h -> do
                alice <- seedUser h "user-m64-a" "m64_alice"
                bob <- seedUser h "user-m64-b" "m64_bob"

                -- 1. Fresh user starts at 0/0/0/0
                u0 <- assertParity h alice
                u0 `shouldBe` UserStorageUsage { activeBytes = 0, trashedBytes = 0, preferencesBytes = 0, templatesBytes = 0 }

                -- 2. Create document with multi-byte UTF-8 + idempotency replay must not double-count
                t1Title <- mustRight (mkDocumentTitle "多バイト文書タイトル")
                let createReq :: CreateDocumentRequest
                    createReq = CreateDocumentRequest
                        { title    = t1Title
                        , body     = DocumentBody "初期本文あいうえお\n"
                        , format   = FormatMarkdown
                        , folder   = Nothing
                        , tags     = emptyTagSet
                        , isPinned = False
                        , revisionNote = Nothing
                        , snapshotLabel = Nothing
                        }
                doc1 <- mustRight =<< createDocumentWithIdempotency h alice (Just "req-m64-001") createReq
                uAfterCreate <- assertParity h alice
                uAfterCreate.activeBytes `shouldSatisfy` (> 0)
                uAfterCreate.trashedBytes `shouldBe` 0

                doc1Replay <- mustRight =<< createDocumentWithIdempotency h alice (Just "req-m64-001") createReq
                doc1Replay.id `shouldBe` doc1.id
                uAfterReplay <- assertParity h alice
                uAfterReplay `shouldBe` uAfterCreate

                -- 3. Metadata-only update leaves counters unchanged
                folder1 <- mustRight (mkFolderPath "notes/perf")
                tags1 <- mustRight (mkTagSetFromTexts ["perf", "sqlite"])
                _ <- mustRight =<< updateDocumentAt h alice doc1.id (utcAt 2026 12 9 10 0 1 0) UpdateDocumentRequest
                    { title         = doc1.title
                    , body          = doc1.body
                    , format        = doc1.format
                    , folder        = Just folder1
                    , tags          = tags1
                    , isPinned      = Just True
                    , baseRevision  = Just doc1.revision
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                uAfterMeta <- assertParity h alice
                uAfterMeta `shouldBe` uAfterCreate

                -- 4. Content growth and content shrink updates (plus revision restore) maintain exact parity
                t2Title <- mustRight (mkDocumentTitle "拡大版タイトル")
                doc2 <- mustRight =<< updateDocumentAt h alice doc1.id (utcAt 2026 12 9 10 0 2 0) UpdateDocumentRequest
                    { title         = t2Title
                    , body          = DocumentBody (Txt.replicate 200 "長い行のテスト\n")
                    , format        = FormatMarkdown
                    , folder        = Just folder1
                    , tags          = tags1
                    , isPinned      = Nothing
                    , baseRevision  = Just doc1.revision
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                uAfterGrow <- assertParity h alice
                uAfterGrow.activeBytes `shouldSatisfy` (> uAfterCreate.activeBytes)

                _ <- mustRight =<< updateDocumentAt h alice doc1.id (utcAt 2026 12 9 10 0 3 0) UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody "短い"
                    , format        = FormatMarkdown
                    , folder        = Just folder1
                    , tags          = tags1
                    , isPinned      = Nothing
                    , baseRevision  = Just doc2.revision
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                _ <- assertParity h alice

                rev1 <- mustRight (mkRevisionNumber 1)
                _ <- mustRight =<< restoreDocumentRevisionAt h alice doc1.id rev1 (utcAt 2026 12 9 10 0 4 0) defaultRestoreRevisionRequest
                uAfterRestoreRev <- assertParity h alice
                uAfterRestoreRev.activeBytes `shouldSatisfy` (> 0)

                -- 5. Soft delete moves bytes from activeBytes -> trashedBytes; idempotent repeat must not double-shift
                _ <- mustRight =<< softDeleteDocumentAt h alice doc1.id (utcAt 2026 12 9 10 1 0 0)
                uAfterTrash <- assertParity h alice
                uAfterTrash.activeBytes `shouldBe` 0
                uAfterTrash.trashedBytes `shouldBe` uAfterRestoreRev.activeBytes

                _ <- mustRight =<< softDeleteDocumentAt h alice doc1.id (utcAt 2026 12 9 10 1 1 0)
                uAfterDupTrash <- assertParity h alice
                uAfterDupTrash `shouldBe` uAfterTrash

                -- 6. Restore moves bytes back from trashedBytes -> activeBytes; idempotent repeat must not double-shift
                _ <- mustRight =<< restoreDocument h alice doc1.id
                uAfterUnTrash <- assertParity h alice
                uAfterUnTrash.activeBytes `shouldBe` uAfterRestoreRev.activeBytes
                uAfterUnTrash.trashedBytes `shouldBe` 0

                _ <- mustRight =<< restoreDocument h alice doc1.id
                uAfterDupRestore <- assertParity h alice
                uAfterDupRestore `shouldBe` uAfterUnTrash

                -- 7. Permanent delete decrements trashedBytes to 0 (and active doc rejects with DocumentNotTrashed)
                ePermActive <- permanentDeleteDocument h alice doc1.id
                ePermActive `shouldBe` Left (DocumentNotTrashed doc1.id)
                _ <- mustRight =<< softDeleteDocumentAt h alice doc1.id (utcAt 2026 12 9 10 2 0 0)
                _ <- mustRight =<< permanentDeleteDocument h alice doc1.id
                uAfterPermDel <- assertParity h alice
                uAfterPermDel.activeBytes `shouldBe` 0
                uAfterPermDel.trashedBytes `shouldBe` 0

                -- 8. purgeTrashedDocumentsAt accurately decrements only purged trashed docs across multiple users
                aKeep <- seedDoc h alice "doc-a-keep" (utcAt 2026 12 9 10 3 0 0) "Alice Active" "active-body" Nothing []
                aPurge <- seedDoc h alice "doc-a-purge" (utcAt 2026 12 9 10 3 1 0) "Alice Old Trash" "old-trash-body" Nothing []
                aRecentTrash <- seedDoc h alice "doc-a-recent" (utcAt 2026 12 9 10 3 2 0) "Alice New Trash" "new-trash-body" Nothing []
                bPurge <- seedDoc h bob "doc-b-purge" (utcAt 2026 12 9 10 3 3 0) "Bob Old Trash" "bob-trash-body" Nothing []
                _ <- mustRight =<< softDeleteDocumentAt h alice aPurge.id (utcAt 2026 12 9 10 4 0 0)
                _ <- mustRight =<< softDeleteDocumentAt h alice aRecentTrash.id (utcAt 2026 12 9 12 0 0 0)
                _ <- mustRight =<< softDeleteDocumentAt h bob bPurge.id (utcAt 2026 12 9 10 4 0 0)
                purgedCount <- mustRight =<< purgeTrashedDocumentsAt h 7 (utcAt 2026 12 16 11 0 0 0)
                purgedCount `shouldBe` 2
                uAlicePostPurge <- assertParity h alice
                uBobPostPurge <- assertParity h bob
                uAlicePostPurge.activeBytes `shouldSatisfy` (> 0)
                uAlicePostPurge.trashedBytes `shouldSatisfy` (> 0)
                uBobPostPurge.trashedBytes `shouldBe` 0

                -- 9. Preferences upsert (growth & shrink) updates preferencesBytes accurately
                let largePrefs :: UserPreferencesPayload
                    largePrefs = emptyUserPreferencesPayload
                        { display           = Just defaultSyncedDisplaySettings { theme = ThemeDark }
                        , enabledExtensions = ["markdown-formatter", "word-count"]
                        , writingGoals      = Map.singleton aKeep.id 4000
                        }
                _ <- mustRight =<< upsertUserPreferencesAt h alice (utcAt 2026 12 9 13 0 0 0)
                    (UpdateUserPreferencesRequest (Just 0) largePrefs)
                uAfterPrefsGrow <- assertParity h alice
                uAfterPrefsGrow.preferencesBytes `shouldSatisfy` (> 0)

                _ <- mustRight =<< upsertUserPreferencesAt h alice (utcAt 2026 12 9 13 0 1 0)
                    (UpdateUserPreferencesRequest (Just 1) emptyUserPreferencesPayload)
                uAfterPrefsShrink <- assertParity h alice
                uAfterPrefsShrink.preferencesBytes `shouldSatisfy` (< uAfterPrefsGrow.preferencesBytes)

                -- 10. Deleting user cascades removal of user_storage_usage row
                _ <- mustRight =<< deleteUserById h bob
                [Only bobUsageRowCount] <- SQLite.query
                    h.connection
                    "SELECT COUNT(*) FROM user_storage_usage WHERE user_id = ?"
                    (Only (toText bob))
                    :: IO [Only Int]
                bobUsageRowCount `shouldBe` 0
                pure (Right ()))

    it "detects and repairs drifted documents.storage_bytes and user_storage_usage rows via recalculateStorageUsage" $
        withTempDbPath "m64-recalculate-drift.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (alice, bob, aDoc, expectedAlice, expectedBob) <- mustRight =<< withStorage cfg (\ h -> do
                a <- seedUser h "user-drift-a" "drift_alice"
                b <- seedUser h "user-drift-b" "drift_bob"
                dA <- seedDoc h a "doc-drift-a" (utcAt 2026 12 9 14 0 0 0) "ドリフト検証A" "本文A12345" Nothing []
                dB <- seedDoc h b "doc-drift-b" (utcAt 2026 12 9 14 0 1 0) "ドリフト検証B" "本文B67890" Nothing []
                _ <- mustRight =<< softDeleteDocumentAt h b dB.id (utcAt 2026 12 9 14 1 0 0)
                _ <- mustRight =<< upsertUserPreferencesAt h a (utcAt 2026 12 9 14 2 0 0)
                    (UpdateUserPreferencesRequest (Just 0) emptyUserPreferencesPayload
                        { enabledExtensions = ["markdown-formatter"] })
                uA <- mustRight =<< getUserStorageUsage h a
                uB <- mustRight =<< getUserStorageUsage h b
                pure (Right (a, b, dA, uA, uB)))

            -- Manually corrupt documents.storage_bytes and user_storage_usage (including deleting Bob's row)
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute conn "UPDATE documents SET storage_bytes = 999999 WHERE id = ?" (Only (toText aDoc.id))
                SQLite.execute conn "UPDATE user_storage_usage SET active_bytes = 1, preferences_bytes = 2 WHERE user_id = ?" (Only (toText alice))
                SQLite.execute conn "DELETE FROM user_storage_usage WHERE user_id = ?" (Only (toText bob))

            report1 <- mustRight =<< withStorage cfg recalculateStorageUsage
            report1 `shouldBe` StorageRecalculateReport
                { userCount            = 2
                , documentCount        = 2
                , driftedUserCount     = 2
                , driftedDocumentCount = 1
                }

            repairedAlice <- mustRight =<< withStorage cfg (`getUserStorageUsage` alice)
            repairedBob <- mustRight =<< withStorage cfg (`getUserStorageUsage` bob)
            repairedAlice `shouldBe` expectedAlice
            repairedBob `shouldBe` expectedBob

            -- Running recalculateStorageUsage again reports 0 drift
            report2 <- mustRight =<< withStorage cfg recalculateStorageUsage
            report2 `shouldBe` StorageRecalculateReport
                { userCount            = 2
                , documentCount        = 2
                , driftedUserCount     = 0
                , driftedDocumentCount = 0
                }

m65SearchAndFiltersSpec :: Spec
m65SearchAndFiltersSpec = describe "M65 Phase 1: FTS5 trigram index, multi-term search, and extended filters" $ do
    it "survives VACUUM and cleans external-content FTS5 rows on user cascade delete" $
        withTempDbPath "m65-fts-vacuum.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            alice <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-v10-a" "v10_alice")
            _ <- mustRight =<< withStorage cfg (\ h ->
                Right <$> seedDoc h alice "doc-v10-1" (utcAt 2026 12 13 0 0 0 0) "吾輩は猫である" "名前はまだ無い AlphaGuide" (Just "novel/classic") [])

            qCat <- mustSearchQuery "猫であ"
            resBeforeVac <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCat })
            map (\ s -> toText s.id) resBeforeVac.documents `shouldBe` ["doc-v10-1"]

            -- VACUUM must preserve documents.seq_id -> documents_fts external-content rowid mapping
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr (`SQLite.execute_` "VACUUM")
            resAfterVac <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCat })
            map (\ s -> toText s.id) resAfterVac.documents `shouldBe` ["doc-v10-1"]
            intAfterVac <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            intAfterVac.isOk `shouldBe` True

            -- User deletion triggers ON DELETE CASCADE on documents -> AFTER DELETE cleans FTS5 index
            () <- mustRight =<< withStorage cfg (`deleteUserById` alice)
            intAfterDel <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            intAfterDel.isOk `shouldBe` True
            resAfterDel <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCat })
            resAfterDel.documents `shouldBe` []

    it "evaluates FTS5 3+ char, 1-2 char LIKE fallback, 4-field search, multi-term AND, exclusions, quoted phrases, and trigger updates" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-m65-s" "m65_search"
            d1 <- seedDoc storage ownerId "m65-d1" (utcAt 2026 12 13 10 0 0 0)
                "猫の観察記録" "今日は Alpha \"quoted\" 第Ａ章 の本文です" (Just "novel/part1") ["動物", "公開"]
            d2 <- seedDoc storage ownerId "m65-d2" (utcAt 2026 12 13 11 0 0 0)
                "犬と猫のメモ" "没エピソード Alpha を含む下書き" (Just "novel/part2") ["動物", "draft"]
            _ <- seedDoc storage ownerId "m65-d3" (utcAt 2026 12 13 12 0 0 0)
                "技術ノート" "SQLite trigram search 実装メモ" (Just "tech/db") ["sqlite"]
            let searchIds :: Text -> IO [Text]
                searchIds rawQ = do
                    q <- mustSearchQuery rawQ
                    res <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just q }
                    pure (map (\ s -> toText s.id) res.documents)

            -- 1-char & 2-char Japanese LIKE fallback vs 3-char FTS5
            searchIds "猫" `shouldReturnEq` ["m65-d2", "m65-d1"]
            searchIds "観察" `shouldReturnEq` ["m65-d1"]
            searchIds "観察記" `shouldReturnEq` ["m65-d1"]

            -- 4-field search (folder + tag + title + body) and cross-field multi-term AND (fullwidth space)
            searchIds "part1" `shouldReturnEq` ["m65-d1"]
            searchIds "動物　alpha" `shouldReturnEq` ["m65-d2", "m65-d1"]
            searchIds "動物 alpha -draft" `shouldReturnEq` ["m65-d1"]
            searchIds "猫 -犬" `shouldReturnEq` ["m65-d1"]
            searchIds "alpha -没エピソード" `shouldReturnEq` ["m65-d1"]

            -- Quoted phrase, embedded double-quote escaping in FTS5, unclosed quote, and pure exclusion query
            searchIds "\"trigram search\"" `shouldReturnEq` ["m65-d3"]
            searchIds "\"trigram search" `shouldReturnEq` ["m65-d3"]
            searchIds "say\"quoted\"word" `shouldReturnEq` []
            searchIds "\"quoted\"" `shouldReturnEq` ["m65-d1"]
            searchIds "alpha \"quoted\"" `shouldReturnEq` ["m65-d1"]
            dQuote <- seedDoc storage ownerId "m65-d-quote" (utcAt 2026 12 13 12 30 0 0)
                "引用符タイトル" "本文に foo\"bar を含む" Nothing []
            searchIds "foo\"bar" `shouldReturnEq` ["m65-d-quote"]
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId dQuote.id (utcAt 2026 12 13 12 31 0 0)
            _ <- mustRight =<< permanentDeleteDocument storage ownerId dQuote.id
            searchIds "-動物" `shouldReturnEq` ["m65-d3"]

            -- ASCII-only case sensitivity (fullwidth Ａ != ａ)
            searchIds "第Ａ章" `shouldReturnEq` ["m65-d1"]
            searchIds "第ａ章" `shouldReturnEq` []

            -- UPDATE trigger refreshes FTS index (old term disappears, new term matches)
            newTitle <- mustRight (mkDocumentTitle "鳥の観察記録")
            _ <- mustRight =<< updateDocumentAt storage ownerId d1.id (utcAt 2026 12 13 13 0 0 0) UpdateDocumentRequest
                { title         = newTitle
                , body          = DocumentBody "更新された本文 Phoenix"
                , format        = FormatMarkdown
                , folder        = d1.folder
                , tags          = d1.tags
                , isPinned      = Nothing
                , baseRevision  = Just d1.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            searchIds "観察記" `shouldReturnEq` ["m65-d1"]
            searchIds "Phoenix" `shouldReturnEq` ["m65-d1"]
            searchIds "猫" `shouldReturnEq` ["m65-d2"]

            -- Pin toggle does not break FTS5 index
            _ <- mustRight =<< setDocumentPinned storage ownerId d1.id True
            searchIds "Phoenix" `shouldReturnEq` ["m65-d1"]

            -- Permanent delete cleans FTS index
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId d2.id (utcAt 2026 12 13 14 0 0 0)
            _ <- mustRight =<< permanentDeleteDocument storage ownerId d2.id
            searchIds "犬" `shouldReturnEq` []

    it "filters by multi-tag AND/OR, untagged, format, pinned, and combined queries" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-m65-f" "m65_filters"
            let mkDoc :: Text -> UTCTime -> DocumentFormat -> [Text] -> Bool -> IO Document
                mkDoc rawId ts fmt rawTags pinned = do
                    docId <- mustRight (mkDocumentId rawId)
                    title <- mustRight (mkDocumentTitle ("文書 " <> rawId))
                    tags <- mustRight (mkTagSetFromTexts rawTags)
                    mustRight =<< createDocumentAt storage ownerId docId ts CreateDocumentRequest
                        { title    = title
                        , body     = DocumentBody ("本文 " <> rawId)
                        , format   = fmt
                        , folder   = Nothing
                        , tags     = tags
                        , isPinned = pinned
                        , revisionNote = Nothing
                        , snapshotLabel = Nothing
                        }
            _ <- mkDoc "f-md-ab-pin"   (utcAt 2026 12 13 10 0 0 0) FormatMarkdown  ["alpha", "beta"] True
            _ <- mkDoc "f-md-a"        (utcAt 2026 12 13 11 0 0 0) FormatMarkdown  ["alpha"] False
            _ <- mkDoc "f-txt-b-pin"   (utcAt 2026 12 13 12 0 0 0) FormatPlainText ["beta"] True
            _ <- mkDoc "f-txt-untag"   (utcAt 2026 12 13 13 0 0 0) FormatPlainText [] False

            tagsAB <- mustRight (mkTagSetFromTexts ["alpha", "beta"])
            let queryIds :: DocumentListQuery -> IO [Text]
                queryIds q = do
                    res <- mustRight =<< listDocuments storage ownerId q
                    pure (map (\ s -> toText s.id) res.documents)

            queryIds defaultDocumentListQuery { tagFilter = TagFilterTags tagsAB TagModeAnd }
                `shouldReturnEq` ["f-md-ab-pin"]
            queryIds defaultDocumentListQuery { tagFilter = TagFilterTags tagsAB TagModeOr }
                `shouldReturnEq` ["f-txt-b-pin", "f-md-ab-pin", "f-md-a"]
            queryIds defaultDocumentListQuery { tagFilter = TagFilterUntagged }
                `shouldReturnEq` ["f-txt-untag"]
            queryIds defaultDocumentListQuery { formatFilter = Just FormatPlainText }
                `shouldReturnEq` ["f-txt-b-pin", "f-txt-untag"]
            queryIds defaultDocumentListQuery { formatFilter = Just FormatMarkdown }
                `shouldReturnEq` ["f-md-ab-pin", "f-md-a"]
            queryIds defaultDocumentListQuery { pinnedOnly = True }
                `shouldReturnEq` ["f-txt-b-pin", "f-md-ab-pin"]
            queryIds defaultDocumentListQuery
                { tagFilter    = TagFilterTags tagsAB TagModeOr
                , formatFilter = Just FormatPlainText
                , pinnedOnly   = True
                }
                `shouldReturnEq` ["f-txt-b-pin"]

    it "populates searchMatches only for positive search queries with body snippet, match count, and 1-based firstHitLine" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-m65-p2" "m65_snippets"
            dBody <- seedDoc storage ownerId "doc-snip-body" (utcAt 2026 12 13 10 0 0 0)
                "第一章" "導入の行\n二行目\nここで探索語が出現します\n探索語が再出現" Nothing []
            dMeta <- seedDoc storage ownerId "doc-snip-meta" (utcAt 2026 12 13 11 0 0 0)
                "探索語タイトル" "本文には一致なし" Nothing []

            -- Non-search query returns empty searchMatches
            resAll <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
            resAll.searchMatches `shouldBe` Map.empty

            -- Pure exclusion query returns empty searchMatches
            qExclOnly <- mustSearchQuery "-除外語"
            resExcl <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qExclOnly }
            resExcl.searchMatches `shouldBe` Map.empty

            -- Positive search query computes snippets & firstHitLine for paginated matches
            qPos <- mustSearchQuery "探索語"
            resPos <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { search = Just qPos }
            case Map.lookup dBody.id resPos.searchMatches of
                Nothing -> fail "Expected searchMatches entry for body hit"
                Just info -> do
                    fmap positiveIntValue info.firstHitLine `shouldBe` Just 3
                    positiveIntValue info.matchCount `shouldBe` 2
                    info.snippet `shouldSatisfy` Txt.isInfixOf "探索語"
            case Map.lookup dMeta.id resPos.searchMatches of
                Nothing -> fail "Expected searchMatches entry for title-only hit"
                Just info -> do
                    info.firstHitLine `shouldBe` Nothing
                    info.snippet `shouldBe` ""
                    positiveIntValue info.matchCount `shouldBe` 1

m66TemplatesSpec :: Spec
m66TemplatesSpec = describe "M66 Phase 3: Document templates CRUD, owner isolation, quota, and user cascade" $ do
    it "cascades template deletion on user removal" $
        withTempDbPath "m66-tpl-cascade.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            alice <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-v11-a" "v11_alice")
            tplId <- mustRight (mkTemplateId "tpl-v11-1")
            tplName <- mustRight (mkTemplateName "日報")
            tplTitle <- mustRight (mkTemplateTitlePattern "{{date}} 日報")
            tplBody <- mustRight (mkTemplateBody "# {{title}}\n- 作業")
            tplFolder <- mustRight (mkFolderPath "work/daily")
            tplTags <- mustRight (mkTagSetFromTexts ["daily"])
            _ <- mustRight =<< withStorage cfg (\ h -> createTemplateAt h alice tplId (utcAt 2026 12 13 9 0 0 0) UpsertTemplateRequest
                { name          = tplName
                , titleTemplate = tplTitle
                , bodyTemplate  = tplBody
                , format        = FormatMarkdown
                , folder        = Just tplFolder
                , tags          = tplTags
                })
            listed <- mustRight =<< withStorage cfg (`listTemplates` alice)
            map (.id) listed.templates `shouldBe` [tplId]

            -- Deleting the owner cascades removal of document_templates rows
            () <- mustRight =<< withStorage cfg (`deleteUserById` alice)
            dbStr <- OS.decodeFS dbPath
            tplRows <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query_ conn "SELECT COUNT(*) FROM document_templates" :: IO [Only Int]
            tplRows `shouldBe` [Only 0]

    it "supports template CRUD, owner isolation, 64 KiB body limit, and 100-template per-user quota" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "user-m66-tpl-a" "m66_tpl_alice"
            bob <- seedUser storage "user-m66-tpl-b" "m66_tpl_bob"

            let t1 :: UTCTime
                t1 = utcAt 2026 12 13 10 0 0 0
                t2 :: UTCTime
                t2 = utcAt 2026 12 13 10 5 0 0
                t3 :: UTCTime
                t3 = utcAt 2026 12 13 10 10 0 0

            tid1 <- mustRight (mkTemplateId "tpl-1")
            tid2 <- mustRight (mkTemplateId "tpl-2")
            name1 <- mustRight (mkTemplateName "議事録")
            name2 <- mustRight (mkTemplateName "小説チャプター")
            name1Updated <- mustRight (mkTemplateName "議事録 v2")
            title1 <- mustRight (mkTemplateTitlePattern "{{date}} {{title}}")
            body1 <- mustRight (mkTemplateBody "# {{title}}\n\n日時: {{datetime}}")
            folder1 <- mustRight (mkFolderPath "work/meetings")
            tags1 <- mustRight (mkTagSetFromTexts ["meeting", "work"])

            created1 <- mustRight =<< createTemplateAt storage alice tid1 t1 UpsertTemplateRequest
                { name          = name1
                , titleTemplate = title1
                , bodyTemplate  = body1
                , format        = FormatMarkdown
                , folder        = Just folder1
                , tags          = tags1
                }
            created1.createdAt `shouldBe` t1
            created1.updatedAt `shouldBe` t1

            _ <- mustRight =<< createTemplateAt storage alice tid2 t2 UpsertTemplateRequest
                { name          = name2
                , titleTemplate = emptyTemplateTitlePattern
                , bodyTemplate  = emptyTemplateBody
                , format        = FormatPlainText
                , folder        = Nothing
                , tags          = emptyTagSet
                }
            listAlice1 <- mustRight =<< listTemplates storage alice
            map (.id) listAlice1.templates `shouldBe` [tid2, tid1]

            -- Bob sees no templates and gets TemplateNotFound on Alice's template update/delete
            listBob <- mustRight =<< listTemplates storage bob
            listBob.templates `shouldBe` []
            eBobUpdate <- updateTemplateAt storage bob tid1 t3 UpsertTemplateRequest
                { name          = name1Updated
                , titleTemplate = title1
                , bodyTemplate  = body1
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                }
            eBobUpdate `shouldBe` Left (TemplateNotFound tid1)
            eBobDelete <- deleteTemplate storage bob tid1
            eBobDelete `shouldBe` Left (TemplateNotFound tid1)

            -- Alice updates tid1 -> moves to top (updated_at DESC), created_at preserved
            updated1 <- mustRight =<< updateTemplateAt storage alice tid1 t3 UpsertTemplateRequest
                { name          = name1Updated
                , titleTemplate = title1
                , bodyTemplate  = body1
                , format        = FormatPlainText
                , folder        = Nothing
                , tags          = emptyTagSet
                }
            updated1.createdAt `shouldBe` t1
            updated1.updatedAt `shouldBe` t3
            updated1.format `shouldBe` FormatPlainText
            listAlice2 <- mustRight =<< listTemplates storage alice
            map (.id) listAlice2.templates `shouldBe` [tid1, tid2]

            -- Delete tid2 succeeds; second delete returns TemplateNotFound
            () <- mustRight =<< deleteTemplate storage alice tid2
            deleteTemplate storage alice tid2 `shouldReturnEq` Left (TemplateNotFound tid2)

            -- Quota enforcement: up to maxTemplatesPerUser (100) for Bob; 101st fails with TemplateQuotaExceeded
            let mkBulk :: Int -> IO (Either StorageError DocumentTemplate)
                mkBulk idx = do
                    tid <- mustRight (mkTemplateId ("bob-tpl-" <> Txt.pack (show idx)))
                    tname <- mustRight (mkTemplateName ("Template " <> Txt.pack (show idx)))
                    createTemplateAt storage bob tid t1 UpsertTemplateRequest
                        { name          = tname
                        , titleTemplate = emptyTemplateTitlePattern
                        , bodyTemplate  = emptyTemplateBody
                        , format        = FormatMarkdown
                        , folder        = Nothing
                        , tags          = emptyTagSet
                        }
            mapM_ (\ idx -> do
                _ <- mustRight =<< mkBulk idx
                pure ()
                ) [1 .. maxTemplatesPerUser]
            eOver <- mkBulk (maxTemplatesPerUser + 1)
            eOver `shouldBe` Left (UserQuotaExceeded (QuotaTemplatesPerUser maxTemplatesPerUser))
            (storageErrorToApiError (UserQuotaExceeded (QuotaTemplatesPerUser maxTemplatesPerUser))).code `shouldBe` ErrPayloadTooLarge

            -- Deleting one Bob template frees a slot
            bobTpl1 <- mustRight (mkTemplateId "bob-tpl-1")
            () <- mustRight =<< deleteTemplate storage bob bobTpl1
            _ <- mustRight =<< mkBulk (maxTemplatesPerUser + 1)

            -- Oversized body (> 64 KiB) fails validation
            mkTemplateBody (Txt.replicate (maxTemplateBodyBytes + 1) "a") `shouldSatisfy` isLeft

m67BacklinksSpec :: Spec
m67BacklinksSpec = describe "M67 Phase 3: Document links index and owner-isolated backlinks" $ do
    it "tracks wiki-links and /documents/<id> links across create, update, trash, restore, revision restore, and enforces owner isolation" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "user-m67-bl-a" "m67_bl_alice"
            bob   <- seedUser storage "user-m67-bl-b" "m67_bl_bob"

            let t1 = utcAt 2026 12 14 10 0 0 0
                t2 = utcAt 2026 12 14 10 1 0 0
                t3 = utcAt 2026 12 14 10 2 0 0
                t4 = utcAt 2026 12 14 10 3 0 0
                t5 = utcAt 2026 12 14 10 4 0 0
                t6 = utcAt 2026 12 14 10 5 0 0

            tgt <- seedDoc storage alice "doc-bl-target" t1 "World Lore" "Self [[World Lore]] should not appear." Nothing []
            srcWiki <- seedDoc storage alice "doc-bl-wiki" t2 "Chapter 1" "See [[world lore|Lore]] and [[World Lore#Timeline]]!" (Just "novel") []
            srcUrl <- seedDoc storage alice "doc-bl-url" t3 "Chapter 2" ("Read [details](/documents/" <> toText tgt.id <> ") now.") Nothing []
            srcPlain <- seedDoc storage alice "doc-bl-plain" t3 "Plain Note" "[[World Lore]] is ignored in plain text" Nothing []
            _ <- mustRight =<< updateDocumentAt storage alice srcPlain.id t3 UpdateDocumentRequest
                { title = srcPlain.title
                , body = srcPlain.body
                , format = FormatPlainText
                , folder = Nothing
                , tags = emptyTagSet
                , isPinned = Nothing
                , baseRevision = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            _bobSrc <- seedDoc storage bob "doc-bl-bob" t4 "Bob Chapter" ("[[World Lore]] [x](/documents/" <> toText tgt.id <> ")") Nothing []

            -- Initial backlinks: srcUrl (t3, newer) then srcWiki (t2); excludes self, plain_text, and Bob
            bl1 <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            nonNegativeIntValue bl1.returnedCount `shouldBe` 2
            bl1.truncated `shouldBe` False
            map (.id) bl1.backlinks `shouldBe` [srcUrl.id, srcWiki.id]

            -- Bob requesting Alice's target document gets DocumentNotFound
            eBob <- listDocumentBacklinks storage bob tgt.id
            eBob `shouldBe` Left (DocumentNotFound tgt.id)

            -- Soft-deleting srcUrl hides it from backlinks; restoring brings it back
            _ <- mustRight =<< softDeleteDocumentAt storage alice srcUrl.id t4
            blTrash <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            map (.id) blTrash.backlinks `shouldBe` [srcWiki.id]

            _ <- mustRight =<< restoreDocument storage alice srcUrl.id
            blRestored <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            map (.id) blRestored.backlinks `shouldBe` [srcUrl.id, srcWiki.id]

            -- Updating srcWiki to remove the link drops it; restoring rev 1 brings it back!
            _ <- mustRight =<< updateDocumentAt storage alice srcWiki.id t5 UpdateDocumentRequest
                { title = srcWiki.title
                , body = DocumentBody "No links here anymore."
                , format = FormatMarkdown
                , folder = srcWiki.folder
                , tags = srcWiki.tags
                , isPinned = Nothing
                , baseRevision = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            blAfterEdit <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            map (.id) blAfterEdit.backlinks `shouldBe` [srcUrl.id]

            rev1 <- mustRight (mkRevisionNumber 1)
            _ <- mustRight =<< restoreDocumentRevisionAt storage alice srcWiki.id rev1 t6 defaultRestoreRevisionRequest
            blAfterRevRestore <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            map (.id) blAfterRevRestore.backlinks `shouldBe` [srcWiki.id, srcUrl.id]

            -- Permanent delete of source document cascades document_links removal
            _ <- mustRight =<< softDeleteDocumentAt storage alice srcWiki.id t6
            () <- mustRight =<< permanentDeleteDocument storage alice srcWiki.id
            blAfterPermDel <- mustRight =<< listDocumentBacklinks storage alice tgt.id
            map (.id) blAfterPermDel.backlinks `shouldBe` [srcUrl.id]

m71StorageUsageAndTrashRetentionSpec :: Spec
m71StorageUsageAndTrashRetentionSpec = describe "M71 Phase 1 storage usage summary and per-user trash auto-expiration" $ do
    it "reports accurate usage summary, lazily purges expired trash on trash list / creation / update quota, and supports per-user admin purge" $
        withTempDbPath "m71-trash-retention.sqlite3" $ \ dbPath -> do
            tightQuotas <- mustRight (mkUserStorageQuotas 2 10 4096)
            let cfg :: StorageConfig
                cfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = defaultJournalMode
                    , quotas        = tightQuotas
                    }

            (alice, bob, charlie, docActiveId, docOldId, docRecentId, bobOldId, charlieOldId) <-
                mustRight =<< withStorage cfg (\ h -> do
                    a <- seedUser h "m71-alice" "m71alice"
                    b <- seedUser h "m71-bob" "m71bob"
                    c <- seedUser h "m71-charlie" "m71charlie"
                    let t0 :: UTCTime
                        t0 = utcAt 2026 11 1 0 0 0 0
                        tOldTrash :: UTCTime
                        tOldTrash = utcAt 2026 11 10 0 0 0 0
                        tRecentTrash :: UTCTime
                        tRecentTrash = utcAt 2026 11 28 0 0 0 0
                    dAct <- seedDoc h a "m71-doc-act" t0 "Active" "Active body" Nothing []
                    dOld <- seedDoc h a "m71-doc-old" t0 "OldTrash" (Txt.replicate 200 "a") Nothing []
                    _ <- mustRight =<< softDeleteDocumentAt h a dOld.id tOldTrash
                    -- Alice now has 1 active + 1 trashed (= maxDocumentsPerUser 2)
                    bOld <- seedDoc h b "m71-bob-old" t0 "BobOld" "Bob trashed body" Nothing []
                    _ <- mustRight =<< softDeleteDocumentAt h b bOld.id tOldTrash
                    cOld <- seedDoc h c "m71-charlie-old" t0 "CharlieOld" "Charlie trashed body" Nothing []
                    _ <- mustRight =<< softDeleteDocumentAt h c cOld.id tOldTrash
                    -- Save preferences for Alice to verify preferences_bytes accounting
                    let prefReq :: UpdateUserPreferencesRequest
                        prefReq = UpdateUserPreferencesRequest
                            { preferences = emptyUserPreferencesPayload
                            , baseVersion = Nothing
                            }
                    _ <- mustRight =<< upsertUserPreferencesAt h a t0 prefReq
                    -- Verify summary before enabling retention
                    let tNow :: UTCTime
                        tNow = utcAt 2026 12 1 0 0 0 0
                    sumBefore <- mustRight =<< getUserStorageUsageSummaryAt h a tNow
                    nonNegativeIntValue sumBefore.activeDocuments `shouldBe` 1
                    nonNegativeIntValue sumBefore.trashedDocuments `shouldBe` 1
                    positiveIntValue sumBefore.maxDocumentsPerUser `shouldBe` 2
                    positiveIntValue sumBefore.maxRevisionsPerDocument `shouldBe` 10
                    positiveInt64Value sumBefore.maxTotalStorageBytesPerUser `shouldBe` 4096
                    sumBefore.trashRetentionDays `shouldBe` Nothing
                    nonNegativeInt64Value sumBefore.preferencesBytes `shouldSatisfy` (> 0)
                    nonNegativeInt64Value sumBefore.trashedBytes `shouldSatisfy` (> 0)
                    nonNegativeInt64Value sumBefore.totalBytes `shouldBe` (nonNegativeInt64Value sumBefore.activeBytes + nonNegativeInt64Value sumBefore.trashedBytes + nonNegativeInt64Value sumBefore.preferencesBytes)

                    -- Invalid retention values rejected at smart constructor boundary
                    mkTrashRetentionDays 0 `shouldSatisfy` isLeft
                    mkTrashRetentionDays 3651 `shouldSatisfy` isLeft

                    -- Enable 7-day retention for Alice: immediately purges 21-day-old dOld!
                    ret7 <- mustRight (mkTrashRetentionDays 7)
                    sumAfterEnable <- mustRight =<< updateUserTrashRetentionAt h a (Just ret7) tNow
                    fmap trashRetentionDaysValue sumAfterEnable.trashRetentionDays `shouldBe` Just 7
                    nonNegativeIntValue sumAfterEnable.activeDocuments `shouldBe` 1
                    nonNegativeIntValue sumAfterEnable.trashedDocuments `shouldBe` 0
                    nonNegativeInt64Value sumAfterEnable.trashedBytes `shouldBe` 0
                    exactAlice <- mustRight =<< runReadTx h (userStorageBytesInTx a)
                    exactAlice `shouldBe` nonNegativeInt64Value sumAfterEnable.totalBytes

                    -- Create a recent trashed doc (deleted Nov 28); at Dec 1 (3 days old) it is NOT expired
                    dRec <- seedDoc h a "m71-doc-rec" tRecentTrash "RecentTrash" "Keep for 7 days" Nothing []
                    _ <- mustRight =<< softDeleteDocumentAt h a dRec.id tRecentTrash
                    listStillThere <- mustRight =<< listDocumentsAt h a tNow defaultDocumentListQuery { status = StatusTrashed }
                    map (.id) listStillThere.documents `shouldBe` [dRec.id]

                    -- At Dec 5 00:00 (exactly 7 days after Nov 28 00:00), createDocumentAt hits doc limit 2,
                    -- lazily purges expired dRec inside the same transaction, and succeeds!
                    let tSevenDaysLater :: UTCTime
                        tSevenDaysLater = utcAt 2026 12 5 0 0 0 0
                    dNew <- seedDoc h a "m71-doc-new" tSevenDaysLater "NewAfterLazyPurge" "Created after expiry" Nothing []
                    dNew.id `shouldSatisfy` (/= dRec.id)
                    listAfterPurge <- mustRight =<< listDocumentsAt h a tSevenDaysLater defaultDocumentListQuery { status = StatusTrashed }
                    listAfterPurge.documents `shouldBe` []

                    -- Verify listDocumentsAt(StatusTrashed) lazily purges when retention expires
                    _ <- mustRight =<< softDeleteDocumentAt h a dNew.id tSevenDaysLater
                    let tEightDaysLater :: UTCTime
                        tEightDaysLater = utcAt 2026 12 13 0 0 0 0
                    listTrashedLazy <- mustRight =<< listDocumentsAt h a tEightDaysLater defaultDocumentListQuery { status = StatusTrashed }
                    listTrashedLazy.documents `shouldBe` []

                    -- Verify zero-op probe returns 0 when nothing is expired
                    purgedZero <- mustRight =<< purgeExpiredTrashForUserAt h a tEightDaysLater
                    purgedZero `shouldBe` 0

                    -- Verify updateDocumentAt byte-quota retry: when expired trash occupies storage bytes,
                    -- a positive-delta update lazily purges the expired trash and succeeds, whereas non-expired trash still blocks.
                    tightByteQuotas <- mustRight (mkUserStorageQuotas 10 2 1500)
                    let byteCfg :: StorageConfig
                        byteCfg = StorageConfig
                            { target        = StorageMemory
                            , busyTimeoutMs = defaultBusyTimeoutMs
                            , journalMode   = defaultJournalMode
                            , quotas        = tightByteQuotas
                            }
                    _ <- mustRight =<< withStorage byteCfg (\ hb -> do
                        u <- seedUser hb "m71-byte-u" "m71byteu"
                        _ <- mustRight =<< updateUserTrashRetentionAt hb u (Just ret7) t0
                        dKeep <- seedDoc hb u "m71-byte-keep" t0 "Keep" "base" Nothing []
                        dTrash <- seedDoc hb u "m71-byte-trash" t0 "Trash" (Txt.replicate 1000 "x") Nothing []
                        _ <- mustRight =<< softDeleteDocumentAt hb u dTrash.id t0
                        let bigUpdateReq :: UpdateDocumentRequest
                            bigUpdateReq = UpdateDocumentRequest
                                { title         = dKeep.title
                                , body          = DocumentBody (Txt.replicate 600 "y")
                                , format        = FormatMarkdown
                                , folder        = Nothing
                                , tags          = emptyTagSet
                                , isPinned      = Nothing
                                , baseRevision  = Just dKeep.revision
                                , baseUpdatedAt = Nothing
                                , revisionNote  = Nothing
                                , snapshotLabel = Nothing
                                }
                        -- Day 3: dTrash is NOT expired yet -> byte quota blocks update
                        eBlocked <- updateDocumentAt hb u dKeep.id (utcAt 2026 11 4 0 0 0 0) bigUpdateReq
                        eBlocked `shouldSatisfy` isUserQuotaExceeded
                        -- Day 8: dTrash IS expired -> update lazily purges dTrash and succeeds!
                        updated <- mustRight =<< updateDocumentAt hb u dKeep.id (utcAt 2026 11 9 0 0 0 0) bigUpdateReq
                        revisionNumberValue updated.revision `shouldBe` 2
                        -- Revision limit (maxRevisionsPerDocument = 2) still blocks a 3rd revision even with free bytes
                        eRevBlocked <- updateDocumentAt hb u dKeep.id (utcAt 2026 11 10 0 0 0 0)
                            bigUpdateReq
                                { body         = DocumentBody "small"
                                , baseRevision = Just updated.revision
                                }
                        eRevBlocked `shouldSatisfy` isUserQuotaExceeded
                        pure (Right ())
                        )

                    -- Configure Bob = 30 days (not yet expired at Nov 25, expired at Dec 15), Charlie = Nothing (disabled)
                    ret30 <- mustRight (mkTrashRetentionDays 30)
                    _ <- mustRight =<< updateUserTrashRetentionAt h b (Just ret30) (utcAt 2026 11 25 0 0 0 0)
                    purgedNov25 <- mustRight =<< purgeTrashedDocumentsByUserRetentionAt h (utcAt 2026 11 25 0 0 0 0)
                    purgedNov25 `shouldBe` 0
                    purgedDec15 <- mustRight =<< purgeTrashedDocumentsByUserRetentionAt h (utcAt 2026 12 15 0 0 0 0)
                    purgedDec15 `shouldBe` 1

                    -- Bob's trashed doc was purged and trashed_bytes became 0; Charlie's (disabled) survived!
                    bobSummary <- mustRight =<< getUserStorageUsageSummaryAt h b (utcAt 2026 12 15 0 0 0 0)
                    nonNegativeIntValue bobSummary.trashedDocuments `shouldBe` 0
                    nonNegativeInt64Value bobSummary.trashedBytes `shouldBe` 0
                    charlieSummary <- mustRight =<< getUserStorageUsageSummaryAt h c (utcAt 2026 12 15 0 0 0 0)
                    nonNegativeIntValue charlieSummary.trashedDocuments `shouldBe` 1

                    pure (Right (a, b, c, dAct.id, dOld.id, dRec.id, bOld.id, cOld.id))
                )
            alice `shouldSatisfy` (/= bob)
            bob `shouldSatisfy` (/= charlie)
            docActiveId `shouldSatisfy` (/= docOldId)
            docRecentId `shouldSatisfy` (/= bobOldId)
            charlieOldId `shouldSatisfy` (/= docActiveId)

withInMemory :: (StorageHandle -> IO ()) -> IO ()
withInMemory testBody = do
    eRes <- withStorage inMemoryStorageConfig (fmap Right . testBody)
    _ <- mustRight eRes
    pure ()

withTempDbPath :: String -> (OsPath -> IO a) -> IO a
withTempDbPath relFileName action = do
    tmpRoot <- DirOS.getTemporaryDirectory
    rawUuid <- UUID4.nextRandom
    -- UUID 文字列および相対テストファイル名から OsPath を生成するため encodeFS を使用する
    dirPart <- OS.encodeFS ("tamatsuzura-storage-test-" <> UUID.toString rawUuid)
    filePart <- OS.encodeFS relFileName
    let testDir :: OsPath
        testDir = tmpRoot OS.</> dirPart

        dbPath :: OsPath
        dbPath = testDir OS.</> filePart
    bracket
        (DirOS.createDirectoryIfMissing True testDir >> pure dbPath)
        (const (DirOS.removePathForcibly testDir))
        action

m75MigrationAndSetBasedSqlSpec :: Spec
m75MigrationAndSetBasedSqlSpec = describe "M75/M77 declarative migration table and set-based SQL (RF-DB-01 / RF-DB-03)" $ do
    it "keeps declarative schemaMigrations strictly monotonic and contiguous from minSupportedSchemaVersion + 1 to currentSchemaVersion" $ do
        let versions :: [Int]
            versions = map (\ (SchemaVersion v, _) -> v) schemaMigrations
        versions `shouldBe` [minSupportedSchemaVersion + 1 .. currentSchemaVersion]

    it "M93 Phase 1: losslessly migrates a real v19 DB (strict parent_revision_id CHECK) to v20 and supports pruning past revisions" $
        withTempDbPath "m93-migrate-v19-v20.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
                t0 :: UTCTime
                t0 = utcAt 2026 12 20 10 0 0 0
                t1 :: UTCTime
                t1 = utcAt 2026 12 20 10 5 0 0
                t2 :: UTCTime
                t2 = utcAt 2026 12 20 10 10 0 0
            docId <- mustRight (mkDocumentId "doc-v19-migrate")
            alice <- mustRight =<< withStorage cfg (\ storage -> do
                u <- seedUser storage "u-v19-alice" "v19_alice"
                _ <- seedDoc storage u (toText docId) t0 "v19 初版" "line 1\n" Nothing ["tag1"]
                t1Title <- mustRight (mkDocumentTitle "v19 第2版")
                t2Title <- mustRight (mkDocumentTitle "v19 第3版")
                lbl <- mustRight (mkSnapshotLabel "milestone")
                _ <- mustRight =<< updateDocumentAt storage u docId t1 UpdateDocumentRequest
                    { title         = t1Title
                    , body          = DocumentBody "line 1\nline 2\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Just lbl
                    }
                _ <- mustRight =<< updateDocumentAt storage u docId t2 UpdateDocumentRequest
                    { title         = t2Title
                    , body          = DocumentBody "line 1\nline 2\nline 3\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                pure (Right u))

            -- Rewrite document_revisions back to exact v19 strict CHECK constraint and PRAGMA user_version = 19
            dbPathStr <- OS.decodeFS dbPath
            SQLite.withConnection dbPathStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute_ conn "BEGIN IMMEDIATE"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions_v19 (\
                    \ id TEXT PRIMARY KEY NOT NULL CHECK (length(id) >= 1),\
                    \ document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL CHECK (revision >= 1),\
                    \ parent_revision_id TEXT,\
                    \ title TEXT NOT NULL,\
                    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
                    \ diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL CHECK (length(content_hash) = 64 AND content_hash NOT GLOB '*[^0-9a-f]*'),\
                    \ created_at INTEGER NOT NULL,\
                    \ snapshot_body TEXT,\
                    \ note TEXT,\
                    \ snapshot_label TEXT,\
                    \ added_lines INTEGER NOT NULL DEFAULT 0 CHECK (added_lines >= 0),\
                    \ removed_lines INTEGER NOT NULL DEFAULT 0 CHECK (removed_lines >= 0),\
                    \ CHECK ((revision = 1 AND parent_revision_id IS NULL) OR (revision > 1 AND parent_revision_id IS NOT NULL)),\
                    \ UNIQUE (document_id, revision),\
                    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
                    \ FOREIGN KEY (parent_revision_id) REFERENCES document_revisions_v19(id) DEFERRABLE INITIALLY DEFERRED\
                    \)"
                SQLite.execute_ conn
                    "INSERT INTO document_revisions_v19 SELECT * FROM document_revisions"
                SQLite.execute_ conn "DROP TABLE document_revisions"
                SQLite.execute_ conn "ALTER TABLE document_revisions_v19 RENAME TO document_revisions"
                SQLite.execute_ conn "PRAGMA user_version = 19"
                SQLite.execute_ conn "COMMIT"

            -- Opening with Storage triggers automatic v19 -> v20 migration
            _ <- mustRight =<< withStorage cfg (\ storage -> do
                pragmas <- mustRight =<< inspectStoragePragmas storage
                pragmas.userVersion `shouldBe` 20
                r1 <- mustRight (mkRevisionNumber 1)
                d1 <- mustRight =<< getDocumentRevision storage alice docId r1
                d1.body `shouldBe` DocumentBody "line 1\n"
                pruned <- mustRight =<< pruneDocumentRevisions storage alice docId PruneRevisionsRequest
                    { target       = PruneKeepLatest onePositiveInt
                    , baseRevision = Nothing
                    , dryRun       = False
                    }
                nonNegativeIntValue pruned.deletedCount `shouldBe` 2
                positiveIntValue pruned.remainingCount `shouldBe` 1
                nonNegativeIntValue pruned.deletedNamedSnapshotCount `shouldBe` 1
                revisionNumberValue pruned.oldestRemainingRevision `shouldBe` 3
                revisionNumberValue pruned.currentRevision `shouldBe` 3
                nonNegativeInt64Value pruned.freedBytes `shouldSatisfy` (> 0)
                pure (Right ()))

            SQLite.withConnection dbPathStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                fkRows <- SQLite.query_ conn "PRAGMA foreign_key_check" :: IO [(Text, Int, Text, Int)]
                fkRows `shouldBe` []
                icRows <- SQLite.query_ conn "PRAGMA integrity_check" :: IO [Only Text]
                icRows `shouldBe` [Only "ok"]
                ddlRows <- SQLite.query_ conn "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'document_revisions'" :: IO [Only Text]
                case ddlRows of
                    [Only ddl] -> do
                        ddl `shouldSatisfy` (not . Txt.isInfixOf "document_revisions_v20")
                        ddl `shouldSatisfy` (\ d -> Txt.isInfixOf "REFERENCES \"document_revisions\"(id)" d || Txt.isInfixOf "REFERENCES document_revisions(id)" d)
                    other -> expectationFailure ("Unexpected DDL rows: " <> show other)
                idxRows <- SQLite.query_ conn "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'document_revisions'" :: IO [Only Text]
                let idxNames :: [Text]
                    idxNames = map (\ (Only nm) -> nm) idxRows
                idxNames `shouldSatisfy` elem "idx_document_revisions_parent"
                idxNames `shouldSatisfy` elem "idx_document_revisions_checkpoint"
                idxNames `shouldSatisfy` elem "idx_document_revisions_snapshot_label"

    it "executes set-based batch mutations (60 docs x 10 tags) and set-based cursor LWW upsert accurately (RF-DB-03)" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "u-batch-alice" "batch_alice"
            bob   <- seedUser storage "u-batch-bob" "batch_bob"
            let t0 :: UTCTime
                t0 = utcAt 2026 12 15 10 0 0 0

                t1 :: UTCTime
                t1 = utcAt 2026 12 15 10 5 0 0

                tOld :: UTCTime
                tOld = utcAt 2026 12 15 9 55 0 0
            aliceDocs <- mapM
                (\ i -> seedDoc storage alice ("bdoc-" <> Txt.pack (show i)) t0 ("Doc " <> Txt.pack (show i)) "body\n" Nothing ["seed"])
                ([1 .. 60] :: [Int])
            bobDoc <- seedDoc storage bob "bdoc-bob" t0 "Bob Doc" "body\n" Nothing []

            let aliceIds :: [DocumentId]
                aliceIds = map (.id) aliceDocs
            addTags <- mustRight (mkTagSetFromTexts (map (\ i -> "t" <> Txt.pack (show i)) ([1 .. 10] :: [Int])))
            remTags <- mustRight (mkTagSetFromTexts ["t1", "t2", "seed"])

            -- Set-based BatchAddTags across 60 docs x 10 tags + 1 unowned skipped
            resAdd <- mustRight =<< batchMutateDocumentsAt storage alice t1 DocumentBatchRequest
                { documentIds = aliceIds <> [bobDoc.id]
                , action      = BatchAddTags addTags
                }
            resAdd.affectedCount `shouldBe` 60
            resAdd.skippedIds `shouldBe` [bobDoc.id]
            dFirst <- mustRight =<< getDocument storage alice (case aliceIds of { x : _ -> x; [] -> bobDoc.id })
            length (tagSetToList dFirst.tags) `shouldBe` 11

            -- Set-based BatchRemoveTags
            resRem <- mustRight =<< batchMutateDocumentsAt storage alice t1 DocumentBatchRequest
                { documentIds = aliceIds
                , action      = BatchRemoveTags remTags
                }
            resRem.affectedCount `shouldBe` 60
            dAfterRem <- mustRight =<< getDocument storage alice (case aliceIds of { x : _ -> x; [] -> bobDoc.id })
            length (tagSetToList dAfterRem.tags) `shouldBe` 8

            -- Set-based upsertUserCursorPositionsAt: owned insert, unowned skip, newer update, equal update, stale skip
            case aliceIds of
                (d1 : d2 : d3 : _) -> do
                    r1 <- mustRight =<< upsertUserCursorPositionsAt storage alice t0 BatchUpsertCursorsRequest
                        { cursors =
                            [ SyncedCursorPosition { documentId = d1, cursorOffset = 10, scrollTop = 20, updatedAt = t0 }
                            , SyncedCursorPosition { documentId = d2, cursorOffset = 30, scrollTop = 40, updatedAt = t0 }
                            , SyncedCursorPosition { documentId = bobDoc.id, cursorOffset = 50, scrollTop = 60, updatedAt = t0 }
                            ]
                        }
                    r1 `shouldBe` BatchUpsertCursorsResponse { appliedCount = clampNonNegativeInt 2, skippedCount = clampNonNegativeInt 1 }

                    r2 <- mustRight =<< upsertUserCursorPositionsAt storage alice t1 BatchUpsertCursorsRequest
                        { cursors =
                            [ SyncedCursorPosition { documentId = d1, cursorOffset = 99, scrollTop = 88, updatedAt = tOld }
                            , SyncedCursorPosition { documentId = d2, cursorOffset = 77, scrollTop = 66, updatedAt = t1 }
                            , SyncedCursorPosition { documentId = d3, cursorOffset = 12, scrollTop = 34, updatedAt = t1 }
                            ]
                        }
                    r2 `shouldBe` BatchUpsertCursorsResponse { appliedCount = clampNonNegativeInt 2, skippedCount = clampNonNegativeInt 1 }

                    listed <- mustRight =<< listUserCursorPositions storage alice
                    let byId :: Map.Map DocumentId SyncedCursorPosition
                        byId = Map.fromList (map (\ c -> (c.documentId, c)) listed.cursors)
                    fmap (.cursorOffset) (Map.lookup d1 byId) `shouldBe` Just 10
                    fmap (.cursorOffset) (Map.lookup d2 byId) `shouldBe` Just 77
                    fmap (.cursorOffset) (Map.lookup d3 byId) `shouldBe` Just 12
                    Map.lookup bobDoc.id byId `shouldBe` Nothing
                _ -> fail "Expected at least 3 seeded documents"

    it "verifies M77 Phase 1 StorageTx helpers (txQueryOptional, withOptimisticRetry) and structured QuotaKind errors (RF-SRV-01, RF-SRV-05)" $ do
        -- txQueryOptional returns Nothing / Just / CorruptedData on 0 / 1 / 2+ rows
        withInMemory $ \ storage -> do
            alice <- seedUser storage "u-m77-a" "m77_alice"
            _ <- seedUser storage "u-m77-b" "m77_bob"
            rNone <- mustRight =<< runReadTx storage
                (txQueryOptional "missing" "SELECT id FROM users WHERE id = ?" (Only ("none" :: Text)) :: StorageTx 'ReadOnly (Maybe (Only Text)))
            rNone `shouldBe` Nothing
            rOne <- mustRight =<< runReadTx storage
                (txQueryOptional "single" "SELECT id FROM users WHERE id = ?" (Only (toText alice)) :: StorageTx 'ReadOnly (Maybe (Only Text)))
            rOne `shouldBe` Just (Only (toText alice))
            rDup <- runReadTx storage
                (txQueryOptional "all users" "SELECT id FROM users WHERE id <> ?" (Only ("" :: Text)) :: StorageTx 'ReadOnly (Maybe (Only Text)))
            rDup `shouldSatisfy` isCorruptedData

        -- QuotaKind structured error mapping and internal error predicate
        (storageErrorToApiError (UserQuotaExceeded (QuotaDocumentsPerUser 100))).code `shouldBe` ErrPayloadTooLarge
        (storageErrorToApiError (UserQuotaExceeded (QuotaRevisionsPerDocument 50))).code `shouldBe` ErrPayloadTooLarge
        (storageErrorToApiError (UserQuotaExceeded (QuotaTotalStorageBytes 1024))).code `shouldBe` ErrPayloadTooLarge
        (storageErrorToApiError (UserQuotaExceeded (QuotaPreferencesBytes 300 256))).code `shouldBe` ErrPayloadTooLarge
        (storageErrorToApiError (UserQuotaExceeded (QuotaTemplatesPerUser 100))).code `shouldBe` ErrPayloadTooLarge
        isInternalStorageError (UserQuotaExceeded (QuotaDocumentsPerUser 100)) `shouldBe` False
        isInternalStorageError (UnsupportedSchemaVersion 99 18) `shouldBe` True
        isInternalStorageError (CorruptedData "bad") `shouldBe` True
        isInternalStorageError (SqliteOperationError "busy") `shouldBe` True
        isInternalStorageError (StoragePoolTimeout 50) `shouldBe` True

        -- withOptimisticRetry retries on RevisionConflict only when allowRetry=True and falls back when exhausted
        r1 <- mustRight (mkRevisionNumber 1)
        r2 <- mustRight (mkRevisionNumber 2)
        docId <- mustRight (mkDocumentId "retry-doc")
        attemptsRef <- newIORef (0 :: Int)
        resRetryOk <- withOptimisticRetry True 3
            ( do
                n <- atomicModifyIORef' attemptsRef (\ c -> (c + 1, c + 1))
                if n < 2
                    then pure (Left (RevisionConflict docId r1 r2))
                    else pure (Right ("ok" :: Text))
            )
            (pure (Right "fallback"))
        resRetryOk `shouldBe` Right "ok"
        readIORef attemptsRef >>= (`shouldBe` 2)

        attemptsExhaust <- newIORef (0 :: Int)
        resFallback <- withOptimisticRetry True 2
            ( do
                _ <- atomicModifyIORef' attemptsExhaust (\ c -> (c + 1, c + 1))
                pure (Left (RevisionConflict docId r1 r2))
            )
            (pure (Right ("locked-fallback" :: Text)))
        resFallback `shouldBe` Right "locked-fallback"
        readIORef attemptsExhaust >>= (`shouldBe` 2)

        resNoRetry <- withOptimisticRetry False 3
            (pure (Left (RevisionConflict docId r1 r2) :: Either StorageError Text))
            (pure (Right "locked-fallback"))
        resNoRetry `shouldBe` Left (RevisionConflict docId r1 r2)

m77SchemaOverhaulSpec :: Spec
m77SchemaOverhaulSpec = describe "M77 Phase 2: Option B FTS5, structured rate limits, DB constraints/indexes, Unix us timestamps, and RF-DB-07 accounting & template cascades" $ do
    it "uses Option B external-content FTS5 without document_fts_map, detects FTS corruption via checkDatabaseIntegrity, and repairs via rebuildFtsIndexInTx (RF-DB-04)" $
        withTempDbPath "m77-fts-option-b.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (alice, bob, docA) <- mustRight =<< withStorage cfg (\ h -> do
                a <- seedUser h "m77-fts-a" "m77_fts_alice"
                b <- seedUser h "m77-fts-b" "m77_fts_bob"
                dA <- seedDoc h a "m77-fts-doc-a" (utcAt 2026 12 18 10 0 0 0) "星雲ガイド" "外宇宙の観測記録 Starlight" (Just "astro/deep") ["space"]
                _ <- seedDoc h b "m77-fts-doc-b" (utcAt 2026 12 18 10 1 0 0) "星雲ガイド" "Starlight Bob Secret" (Just "astro/deep") ["space"]
                pure (Right (a, b, dA)))

            dbStr <- OS.decodeFS dbPath
            -- 1. document_fts_map & auth_rate_limits do NOT exist; auth_backoff_limits & auth_burst_limits DO exist
            tableNames <- SQLite.withConnection dbStr $ \ conn -> do
                rows <- SQLite.query_ conn "SELECT name FROM sqlite_master WHERE type = 'table'" :: IO [Only Text]
                pure (Set.fromList [n | Only n <- rows])
            Set.member "document_fts_map" tableNames `shouldBe` False
            Set.member "auth_rate_limits" tableNames `shouldBe` False
            Set.member "auth_backoff_limits" tableNames `shouldBe` True
            Set.member "auth_burst_limits" tableNames `shouldBe` True
            Set.member "documents_fts" tableNames `shouldBe` True

            -- 2. Folder-only update (via renameFolder) updates folder search without breaking external-content FTS5
            fromF <- mustRight (mkFolderPath "astro")
            toF <- mustRight (mkFolderPath "cosmos")
            _ <- mustRight =<< withStorage cfg (\ h -> renameFolder h alice RenameFolderRequest { fromFolder = fromF, toFolder = toF })
            qCosmos <- mustSearchQuery "cosmos"
            resCosmos <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCosmos })
            map (.id) resCosmos.documents `shouldBe` [docA.id]
            -- Bob's folder was not renamed and Alice's search never leaks Bob's document
            qStar <- mustSearchQuery "starlight"
            resAliceStar <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qStar })
            map (.id) resAliceStar.documents `shouldBe` [docA.id]
            resBobStar <- mustRight =<< withStorage cfg (\ h -> listDocuments h bob defaultDocumentListQuery { search = Just qStar })
            map (\ s -> toText s.id) resBobStar.documents `shouldBe` ["m77-fts-doc-b"]

            -- 3. checkDatabaseIntegrity passes cleanly; deliberate FTS5 corruption is caught and repaired by rebuildFtsIndexInTx
            repClean <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            repClean.isOk `shouldBe` True
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "INSERT INTO documents_fts (documents_fts) VALUES ('delete-all')"
            repCorrupt <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            repCorrupt.isOk `shouldBe` False
            repCorrupt.messages `shouldSatisfy` any (Txt.isInfixOf "documents_fts integrity-check failed")
            rebuiltCnt <- mustRight =<< withStorage cfg (`runImmediateTx` rebuildFtsIndexInTx)
            rebuiltCnt `shouldBe` 2
            repFixed <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            repFixed.isOk `shouldBe` True

    it "enforces v19 DB constraints, composite FKs, deduped/optimal indexes, and INTEGER Unix microsecond timestamps (RF-DB-06)" $
        withTempDbPath "m77-constraints.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (alice, bob, docA) <- mustRight =<< withStorage cfg (\ h -> do
                a <- seedUser h "m77-c-alice" "m77_c_alice"
                b <- seedUser h "m77-c-bob" "m77_c_bob"
                dA <- seedDoc h a "m77-c-doc-a" (utcAt 2026 12 18 11 0 0 0) "Constraint Test" "Body" Nothing []
                pure (Right (a, b, dA)))

            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                -- 1. Timestamps are stored as INTEGER
                [Only createdType] <- SQLite.query conn "SELECT typeof(created_at) FROM documents WHERE id = ?" (Only (toText docA.id)) :: IO [Only Text]
                createdType `shouldBe` "integer"

                -- 2. Redundant indexes removed; optimal indexes present
                idxRows <- SQLite.query_ conn "SELECT name FROM sqlite_master WHERE type = 'index' AND sql IS NOT NULL" :: IO [Only Text]
                let idxSet :: Set Text
                    idxSet = Set.fromList [n | Only n <- idxRows]
                Set.member "idx_document_shares_token" idxSet `shouldBe` False
                Set.member "idx_documents_owner_deleted_updated" idxSet `shouldBe` False
                Set.member "idx_documents_owner_folder" idxSet `shouldBe` False
                Set.member "idx_sessions_user_id" idxSet `shouldBe` False
                Set.member "idx_sessions_session_id" idxSet `shouldBe` False
                Set.member "idx_documents_active_pinned_updated" idxSet `shouldBe` True
                Set.member "idx_documents_trashed_deleted" idxSet `shouldBe` True
                Set.member "idx_documents_owner_deleted_folder" idxSet `shouldBe` True
                Set.member "idx_sessions_user_expires" idxSet `shouldBe` True
                Set.member "idx_document_tags_owner_tag_lower" idxSet `shouldBe` True
                Set.member "idx_document_tags_owner_tag" idxSet `shouldBe` True
                Set.member "idx_auth_backoff_limits_username" idxSet `shouldBe` True
                Set.member "idx_auth_backoff_limits_ip_bucket" idxSet `shouldBe` True
                Set.member "idx_auth_burst_limits_username" idxSet `shouldBe` True
                Set.member "idx_auth_burst_limits_ip_bucket" idxSet `shouldBe` True

                -- 2b. Verify partial-index DELETE query plans in RateLimit.hs use SEARCH ... USING INDEX (RF-DB-05)
                let assertUsesIndex :: SQLite.Query -> Text -> IO ()
                    assertUsesIndex q expectedIdx = do
                        planRows <- SQLite.query_ conn ("EXPLAIN QUERY PLAN " <> q) :: IO [(Int, Int, Int, Text)]
                        let details :: [Text]
                            details = map (\ (_, _, _, d) -> d) planRows
                        details `shouldSatisfy` any (Txt.isInfixOf ("USING INDEX " <> expectedIdx))
                assertUsesIndex
                    "DELETE FROM auth_backoff_limits WHERE ip_bucket = '203.0.113.1' AND ip_bucket <> ''"
                    "idx_auth_backoff_limits_ip_bucket"
                assertUsesIndex
                    "DELETE FROM auth_burst_limits WHERE ip_bucket = '203.0.113.1' AND ip_bucket <> ''"
                    "idx_auth_burst_limits_ip_bucket"
                assertUsesIndex
                    "DELETE FROM auth_backoff_limits WHERE username = 'alice' AND username <> ''"
                    "idx_auth_backoff_limits_username"
                assertUsesIndex
                    "DELETE FROM auth_burst_limits WHERE username = 'alice' AND username <> ''"
                    "idx_auth_burst_limits_username"

                -- 3. Trashed + pinned CHECK constraint rejects invalid row
                let tsUs :: Int64
                    tsUs = utcTimeToUnixMicros (utcAt 2026 12 18 11 5 0 0)
                eTrashPin <- try
                    (SQLite.execute conn "UPDATE documents SET deleted_at = ?, is_pinned = 1 WHERE id = ?" (tsUs, toText docA.id))
                    :: IO (Either SQLite.SQLError ())
                eTrashPin `shouldSatisfy` isLeft

                -- 4. sessions CHECK constraints reject expires_at <= created_at and non-hex token_hash
                eSessBadExp <- try
                    ( SQLite.execute conn
                        "INSERT INTO sessions (token_hash, session_id, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                        \ VALUES (?, 'sid-bad-exp', ?, 'csrf-token', ?, ?, ?)"
                        (Txt.replicate 64 "a", toText alice, tsUs, tsUs, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eSessBadExp `shouldSatisfy` isLeft
                eSessBadHash <- try
                    ( SQLite.execute conn
                        "INSERT INTO sessions (token_hash, session_id, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                        \ VALUES ('not-hex', 'sid-bad-hash', ?, 'csrf-token', ?, ?, ?)"
                        (toText alice, tsUs, tsUs + 1000, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eSessBadHash `shouldSatisfy` isLeft

                -- 5. document_links exclusivity CHECK and partial UNIQUE indexes
                eLinkBothNull <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, NULL, NULL, 's')"
                        (toText docA.id, toText alice)
                    ) :: IO (Either SQLite.SQLError ())
                eLinkBothNull `shouldSatisfy` isLeft
                eLinkBothSet <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, 't1', 'title', 's')"
                        (toText docA.id, toText alice)
                    ) :: IO (Either SQLite.SQLError ())
                eLinkBothSet `shouldSatisfy` isLeft
                SQLite.execute conn
                    "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                    \ VALUES (?, ?, 't1', NULL, 's1')"
                    (toText docA.id, toText alice)
                eLinkDupId <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, 't1', NULL, 's2')"
                        (toText docA.id, toText alice)
                    ) :: IO (Either SQLite.SQLError ())
                eLinkDupId `shouldSatisfy` isLeft

                -- 6. JSON validity CHECK constraints on user_preferences and document_templates
                eBadPrefJson <- try
                    ( SQLite.execute conn
                        "INSERT INTO user_preferences (user_id, preferences_json, version, updated_at)\
                        \ VALUES (?, 'not-json', 1, ?)"
                        (toText alice, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eBadPrefJson `shouldSatisfy` isLeft
                eBadPrefArray <- try
                    ( SQLite.execute conn
                        "INSERT INTO user_preferences (user_id, preferences_json, version, updated_at)\
                        \ VALUES (?, '[]', 1, ?)"
                        (toText alice, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eBadPrefArray `shouldSatisfy` isLeft
                eBadTplTags <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_templates (id, owner_id, name, title_template, body_template, format, folder, tags_json, created_at, updated_at)\
                        \ VALUES ('tpl-bad', ?, 'n', '', '', 'markdown', NULL, '{}', ?, ?)"
                        (toText alice, tsUs, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eBadTplTags `shouldSatisfy` isLeft

                -- 7. Composite FK rejects cross-owner inserts on document_tags, document_links, document_shares, user_cursor_positions
                eCrossTag <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_tags (document_id, owner_id, tag) VALUES (?, ?, 'x')"
                        (toText docA.id, toText bob)
                    ) :: IO (Either SQLite.SQLError ())
                eCrossTag `shouldSatisfy` isLeft
                eCrossLink <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, 't2', NULL, 's')"
                        (toText docA.id, toText bob)
                    ) :: IO (Either SQLite.SQLError ())
                eCrossLink `shouldSatisfy` isLeft
                eCrossShare <- try
                    ( SQLite.execute conn
                        "INSERT INTO document_shares (document_id, owner_id, token, expires_at, passcode_hash, created_at, updated_at)\
                        \ VALUES (?, ?, ?, NULL, NULL, ?, ?)"
                        (toText docA.id, toText bob, Txt.replicate 43 "s", tsUs, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eCrossShare `shouldSatisfy` isLeft
                eCrossCursor <- try
                    ( SQLite.execute conn
                        "INSERT INTO user_cursor_positions (user_id, document_id, cursor_offset, scroll_top, updated_at)\
                        \ VALUES (?, ?, 0, 0, ?)"
                        (toText bob, toText docA.id, tsUs)
                    ) :: IO (Either SQLite.SQLError ())
                eCrossCursor `shouldSatisfy` isLeft

    it "accounts for links, revision metadata, and templates in user_storage_usage with 0 drift and cascades folder/tag renames & deletes into templates (RF-DB-07)" $
        withTempDbPath "m77-rf-db-07.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
                assertZeroDrift :: StorageHandle -> UserId -> IO UserStorageUsage
                assertZeroDrift h uid = do
                    u <- mustRight =<< getUserStorageUsage h uid
                    exact <- mustRight =<< runReadTx h (computeExactUserStorageBytesInTx uid)
                    fast <- mustRight =<< runReadTx h (userStorageBytesInTx uid)
                    totalStorageBytes u `shouldBe` exact
                    fast `shouldBe` exact
                    rep <- mustRight =<< recalculateStorageUsage h
                    rep.driftedDocumentCount `shouldBe` 0
                    rep.driftedUserCount `shouldBe` 0
                    pure u

            mustRight =<< withStorage cfg (\ h -> do
                alice <- seedUser h "m77-u-alice" "m77_u_alice"
                let t0 :: UTCTime
                    t0 = utcAt 2026 12 18 12 0 0 0
                    t1 :: UTCTime
                    t1 = utcAt 2026 12 18 12 1 0 0
                    t2 :: UTCTime
                    t2 = utcAt 2026 12 18 12 2 0 0

                -- 1. Create document with revisionNote, snapshotLabel, and wiki-links
                docId <- mustRight (mkDocumentId "m77-doc-links")
                docTitle <- mustRight (mkDocumentTitle "リンク検証")
                initNote <- mustRight (mkRevisionNote "初回メモです")
                initLabel <- mustRight (mkSnapshotLabel "初稿")
                fWork <- mustRight (mkFolderPath "work/drafts")
                docTags <- mustRight (mkTagSetFromTexts ["alpha", "beta"])
                doc1 <- mustRight =<< createDocumentAt h alice docId t0 CreateDocumentRequest
                    { title         = docTitle
                    , body          = DocumentBody "参照: [[設定資料]] と [[登場人物]]"
                    , format        = FormatMarkdown
                    , folder        = Just fWork
                    , tags          = docTags
                    , isPinned      = False
                    , revisionNote  = Just initNote
                    , snapshotLabel = Just initLabel
                    }
                u1 <- assertZeroDrift h alice
                u1.activeBytes `shouldSatisfy` (> 0)

                -- 2. updateRevisionMetadata grows & shrinks bytes accurately
                bigNote <- mustRight (mkRevisionNote (Txt.replicate 200 "注"))
                bigLabel <- mustRight (mkSnapshotLabel "拡大ラベル")
                rev1 <- mustRight (mkRevisionNumber 1)
                _ <- mustRight =<< updateRevisionMetadata h alice doc1.id rev1 UpdateRevisionMetadataRequest
                    { note          = Just bigNote
                    , snapshotLabel = Just bigLabel
                    }
                uAfterMetaGrow <- assertZeroDrift h alice
                uAfterMetaGrow.activeBytes `shouldSatisfy` (> u1.activeBytes)

                _ <- mustRight =<< updateRevisionMetadata h alice doc1.id rev1 UpdateRevisionMetadataRequest
                    { note          = Nothing
                    , snapshotLabel = Nothing
                    }
                uAfterMetaClear <- assertZeroDrift h alice
                uAfterMetaClear.activeBytes `shouldSatisfy` (< u1.activeBytes)

                -- 3. Updating body to add/remove links keeps document_links bytes exact
                _ <- mustRight =<< updateDocumentAt h alice doc1.id t1 UpdateDocumentRequest
                    { title         = doc1.title
                    , body          = DocumentBody "リンク削除済み"
                    , format        = FormatMarkdown
                    , folder        = doc1.folder
                    , tags          = doc1.tags
                    , isPinned      = Nothing
                    , baseRevision  = Just doc1.revision
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                _ <- assertZeroDrift h alice
                _ <- mustRight =<< restoreDocumentRevisionAt h alice doc1.id rev1 t2 defaultRestoreRevisionRequest
                _ <- assertZeroDrift h alice

                -- 4. Templates create / update / delete update templates_bytes and appear in StorageUsageResponse.preferencesBytes + totalBytes
                tpl1Id <- mustRight (mkTemplateId "m77-tpl-1")
                tpl2Id <- mustRight (mkTemplateId "m77-tpl-2")
                tplName1 <- mustRight (mkTemplateName "小説下書き")
                tplName2 <- mustRight (mkTemplateName "議事録")
                tplTitlePat <- mustRight (mkTemplateTitlePattern "{{date}} タイトル")
                tplBody1 <- mustRight (mkTemplateBody "# 見出し\nテンプレート本文")
                fSub <- mustRight (mkFolderPath "work/drafts/sub")
                tTags1 <- mustRight (mkTagSetFromTexts ["alpha", "keep"])
                tTags2 <- mustRight (mkTagSetFromTexts ["alpha", "gamma"])
                _ <- mustRight =<< createTemplateAt h alice tpl1Id t0 UpsertTemplateRequest
                    { name          = tplName1
                    , titleTemplate = tplTitlePat
                    , bodyTemplate  = tplBody1
                    , format        = FormatMarkdown
                    , folder        = Just fSub
                    , tags          = tTags1
                    }
                _ <- mustRight =<< createTemplateAt h alice tpl2Id t1 UpsertTemplateRequest
                    { name          = tplName2
                    , titleTemplate = emptyTemplateTitlePattern
                    , bodyTemplate  = emptyTemplateBody
                    , format        = FormatPlainText
                    , folder        = Just fWork
                    , tags          = tTags2
                    }
                uWithTpls <- assertZeroDrift h alice
                uWithTpls.templatesBytes `shouldSatisfy` (> 0)
                sumResp <- mustRight =<< getUserStorageUsageSummaryAt h alice t2
                nonNegativeInt64Value sumResp.preferencesBytes `shouldBe` (uWithTpls.preferencesBytes + uWithTpls.templatesBytes)
                nonNegativeInt64Value sumResp.totalBytes `shouldBe`
                    (nonNegativeInt64Value sumResp.activeBytes + nonNegativeInt64Value sumResp.trashedBytes + nonNegativeInt64Value sumResp.preferencesBytes)

                -- 5. renameFolder cascades into templates (both exact & subfolder) with 0 drift
                fFrom <- mustRight (mkFolderPath "work/drafts")
                fTo <- mustRight (mkFolderPath "projects/novels")
                _ <- mustRight =<< renameFolder h alice RenameFolderRequest { fromFolder = fFrom, toFolder = fTo }
                tplsAfterRenF <- mustRight =<< listTemplates h alice
                let tplFolderMap :: Map.Map Text (Maybe Text)
                    tplFolderMap = Map.fromList (map (\ t -> (toText t.id, fmap toText t.folder)) tplsAfterRenF.templates)
                Map.lookup "m77-tpl-1" tplFolderMap `shouldBe` Just (Just "projects/novels/sub")
                Map.lookup "m77-tpl-2" tplFolderMap `shouldBe` Just (Just "projects/novels")
                _ <- assertZeroDrift h alice

                -- 6. renameTag cascades & deduplicates template tags_json with 0 drift
                tagAlpha <- mustRight (mkTag "alpha")
                tagGamma <- mustRight (mkTag "gamma")
                _ <- mustRight =<< renameTag h alice RenameTagRequest { fromTag = tagAlpha, toTag = tagGamma }
                tplsAfterRenT <- mustRight =<< listTemplates h alice
                let tplTagMap :: Map.Map Text [Text]
                    tplTagMap = Map.fromList (map (\ t -> (toText t.id, map toText (tagSetToList t.tags))) tplsAfterRenT.templates)
                Map.lookup "m77-tpl-1" tplTagMap `shouldBe` Just ["gamma", "keep"]
                Map.lookup "m77-tpl-2" tplTagMap `shouldBe` Just ["gamma"]
                _ <- assertZeroDrift h alice

                -- 7. deleteTag removes tag from templates with 0 drift
                _ <- mustRight =<< deleteTag h alice tagGamma
                tplsAfterDelT <- mustRight =<< listTemplates h alice
                let tplTagMap2 :: Map.Map Text [Text]
                    tplTagMap2 = Map.fromList (map (\ t -> (toText t.id, map toText (tagSetToList t.tags))) tplsAfterDelT.templates)
                Map.lookup "m77-tpl-1" tplTagMap2 `shouldBe` Just ["keep"]
                Map.lookup "m77-tpl-2" tplTagMap2 `shouldBe` Just []
                _ <- assertZeroDrift h alice

                -- 8. deleteFolderAt clears template folder references to Nothing with 0 drift
                _ <- mustRight =<< deleteFolderAt h alice t2 DeleteFolderRequest { folder = fTo, mode = FolderDeleteMoveToRoot }
                tplsAfterDelF <- mustRight =<< listTemplates h alice
                map (.folder) tplsAfterDelF.templates `shouldBe` [Nothing, Nothing]
                _ <- assertZeroDrift h alice

                -- 9. Deleting both templates returns templates_bytes to 0
                () <- mustRight =<< deleteTemplate h alice tpl1Id
                () <- mustRight =<< deleteTemplate h alice tpl2Id
                uAfterTplDel <- assertZeroDrift h alice
                uAfterTplDel.templatesBytes `shouldBe` 0

                -- 10. Tight byte quota blocks oversized template creation and oversized revision metadata update
                tightQ <- mustRight (mkUserStorageQuotas 100 100 1024)
                let tightCfg :: StorageConfig
                    tightCfg = StorageConfig
                        { target        = StorageMemory
                        , busyTimeoutMs = defaultBusyTimeoutMs
                        , journalMode   = defaultJournalMode
                        , quotas        = tightQ
                        }
                _ <- mustRight =<< withStorage tightCfg (\ ht -> do
                    uT <- seedUser ht "m77-tight-u" "m77_tight_u"
                    dT <- seedDoc ht uT "m77-tight-doc" t0 "Title" (Txt.replicate 900 "a") Nothing []
                    bigTplBody <- mustRight (mkTemplateBody (Txt.replicate 300 "b"))
                    eTplOver <- createTemplateAt ht uT tpl1Id t0 UpsertTemplateRequest
                        { name          = tplName1
                        , titleTemplate = emptyTemplateTitlePattern
                        , bodyTemplate  = bigTplBody
                        , format        = FormatMarkdown
                        , folder        = Nothing
                        , tags          = emptyTagSet
                        }
                    eTplOver `shouldSatisfy` isUserQuotaExceeded
                    hugeNote <- mustRight (mkRevisionNote (Txt.replicate 300 "n"))
                    eMetaOver <- updateRevisionMetadata ht uT dT.id rev1 UpdateRevisionMetadataRequest
                        { note          = Just hugeNote
                        , snapshotLabel = Nothing
                        }
                    eMetaOver `shouldSatisfy` isUserQuotaExceeded
                    pure (Right ())
                    )
                pure (Right ()))

    it "supports M80 RF-API-05 storage operations: createDocumentWithIdempotencyStatus, getTemplate isolation, and updateUserTrashRetentionResultAt" $
        mustRight =<< withStorage inMemoryStorageConfig (\ h -> do
            alice <- seedUser h "m80-alice" "m80_alice"
            bob   <- seedUser h "m80-bob" "m80_bob"

            -- 1. createDocumentWithIdempotencyStatus distinguishes initial creation (True) vs replay (False)
            (doc1, created1) <- mustRight =<< createDocumentWithIdempotencyStatus h alice (Just "idem-m80-1") defaultCreateDocumentRequest
            created1 `shouldBe` True
            (doc1Replay, created2) <- mustRight =<< createDocumentWithIdempotencyStatus h alice (Just "idem-m80-1") defaultCreateDocumentRequest
            created2 `shouldBe` False
            doc1Replay `shouldBe` doc1
            -- Same key for a different owner creates a fresh document
            (bobDoc, bobCreated) <- mustRight =<< createDocumentWithIdempotencyStatus h bob (Just "idem-m80-1") defaultCreateDocumentRequest
            bobCreated `shouldBe` True
            bobDoc.id `shouldSatisfy` (/= doc1.id)

            -- 2. getTemplate returns owned template and enforces strict owner isolation
            let t0 :: UTCTime
                t0 = utcAt 2026 12 10 0 0 0 0
                tNow :: UTCTime
                tNow = utcAt 2026 12 20 0 0 0 0
            tplId <- mustRight (mkTemplateId "m80-tpl-1")
            tplName <- mustRight (mkTemplateName "M80 テンプレ")
            tplBody <- mustRight (mkTemplateBody "# M80")
            createdTpl <- mustRight =<< createTemplateAt h alice tplId t0 UpsertTemplateRequest
                { name          = tplName
                , titleTemplate = emptyTemplateTitlePattern
                , bodyTemplate  = tplBody
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                }
            fetchedTpl <- mustRight =<< getTemplate h alice tplId
            fetchedTpl `shouldBe` createdTpl
            getTemplate h bob tplId `shouldReturnEq` Left (TemplateNotFound tplId)
            missingTplId <- mustRight (mkTemplateId "m80-tpl-missing")
            getTemplate h alice missingTplId `shouldReturnEq` Left (TemplateNotFound missingTplId)

            -- 3. updateUserTrashRetentionResultAt reports exact purged_count and updated retention
            oldDoc <- seedDoc h alice "m80-old-trash" t0 "Old Trash" "body" Nothing []
            _ <- mustRight =<< softDeleteDocumentAt h alice oldDoc.id t0
            ret7 <- mustRight (mkTrashRetentionDays 7)
            resEnable <- mustRight =<< updateUserTrashRetentionResultAt h alice (Just ret7) tNow
            resEnable `shouldBe` TrashRetentionResponse
                { trashRetentionDays = Just ret7
                , purgedCount        = clampNonNegativeInt 1
                }
            resDisable <- mustRight =<< updateUserTrashRetentionResultAt h alice Nothing tNow
            resDisable `shouldBe` TrashRetentionResponse
                { trashRetentionDays = Nothing
                , purgedCount        = clampNonNegativeInt 0
                }
            pure (Right ()))

m80CursorPaginationAndBacklinksSpec :: Spec
m80CursorPaginationAndBacklinksSpec = describe "M80 Phase 2 (RF-API-06): Cursor pagination and backlinks truncation" $ do
    it "encodes and decodes document and revision cursors across all sort orders and rejects tampered payloads" $ do
        docId1 <- mustRight (mkDocumentId "doc-cur-1")
        docId2 <- mustRight (mkDocumentId "doc-cur-2")
        rev3 <- mustRight (mkRevisionNumber 3)
        let baseKey :: DocumentCursorKey
            baseKey = DocumentCursorKey
                { isPinned   = 1
                , updatedAt  = 1766200000123456
                , createdAt  = 1766100000654321
                , titleLower = "日本語テスト alpha"
                , deletedAt  = Just 1766250000000000
                , docId      = docId1
                }
            allSorts :: [DocumentSortOrder]
            allSorts = [minBound .. maxBound]

        forM_ allSorts $ \ sortOrd -> do
            cur <- mustRight (encodeDocumentCursor sortOrd baseKey)
            decoded <- mustRight (decodeDocumentCursor sortOrd cur)
            decoded.isPinned `shouldBe` baseKey.isPinned
            decoded.docId `shouldBe` baseKey.docId
            case sortOrd of
                SortUpdatedDesc -> decoded.updatedAt `shouldBe` baseKey.updatedAt
                SortUpdatedAsc  -> decoded.updatedAt `shouldBe` baseKey.updatedAt
                SortCreatedDesc -> decoded.createdAt `shouldBe` baseKey.createdAt
                SortCreatedAsc  -> decoded.createdAt `shouldBe` baseKey.createdAt
                SortTitleAsc    -> do
                    decoded.titleLower `shouldBe` baseKey.titleLower
                    decoded.updatedAt `shouldBe` baseKey.updatedAt
                SortTitleDesc   -> do
                    decoded.titleLower `shouldBe` baseKey.titleLower
                    decoded.updatedAt `shouldBe` baseKey.updatedAt
                SortDeletedDesc -> do
                    decoded.deletedAt `shouldBe` baseKey.deletedAt
                    decoded.updatedAt `shouldBe` baseKey.updatedAt
                SortDeletedAsc  -> do
                    decoded.deletedAt `shouldBe` baseKey.deletedAt
                    decoded.updatedAt `shouldBe` baseKey.updatedAt

        -- SortDeletedDesc / SortDeletedAsc round-trip with deletedAt = Nothing (active docs in StatusAll)
        let activeKey :: DocumentCursorKey
            activeKey = baseKey { isPinned = 0, deletedAt = Nothing }
        forM_ [SortDeletedDesc, SortDeletedAsc] $ \ sortOrd -> do
            cur <- mustRight (encodeDocumentCursor sortOrd activeKey)
            decoded <- mustRight (decodeDocumentCursor sortOrd cur)
            decoded.deletedAt `shouldBe` Nothing
            decoded.updatedAt `shouldBe` activeKey.updatedAt

        -- Revision cursor round-trip and wrong-document / wrong-kind rejection
        revCur <- mustRight (encodeRevisionCursor docId1 rev3)
        decodeRevisionCursor docId1 revCur `shouldBe` Right rev3
        decodeRevisionCursor docId2 revCur `shouldSatisfy` isInvalidCursorVal
        decodeDocumentCursor SortUpdatedDesc revCur `shouldSatisfy` isInvalidCursorVal

        -- Document cursor sort mismatch & wrong kind on revision decoder
        docCurUpd <- mustRight (encodeDocumentCursor SortUpdatedDesc baseKey)
        decodeDocumentCursor SortUpdatedAsc docCurUpd `shouldSatisfy` isInvalidCursorVal
        decodeDocumentCursor SortTitleAsc docCurUpd `shouldSatisfy` isInvalidCursorVal
        decodeRevisionCursor docId1 docCurUpd `shouldSatisfy` isInvalidCursorVal

        -- Malformed base64url, non-JSON, non-object JSON, wrong version, bad pinned flag, missing sort key, r=0
        let malformedDocVectors :: [Text]
            malformedDocVectors =
                [ "a"
                , "e31" -- non-canonical Base64URL (trailing unused bit set; canonical for "{}" is "e30")
                , "bm90LWpzb24"
                , "WzFd"
                , "eyJ2IjoyLCJrIjoiZG9jIiwicyI6InVwZGF0ZWRfZGVzYyIsInAiOjAsImlkIjoiZC0xIiwidSI6MX0"
                , "eyJ2IjoxLCJrIjoiZG9jIiwicyI6InVwZGF0ZWRfZGVzYyIsInAiOjIsImlkIjoiZC0xIiwidSI6MX0"
                ]
        forM_ malformedDocVectors $ \ rawVec -> do
            cur <- mustRight (mkListCursor rawVec)
            decodeDocumentCursor SortUpdatedDesc cur `shouldSatisfy` isInvalidCursorVal

        missingDelCur <- mustRight (mkListCursor "eyJ2IjoxLCJrIjoiZG9jIiwicyI6ImRlbGV0ZWRfZGVzYyIsInAiOjAsImlkIjoiZC0xIiwidSI6MX0")
        decodeDocumentCursor SortDeletedDesc missingDelCur `shouldSatisfy` isInvalidCursorVal

        revZeroCur <- mustRight (mkListCursor "eyJ2IjoxLCJrIjoicmV2IiwiZG9jIjoiZC0xIiwiciI6MH0")
        revWrongVerCur <- mustRight (mkListCursor "eyJ2IjoyLCJrIjoicmV2IiwiZG9jIjoiZC0xIiwiciI6MX0")
        docD1 <- mustRight (mkDocumentId "d-1")
        decodeRevisionCursor docD1 revZeroCur `shouldSatisfy` isInvalidCursorVal
        decodeRevisionCursor docD1 revWrongVerCur `shouldSatisfy` isInvalidCursorVal

    it "walks identical order without duplicates or gaps across all 8 DocumentSortOrder modes over mixed pinned/active/trashed docs" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "m80-cur-u1" "m80_cur_alice"
            let t1 :: UTCTime
                t1 = utcAt 2026 12 10 10 0 0 0
                t2 :: UTCTime
                t2 = utcAt 2026 12 10 11 0 0 0
                t3 :: UTCTime
                t3 = utcAt 2026 12 10 12 0 0 0
                t4 :: UTCTime
                t4 = utcAt 2026 12 10 13 0 0 0
                tDel1 :: UTCTime
                tDel1 = utcAt 2026 12 15 10 0 0 0
                tDel2 :: UTCTime
                tDel2 = utcAt 2026 12 15 12 0 0 0

            -- 2 pinned active docs sharing identical timestamps & identical lowercase title
            p1 <- seedDoc storage ownerId "doc-p-1" t2 "Alpha" "body" Nothing []
            p2 <- seedDoc storage ownerId "doc-p-2" t2 "alpha" "body" Nothing []
            _ <- mustRight =<< setDocumentPinned storage ownerId p1.id True
            _ <- mustRight =<< setDocumentPinned storage ownerId p2.id True

            -- 5 unpinned active docs with ties on created_at, updated_at, and title_lower + Unicode title
            _ <- seedDoc storage ownerId "doc-a-1" t1 "Alpha" "body" Nothing []
            _ <- seedDoc storage ownerId "doc-a-2" t3 "alpha" "body" Nothing []
            _ <- seedDoc storage ownerId "doc-a-3" t3 "Beta" "body" Nothing []
            _ <- seedDoc storage ownerId "doc-a-4" t3 "日本語タイトル" "body" Nothing []
            a5 <- seedDoc storage ownerId "doc-a-5" t1 "Gamma" "body" Nothing []
            -- Advance a5 updated_at separately from created_at so SortCreated* and SortUpdated* diverge
            _ <- mustRight =<< updateDocumentAt storage ownerId a5.id t4 UpdateDocumentRequest
                { title         = a5.title
                , body          = DocumentBody "updated body"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }

            -- 3 trashed docs (2 sharing identical deleted_at tDel2, 1 older deleted_at tDel1)
            tr1 <- seedDoc storage ownerId "doc-t-1" t1 "Trashed Old" "body" Nothing []
            tr2 <- seedDoc storage ownerId "doc-t-2" t2 "Trashed Tie A" "body" Nothing []
            tr3 <- seedDoc storage ownerId "doc-t-3" t2 "Trashed Tie B" "body" Nothing []
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId tr1.id tDel1
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId tr2.id tDel2
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId tr3.id tDel2

            lim1 <- mustRight (mkListLimit 1)
            lim2 <- mustRight (mkListLimit 2)
            lim50 <- mustRight (mkListLimit 50)
            let allSorts :: [DocumentSortOrder]
                allSorts = [minBound .. maxBound]

            forM_ allSorts $ \ sortOrd -> do
                fullRes <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                    { status = StatusAll
                    , sort   = sortOrd
                    , limit  = lim50
                    }
                fullRes.nextCursor `shouldBe` Nothing
                let expectedIds :: [DocumentId]
                    expectedIds = map (.id) fullRes.documents
                    expectedTotal :: Int
                    expectedTotal = length expectedIds
                expectedTotal `shouldBe` 10

                walked2 <- walkAllCursorPages storage ownerId
                    defaultDocumentListQuery { status = StatusAll, sort = sortOrd, limit = lim2 }
                    expectedTotal
                walked2 `shouldBe` expectedIds

                walked1 <- walkAllCursorPages storage ownerId
                    defaultDocumentListQuery { status = StatusAll, sort = sortOrd, limit = lim1 }
                    expectedTotal
                walked1 `shouldBe` expectedIds

            -- Mismatched sort order and wrong kind cursor fail with StorageValidationError
            page1 <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery
                { status = StatusAll
                , sort   = SortUpdatedDesc
                , limit  = lim2
                }
            curUpdDesc <- case page1.nextCursor of
                Just c  -> pure c
                Nothing -> fail "Expected nextCursor on page 1"
            eMismatch <- listDocuments storage ownerId defaultDocumentListQuery
                { status = StatusAll
                , sort   = SortTitleAsc
                , limit  = lim2
                , cursor = Just curUpdDesc
                }
            eMismatch `shouldSatisfy` isInvalidCursorStorage

            rev1 <- mustRight (mkRevisionNumber 1)
            revCur <- mustRight (encodeRevisionCursor p1.id rev1)
            eWrongKind <- listDocuments storage ownerId defaultDocumentListQuery
                { status = StatusAll
                , sort   = SortUpdatedDesc
                , limit  = lim2
                , cursor = Just revCur
                }
            eWrongKind `shouldSatisfy` isInvalidCursorStorage

    it "keeps keyset pagination stable across concurrent inserts and deletions of prior/anchor rows" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "m80-cur-u2" "m80_cur_bob"
            d1 <- seedDoc storage ownerId "doc-s-1" (utcAt 2026 12 10 10 0 1 0) "D1" "b" Nothing []
            d2 <- seedDoc storage ownerId "doc-s-2" (utcAt 2026 12 10 10 0 2 0) "D2" "b" Nothing []
            d3 <- seedDoc storage ownerId "doc-s-3" (utcAt 2026 12 10 10 0 3 0) "D3" "b" Nothing []
            d4 <- seedDoc storage ownerId "doc-s-4" (utcAt 2026 12 10 10 0 4 0) "D4" "b" Nothing []
            d5 <- seedDoc storage ownerId "doc-s-5" (utcAt 2026 12 10 10 0 5 0) "D5" "b" Nothing []
            d6 <- seedDoc storage ownerId "doc-s-6" (utcAt 2026 12 10 10 0 6 0) "D6" "b" Nothing []
            lim2 <- mustRight (mkListLimit 2)

            p1 <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { limit = lim2 }
            map (.id) p1.documents `shouldBe` [d6.id, d5.id]
            nonNegativeIntValue p1.total `shouldBe` 6
            cur1 <- case p1.nextCursor of
                Just c  -> pure c
                Nothing -> fail "Expected nextCursor on page 1"

            -- Concurrent mutations before page 2: insert newer d7, soft-delete d6 and anchor d5
            _ <- seedDoc storage ownerId "doc-s-7" (utcAt 2026 12 10 10 0 7 0) "D7" "b" Nothing []
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId d6.id (utcAt 2026 12 10 11 0 0 0)
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId d5.id (utcAt 2026 12 10 11 0 1 0)

            -- Page 2 continues cleanly at [d4, d3] with no duplicates and no skips; total reflects current 5 active docs
            p2 <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { limit = lim2, cursor = Just cur1 }
            map (.id) p2.documents `shouldBe` [d4.id, d3.id]
            nonNegativeIntValue p2.total `shouldBe` 5
            cur2 <- case p2.nextCursor of
                Just c  -> pure c
                Nothing -> fail "Expected nextCursor on page 2"

            p3 <- mustRight =<< listDocuments storage ownerId defaultDocumentListQuery { limit = lim2, cursor = Just cur2 }
            map (.id) p3.documents `shouldBe` [d2.id, d1.id]
            nonNegativeIntValue p3.total `shouldBe` 5
            p3.nextCursor `shouldBe` Nothing

    it "reports exact returned_count and truncated boundary on backlinks (200 vs 201 linking documents)" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "m80-bl-u1" "m80_bl_alice"
            tgt <- seedDoc storage ownerId "doc-bl-hub" (utcAt 2026 12 10 0 0 0 0) "Hub Target" "Hub body" Nothing []

            -- Seed exactly maxBacklinksPerQuery (200) linking documents
            forM_ [1 :: Int .. maxBacklinksPerQuery] $ \ idx -> do
                let rawId :: Text
                    rawId = "doc-bl-src-" <> Txt.pack (show idx)
                    ts :: UTCTime
                    ts = utcAt 2026 12 10 1 (idx `div` 60) (idx `mod` 60) 0
                _ <- seedDoc storage ownerId rawId ts ("Ref " <> Txt.pack (show idx)) "See [[Hub Target]]" Nothing []
                pure ()

            bl200 <- mustRight =<< listDocumentBacklinks storage ownerId tgt.id
            nonNegativeIntValue bl200.returnedCount `shouldBe` maxBacklinksPerQuery
            length bl200.backlinks `shouldBe` maxBacklinksPerQuery
            bl200.truncated `shouldBe` False

            -- Add 201st linking document with the newest timestamp -> truncated becomes True
            newestSrc <- seedDoc storage ownerId "doc-bl-src-201" (utcAt 2026 12 10 5 0 0 0) "Ref 201" "See [[Hub Target]]" Nothing []
            bl201 <- mustRight =<< listDocumentBacklinks storage ownerId tgt.id
            nonNegativeIntValue bl201.returnedCount `shouldBe` maxBacklinksPerQuery
            length bl201.backlinks `shouldBe` maxBacklinksPerQuery
            bl201.truncated `shouldBe` True
            case bl201.backlinks of
                firstBl : _ -> firstBl.id `shouldBe` newestSrc.id
                []          -> fail "Expected non-empty backlinks list"

walkAllCursorPages :: StorageHandle -> UserId -> DocumentListQuery -> Int -> IO [DocumentId]
walkAllCursorPages storage ownerId baseQuery expectedTotal = go Nothing []
  where
    go :: Maybe ListCursor -> [[DocumentId]] -> IO [DocumentId]
    go mCur accRev = do
        res <- mustRight =<< listDocuments storage ownerId baseQuery { cursor = mCur }
        nonNegativeIntValue res.total `shouldBe` expectedTotal
        let pageIds :: [DocumentId]
            pageIds = map (.id) res.documents

            nextAcc :: [[DocumentId]]
            nextAcc = pageIds : accRev
        when (isJust mCur) $
            pageIds `shouldNotBe` []
        case res.nextCursor of
            Nothing      -> pure (concat (reverse nextAcc))
            Just nextCur -> go (Just nextCur) nextAcc

isInvalidCursorVal :: Either ValidationError a -> Bool
isInvalidCursorVal (Left (QueryValError InvalidListCursor{})) = True
isInvalidCursorVal _                                          = False

isInvalidCursorStorage :: Either StorageError a -> Bool
isInvalidCursorStorage (Left (StorageValidationError (QueryValError InvalidListCursor{}))) = True
isInvalidCursorStorage _                                                                    = False

seedUser :: StorageHandle -> Text -> Text -> IO UserId
seedUser storage rawUid rawUname = do
    uid <- mustRight (mkUserId rawUid)
    uname <- mustRight (mkUsername rawUname)
    pw <- mustRight (mkPassword "password-12345")
    pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
    stored <- mustRight =<< createUserAt storage uid (utcAt 2026 11 20 7 0 0 0) uname Nothing pwHash
    pure stored.profile.id

seedDoc ::
       StorageHandle
    -> UserId
    -> Text
    -> UTCTime
    -> Text
    -> Text
    -> Maybe Text
    -> [Text]
    -> IO Document
seedDoc storage ownerId rawId ts rawTitle rawBody mRawFolder rawTags = do
    docId <- mustRight (mkDocumentId rawId)
    title <- mustRight (mkDocumentTitle rawTitle)
    mFolder <- traverse (mustRight . mkFolderPath) mRawFolder
    tags <- mustRight (mkTagSetFromTexts rawTags)
    mustRight =<< createDocumentAt storage ownerId docId ts CreateDocumentRequest
        { title    = title
        , body     = DocumentBody rawBody
        , format   = FormatMarkdown
        , folder   = mFolder
        , tags     = tags
        , isPinned = False
        , revisionNote = Nothing
        , snapshotLabel = Nothing
        }

utcAt :: Integer -> Int -> Int -> Int -> Int -> Int -> Integer -> UTCTime
utcAt year month day hour minute second micros =
    let totalSeconds :: Integer
        totalSeconds = fromIntegral (hour * 3600 + minute * 60 + second)

        totalPicos :: Integer
        totalPicos = totalSeconds * 1000000000000 + micros * 1000000
    in  UTCTime (fromGregorian year month day) (picosecondsToDiffTime totalPicos)

mustRight :: Show e => Either e a -> IO a
mustRight (Right val) = pure val
mustRight (Left err)  = fail ("Expected Right, got Left: " <> show err)

mustSearchQuery :: Text -> IO SearchQuery
mustSearchQuery raw = do
    mQuery <- mustRight (mkSearchQuery raw)
    case mQuery of
        Just q  -> pure q
        Nothing -> fail ("Expected non-empty SearchQuery for: " <> Txt.unpack raw)

shouldReturnEq :: (Eq a, Show a) => IO a -> a -> IO ()
shouldReturnEq action expected = do
    actual <- action
    actual `shouldBe` expected

isLeft :: Either a b -> Bool
isLeft Left{}  = True
isLeft Right{} = False

isCorruptedData :: Either StorageError a -> Bool
isCorruptedData (Left CorruptedData{}) = True
isCorruptedData _                      = False

isSqliteOperationError :: Either StorageError a -> Bool
isSqliteOperationError (Left SqliteOperationError{}) = True
isSqliteOperationError _                             = False

isUserQuotaExceeded :: Either StorageError a -> Bool
isUserQuotaExceeded (Left UserQuotaExceeded{}) = True
isUserQuotaExceeded _                          = False
