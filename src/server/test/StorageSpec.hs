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
import qualified Data.Text.Encoding                as TxtEnc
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
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( StorageUsageResponse(..)
    , UserId
    , UserProfile(..)
    , mkPassword
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.DocLink        (BacklinkItem(..), BacklinksResponse(..))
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
    , positiveInt64Value
    , positiveIntValue
    , trashRetentionDaysValue
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( RevisionListResponse(..)
    , RevisionSummary(..)
    , defaultRestoreRevisionRequest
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
import           TamaTsuzura.Server.Auth.Crypto
    ( fastTestPasswordHashParams
    , hashPasswordWithSalt
    )
import           TamaTsuzura.Server.Storage
    ( JournalMode(..)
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
    , checkStorageHealth
    , createDocument
    , createDocumentWith
    , createDocumentWithIdempotency
    , createUserTemplateWith
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultStorageConfig
    , defaultUserStorageQuotas
    , deleteFolderAt
    , deleteTag
    , deleteUserTemplate
    , getDocument
    , getUserPreferences
    , getUserStorageUsage
    , getUserStorageUsageSummaryAt
    , inMemoryStorageConfig
    , inspectStoragePragmas
    , isInternalStorageError
    , listDocumentBacklinks
    , listDocumentRevisions
    , listDocuments
    , listDocumentsAt
    , listFolders
    , listTags
    , listTagsWithStatus
    , listUserCursorPositions
    , listUserTemplates
    , maxBusyTimeoutMs
    , mkBusyTimeoutMs
    , mkUserStorageQuotas
    , permanentDeleteDocument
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
    , updateUserTemplateAt
    , updateUserTrashRetentionAt
    , upsertUserCursorPositionsAt
    , upsertUserPreferencesAt
    , withRequestStorage
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth       (StoredUser(..), createUserWith, deleteUserById)
import           TamaTsuzura.Server.Storage.Connection (synchronousPragmaForJournalMode)
import           TamaTsuzura.Server.Storage.FileMode   (getPosixPermissionBits, setPosixPermissionBits)
import           TamaTsuzura.Server.Storage.Migrations (initializeSchema, schemaMigrations)
import           TamaTsuzura.Server.Storage.Schema     (SchemaVersion(..), currentSchemaVersion, minSupportedSchemaVersion)
import           TamaTsuzura.Server.Storage.Time       (formatSqliteUtcTime, parseSqliteUtcTime, truncateToMicros)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , runImmediateTxOnConn
    , runReadTx
    , txExecute
    , txQueryOptional
    , txThrowError
    , withOptimisticRetry
    )
import           TamaTsuzura.Server.Storage.Usage      (computeExactUserStorageBytesInTx, userStorageBytesInTx)
import           TamaTsuzura.Server.TextUtil           (asciiToLower, escapeLikePattern)
import           Test.Hspec                        (Spec, describe, it, shouldBe, shouldSatisfy)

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
    m68RevisionMigrationSpec
    m71StorageUsageAndTrashRetentionSpec
    m75MigrationAndSetBasedSqlSpec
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
        parseSqliteUtcTime s0 `shouldBe` Right t0
        parseSqliteUtcTime s1 `shouldBe` Right t1
        parseSqliteUtcTime s2 `shouldBe` Right t2
        parseSqliteUtcTime (formatSqliteUtcTime tWithPicos) `shouldBe` Right (truncateToMicros tWithPicos)
        parseSqliteUtcTime "not-a-timestamp" `shouldSatisfy` isCorruptedData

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
            created <- mustRight =<< withStorage cfg (\ h -> createDocumentWith h ownerId docId createdTime req)
            fetched <- mustRight =<< withStorage cfg (\ h -> getDocument h ownerId docId)
            fetched `shouldBe` created

    it "rejects databases with an unsupported schema user_version" $
        withTempDbPath "future.sqlite3" $ \ dbPath -> do
            -- sqlite-simple の withConnection には OsPath 版がないためテスト準備時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 99"
            eRes <- withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
            eRes `shouldBe` Left (UnsupportedSchemaVersion 99 currentSchemaVersion)

    it "migrates an existing v4 database to v5 automatically while preserving documents and revisions" $
        withTempDbPath "migrate-v4-to-v5.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            -- Construct a minimal v4 schema (without snapshot_body column) with one user, doc, and r1
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL,\
                    \ username TEXT NOT NULL UNIQUE CHECK (username = lower(username) AND username = trim(username)),\
                    \ display_name TEXT,\
                    \ password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL,\
                    \ updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE sessions (\
                    \ token_hash TEXT PRIMARY KEY NOT NULL,\
                    \ user_id TEXT NOT NULL,\
                    \ csrf_token TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL,\
                    \ expires_at TEXT NOT NULL,\
                    \ last_accessed_at TEXT NOT NULL,\
                    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL,\
                    \ owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL,\
                    \ body TEXT NOT NULL,\
                    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
                    \ folder TEXT,\
                    \ revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),\
                    \ created_at TEXT NOT NULL,\
                    \ updated_at TEXT NOT NULL,\
                    \ deleted_at TEXT,\
                    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE document_tags (\
                    \ document_id TEXT NOT NULL,\
                    \ tag TEXT NOT NULL,\
                    \ PRIMARY KEY (document_id, tag),\
                    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL,\
                    \ document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL CHECK (revision >= 1),\
                    \ parent_revision_id TEXT,\
                    \ title TEXT NOT NULL,\
                    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
                    \ diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL CHECK (length(content_hash) = 64 AND content_hash NOT GLOB '*[^0-9a-f]*'),\
                    \ created_at TEXT NOT NULL,\
                    \ CHECK ((revision = 1 AND parent_revision_id IS NULL) OR (revision > 1 AND parent_revision_id IS NOT NULL)),\
                    \ UNIQUE (document_id, revision),\
                    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
                    \ FOREIGN KEY (parent_revision_id) REFERENCES document_revisions(id) DEFERRABLE INITIALLY DEFERRED)"
                -- Seed pre-existing v4 user, document, tag, and r1 row BEFORE migration
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v4', 'v4_user', 'V4', 'dummyhash', '2026-11-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z')"
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, revision, created_at, updated_at, deleted_at)\
                    \ VALUES ('doc-v4', 'user-v4', 'V4文書', 'v4-body\n', 'markdown', 'legacy', 1, '2026-11-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z', NULL)"
                SQLite.execute_ conn
                    "INSERT INTO document_tags (document_id, tag) VALUES ('doc-v4', 'v4tag')"
                SQLite.execute_ conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at)\
                    \ VALUES ('rev-v4-1', 'doc-v4', 1, NULL, 'V4文書', 'markdown', '@@ -0,0 +1 @@\n+v4-body\n', '0000000000000000000000000000000000000000000000000000000000000000', '2026-11-20T00:00:00.000000Z')"
                SQLite.execute_ conn "PRAGMA user_version = 4"
            pragmas <- mustRight =<< withStorage (defaultStorageConfig dbPath) inspectStoragePragmas
            pragmas.userVersion `shouldBe` currentSchemaVersion
            -- Verify pre-existing v4 document and tags survived migration intact
            v4Owner <- mustRight (mkUserId "user-v4")
            v4DocId <- mustRight (mkDocumentId "doc-v4")
            fetchedV4 <- mustRight =<< withStorage (defaultStorageConfig dbPath) (\ h -> getDocument h v4Owner v4DocId)
            toText fetchedV4.title `shouldBe` "V4文書"
            fetchedV4.body `shouldBe` DocumentBody "v4-body\n"
            map toText (tagSetToList fetchedV4.tags) `shouldBe` ["v4tag"]
            -- Verify v4 document can be updated cleanly to r2 under v5 schema
            updatedV4 <- mustRight =<< withStorage (defaultStorageConfig dbPath) (\ h -> updateDocument h v4Owner v4DocId UpdateDocumentRequest
                { title         = fetchedV4.title
                , body          = DocumentBody "v5-body\n"
                , format        = FormatMarkdown
                , folder        = fetchedV4.folder
                , tags          = fetchedV4.tags
                , isPinned      = Nothing
                , baseRevision  = Just fetchedV4.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            revisionNumberValue updatedV4.revision `shouldBe` 2
            -- Verify unsupported v3 DB is still rejected
            withTempDbPath "unsupported-v3.sqlite3" $ \ v3Path -> do
                v3Str <- OS.decodeFS v3Path
                SQLite.withConnection v3Str (`SQLite.execute_` "PRAGMA user_version = 3")
                eV3 <- withStorage (defaultStorageConfig v3Path) inspectStoragePragmas
                eV3 `shouldBe` Left (UnsupportedSchemaVersion 3 currentSchemaVersion)
            -- Verify direct v6 -> v7 migration adds client_request_id without data loss
            withTempDbPath "migrate-v6.sqlite3" $ \ v6Path -> do
                v6Str <- OS.decodeFS v6Path
                SQLite.withConnection v6Str $ \ conn -> do
                    SQLite.execute_ conn
                        "CREATE TABLE users (\
                        \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                        \ display_name TEXT, password_hash TEXT NOT NULL,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "CREATE TABLE documents (\
                        \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                        \ title TEXT NOT NULL, body TEXT NOT NULL,\
                        \ format TEXT NOT NULL, folder TEXT,\
                        \ revision INTEGER NOT NULL DEFAULT 1,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE document_tags (document_id TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY (document_id, tag))"
                    SQLite.execute_ conn
                        "CREATE TABLE document_revisions (\
                        \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                        \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                        \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                        \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE auth_rate_limits (\
                        \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                        \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn "PRAGMA user_version = 6"
                v6Pragmas <- mustRight =<< withStorage (defaultStorageConfig v6Path) inspectStoragePragmas
                v6Pragmas.userVersion `shouldBe` currentSchemaVersion
                v6Owner <- mustRight =<< withStorage (defaultStorageConfig v6Path) (\ h -> Right <$> seedUser h "user-v6" "v6_user")
                v6Doc1 <- mustRight =<< withStorage (defaultStorageConfig v6Path) (\ h -> createDocumentWithIdempotency h v6Owner (Just "v6-idem-1") defaultCreateDocumentRequest)
                v6Doc2 <- mustRight =<< withStorage (defaultStorageConfig v6Path) (\ h -> createDocumentWithIdempotency h v6Owner (Just "v6-idem-1") defaultCreateDocumentRequest)
                v6Doc2.id `shouldBe` v6Doc1.id
            -- Verify direct v7 -> v8 migration adds is_pinned (default 0) and pinned index without data loss, idempotently
            withTempDbPath "migrate-v7-to-v8.sqlite3" $ \ v7Path -> do
                v7Str <- OS.decodeFS v7Path
                SQLite.withConnection v7Str $ \ conn -> do
                    SQLite.execute_ conn
                        "CREATE TABLE users (\
                        \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                        \ display_name TEXT, password_hash TEXT NOT NULL,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "CREATE TABLE documents (\
                        \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                        \ title TEXT NOT NULL, body TEXT NOT NULL,\
                        \ format TEXT NOT NULL, folder TEXT,\
                        \ revision INTEGER NOT NULL DEFAULT 1,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\
                        \ deleted_at TEXT, client_request_id TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE document_tags (document_id TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY (document_id, tag))"
                    SQLite.execute_ conn
                        "CREATE TABLE document_revisions (\
                        \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                        \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                        \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                        \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE auth_rate_limits (\
                        \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                        \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                        \ VALUES ('user-v7', 'v7_user', 'V7', 'dummyhash', '2026-11-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z')"
                    SQLite.execute_ conn
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, revision, created_at, updated_at, deleted_at, client_request_id)\
                        \ VALUES ('doc-v7', 'user-v7', 'V7文書', 'v7-body\n', 'markdown', 'notes', 1, '2026-11-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z', NULL, NULL)"
                    SQLite.execute_ conn "PRAGMA user_version = 7"
                v7Pragmas <- mustRight =<< withStorage (defaultStorageConfig v7Path) inspectStoragePragmas
                v7Pragmas.userVersion `shouldBe` currentSchemaVersion
                -- Reopening is idempotent
                v7Pragmas2 <- mustRight =<< withStorage (defaultStorageConfig v7Path) inspectStoragePragmas
                v7Pragmas2.userVersion `shouldBe` currentSchemaVersion
                v7Owner <- mustRight (mkUserId "user-v7")
                v7DocId <- mustRight (mkDocumentId "doc-v7")
                fetchedV7 <- mustRight =<< withStorage (defaultStorageConfig v7Path) (\ h -> getDocument h v7Owner v7DocId)
                fetchedV7.isPinned `shouldBe` False
                toText fetchedV7.title `shouldBe` "V7文書"
                -- Verify pinned index exists after migration
                idxRows <- SQLite.withConnection v7Str $ \ conn ->
                    SQLite.query_
                        conn
                        "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_documents_owner_deleted_pinned_updated'"
                        :: IO [Only Text]
                idxRows `shouldBe` [Only "idx_documents_owner_deleted_pinned_updated"]
                -- Migrated v7 doc can now be pinned cleanly
                pinnedSummary <- mustRight =<< withStorage (defaultStorageConfig v7Path) (\ h -> setDocumentPinned h v7Owner v7DocId True)
                pinnedSummary.isPinned `shouldBe` True

            -- Verify direct v8 -> v9 migration adds user_preferences and user_cursor_positions without data loss, idempotently
            withTempDbPath "migrate-v8-to-v9.sqlite3" $ \ v8Path -> do
                v8Str <- OS.decodeFS v8Path
                SQLite.withConnection v8Str $ \ conn -> do
                    SQLite.execute_ conn
                        "CREATE TABLE users (\
                        \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                        \ display_name TEXT, password_hash TEXT NOT NULL,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "CREATE TABLE documents (\
                        \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                        \ title TEXT NOT NULL, body TEXT NOT NULL,\
                        \ format TEXT NOT NULL, folder TEXT,\
                        \ is_pinned INTEGER NOT NULL DEFAULT 0,\
                        \ revision INTEGER NOT NULL DEFAULT 1,\
                        \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\
                        \ deleted_at TEXT, client_request_id TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE document_tags (document_id TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY (document_id, tag))"
                    SQLite.execute_ conn
                        "CREATE TABLE document_revisions (\
                        \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                        \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                        \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                        \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                    SQLite.execute_ conn
                        "CREATE TABLE auth_rate_limits (\
                        \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                        \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                        \ VALUES ('user-v8', 'v8_user', 'V8', 'dummyhash', '2026-12-08T00:00:00.000000Z', '2026-12-08T00:00:00.000000Z')"
                    SQLite.execute_ conn
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id)\
                        \ VALUES ('doc-v8', 'user-v8', 'V8ピン文書', 'v8-body\n', 'markdown', 'drafts', 1, 1, '2026-12-08T00:00:00.000000Z', '2026-12-08T00:00:00.000000Z', NULL, NULL)"
                    SQLite.execute_ conn "PRAGMA user_version = 8"
                v8Pragmas <- mustRight =<< withStorage (defaultStorageConfig v8Path) inspectStoragePragmas
                v8Pragmas.userVersion `shouldBe` currentSchemaVersion
                v8Pragmas2 <- mustRight =<< withStorage (defaultStorageConfig v8Path) inspectStoragePragmas
                v8Pragmas2.userVersion `shouldBe` currentSchemaVersion
                v8Owner <- mustRight (mkUserId "user-v8")
                v8DocId <- mustRight (mkDocumentId "doc-v8")
                fetchedV8 <- mustRight =<< withStorage (defaultStorageConfig v8Path) (\ h -> getDocument h v8Owner v8DocId)
                fetchedV8.isPinned `shouldBe` True
                toText fetchedV8.title `shouldBe` "V8ピン文書"
                -- Newly migrated v9 tables accept preferences & cursors cleanly
                initPrefs <- mustRight =<< withStorage (defaultStorageConfig v8Path) (`getUserPreferences` v8Owner)
                nonNegativeIntValue initPrefs.version `shouldBe` 0
                savedPrefs <- mustRight =<< withStorage (defaultStorageConfig v8Path) (\ h ->
                    upsertUserPreferencesAt h v8Owner (utcAt 2026 12 8 10 0 0 0)
                        (UpdateUserPreferencesRequest (Just 0) emptyUserPreferencesPayload
                            { display = Just defaultSyncedDisplaySettings { theme = ThemeDark }
                            }))
                nonNegativeIntValue savedPrefs.version `shouldBe` 1
                batchRes <- mustRight =<< withStorage (defaultStorageConfig v8Path) (\ h ->
                    upsertUserCursorPositionsAt h v8Owner (utcAt 2026 12 8 10 0 0 0)
                        (BatchUpsertCursorsRequest [SyncedCursorPosition v8DocId 4 12 (utcAt 2026 12 8 10 0 0 0)]))
                batchRes `shouldBe` BatchUpsertCursorsResponse { appliedCount = clampNonNegativeInt 1, skippedCount = zeroNonNegativeInt }
                -- Verify both user_cursor_positions indexes (user_updated and document_id CASCADE index) exist after v8 -> v9 migration
                v9IdxRows <- SQLite.withConnection v8Str $ \ conn ->
                    SQLite.query_
                        conn
                        "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'user_cursor_positions' AND name LIKE 'idx_%' ORDER BY name ASC"
                        :: IO [Only Text]
                v9IdxRows `shouldBe`
                    [ Only "idx_user_cursor_positions_document"
                    , Only "idx_user_cursor_positions_user_updated"
                    ]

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
            let ts :: Text
                ts = formatSqliteUtcTime (utcAt 2026 11 20 10 0 0 0)
            SQLite.execute
                conn
                "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                \ VALUES ('user-rb', 'rb_user', NULL, '$argon2id$v=19$m=64,t=1,p=1$c2FsdHNhbHRzYWx0c2FsdA$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA', ?, ?)"
                (ts, ts)

            let insertRowTx :: StorageTx 'ReadWrite ()
                insertRowTx =
                    txExecute
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, created_at, updated_at, deleted_at)\
                        \ VALUES (?, 'user-rb', 't', 'b', 'markdown', NULL, ?, ?, NULL)"
                        (toText docId, ts, ts)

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
            created <- mustRight =<< createDocumentWith storage ownerId docId t1 req
            created.id `shouldBe` docId
            created.format `shouldBe` FormatPlainText
            created.folder `shouldBe` Just folder
            created.tags `shouldBe` tags

            dupRes <- createDocumentWith storage ownerId docId t1 req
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
            _ <- mustRight =<< createDocumentWith storage ownerId docId t1 CreateDocumentRequest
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
            created <- mustRight =<< createDocumentWith storage ownerId docId tCreate defaultCreateDocumentRequest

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
                createDocumentWith h ownerId docId tCreate CreateDocumentRequest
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
            emptyList `shouldBe` DocumentListResponse { documents = [], total = zeroNonNegativeInt, searchMatches = Map.empty }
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
            pinnedCreated <- mustRight =<< createDocumentWith storage aliceId pinnedOnCreateId tCreate CreateDocumentRequest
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
                { folders      = [fpNovel, fpNovelCh1]
                , folderCounts =
                    [ FolderCountEntry { folder = fpNovel, count = clampNonNegativeInt 1 }
                    , FolderCountEntry { folder = fpNovelCh1, count = clampNonNegativeInt 2 }
                    ]
                , rootCount    = clampNonNegativeInt 2
                , totalCount   = clampNonNegativeInt 5
                }

            trashedFolders <- mustRight =<< listFolders storage aliceId StatusTrashed
            trashedFolders `shouldBe` FolderListResponse
                { folders      = [fpArchiveOld]
                , folderCounts = [FolderCountEntry { folder = fpArchiveOld, count = clampNonNegativeInt 1 }]
                , rootCount    = clampNonNegativeInt 1
                , totalCount   = clampNonNegativeInt 2
                }

            allFolders <- mustRight =<< listFolders storage aliceId StatusAll
            allFolders `shouldBe` FolderListResponse
                { folders      = [fpArchiveOld, fpNovel, fpNovelCh1]
                , folderCounts =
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
                createDocumentWith h ownerId docId (utcAt 2026 11 20 12 0 0 0) defaultCreateDocumentRequest)
            -- sqlite-simple の withConnection には OsPath 版がないため破損データ注入時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute
                    conn
                    "UPDATE documents SET created_at = 'broken-timestamp', folder = '../escape' WHERE id = ?"
                    (Only (toText docId))
                SQLite.execute
                    conn
                    "INSERT INTO document_tags (document_id, tag) VALUES (?, '')"
                    (Only (toText docId))
            eDoc <- withStorage cfg (\ h -> getDocument h ownerId docId)
            eDoc `shouldSatisfy` isCorruptedData
            eTags <- withStorage cfg (`listTags` ownerId)
            eTags `shouldSatisfy` isCorruptedData
            eFolders <- withStorage cfg (\ h -> listFolders h ownerId StatusActive)
            eFolders `shouldSatisfy` isCorruptedData

            -- Out-of-range is_pinned (e.g. 2) is detected as CorruptedData across get/list/pin paths
            badPinId <- mustRight (mkDocumentId "corrupt-pin-doc")
            _ <- mustRight =<< withStorage cfg (\ h ->
                createDocumentWith h ownerId badPinId (utcAt 2026 11 20 12 1 0 0) defaultCreateDocumentRequest)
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
                        tsSql :: Text
                        tsSql = formatSqliteUtcTime (utcAt 2026 12 8 12 (i `div` 60) (i `mod` 60) 0)
                    SQLite.execute conn
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at)\
                        \ VALUES (?, ?, 'T', '', 'markdown', NULL, 0, 1, ?, ?)"
                        (did, toText bob, tsSql, tsSql)
                    SQLite.execute conn
                        "INSERT INTO user_cursor_positions (user_id, document_id, cursor_offset, scroll_top, updated_at)\
                        \ VALUES (?, ?, ?, 0, ?)"
                        (toText bob, did, i, tsSql)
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
m64StorageCountersSpec = describe "M64 Phase 3: O(1) storage usage counters, v9->v10 migration, and drift recalculation" $ do
    it "migrates v9 databases to v10 losslessly, backfilling documents.storage_bytes and user_storage_usage" $
        withTempDbPath "migrate-v9-to-v10.sqlite3" $ \ v9Path -> do
            v9Str <- OS.decodeFS v9Path
            let activeTitle :: Text
                activeTitle = "日本語タイトル"
                activeBody :: Text
                activeBody = "本文あいうえお\n2行目"
                rev1Title :: Text
                rev1Title = "初版タイトル"
                rev1Diff :: Text
                rev1Diff = "@@ -0,0 +1,2 @@\n+本文あいうえお"
                rev2Title :: Text
                rev2Title = activeTitle
                rev2Diff :: Text
                rev2Diff = "@@ -1,1 +1,2 @@\n+2行目"
                rev2Snap :: Text
                rev2Snap = activeBody
                trashTitle :: Text
                trashTitle = "ゴミ箱文書"
                trashBody :: Text
                trashBody = "削除予定テキスト"
                trashRevDiff :: Text
                trashRevDiff = "+削除予定テキスト"
                prefsJson :: Text
                prefsJson = "{\"display\":{\"theme\":\"dark\"},\"writingGoals\":{\"doc-a\":1500}}"
                bLen :: Text -> Int64
                bLen = fromIntegral . BS.length . TxtEnc.encodeUtf8
                expectedAliceActive :: Int64
                expectedAliceActive =
                    bLen activeTitle + bLen activeBody
                        + bLen rev1Title + bLen rev1Diff
                        + bLen rev2Title + bLen rev2Diff + bLen rev2Snap
                expectedAliceTrashed :: Int64
                expectedAliceTrashed =
                    bLen trashTitle + bLen trashBody + bLen trashTitle + bLen trashRevDiff
                expectedAlicePrefs :: Int64
                expectedAlicePrefs = bLen prefsJson
            SQLite.withConnection v9Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT, password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL, body TEXT NOT NULL,\
                    \ format TEXT NOT NULL, folder TEXT,\
                    \ is_pinned INTEGER NOT NULL DEFAULT 0,\
                    \ revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\
                    \ deleted_at TEXT, client_request_id TEXT)"
                SQLite.execute_ conn
                    "CREATE TABLE document_tags (document_id TEXT NOT NULL, tag TEXT NOT NULL, PRIMARY KEY (document_id, tag))"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                    \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                SQLite.execute_ conn
                    "CREATE TABLE auth_rate_limits (\
                    \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                    \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE user_preferences (\
                    \ user_id TEXT PRIMARY KEY NOT NULL, preferences_json TEXT NOT NULL,\
                    \ version INTEGER NOT NULL DEFAULT 1, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE user_cursor_positions (\
                    \ user_id TEXT NOT NULL, document_id TEXT NOT NULL,\
                    \ cursor_offset INTEGER NOT NULL, scroll_top INTEGER NOT NULL,\
                    \ updated_at TEXT NOT NULL, PRIMARY KEY (user_id, document_id))"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v9-a', 'v9_alice', 'Alice', 'dummyhash', '2026-12-09T00:00:00.000000Z', '2026-12-09T00:00:00.000000Z'),\
                    \        ('user-v9-b', 'v9_bob', 'Bob', 'dummyhash', '2026-12-09T00:00:00.000000Z', '2026-12-09T00:00:00.000000Z')"
                SQLite.execute conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id)\
                    \ VALUES ('doc-v9-active', 'user-v9-a', ?, ?, 'markdown', NULL, 0, 2, '2026-12-09T00:00:00.000000Z', '2026-12-09T00:01:00.000000Z', NULL, NULL),\
                    \        ('doc-v9-trash', 'user-v9-a', ?, ?, 'markdown', NULL, 0, 1, '2026-12-09T00:00:00.000000Z', '2026-12-09T00:02:00.000000Z', '2026-12-09T00:03:00.000000Z', NULL)"
                    (activeTitle, activeBody, trashTitle, trashBody)
                let hash64 :: Text
                    hash64 = Txt.replicate 64 "a"
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-1', 'doc-v9-active', 1, NULL, ?, 'markdown', ?, ?, '2026-12-09T00:00:00.000000Z', NULL),\
                    \        ('rev-2', 'doc-v9-active', 2, 'rev-1', ?, 'markdown', ?, ?, '2026-12-09T00:01:00.000000Z', ?),\
                    \        ('rev-t1', 'doc-v9-trash', 1, NULL, ?, 'markdown', ?, ?, '2026-12-09T00:02:00.000000Z', NULL)"
                    (rev1Title, rev1Diff, hash64, rev2Title, rev2Diff, hash64, rev2Snap, trashTitle, trashRevDiff, hash64)
                SQLite.execute conn
                    "INSERT INTO user_preferences (user_id, preferences_json, version, updated_at)\
                    \ VALUES ('user-v9-a', ?, 1, '2026-12-09T00:04:00.000000Z')"
                    (Only prefsJson)
                SQLite.execute_ conn "PRAGMA user_version = 9"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v9Path
            -- First open upgrades v9 -> v10; second open is idempotent
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v9-a")
            bob <- mustRight (mkUserId "user-v9-b")
            (aliceUsage, bobUsage, aliceFast, aliceExact, bobFast, bobExact) <- mustRight =<< withStorage cfg (\ h -> do
                uA <- mustRight =<< getUserStorageUsage h alice
                uB <- mustRight =<< getUserStorageUsage h bob
                fA <- mustRight =<< runReadTx h (userStorageBytesInTx alice)
                eA <- mustRight =<< runReadTx h (computeExactUserStorageBytesInTx alice)
                fB <- mustRight =<< runReadTx h (userStorageBytesInTx bob)
                eB <- mustRight =<< runReadTx h (computeExactUserStorageBytesInTx bob)
                pure (Right (uA, uB, fA, eA, fB, eB)))

            aliceUsage `shouldBe` UserStorageUsage
                { activeBytes      = expectedAliceActive
                , trashedBytes     = expectedAliceTrashed
                , preferencesBytes = expectedAlicePrefs
                }
            totalStorageBytes aliceUsage `shouldBe` aliceExact
            aliceFast `shouldBe` aliceExact
            bobUsage `shouldBe` UserStorageUsage { activeBytes = 0, trashedBytes = 0, preferencesBytes = 0 }
            bobFast `shouldBe` 0
            bobExact `shouldBe` 0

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

                -- 1. Fresh user starts at 0/0/0
                u0 <- assertParity h alice
                u0 `shouldBe` UserStorageUsage { activeBytes = 0, trashedBytes = 0, preferencesBytes = 0 }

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
m65SearchAndFiltersSpec = describe "M65 Phase 1: FTS5 trigram index, v10->v11 migration, multi-term search, and extended filters" $ do
    it "migrates v10 databases to v11 losslessly, survives VACUUM, and cleans FTS rows on user cascade delete" $
        withTempDbPath "migrate-v10-to-v11.sqlite3" $ \ v10Path -> do
            v10Str <- OS.decodeFS v10Path
            SQLite.withConnection v10Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT, password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL, body TEXT NOT NULL,\
                    \ format TEXT NOT NULL, folder TEXT,\
                    \ is_pinned INTEGER NOT NULL DEFAULT 0,\
                    \ revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL,\
                    \ deleted_at TEXT, client_request_id TEXT,\
                    \ storage_bytes INTEGER NOT NULL DEFAULT 0,\
                    \ FOREIGN KEY (owner_id) REFERENCES users (id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE document_tags (\
                    \ document_id TEXT NOT NULL, tag TEXT NOT NULL,\
                    \ PRIMARY KEY (document_id, tag),\
                    \ FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                    \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT,\
                    \ FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "CREATE TABLE auth_rate_limits (\
                    \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                    \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE user_preferences (\
                    \ user_id TEXT PRIMARY KEY NOT NULL, preferences_json TEXT NOT NULL,\
                    \ version INTEGER NOT NULL DEFAULT 1, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE user_cursor_positions (\
                    \ user_id TEXT NOT NULL, document_id TEXT NOT NULL,\
                    \ cursor_offset INTEGER NOT NULL, scroll_top INTEGER NOT NULL,\
                    \ updated_at TEXT NOT NULL, PRIMARY KEY (user_id, document_id))"
                SQLite.execute_ conn
                    "CREATE TABLE user_storage_usage (\
                    \ user_id TEXT PRIMARY KEY NOT NULL,\
                    \ active_bytes INTEGER NOT NULL DEFAULT 0,\
                    \ trashed_bytes INTEGER NOT NULL DEFAULT 0,\
                    \ preferences_bytes INTEGER NOT NULL DEFAULT 0)"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v10-a', 'v10_alice', 'Alice', 'dummyhash', '2026-12-13T00:00:00.000000Z', '2026-12-13T00:00:00.000000Z')"
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v10-1', 'user-v10-a', '吾輩は猫である', '名前はまだ無い AlphaGuide', 'markdown', 'novel/classic', 0, 1, '2026-12-13T00:00:00.000000Z', '2026-12-13T00:00:00.000000Z', NULL, NULL, 100)"
                SQLite.execute_ conn "PRAGMA user_version = 10"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v10Path
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v10-a")
            qCat <- mustSearchQuery "猫であ"
            resBeforeVac <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCat })
            map (\ s -> toText s.id) resBeforeVac.documents `shouldBe` ["doc-v10-1"]

            -- VACUUM must preserve document_fts_map.fts_rowid -> documents_fts.rowid mapping
            SQLite.withConnection v10Str (`SQLite.execute_` "VACUUM")
            resAfterVac <- mustRight =<< withStorage cfg (\ h -> listDocuments h alice defaultDocumentListQuery { search = Just qCat })
            map (\ s -> toText s.id) resAfterVac.documents `shouldBe` ["doc-v10-1"]

            -- User deletion triggers ON DELETE CASCADE on documents -> BEFORE DELETE cleans FTS tables
            () <- mustRight =<< withStorage cfg (`deleteUserById` alice)
            (mapRows, ftsRows) <- SQLite.withConnection v10Str $ \ conn -> do
                mRows <- SQLite.query_ conn "SELECT COUNT(*) FROM document_fts_map" :: IO [Only Int]
                fRows <- SQLite.query_ conn "SELECT COUNT(*) FROM documents_fts" :: IO [Only Int]
                pure (mRows, fRows)
            mapRows `shouldBe` [Only 0]
            ftsRows `shouldBe` [Only 0]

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
                    mustRight =<< createDocumentWith storage ownerId docId ts CreateDocumentRequest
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
m66TemplatesSpec = describe "M66 Phase 3: Document templates CRUD, owner isolation, quota, and v11->v12 migration" $ do
    it "migrates v11 databases to v12 losslessly and cascades template deletion on user removal" $
        withTempDbPath "migrate-v11-to-v12.sqlite3" $ \ v11Path -> do
            v11Str <- OS.decodeFS v11Path
            SQLite.withConnection v11Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT, password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL, body TEXT NOT NULL, format TEXT NOT NULL,\
                    \ folder TEXT, is_pinned INTEGER NOT NULL DEFAULT 0, revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT,\
                    \ client_request_id TEXT, storage_bytes INTEGER NOT NULL DEFAULT 0)"
                SQLite.execute_ conn
                    "CREATE TABLE auth_rate_limits (\
                    \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                    \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                    \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v11-a', 'v11_alice', 'Alice', 'dummyhash', '2026-12-13T00:00:00.000000Z', '2026-12-13T00:00:00.000000Z')"
                SQLite.execute_ conn "PRAGMA user_version = 11"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v11Path
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v11-a")
            tplId <- mustRight (mkTemplateId "tpl-v11-1")
            tplName <- mustRight (mkTemplateName "日報")
            tplTitle <- mustRight (mkTemplateTitlePattern "{{date}} 日報")
            tplBody <- mustRight (mkTemplateBody "# {{title}}\n- 作業")
            tplFolder <- mustRight (mkFolderPath "work/daily")
            tplTags <- mustRight (mkTagSetFromTexts ["daily"])
            _ <- mustRight =<< withStorage cfg (\ h -> createUserTemplateWith h alice tplId (utcAt 2026 12 13 9 0 0 0) UpsertTemplateRequest
                { reqTplName          = tplName
                , reqTplTitleTemplate = tplTitle
                , reqTplBodyTemplate  = tplBody
                , reqTplFormat        = FormatMarkdown
                , reqTplFolder        = Just tplFolder
                , reqTplTags          = tplTags
                })
            listed <- mustRight =<< withStorage cfg (`listUserTemplates` alice)
            map (.tplId) listed.tplItems `shouldBe` [tplId]

            -- Deleting the owner cascades removal of document_templates rows
            () <- mustRight =<< withStorage cfg (`deleteUserById` alice)
            tplRows <- SQLite.withConnection v11Str $ \ conn ->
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

            created1 <- mustRight =<< createUserTemplateWith storage alice tid1 t1 UpsertTemplateRequest
                { reqTplName          = name1
                , reqTplTitleTemplate = title1
                , reqTplBodyTemplate  = body1
                , reqTplFormat        = FormatMarkdown
                , reqTplFolder        = Just folder1
                , reqTplTags          = tags1
                }
            created1.tplCreatedAt `shouldBe` t1
            created1.tplUpdatedAt `shouldBe` t1

            _ <- mustRight =<< createUserTemplateWith storage alice tid2 t2 UpsertTemplateRequest
                { reqTplName          = name2
                , reqTplTitleTemplate = emptyTemplateTitlePattern
                , reqTplBodyTemplate  = emptyTemplateBody
                , reqTplFormat        = FormatPlainText
                , reqTplFolder        = Nothing
                , reqTplTags          = emptyTagSet
                }
            listAlice1 <- mustRight =<< listUserTemplates storage alice
            map (.tplId) listAlice1.tplItems `shouldBe` [tid2, tid1]

            -- Bob sees no templates and gets TemplateNotFound on Alice's template update/delete
            listBob <- mustRight =<< listUserTemplates storage bob
            listBob.tplItems `shouldBe` []
            eBobUpdate <- updateUserTemplateAt storage bob tid1 t3 UpsertTemplateRequest
                { reqTplName          = name1Updated
                , reqTplTitleTemplate = title1
                , reqTplBodyTemplate  = body1
                , reqTplFormat        = FormatMarkdown
                , reqTplFolder        = Nothing
                , reqTplTags          = emptyTagSet
                }
            eBobUpdate `shouldBe` Left (TemplateNotFound tid1)
            eBobDelete <- deleteUserTemplate storage bob tid1
            eBobDelete `shouldBe` Left (TemplateNotFound tid1)

            -- Alice updates tid1 -> moves to top (updated_at DESC), created_at preserved
            updated1 <- mustRight =<< updateUserTemplateAt storage alice tid1 t3 UpsertTemplateRequest
                { reqTplName          = name1Updated
                , reqTplTitleTemplate = title1
                , reqTplBodyTemplate  = body1
                , reqTplFormat        = FormatPlainText
                , reqTplFolder        = Nothing
                , reqTplTags          = emptyTagSet
                }
            updated1.tplCreatedAt `shouldBe` t1
            updated1.tplUpdatedAt `shouldBe` t3
            updated1.tplFormat `shouldBe` FormatPlainText
            listAlice2 <- mustRight =<< listUserTemplates storage alice
            map (.tplId) listAlice2.tplItems `shouldBe` [tid1, tid2]

            -- Delete tid2 succeeds; second delete returns TemplateNotFound
            () <- mustRight =<< deleteUserTemplate storage alice tid2
            deleteUserTemplate storage alice tid2 `shouldReturnEq` Left (TemplateNotFound tid2)

            -- Quota enforcement: up to maxTemplatesPerUser (100) for Bob; 101st fails with TemplateQuotaExceeded
            let mkBulk :: Int -> IO (Either StorageError DocumentTemplate)
                mkBulk idx = do
                    tid <- mustRight (mkTemplateId ("bob-tpl-" <> Txt.pack (show idx)))
                    tname <- mustRight (mkTemplateName ("Template " <> Txt.pack (show idx)))
                    createUserTemplateWith storage bob tid t1 UpsertTemplateRequest
                        { reqTplName          = tname
                        , reqTplTitleTemplate = emptyTemplateTitlePattern
                        , reqTplBodyTemplate  = emptyTemplateBody
                        , reqTplFormat        = FormatMarkdown
                        , reqTplFolder        = Nothing
                        , reqTplTags          = emptyTagSet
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
            () <- mustRight =<< deleteUserTemplate storage bob bobTpl1
            _ <- mustRight =<< mkBulk (maxTemplatesPerUser + 1)

            -- Oversized body (> 64 KiB) fails validation
            mkTemplateBody (Txt.replicate (maxTemplateBodyBytes + 1) "a") `shouldSatisfy` isLeft

m67BacklinksSpec :: Spec
m67BacklinksSpec = describe "M67 Phase 3: Document links index, v12->v13 migration, and owner-isolated backlinks" $ do
    it "migrates v12 databases to v13 losslessly and backfills document_links for existing Markdown documents" $
        withTempDbPath "migrate-v12-to-v13.sqlite3" $ \ v12Path -> do
            v12Str <- OS.decodeFS v12Path
            SQLite.withConnection v12Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT, password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL, body TEXT NOT NULL, format TEXT NOT NULL,\
                    \ folder TEXT, is_pinned INTEGER NOT NULL DEFAULT 0, revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT,\
                    \ client_request_id TEXT, storage_bytes INTEGER NOT NULL DEFAULT 0)"
                SQLite.execute_ conn
                    "CREATE TABLE auth_rate_limits (\
                    \ rate_key TEXT PRIMARY KEY NOT NULL, failure_count INTEGER NOT NULL,\
                    \ locked_until TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE document_templates (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,\
                    \ name TEXT NOT NULL, title_template TEXT NOT NULL, body_template TEXT NOT NULL,\
                    \ format TEXT NOT NULL, folder TEXT, tags_json TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                    \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v12-a', 'v12_alice', 'Alice', 'dummyhash', '2026-12-14T00:00:00.000000Z', '2026-12-14T00:00:00.000000Z')"
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v12-tgt', 'user-v12-a', '世界観設定', '# 世界観\n本文', 'markdown', NULL, 0, 1, '2026-12-14T00:00:00.000000Z', '2026-12-14T00:00:00.000000Z', NULL, NULL, 20)"
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v12-src', 'user-v12-a', '第一章', '詳しくは[[世界観設定]]を参照。', 'markdown', 'novel', 0, 1, '2026-12-14T00:01:00.000000Z', '2026-12-14T00:01:00.000000Z', NULL, NULL, 30)"
                SQLite.execute_ conn "PRAGMA user_version = 12"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v12Path
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v12-a")
            tgtId <- mustRight (mkDocumentId "doc-v12-tgt")
            srcId <- mustRight (mkDocumentId "doc-v12-src")
            bl <- mustRight =<< withStorage cfg (\ h -> listDocumentBacklinks h alice tgtId)
            nonNegativeIntValue bl.total `shouldBe` 1
            map (.id) bl.backlinks `shouldBe` [srcId]
            map (.snippet) bl.backlinks `shouldSatisfy` all (Txt.isInfixOf "世界観設定")

            -- Deleting source document cascades document_links removal via ON DELETE CASCADE
            SQLite.withConnection v12Str $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute_ conn "DELETE FROM documents WHERE id = 'doc-v12-src'"
            linkRows <- SQLite.withConnection v12Str $ \ conn ->
                SQLite.query_ conn "SELECT COUNT(*) FROM document_links" :: IO [Only Int]
            linkRows `shouldBe` [Only 0]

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
            nonNegativeIntValue bl1.total `shouldBe` 2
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

m68RevisionMigrationSpec :: Spec
m68RevisionMigrationSpec = describe "M68 Phase 1: v13->v14 schema migration and line-count backfill" $
    it "migrates v13 databases to v14 losslessly and backfills added_lines/removed_lines" $
        withTempDbPath "migrate-v13-to-v14.sqlite3" $ \ v13Path -> do
            v13Str <- OS.decodeFS v13Path
            let dummyHash :: Text
                dummyHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
            SQLite.withConnection v13Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL, username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT, password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL, owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL, body TEXT NOT NULL, format TEXT NOT NULL,\
                    \ folder TEXT, is_pinned INTEGER NOT NULL DEFAULT 0, revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT,\
                    \ client_request_id TEXT, storage_bytes INTEGER NOT NULL DEFAULT 0)"
                SQLite.execute_ conn
                    "CREATE TABLE document_revisions (\
                    \ id TEXT PRIMARY KEY NOT NULL, document_id TEXT NOT NULL,\
                    \ revision INTEGER NOT NULL, parent_revision_id TEXT,\
                    \ title TEXT NOT NULL, format TEXT NOT NULL, diff TEXT NOT NULL,\
                    \ content_hash TEXT NOT NULL, created_at TEXT NOT NULL, snapshot_body TEXT)"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v13-a', 'v13_alice', 'Alice', 'dummyhash', '2026-12-14T00:00:00.000000Z', '2026-12-14T00:00:00.000000Z')"
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v13-1', 'user-v13-a', 'SingleRev', 'line1\nline2\nline3\n', 'markdown', NULL, 0, 1, '2026-12-14T00:00:00.000000Z', '2026-12-14T00:00:00.000000Z', NULL, NULL, 30)"
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-1', 'doc-v13-1', 1, NULL, 'SingleRev', 'markdown', '', ?, '2026-12-14T00:00:00.000000Z', NULL)"
                    (Only dummyHash)
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v13-2', 'user-v13-a', 'MultiRevNullSnap', 'a\nb2\n', 'markdown', NULL, 0, 3, '2026-12-14T00:00:00.000000Z', '2026-12-14T00:02:00.000000Z', NULL, NULL, 40)"
                -- Real v13 multi-revision document: r1.snapshot_body IS NULL (must be backfilled via telescoping sum)
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-2a', 'doc-v13-2', 1, NULL, 'MultiRevNullSnap', 'markdown', '', ?, '2026-12-14T00:00:00.000000Z', NULL)"
                    (Only dummyHash)
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-2b', 'doc-v13-2', 2, 'rev-v13-2a', 'MultiRevNullSnap', 'markdown', ?, ?, '2026-12-14T00:01:00.000000Z', NULL)"
                    ("@@ -1,3 +1,4 @@\n a\n-b1\n+b2\n c\n+d\n" :: Text, dummyHash)
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-2c', 'doc-v13-2', 3, 'rev-v13-2b', 'MultiRevNullSnap', 'markdown', ?, ?, '2026-12-14T00:02:00.000000Z', NULL)"
                    ("@@ -1,4 +1,2 @@\n a\n b2\n-c\n-d\n" :: Text, dummyHash)
                -- Multi-revision doc starting from empty r1 (snapshot_body NULL) -> r2 adds 2 lines
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v13-3', 'user-v13-a', 'EmptyR1', 'x\ny\n', 'markdown', NULL, 0, 2, '2026-12-14T00:00:00.000000Z', '2026-12-14T00:01:00.000000Z', NULL, NULL, 20)"
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-3a', 'doc-v13-3', 1, NULL, 'EmptyR1', 'markdown', '', ?, '2026-12-14T00:00:00.000000Z', NULL)"
                    (Only dummyHash)
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-3b', 'doc-v13-3', 2, 'rev-v13-3a', 'EmptyR1', 'markdown', ?, ?, '2026-12-14T00:01:00.000000Z', NULL)"
                    ("@@ -0,0 +1,2 @@\n+x\n+y\n" :: Text, dummyHash)
                -- Multi-revision doc with explicit r1.snapshot_body checkpoint
                SQLite.execute_ conn
                    "INSERT INTO documents (id, owner_id, title, body, format, folder, is_pinned, revision, created_at, updated_at, deleted_at, client_request_id, storage_bytes)\
                    \ VALUES ('doc-v13-4', 'user-v13-a', 'ExplicitSnap', 'p\nq\nr\n', 'markdown', NULL, 0, 2, '2026-12-14T00:00:00.000000Z', '2026-12-14T00:01:00.000000Z', NULL, NULL, 20)"
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-4a', 'doc-v13-4', 1, NULL, 'ExplicitSnap', 'markdown', '', ?, '2026-12-14T00:00:00.000000Z', 'p\nq\n')"
                    (Only dummyHash)
                SQLite.execute conn
                    "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at, snapshot_body)\
                    \ VALUES ('rev-v13-4b', 'doc-v13-4', 2, 'rev-v13-4a', 'ExplicitSnap', 'markdown', ?, ?, '2026-12-14T00:01:00.000000Z', NULL)"
                    ("@@ -1,2 +1,3 @@\n p\n q\n+r\n" :: Text, dummyHash)
                SQLite.execute_ conn "PRAGMA user_version = 13"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v13Path
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v13-a")
            doc1Id <- mustRight (mkDocumentId "doc-v13-1")
            doc2Id <- mustRight (mkDocumentId "doc-v13-2")
            doc3Id <- mustRight (mkDocumentId "doc-v13-3")
            doc4Id <- mustRight (mkDocumentId "doc-v13-4")
            lim <- mustRight (mkListLimit 50)
            off <- mustRight (mkListOffset 0)
            rList1 <- mustRight =<< withStorage cfg (\ h -> listDocumentRevisions h alice doc1Id lim off)
            map (\ s -> (nonNegativeIntValue s.addedLines, nonNegativeIntValue s.removedLines, s.note, s.snapshotLabel)) rList1.revisions
                `shouldBe` [(3, 0, Nothing, Nothing)]
            rList2 <- mustRight =<< withStorage cfg (\ h -> listDocumentRevisions h alice doc2Id lim off)
            map (\ s -> (revisionNumberValue s.revision, nonNegativeIntValue s.addedLines, nonNegativeIntValue s.removedLines)) rList2.revisions
                `shouldBe` [(3, 0, 2), (2, 2, 1), (1, 3, 0)]
            rList3 <- mustRight =<< withStorage cfg (\ h -> listDocumentRevisions h alice doc3Id lim off)
            map (\ s -> (revisionNumberValue s.revision, nonNegativeIntValue s.addedLines, nonNegativeIntValue s.removedLines)) rList3.revisions
                `shouldBe` [(2, 2, 0), (1, 0, 0)]
            rList4 <- mustRight =<< withStorage cfg (\ h -> listDocumentRevisions h alice doc4Id lim off)
            map (\ s -> (revisionNumberValue s.revision, nonNegativeIntValue s.addedLines, nonNegativeIntValue s.removedLines)) rList4.revisions
                `shouldBe` [(2, 1, 0), (1, 2, 0)]

m71StorageUsageAndTrashRetentionSpec :: Spec
m71StorageUsageAndTrashRetentionSpec = describe "M71 Phase 1 storage usage summary and per-user trash auto-expiration" $ do
    it "migrates schema v14 to v15 idempotently and defaults trash_retention_days to Nothing" $
        withTempDbPath "m71-v14-migrate.sqlite3" $ \ v14Path -> do
            v14Str <- OS.decodeFS v14Path
            SQLite.withConnection v14Str $ \ conn -> do
                SQLite.execute_ conn
                    "CREATE TABLE users (\
                    \ id TEXT PRIMARY KEY NOT NULL,\
                    \ username TEXT NOT NULL UNIQUE,\
                    \ display_name TEXT,\
                    \ password_hash TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL,\
                    \ updated_at TEXT NOT NULL\
                    \)"
                SQLite.execute_ conn
                    "CREATE TABLE documents (\
                    \ id TEXT PRIMARY KEY NOT NULL,\
                    \ owner_id TEXT NOT NULL,\
                    \ title TEXT NOT NULL,\
                    \ body TEXT NOT NULL,\
                    \ format TEXT NOT NULL,\
                    \ folder TEXT,\
                    \ is_pinned INTEGER NOT NULL DEFAULT 0,\
                    \ revision INTEGER NOT NULL DEFAULT 1,\
                    \ created_at TEXT NOT NULL,\
                    \ updated_at TEXT NOT NULL,\
                    \ deleted_at TEXT,\
                    \ client_request_id TEXT,\
                    \ storage_bytes INTEGER NOT NULL DEFAULT 0\
                    \)"
                SQLite.execute_ conn
                    "CREATE TABLE user_storage_usage (\
                    \ user_id TEXT PRIMARY KEY NOT NULL,\
                    \ active_bytes INTEGER NOT NULL DEFAULT 0,\
                    \ trashed_bytes INTEGER NOT NULL DEFAULT 0,\
                    \ preferences_bytes INTEGER NOT NULL DEFAULT 0\
                    \)"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('user-v14-a', 'v14alice', NULL, 'hash', '2026-12-14T00:00:00.000000Z', '2026-12-14T00:00:00.000000Z')"
                SQLite.execute_ conn
                    "INSERT INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes)\
                    \ VALUES ('user-v14-a', 120, 40, 16)"
                SQLite.execute_ conn "PRAGMA user_version = 14"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig v14Path
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion
            p2 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p2.userVersion `shouldBe` currentSchemaVersion

            alice <- mustRight (mkUserId "user-v14-a")
            summary <- mustRight =<< withStorage cfg (\ h -> getUserStorageUsageSummaryAt h alice (utcAt 2026 12 14 12 0 0 0))
            summary.trashRetentionDays `shouldBe` Nothing
            nonNegativeInt64Value summary.activeBytes `shouldBe` 120
            nonNegativeInt64Value summary.trashedBytes `shouldBe` 40
            nonNegativeInt64Value summary.preferencesBytes `shouldBe` 16
            nonNegativeInt64Value summary.totalBytes `shouldBe` 176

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

                    -- At Dec 5 00:00 (exactly 7 days after Nov 28 00:00), createDocumentWith hits doc limit 2,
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
m75MigrationAndSetBasedSqlSpec = describe "M75 Phase 1: declarative migrations, schema equivalence, and set-based SQL (RF-DB-01 / RF-DB-03)" $ do
    it "keeps declarative schemaMigrations strictly monotonic and contiguous up to currentSchemaVersion" $ do
        let versions :: [Int]
            versions = map (\ (SchemaVersion v, _) -> v) schemaMigrations
        versions `shouldBe` [minSupportedSchemaVersion + 1 .. currentSchemaVersion]

    it "produces equivalent sqlite_master tables, columns, foreign keys, indexes, and triggers between v4->v18 migrated DB and fresh DB" $
        withTempDbPath "m75-fresh.sqlite3" $ \ freshPath ->
            withTempDbPath "m75-migrated-v4.sqlite3" $ \ migratedPath -> do
                -- 1. Fresh v18 DB
                pFresh <- mustRight =<< withStorage (defaultStorageConfig freshPath) inspectStoragePragmas
                pFresh.userVersion `shouldBe` currentSchemaVersion

                -- 2. Realistic v4 DB (tables + v4 indexes + pre-existing rows) migrated through declarative steps to v18
                migratedStr <- OS.decodeFS migratedPath
                SQLite.withConnection migratedStr $ \ conn -> do
                    SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                    SQLite.execute_ conn
                        "CREATE TABLE users (\
                        \ id TEXT PRIMARY KEY NOT NULL,\
                        \ username TEXT NOT NULL UNIQUE CHECK (username = lower(username) AND username = trim(username)),\
                        \ display_name TEXT,\
                        \ password_hash TEXT NOT NULL,\
                        \ created_at TEXT NOT NULL,\
                        \ updated_at TEXT NOT NULL)"
                    SQLite.execute_ conn
                        "CREATE TABLE sessions (\
                        \ token_hash TEXT PRIMARY KEY NOT NULL,\
                        \ user_id TEXT NOT NULL,\
                        \ csrf_token TEXT NOT NULL,\
                        \ created_at TEXT NOT NULL,\
                        \ expires_at TEXT NOT NULL,\
                        \ last_accessed_at TEXT NOT NULL,\
                        \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE)"
                    SQLite.execute_ conn
                        "CREATE TABLE documents (\
                        \ id TEXT PRIMARY KEY NOT NULL,\
                        \ owner_id TEXT NOT NULL,\
                        \ title TEXT NOT NULL,\
                        \ body TEXT NOT NULL,\
                        \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
                        \ folder TEXT,\
                        \ revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),\
                        \ created_at TEXT NOT NULL,\
                        \ updated_at TEXT NOT NULL,\
                        \ deleted_at TEXT,\
                        \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE)"
                    SQLite.execute_ conn
                        "CREATE TABLE document_tags (\
                        \ document_id TEXT NOT NULL,\
                        \ tag TEXT NOT NULL,\
                        \ PRIMARY KEY (document_id, tag),\
                        \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE)"
                    SQLite.execute_ conn
                        "CREATE TABLE document_revisions (\
                        \ id TEXT PRIMARY KEY NOT NULL,\
                        \ document_id TEXT NOT NULL,\
                        \ revision INTEGER NOT NULL CHECK (revision >= 1),\
                        \ parent_revision_id TEXT,\
                        \ title TEXT NOT NULL,\
                        \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
                        \ diff TEXT NOT NULL,\
                        \ content_hash TEXT NOT NULL CHECK (length(content_hash) = 64 AND content_hash NOT GLOB '*[^0-9a-f]*'),\
                        \ created_at TEXT NOT NULL,\
                        \ CHECK ((revision = 1 AND parent_revision_id IS NULL) OR (revision > 1 AND parent_revision_id IS NOT NULL)),\
                        \ UNIQUE (document_id, revision),\
                        \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
                        \ FOREIGN KEY (parent_revision_id) REFERENCES document_revisions(id) DEFERRABLE INITIALLY DEFERRED)"
                    -- v4 indexes
                    SQLite.execute_ conn "CREATE INDEX idx_documents_owner_deleted_updated ON documents (owner_id, deleted_at, updated_at DESC, id ASC)"
                    SQLite.execute_ conn "CREATE INDEX idx_documents_owner_folder ON documents (owner_id, folder) WHERE folder IS NOT NULL"
                    SQLite.execute_ conn "CREATE INDEX idx_document_tags_tag ON document_tags (tag, document_id)"
                    SQLite.execute_ conn "CREATE INDEX idx_document_revisions_parent ON document_revisions (parent_revision_id) WHERE parent_revision_id IS NOT NULL"
                    SQLite.execute_ conn "CREATE INDEX idx_sessions_user_id ON sessions (user_id)"
                    SQLite.execute_ conn "CREATE INDEX idx_sessions_expires_at ON sessions (expires_at)"
                    -- Seed sample data including legacy session & multi-revision document for v13->v14 + v15->v16 + v17->v18
                    SQLite.execute_ conn
                        "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                        \ VALUES ('u-m75', 'm75_legacy', 'Legacy', 'dummyhash', '2026-11-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z')"
                    SQLite.execute_ conn
                        "INSERT INTO sessions (token_hash, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                        \ VALUES ('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb', 'u-m75', '47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU', '2026-11-20T00:00:00.000000Z', '2026-12-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z')"
                    SQLite.execute_ conn
                        "INSERT INTO documents (id, owner_id, title, body, format, folder, revision, created_at, updated_at, deleted_at)\
                        \ VALUES ('doc-m75', 'u-m75', 'M75文書', 'line1\nline2\n', 'markdown', 'work', 2, '2026-11-20T00:00:00.000000Z', '2026-11-20T00:01:00.000000Z', NULL)"
                    SQLite.execute_ conn
                        "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at)\
                        \ VALUES ('rev-m75-1', 'doc-m75', 1, NULL, 'M75文書', 'markdown', '', '0000000000000000000000000000000000000000000000000000000000000000', '2026-11-20T00:00:00.000000Z')"
                    SQLite.execute_ conn
                        "INSERT INTO document_revisions (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at)\
                        \ VALUES ('rev-m75-2', 'doc-m75', 2, 'rev-m75-1', 'M75文書', 'markdown', '@@ -1,1 +1,2 @@\n line1\n+line2\n', '1111111111111111111111111111111111111111111111111111111111111111', '2026-11-20T00:01:00.000000Z')"
                    SQLite.execute_ conn "PRAGMA user_version = 4"

                pMigrated <- mustRight =<< withStorage (defaultStorageConfig migratedPath) inspectStoragePragmas
                pMigrated.userVersion `shouldBe` currentSchemaVersion

                -- 3. Compare normalized sqlite_master (tables, columns+NOT NULL+defaults+PK, foreign keys, indexes, triggers)
                freshStr <- OS.decodeFS freshPath
                freshSnap <- inspectNormalizedSchema freshStr
                migratedSnap <- inspectNormalizedSchema migratedStr
                migratedSnap `shouldBe` freshSnap

                -- 4. Verify sessions column order matches fresh DB and NOT NULL on session_id is strictly enforced
                freshSessCols <- inspectOrderedColumns freshStr "sessions"
                migratedSessCols <- inspectOrderedColumns migratedStr "sessions"
                migratedSessCols `shouldBe` freshSessCols

                eNullInsert <- SQLite.withConnection migratedStr $ \ conn ->
                    try
                        ( SQLite.execute_
                            conn
                            "INSERT INTO sessions (token_hash, session_id, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                            \ VALUES ('cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc', NULL, 'u-m75', 'csrf', '2026-11-20T00:00:00.000000Z', '2026-12-20T00:00:00.000000Z', '2026-11-20T00:00:00.000000Z')"
                        ) :: IO (Either SQLite.SQLError ())
                eNullInsert `shouldSatisfy` isLeft

                -- 5. Verify v13->v14 line counts were accurately backfilled without concurrent cursor mutation
                revCounts <- SQLite.withConnection migratedStr $ \ conn ->
                    SQLite.query_ conn "SELECT revision, added_lines, removed_lines FROM document_revisions WHERE document_id = 'doc-m75' ORDER BY revision ASC"
                        :: IO [(Int, Int, Int)]
                revCounts `shouldBe` [(1, 1, 0), (2, 1, 0)]

    it "repairs pre-M75 migrated v17 DB with nullable sessions.session_id during v17->v18 upgrade without data loss" $
        withTempDbPath "m75-v17-repair.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            () <- mustRight =<< withStorage cfg (\ _ -> pure (Right ()))
            dbStr <- OS.decodeFS dbPath
            -- Downgrade to simulate a pre-M75 DB that had been migrated via old v15->v16 ALTER TABLE
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute_ conn
                    "INSERT INTO users (id, username, display_name, password_hash, created_at, updated_at)\
                    \ VALUES ('u-v17', 'v17_user', NULL, 'hash', '2026-12-01T00:00:00.000000Z', '2026-12-01T00:00:00.000000Z')"
                SQLite.execute_ conn "DROP TABLE sessions"
                SQLite.execute_ conn
                    "CREATE TABLE sessions (\
                    \ token_hash TEXT PRIMARY KEY NOT NULL,\
                    \ user_id TEXT NOT NULL,\
                    \ csrf_token TEXT NOT NULL,\
                    \ created_at TEXT NOT NULL,\
                    \ expires_at TEXT NOT NULL,\
                    \ last_accessed_at TEXT NOT NULL,\
                    \ session_id TEXT,\
                    \ user_agent_summary TEXT,\
                    \ created_ip TEXT,\
                    \ last_seen_ip TEXT,\
                    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE)"
                SQLite.execute_ conn
                    "INSERT INTO sessions (token_hash, user_id, csrf_token, created_at, expires_at, last_accessed_at, session_id)\
                    \ VALUES ('1111111111111111111111111111111111111111111111111111111111111111', 'u-v17', 'csrf1', '2026-12-01T00:00:00.000000Z', '2026-12-20T00:00:00.000000Z', '2026-12-01T00:00:00.000000Z', 'existing-sid-1234')"
                SQLite.execute_ conn
                    "INSERT INTO sessions (token_hash, user_id, csrf_token, created_at, expires_at, last_accessed_at, session_id)\
                    \ VALUES ('2222222222222222222222222222222222222222222222222222222222222222', 'u-v17', 'csrf2', '2026-12-01T00:00:00.000000Z', '2026-12-20T00:00:00.000000Z', '2026-12-01T00:00:00.000000Z', NULL)"
                SQLite.execute_ conn "PRAGMA user_version = 17"

            pUpgraded <- mustRight =<< withStorage cfg inspectStoragePragmas
            pUpgraded.userVersion `shouldBe` currentSchemaVersion
            rows <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query_ conn "SELECT token_hash, session_id FROM sessions ORDER BY token_hash ASC"
                    :: IO [(Text, Text)]
            case rows of
                [(_, sid1), (_, sid2)] -> do
                    sid1 `shouldBe` "existing-sid-1234"
                    sid2 `shouldSatisfy` (not . Txt.null)
                other -> fail ("Expected 2 preserved session rows, got: " <> show other)
            eNullInsert <- SQLite.withConnection dbStr $ \ conn ->
                try
                    ( SQLite.execute_
                        conn
                        "INSERT INTO sessions (token_hash, session_id, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                        \ VALUES ('3333333333333333333333333333333333333333333333333333333333333333', NULL, 'u-v17', 'csrf3', '2026-12-01T00:00:00.000000Z', '2026-12-20T00:00:00.000000Z', '2026-12-01T00:00:00.000000Z')"
                    ) :: IO (Either SQLite.SQLError ())
            eNullInsert `shouldSatisfy` isLeft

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
  where
    normalizeSql :: Text -> Text
    normalizeSql = Txt.unwords . Txt.words

    inspectOrderedColumns :: String -> Text -> IO [(Text, Text, Int, Maybe Text, Int)]
    inspectOrderedColumns dbStr tblName = SQLite.withConnection dbStr $ \ conn -> do
        rows <- SQLite.query_ conn (SQLite.Query ("PRAGMA table_info(" <> tblName <> ")"))
            :: IO [(Int, Text, Text, Int, Maybe Text, Int)]
        pure (map (\ (_, name, colType, notNull, mDflt, pk) -> (name, colType, notNull, mDflt, pk)) rows)

    inspectNormalizedSchema ::
           String
        -> IO
            ( Set Text
            , Map.Map Text (Map.Map Text (Text, Int, Maybe Text, Int))
            , Map.Map Text (Set (Text, Text, Text, Text, Text))
            , Set (Text, Text, Text)
            , Set (Text, Text, Text)
            )
    inspectNormalizedSchema dbStr = SQLite.withConnection dbStr $ \ conn -> do
        tblRows <- SQLite.query_
            conn
            "SELECT name FROM sqlite_master\
            \ WHERE type = 'table'\
            \   AND name NOT LIKE 'sqlite_%'\
            \   AND name NOT LIKE 'documents_fts_%'"
            :: IO [Only Text]
        let tblNames :: [Text]
            tblNames = [n | Only n <- tblRows]
        colPairs <- mapM (\ tbl -> do
            rows <- SQLite.query_ conn (SQLite.Query ("PRAGMA table_info(" <> tbl <> ")"))
                :: IO [(Int, Text, Text, Int, Maybe Text, Int)]
            let colMap :: Map.Map Text (Text, Int, Maybe Text, Int)
                colMap = Map.fromList
                    (map (\ (_, name, colType, notNull, mDflt, pk) -> (name, (colType, notNull, mDflt, pk))) rows)
            pure (tbl, colMap)
            ) tblNames
        fkPairs <- mapM (\ tbl -> do
            rows <- SQLite.query_ conn (SQLite.Query ("PRAGMA foreign_key_list(" <> tbl <> ")"))
                :: IO [(Int, Int, Text, Text, Text, Text, Text, Text)]
            let fkSet :: Set (Text, Text, Text, Text, Text)
                fkSet = Set.fromList
                    (map (\ (_, _, targetTbl, fromCol, toCol, onUpd, onDel, _) -> (targetTbl, fromCol, toCol, onUpd, onDel)) rows)
            pure (tbl, fkSet)
            ) tblNames
        idxRows <- SQLite.query_
            conn
            "SELECT name, tbl_name, sql FROM sqlite_master\
            \ WHERE type = 'index' AND sql IS NOT NULL"
            :: IO [(Text, Text, Text)]
        trgRows <- SQLite.query_
            conn
            "SELECT name, tbl_name, sql FROM sqlite_master\
            \ WHERE type = 'trigger' AND sql IS NOT NULL"
            :: IO [(Text, Text, Text)]
        pure
            ( Set.fromList tblNames
            , Map.fromList colPairs
            , Map.fromList fkPairs
            , Set.fromList (map (\ (n, t, s) -> (n, t, normalizeSql s)) idxRows)
            , Set.fromList (map (\ (n, t, s) -> (n, t, normalizeSql s)) trgRows)
            )

seedUser :: StorageHandle -> Text -> Text -> IO UserId
seedUser storage rawUid rawUname = do
    uid <- mustRight (mkUserId rawUid)
    uname <- mustRight (mkUsername rawUname)
    pw <- mustRight (mkPassword "password-12345")
    pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
    stored <- mustRight =<< createUserWith storage uid (utcAt 2026 11 20 7 0 0 0) uname Nothing pwHash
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
    mustRight =<< createDocumentWith storage ownerId docId ts CreateDocumentRequest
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
