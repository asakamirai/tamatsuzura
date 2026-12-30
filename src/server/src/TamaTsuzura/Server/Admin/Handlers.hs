{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Admin.Handlers
    ( -- * 管理 CLI コマンド実行
      runAdminCommand
    , runAdminCommandWithPrefix
    ) where

import           Control.Exception               (IOException, try)
import qualified Data.Char                       as Char
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Format                (defaultTimeLocale, formatTime)
import qualified System.Directory.OsPath         as DirOS
import qualified System.OsPath                   as OS
import           TamaTsuzura.Common.Api          (DocumentStatusFilter, ListLimit)
import           TamaTsuzura.Common.Auth
    ( DisplayName
    , UserProfile(..)
    , Username
    , ValidatedNewPassword
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateNewPassword
    )
import           TamaTsuzura.Common.Document     (DocumentId, mkDocumentId)
import           TamaTsuzura.Common.Quantity     (positiveIntValue)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Server.Admin.Cli    (AdminCommand(..), PasswordInputSource(..))
import           TamaTsuzura.Server.Auth.Crypto  (PasswordHashParams, hashPassword)
import           TamaTsuzura.Server.Storage
    ( AdminDocumentStorageReport(..)
    , AdminDocumentStorageRow(..)
    , AdminPruneRevisionsPolicy(..)
    , AdminPruneRevisionsReport(..)
    , DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageHandle
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , UserDbInfoRow(..)
    , UserStorageUsage(..)
    , WalCheckpointMode
    , WalCheckpointReport(..)
    , backupDatabase
    , checkDatabaseIntegrity
    , inspectDatabaseInfo
    , listAdminDocumentStorageUsage
    , pruneAdminDocumentRevisions
    , purgeTrashedDocuments
    , purgeTrashedDocumentsByUserRetention
    , recalculateStorageUsage
    , totalStorageBytes
    , vacuumDatabase
    , walCheckpointDatabase
    , walCheckpointModeToSql
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth
    ( Ipv6RateLimitPrefixBits
    , StoredUser(..)
    , createUser
    , defaultIpv6RateLimitPrefixBits
    , deleteUserById
    , deleteUserSessions
    , getUserByUsername
    , listUsers
    , normalizeIpAddress
    , purgeExpiredRateLimits
    , purgeExpiredSessions
    , unlockIpRateLimitsWithPrefix
    , unlockUserRateLimits
    , updateUserPassword
    )

-- | 既定の IPv6 レート制限プレフィックス長 (@/64@) で管理 CLI コマンドを実行し、
-- 成功メッセージまたはエラーメッセージを返す。
-- @create-user@ 以外のサブコマンドでは未存在の @--db-path@ に対するサイレント新規 DB 作成を防止する。
runAdminCommand ::
       StorageConfig
    -> PasswordHashParams
    -> IO Text
    -> AdminCommand
    -> IO (Either Text Text)
runAdminCommand storageCfg hashParams =
    runAdminCommandWithPrefix storageCfg hashParams defaultIpv6RateLimitPrefixBits

-- | 指定した IPv6 レート制限プレフィックス長で管理 CLI コマンドを実行する。
runAdminCommandWithPrefix ::
       StorageConfig
    -> PasswordHashParams
    -> Ipv6RateLimitPrefixBits
    -> IO Text
    -> AdminCommand
    -> IO (Either Text Text)
runAdminCommandWithPrefix storageCfg hashParams ipv6PrefixBits readStdinPw cmd = case cmd of
    AdminCreateUser rawUname mRawDisp pwSrc ->
        handleCreateUser storageCfg hashParams readStdinPw rawUname mRawDisp pwSrc
    _ -> do
        eDbOk <- ensureExistingDatabase storageCfg.target
        case eDbOk of
            Left err -> pure (Left err)
            Right () -> dispatchExistingDbCommand storageCfg hashParams ipv6PrefixBits readStdinPw cmd

dispatchExistingDbCommand ::
       StorageConfig
    -> PasswordHashParams
    -> Ipv6RateLimitPrefixBits
    -> IO Text
    -> AdminCommand
    -> IO (Either Text Text)
dispatchExistingDbCommand storageCfg hashParams ipv6PrefixBits readStdinPw cmd = case cmd of
    AdminCreateUser{}                               -> pure (Left "Unexpected create-user command")
    AdminResetPassword u pwSrc                      -> handleResetPassword storageCfg hashParams readStdinPw u pwSrc
    AdminDeleteUser u                               -> handleDeleteUser storageCfg u
    AdminListUsers                                  -> handleListUsers storageCfg
    AdminRevokeSessions u                           -> handleRevokeSessions storageCfg u
    AdminUnlockUser u                               -> handleUnlockUser storageCfg u
    AdminUnlockIp rawIp                             -> handleUnlockIp storageCfg ipv6PrefixBits rawIp
    AdminPurgeSessions                              -> handlePurgeSessions storageCfg
    AdminPurgeRateLimits                            -> handlePurgeRateLimits storageCfg
    AdminPurgeTrash days                            -> handlePurgeTrash storageCfg days
    AdminPurgeTrashByUserRetention                  -> handlePurgeTrashByUserRetention storageCfg
    AdminRecalculateStorage                         -> handleRecalculateStorage storageCfg
    AdminBackup rawOutPath                          -> handleBackup storageCfg rawOutPath
    AdminWalCheckpoint cpMode                       -> handleWalCheckpoint storageCfg cpMode
    AdminVacuum                                     -> handleVacuum storageCfg
    AdminIntegrityCheck                             -> handleIntegrityCheck storageCfg
    AdminDbInfo                                     -> handleDbInfo storageCfg
    AdminStorageUsage mU st lim                     -> handleStorageUsage storageCfg mU st lim
    AdminPruneRevisions pol mU mDoc st isDry runVac -> handlePruneRevisions storageCfg pol mU mDoc st isDry runVac

-- ---------------------------------------------------------------------------
-- ユーザー・セッション管理コマンド
-- ---------------------------------------------------------------------------

handleCreateUser ::
       StorageConfig
    -> PasswordHashParams
    -> IO Text
    -> Text
    -> Maybe Text
    -> PasswordInputSource
    -> IO (Either Text Text)
handleCreateUser storageCfg hashParams readStdinPw rawUname mRawDisp pwSrc = do
    eRawPw <- resolvePassword readStdinPw pwSrc
    case eRawPw >>= validateCreateInputs rawUname mRawDisp of
        Left err -> pure (Left err)
        Right (uname, mDisp, pw) -> do
            eHash <- hashPassword hashParams pw
            case eHash of
                Left hashErr -> pure (Left ("Failed to hash password: " <> Txt.pack (show hashErr)))
                Right pwHash ->
                    runStorageResult storageCfg (\ h -> createUser h uname mDisp pwHash) $ \ stored ->
                        "Created user @"
                            <> toText stored.profile.username
                            <> " (id="
                            <> toText stored.profile.id
                            <> ")"

handleResetPassword ::
       StorageConfig
    -> PasswordHashParams
    -> IO Text
    -> Text
    -> PasswordInputSource
    -> IO (Either Text Text)
handleResetPassword storageCfg hashParams readStdinPw rawUname pwSrc = do
    eRawPw <- resolvePassword readStdinPw pwSrc
    case eRawPw >>= validateResetInputs rawUname of
        Left err -> pure (Left err)
        Right (uname, pw) -> do
            eHash <- hashPassword hashParams pw
            case eHash of
                Left hashErr -> pure (Left ("Failed to hash password: " <> Txt.pack (show hashErr)))
                Right pwHash ->
                    withExistingUser storageCfg uname (\ h stored -> updateUserPassword h stored.profile.id pwHash) $ \ () ->
                        "Password reset and all sessions revoked for @" <> toText uname

handleDeleteUser :: StorageConfig -> Text -> IO (Either Text Text)
handleDeleteUser storageCfg rawUname =
    case mkUsername rawUname of
        Left vErr -> pure (Left (toText vErr))
        Right uname ->
            withExistingUser storageCfg uname (\ h stored -> deleteUserById h stored.profile.id) $ \ () ->
                "Deleted user @" <> toText uname <> " and all owned data"

handleListUsers :: StorageConfig -> IO (Either Text Text)
handleListUsers storageCfg =
    runStorageResult storageCfg listUsers $ \ users -> case users of
        [] -> "No users found."
        _  -> Txt.intercalate "\n" (map formatUserLine users)

handleRevokeSessions :: StorageConfig -> Text -> IO (Either Text Text)
handleRevokeSessions storageCfg rawUname =
    case mkUsername rawUname of
        Left vErr -> pure (Left (toText vErr))
        Right uname ->
            withExistingUser storageCfg uname (\ h stored -> deleteUserSessions h stored.profile.id) $ \ count ->
                "Revoked " <> Txt.pack (show count) <> " session(s) for @" <> toText uname

-- ---------------------------------------------------------------------------
-- レート制限・ゴミ箱／期限切れ掃除コマンド
-- ---------------------------------------------------------------------------

handleUnlockUser :: StorageConfig -> Text -> IO (Either Text Text)
handleUnlockUser storageCfg rawUname =
    case mkUsername rawUname of
        Left vErr -> pure (Left (toText vErr))
        Right uname ->
            runStorageResult storageCfg (`unlockUserRateLimits` uname) $ \ count ->
                "Unlocked @" <> toText uname <> " (cleared " <> Txt.pack (show count) <> " rate-limit record(s))"

handleUnlockIp :: StorageConfig -> Ipv6RateLimitPrefixBits -> Text -> IO (Either Text Text)
handleUnlockIp storageCfg ipv6PrefixBits rawIp =
    let ip :: Text
        ip = normalizeIpAddress rawIp
    in  if Txt.null ip || Txt.any (\ c -> Char.isSpace c || Char.isControl c) ip
            then pure (Left "--ip must be a non-empty address without whitespace or control characters")
            else
                runStorageResult storageCfg (\ h -> unlockIpRateLimitsWithPrefix ipv6PrefixBits h ip) $ \ count ->
                    "Unlocked IP " <> ip <> " (cleared " <> Txt.pack (show count) <> " rate-limit record(s))"

handlePurgeSessions :: StorageConfig -> IO (Either Text Text)
handlePurgeSessions storageCfg =
    runStorageResult storageCfg purgeExpiredSessions $ \ count ->
        "Purged " <> Txt.pack (show count) <> " expired session(s)"

handlePurgeRateLimits :: StorageConfig -> IO (Either Text Text)
handlePurgeRateLimits storageCfg =
    runStorageResult storageCfg purgeExpiredRateLimits $ \ count ->
        "Purged " <> Txt.pack (show count) <> " expired rate-limit record(s)"

handlePurgeTrash :: StorageConfig -> Int -> IO (Either Text Text)
handlePurgeTrash storageCfg olderThanDays =
    runStorageResult storageCfg (`purgeTrashedDocuments` olderThanDays) $ \ count ->
        "Purged "
            <> Txt.pack (show count)
            <> " trashed document(s) (older-than-days="
            <> Txt.pack (show olderThanDays)
            <> ")"

handlePurgeTrashByUserRetention :: StorageConfig -> IO (Either Text Text)
handlePurgeTrashByUserRetention storageCfg =
    runStorageResult storageCfg purgeTrashedDocumentsByUserRetention $ \ count ->
        "Purged "
            <> Txt.pack (show count)
            <> " trashed document(s) (mode=user-retention)"

-- ---------------------------------------------------------------------------
-- データベース保守・診断コマンド
-- ---------------------------------------------------------------------------

handleRecalculateStorage :: StorageConfig -> IO (Either Text Text)
handleRecalculateStorage storageCfg =
    runStorageResult storageCfg recalculateStorageUsage $ \ report ->
        "Recalculated storage usage for "
            <> Txt.pack (show report.userCount)
            <> " user(s) / "
            <> Txt.pack (show report.documentCount)
            <> " document(s) (repaired "
            <> Txt.pack (show report.driftedUserCount)
            <> " drifted user(s), "
            <> Txt.pack (show report.driftedDocumentCount)
            <> " drifted document(s))"

handleBackup :: StorageConfig -> String -> IO (Either Text Text)
handleBackup storageCfg rawOutPath = do
    eOutPath <- try (OS.encodeFS rawOutPath) :: IO (Either IOException OS.OsPath)
    case eOutPath of
        Left ioErr -> pure (Left ("Invalid backup output path: " <> Txt.pack (show ioErr)))
        Right outOsPath ->
            runStorageResult storageCfg (`backupDatabase` outOsPath) $ \ () ->
                "Backed up database to " <> Txt.pack rawOutPath

handleWalCheckpoint :: StorageConfig -> WalCheckpointMode -> IO (Either Text Text)
handleWalCheckpoint storageCfg cpMode =
    runStorageResult storageCfg (`walCheckpointDatabase` cpMode) $ \ report ->
        "WAL checkpoint completed (mode="
            <> walCheckpointModeToSql report.mode
            <> ", busy="
            <> Txt.pack (show report.busy)
            <> ", log_frames="
            <> Txt.pack (show report.logFrames)
            <> ", checkpointed_frames="
            <> Txt.pack (show report.checkpointedFrames)
            <> ")"

handleVacuum :: StorageConfig -> IO (Either Text Text)
handleVacuum storageCfg =
    runStorageResult storageCfg vacuumDatabase $ \ () ->
        "Database VACUUM completed"

handleIntegrityCheck :: StorageConfig -> IO (Either Text Text)
handleIntegrityCheck storageCfg = do
    eRes <- withStorage storageCfg checkDatabaseIntegrity
    pure $ case eRes of
        Left storageErr -> Left (formatStorageErr storageErr)
        Right report
            | report.isOk -> Right "Database integrity check passed (ok)"
            | otherwise   -> Left ("Database integrity check failed:\n" <> Txt.intercalate "\n" report.messages)

handleDbInfo :: StorageConfig -> IO (Either Text Text)
handleDbInfo storageCfg =
    runStorageResult storageCfg (`inspectDatabaseInfo` storageCfg.target) formatDbInfoReport

handleStorageUsage ::
       StorageConfig
    -> Maybe Text
    -> DocumentStatusFilter
    -> ListLimit
    -> IO (Either Text Text)
handleStorageUsage storageCfg Nothing statusFilter limit =
    runStorageResult storageCfg (\ h -> listAdminDocumentStorageUsage h Nothing statusFilter limit) (formatAdminStorageReport Nothing statusFilter)
handleStorageUsage storageCfg (Just rawUname) statusFilter limit =
    case mkUsername rawUname of
        Left vErr   -> pure (Left (toText vErr))
        Right uname ->
            withExistingUser storageCfg uname (\ h stored -> listAdminDocumentStorageUsage h (Just stored.profile.id) statusFilter limit) (formatAdminStorageReport (Just uname) statusFilter)

handlePruneRevisions ::
       StorageConfig
    -> AdminPruneRevisionsPolicy
    -> Maybe Text
    -> Maybe Text
    -> DocumentStatusFilter
    -> Bool
    -> Bool
    -> IO (Either Text Text)
handlePruneRevisions storageCfg policy mRawUname mRawDocId statusFilter isDryRun runVacuum =
    case traverse mkDocumentId mRawDocId of
        Left vErr -> pure (Left (toText vErr))
        Right mDocId -> case mRawUname of
            Nothing ->
                executePrune Nothing mDocId
            Just rawUname -> case mkUsername rawUname of
                Left vErr   -> pure (Left (toText vErr))
                Right uname -> executePrune (Just uname) mDocId
  where
    executePrune :: Maybe Username -> Maybe DocumentId -> IO (Either Text Text)
    executePrune mUname mDocId = do
        eReport <- withStorage storageCfg $ \ h -> case mUname of
            Nothing ->
                fmap Right <$> pruneAdminDocumentRevisions h policy Nothing mDocId statusFilter isDryRun
            Just uname -> do
                eUser <- getUserByUsername h uname
                case eUser of
                    Left err            -> pure (Left err)
                    Right Nothing       -> pure (Right (Left ("User not found: @" <> toText uname)))
                    Right (Just stored) ->
                        fmap Right <$> pruneAdminDocumentRevisions h policy (Just stored.profile.id) mDocId statusFilter isDryRun
        case eReport of
            Left storageErr  -> pure (Left (formatStorageErr storageErr))
            Right (Left err) -> pure (Left err)
            Right (Right report) ->
                if runVacuum && not isDryRun && report.deletedRevisions > 0
                    then do
                        eVac <- withStorage storageCfg vacuumDatabase
                        pure $ case eVac of
                            Left vacErr ->
                                Left (formatAdminPruneReport policy mUname mDocId statusFilter report False <> "\nVACUUM failed: " <> formatStorageErr vacErr)
                            Right () ->
                                Right (formatAdminPruneReport policy mUname mDocId statusFilter report True)
                    else
                        pure (Right (formatAdminPruneReport policy mUname mDocId statusFilter report False))

-- ---------------------------------------------------------------------------
-- 共通ヘルパ・フォーマッタ
-- ---------------------------------------------------------------------------

ensureExistingDatabase :: StorageTarget -> IO (Either Text ())
ensureExistingDatabase StorageMemory = pure (Right ())
ensureExistingDatabase (StorageFile dbPath) = do
    exists <- DirOS.doesFileExist dbPath
    if exists
        then pure (Right ())
        else do
            eDecoded <- try (OS.decodeFS dbPath) :: IO (Either IOException FilePath)
            let pathLabel :: Text
                pathLabel = either (const "<invalid-path>") Txt.pack eDecoded
            pure (Left ("Database file does not exist: " <> pathLabel))

runStorageResult ::
       StorageConfig
    -> (StorageHandle -> IO (Either StorageError a))
    -> (a -> Text)
    -> IO (Either Text Text)
runStorageResult storageCfg action onSuccess = do
    eRes <- withStorage storageCfg action
    pure $ case eRes of
        Left storageErr -> Left (formatStorageErr storageErr)
        Right val       -> Right (onSuccess val)

withExistingUser ::
       StorageConfig
    -> Username
    -> (StorageHandle -> StoredUser -> IO (Either StorageError a))
    -> (a -> Text)
    -> IO (Either Text Text)
withExistingUser storageCfg uname action onSuccess = do
    eRes <- withStorage storageCfg $ \ h -> do
        eUser <- getUserByUsername h uname
        case eUser of
            Left err            -> pure (Left err)
            Right Nothing       -> pure (Right (Left ("User not found: @" <> toText uname)))
            Right (Just stored) -> fmap Right <$> action h stored
    pure $ case eRes of
        Left storageErr  -> Left (formatStorageErr storageErr)
        Right (Left err) -> Left err
        Right (Right v)  -> Right (onSuccess v)

resolvePassword :: IO Text -> PasswordInputSource -> IO (Either Text Text)
resolvePassword readStdin PasswordFromStdin = do
    stripped <- Txt.dropWhileEnd (\ ch -> ch == '\n' || ch == '\r') <$> readStdin
    if Txt.any (\ ch -> ch == '\n' || ch == '\r') stripped
        then pure (Left "Password read from stdin must be a single line without embedded line breaks")
        else pure (Right stripped)

validateCreateInputs :: Text -> Maybe Text -> Text -> Either Text (Username, Maybe DisplayName, ValidatedNewPassword)
validateCreateInputs rawU mRawD rawP = do
    u <- mapVal (mkUsername rawU)
    d <- case mRawD of
        Nothing -> Right Nothing
        Just rawD
            | Txt.null (Txt.strip rawD) -> Right Nothing
            | otherwise                 -> Just <$> mapVal (mkDisplayName (Txt.strip rawD))
    p <- mapVal (mkPassword rawP >>= validateNewPassword)
    Right (u, d, p)

validateResetInputs :: Text -> Text -> Either Text (Username, ValidatedNewPassword)
validateResetInputs rawU rawP = do
    u <- mapVal (mkUsername rawU)
    p <- mapVal (mkPassword rawP >>= validateNewPassword)
    Right (u, p)

mapVal :: ToText e => Either e a -> Either Text a
mapVal (Left err)  = Left (toText err)
mapVal (Right val) = Right val

formatUserLine :: UserProfile -> Text
formatUserLine prof =
    "@"
        <> toText prof.username
        <> "\tid="
        <> toText prof.id
        <> "\tdisplay_name="
        <> maybe "-" toText prof.displayName
        <> "\tcreated_at="
        <> Txt.pack (formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" prof.createdAt)

formatDbInfoReport :: DatabaseInfoReport -> Text
formatDbInfoReport report =
    let summaryLines :: [Text]
        summaryLines =
            [ "schema_version="
                <> Txt.pack (show report.pragmas.userVersion)
                <> " journal_mode="
                <> report.pragmas.journalMode
                <> " busy_timeout_ms="
                <> Txt.pack (show report.pragmas.busyTimeoutMs)
                <> " foreign_keys="
                <> (if report.pragmas.foreignKeys then "on" else "off")
            , "db_file_bytes="
                <> formatMaybeVal report.dbFileBytes
                <> " wal_file_bytes="
                <> formatMaybeVal report.walFileBytes
                <> " shm_file_bytes="
                <> formatMaybeVal report.shmFileBytes
            , "pages="
                <> Txt.pack (show report.pageCount)
                <> " page_size="
                <> Txt.pack (show report.pageSize)
                <> " freelist_pages="
                <> Txt.pack (show report.freelistCount)
            , "users="
                <> Txt.pack (show report.userCount)
                <> " documents="
                <> Txt.pack (show report.documentCount)
                <> " trashed_documents="
                <> Txt.pack (show report.trashedDocumentCount)
                <> " active_sessions="
                <> Txt.pack (show report.activeSessionCount)
                <> " expired_sessions="
                <> Txt.pack (show report.expiredSessionCount)
                <> " active_shares="
                <> Txt.pack (show report.activeShareCount)
            ]

        userLines :: [Text]
        userLines = case report.users of
            []   -> ["users_detail=none"]
            rows -> map formatUserDbRow rows
    in  Txt.intercalate "\n" (summaryLines <> userLines)

formatMaybeVal :: Show a => Maybe a -> Text
formatMaybeVal Nothing  = "n/a"
formatMaybeVal (Just n) = Txt.pack (show n)

formatUserDbRow :: UserDbInfoRow -> Text
formatUserDbRow row =
    "@"
        <> row.username
        <> "\tactive_docs="
        <> Txt.pack (show row.activeDocuments)
        <> "\ttrashed_docs="
        <> Txt.pack (show row.trashedDocuments)
        <> "\tactive_bytes="
        <> Txt.pack (show row.usage.activeBytes)
        <> "\ttrashed_bytes="
        <> Txt.pack (show row.usage.trashedBytes)
        <> "\tpreferences_bytes="
        <> Txt.pack (show row.usage.preferencesBytes)
        <> "\ttemplates_bytes="
        <> Txt.pack (show row.usage.templatesBytes)
        <> "\ttotal_bytes="
        <> Txt.pack (show (totalStorageBytes row.usage))

formatAdminStorageReport :: Maybe Username -> DocumentStatusFilter -> AdminDocumentStorageReport -> Text
formatAdminStorageReport mUser statusFilter report =
    let userSuffix :: Text
        userSuffix = case mUser of
            Nothing -> ""
            Just u  -> " user=@" <> toText u

        headerLine :: Text
        headerLine =
            "documents="
                <> Txt.pack (show (length report.documents))
                <> "/"
                <> Txt.pack (show report.totalDocuments)
                <> " total_storage_bytes="
                <> Txt.pack (show report.totalStorageBytes)
                <> " status="
                <> toText statusFilter
                <> userSuffix

        docLines :: [Text]
        docLines = case report.documents of
            []   -> ["documents_detail=none"]
            rows -> map formatDocRow rows
    in  Txt.intercalate "\n" (headerLine : docLines)
  where
    formatDocRow :: AdminDocumentStorageRow -> Text
    formatDocRow row =
        let statusLabel :: Text
            statusLabel = if row.isTrashed then "trashed" else "active"

            cleanTitle :: Text
            cleanTitle = Txt.map sanitizeChar row.title
        in  "@"
                <> row.username
                <> "\tid="
                <> row.docId
                <> "\tstatus="
                <> statusLabel
                <> "\trevisions="
                <> Txt.pack (show row.revision)
                <> "\tstorage_bytes="
                <> Txt.pack (show row.storageBytes)
                <> "\tcurrent_bytes="
                <> Txt.pack (show row.currentBytes)
                <> "\thistory_bytes="
                <> Txt.pack (show row.historyBytes)
                <> "\ttitle="
                <> cleanTitle

    sanitizeChar :: Char -> Char
    sanitizeChar ch
        | Char.isControl ch = ' '
        | otherwise         = ch

formatAdminPruneReport ::
       AdminPruneRevisionsPolicy
    -> Maybe Username
    -> Maybe DocumentId
    -> DocumentStatusFilter
    -> AdminPruneRevisionsReport
    -> Bool
    -> Text
formatAdminPruneReport policy mUser mDocId statusFilter report vacuumed =
    let modeLabel :: Text
        modeLabel = if report.dryRun then "dry-run" else "applied"

        policyLabel :: Text
        policyLabel = case policy of
            AdminPruneKeepLatest k     -> "keep_latest=" <> Txt.pack (show (positiveIntValue k))
            AdminPruneOlderThanDays d  -> "older_than_days=" <> Txt.pack (show (positiveIntValue d))

        scopeParts :: [Text]
        scopeParts =
            [ "status=" <> toText statusFilter ]
                <> [ "user=@" <> toText u | Just u <- [mUser] ]
                <> [ "document_id=" <> toText d | Just d <- [mDocId] ]

        summaryLine :: Text
        summaryLine =
            "prune-revisions ("
                <> modeLabel
                <> ", "
                <> policyLabel
                <> ", "
                <> Txt.intercalate ", " scopeParts
                <> "): scanned_documents="
                <> Txt.pack (show report.scannedDocuments)
                <> " affected_documents="
                <> Txt.pack (show report.affectedDocuments)
                <> " deleted_revisions="
                <> Txt.pack (show report.deletedRevisions)
                <> " deleted_named_snapshots="
                <> Txt.pack (show report.deletedNamedSnapshots)
                <> " freed_bytes="
                <> Txt.pack (show report.freedBytes)
                <> (if vacuumed then " vacuum=completed" else "")

        vacuumHint :: [Text]
        vacuumHint
            | not report.dryRun && not vacuumed && report.deletedRevisions > 0 =
                ["Hint: Freed SQLite pages will be reused automatically; run 'tamatsuzura-admin vacuum' to shrink the physical database file."]
            | otherwise = []
    in  Txt.intercalate "\n" (summaryLine : vacuumHint)

formatStorageErr :: StorageError -> Text
formatStorageErr (UsernameAlreadyExists u)      = "Username already exists: @" <> toText u
formatStorageErr (DocumentNotFound docId)       = "Document not found: " <> toText docId
formatStorageErr (SqliteOperationError msg)     = msg
formatStorageErr err@LegacySchemaVersion{}      = toText err
formatStorageErr err@UnsupportedSchemaVersion{} = toText err
formatStorageErr other                          = Txt.pack (show other)
