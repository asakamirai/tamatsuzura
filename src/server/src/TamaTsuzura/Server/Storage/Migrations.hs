{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Migrations
    ( -- * 宣言的スキーママイグレーション
      schemaMigrations
    , initializeSchema
    ) where

import           Control.Monad                         (forM_, unless, void)
import           Control.Monad.IO.Class                (liftIO)
import           Data.Text                             (Text)
import qualified Data.UUID                             as UUID
import qualified Data.UUID.V4                          as UUID4
import           Database.SQLite.Simple                (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple                as SQLite
import           TamaTsuzura.Common.Diff               (UnifiedDiff(..), countUnifiedDiffLines, splitTextLines)
import           TamaTsuzura.Common.Text               (ToText(..))
import           TamaTsuzura.Server.Storage.Error      (StorageError(..))
import           TamaTsuzura.Server.Storage.IndexSync  (rebuildDocumentLinksIndexInTx, rebuildFtsIndexInTx)
import           TamaTsuzura.Server.Storage.Schema
    ( SchemaVersion(..)
    , applyInitialSchema
    , createAuthRateLimitsLockedIndexSql
    , createAuthRateLimitsTableSql
    , createDocumentFtsMapTableSql
    , createDocumentLinksOwnerTargetIdIndexSql
    , createDocumentLinksOwnerTargetTitleIndexSql
    , createDocumentLinksSourceIndexSql
    , createDocumentLinksTableSql
    , createDocumentSharesOwnerIndexSql
    , createDocumentSharesTableSql
    , createDocumentSharesTokenIndexSql
    , createDocumentTemplatesOwnerUpdatedIndexSql
    , createDocumentTemplatesTableSql
    , createDocumentsFtsDeleteTriggerSql
    , createDocumentsFtsInsertTriggerSql
    , createDocumentsFtsTableSql
    , createDocumentsFtsUpdateTriggerSql
    , createOwnerClientRequestIdIndexSql
    , createOwnerDeletedPinnedUpdatedIndexSql
    , createRevisionsCheckpointIndexSql
    , createRevisionsSnapshotLabelIndexSql
    , createSessionsExpiresIndexSql
    , createSessionsSessionIdIndexSql
    , createSessionsTableSql
    , createSessionsTableSqlNamed
    , createSessionsUserIndexSql
    , createUserCursorPositionsDocumentIndexSql
    , createUserCursorPositionsTableSql
    , createUserCursorPositionsUpdatedIndexSql
    , createUserPreferencesTableSql
    , createUserStorageUsageTableSql
    , currentSchemaVersion
    , minSupportedSchemaVersion
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageTx
    , TxMode(..)
    , catchSqliteErrors
    , runImmediateTxOnConn
    , txExecute
    , txExecute_
    , txFold_
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Usage      (recalculateStorageUsageInTx)

data TableInfoRow = TableInfoRow
    { colName :: !Text
    , colType :: !Text
    , notNull :: !Int
    }

instance FromRow TableInfoRow where
    fromRow = do
        _ <- field @SQLite.SQLData
        name <- field
        cType <- field
        nn <- field
        _ <- field @SQLite.SQLData
        _ <- field @SQLite.SQLData
        pure TableInfoRow { colName = name, colType = cType, notNull = nn }

data DiffBackfillRow = DiffBackfillRow
    { revId   :: !Text
    , rawDiff :: !Text
    }

instance FromRow DiffBackfillRow where
    fromRow = DiffBackfillRow <$> field <*> field

data R1BackfillRow = R1BackfillRow
    { revId        :: !Text
    , snapshotBody :: !(Maybe Text)
    , currentBody  :: !Text
    , netDelta     :: !Int
    }

instance FromRow R1BackfillRow where
    fromRow = R1BackfillRow <$> field <*> field <*> field <*> field

-- | 宣言的スキーママイグレーション一覧 (移行後バージョンの厳密昇順)。
-- ファントム型 @StorageTx 'ReadWrite ()@ で書き込みトランザクション内実行をコンパイル時保証する。
schemaMigrations :: [(SchemaVersion, StorageTx 'ReadWrite ())]
schemaMigrations =
    [ (SchemaVersion 5,  migrateV4ToV5)
    , (SchemaVersion 6,  migrateV5ToV6)
    , (SchemaVersion 7,  migrateV6ToV7)
    , (SchemaVersion 8,  migrateV7ToV8)
    , (SchemaVersion 9,  migrateV8ToV9)
    , (SchemaVersion 10, migrateV9ToV10)
    , (SchemaVersion 11, migrateV10ToV11)
    , (SchemaVersion 12, migrateV11ToV12)
    , (SchemaVersion 13, migrateV12ToV13)
    , (SchemaVersion 14, migrateV13ToV14)
    , (SchemaVersion 15, migrateV14ToV15)
    , (SchemaVersion 16, migrateV15ToV16)
    , (SchemaVersion 17, migrateV16ToV17)
    , (SchemaVersion 18, migrateV17ToV18)
    ]

-- | データベーススキーマを冪等に初期化および段階マイグレーションする。
-- 読み取り専用リクエストが不要な書き込みロックを取らないよう、まずトランザクション外で
-- @PRAGMA user_version@ を確認する (ダブルチェックロッキング)。
-- 未初期化 (@0@) または移行対象バージョンの場合のみ @BEGIN IMMEDIATE@ トランザクションへ入り、
-- 再確認した上で初期スキーマ作成または宣言的マイグレーションを原子的に適用する。
initializeSchema :: SQLite.Connection -> IO (Either StorageError ())
initializeSchema conn = catchSqliteErrors $ do
    eVersion <- readUserVersion conn
    case eVersion of
        Left err -> pure (Left err)
        Right version
            | version == currentSchemaVersion ->
                pure (Right ())
            | isSupportedMigrationStart version ->
                runImmediateTxOnConn conn $ do
                    rechecked <- readUserVersionInTx
                    if rechecked == currentSchemaVersion
                        then pure ()
                        else if rechecked == 0
                            then applyInitialSchema
                            else if isSupportedMigrationStart rechecked
                                then applyMigrationsFrom (SchemaVersion rechecked)
                                else txThrowError (UnsupportedSchemaVersion rechecked currentSchemaVersion)
            | otherwise ->
                pure (Left (UnsupportedSchemaVersion version currentSchemaVersion))
  where
    isSupportedMigrationStart :: Int -> Bool
    isSupportedMigrationStart v =
        v == 0 || (v >= minSupportedSchemaVersion && v < currentSchemaVersion)

    readUserVersion :: SQLite.Connection -> IO (Either StorageError Int)
    readUserVersion c = do
        rows <- SQLite.query_ c "PRAGMA user_version" :: IO [Only Int]
        pure $ case rows of
            [Only val] -> Right val
            _          -> Left (CorruptedData "Unexpected result row count for pragma: PRAGMA user_version")

    readUserVersionInTx :: StorageTx 'ReadWrite Int
    readUserVersionInTx = do
        rows <- txQuery_ "PRAGMA user_version" :: StorageTx 'ReadWrite [Only Int]
        case rows of
            [Only val] -> pure val
            _          -> txThrowError (CorruptedData "Unexpected result row count for pragma: PRAGMA user_version")

applyMigrationsFrom :: SchemaVersion -> StorageTx 'ReadWrite ()
applyMigrationsFrom startVer =
    forM_ pendingSteps $ \ (targetVer, stepAction) -> do
        stepAction
        txExecute_ (SQLite.Query ("PRAGMA user_version = " <> toText targetVer))
  where
    pendingSteps :: [(SchemaVersion, StorageTx 'ReadWrite ())]
    pendingSteps = filter (\ (targetVer, _) -> targetVer > startVer) schemaMigrations

hasTableColumnInTx :: Text -> Text -> StorageTx m Bool
hasTableColumnInTx tableName targetCol = do
    rows <- txQuery_ (SQLite.Query ("PRAGMA table_info(" <> tableName <> ")")) :: StorageTx m [TableInfoRow]
    pure (any (\ r -> r.colName == targetCol) rows)

migrateV4ToV5 :: StorageTx 'ReadWrite ()
migrateV4ToV5 = do
    hasSnapshotCol <- hasTableColumnInTx "document_revisions" "snapshot_body"
    unless hasSnapshotCol $
        txExecute_ "ALTER TABLE document_revisions ADD COLUMN snapshot_body TEXT"
    txExecute_ createRevisionsCheckpointIndexSql

migrateV5ToV6 :: StorageTx 'ReadWrite ()
migrateV5ToV6 = do
    txExecute_ createAuthRateLimitsTableSql
    txExecute_ createAuthRateLimitsLockedIndexSql

migrateV6ToV7 :: StorageTx 'ReadWrite ()
migrateV6ToV7 = do
    hasClientReqCol <- hasTableColumnInTx "documents" "client_request_id"
    unless hasClientReqCol $
        txExecute_ "ALTER TABLE documents ADD COLUMN client_request_id TEXT"
    txExecute_ createOwnerClientRequestIdIndexSql

migrateV7ToV8 :: StorageTx 'ReadWrite ()
migrateV7ToV8 = do
    hasPinnedCol <- hasTableColumnInTx "documents" "is_pinned"
    unless hasPinnedCol $
        txExecute_ "ALTER TABLE documents ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1))"
    txExecute_ createOwnerDeletedPinnedUpdatedIndexSql

migrateV8ToV9 :: StorageTx 'ReadWrite ()
migrateV8ToV9 = do
    txExecute_ createUserPreferencesTableSql
    txExecute_ createUserCursorPositionsTableSql
    txExecute_ createUserCursorPositionsUpdatedIndexSql
    txExecute_ createUserCursorPositionsDocumentIndexSql

migrateV9ToV10 :: StorageTx 'ReadWrite ()
migrateV9ToV10 = do
    hasStorageBytesCol <- hasTableColumnInTx "documents" "storage_bytes"
    unless hasStorageBytesCol $
        txExecute_ "ALTER TABLE documents ADD COLUMN storage_bytes INTEGER NOT NULL DEFAULT 0 CHECK (storage_bytes >= 0)"
    txExecute_ createUserStorageUsageTableSql
    void recalculateStorageUsageInTx

migrateV10ToV11 :: StorageTx 'ReadWrite ()
migrateV10ToV11 = do
    txExecute_ createDocumentFtsMapTableSql
    txExecute_ createDocumentsFtsTableSql
    txExecute_ createDocumentsFtsInsertTriggerSql
    txExecute_ createDocumentsFtsUpdateTriggerSql
    txExecute_ createDocumentsFtsDeleteTriggerSql
    void rebuildFtsIndexInTx

migrateV11ToV12 :: StorageTx 'ReadWrite ()
migrateV11ToV12 = do
    txExecute_ createDocumentTemplatesTableSql
    txExecute_ createDocumentTemplatesOwnerUpdatedIndexSql

migrateV12ToV13 :: StorageTx 'ReadWrite ()
migrateV12ToV13 = do
    txExecute_ createDocumentLinksTableSql
    txExecute_ createDocumentLinksOwnerTargetIdIndexSql
    txExecute_ createDocumentLinksOwnerTargetTitleIndexSql
    txExecute_ createDocumentLinksSourceIndexSql
    void rebuildDocumentLinksIndexInTx

migrateV13ToV14 :: StorageTx 'ReadWrite ()
migrateV13ToV14 = do
    hasNoteCol <- hasTableColumnInTx "document_revisions" "note"
    unless hasNoteCol $
        txExecute_ "ALTER TABLE document_revisions ADD COLUMN note TEXT"
    hasLabelCol <- hasTableColumnInTx "document_revisions" "snapshot_label"
    unless hasLabelCol $
        txExecute_ "ALTER TABLE document_revisions ADD COLUMN snapshot_label TEXT"
    hasAddedCol <- hasTableColumnInTx "document_revisions" "added_lines"
    unless hasAddedCol $
        txExecute_ "ALTER TABLE document_revisions ADD COLUMN added_lines INTEGER NOT NULL DEFAULT 0 CHECK (added_lines >= 0)"
    hasRemovedCol <- hasTableColumnInTx "document_revisions" "removed_lines"
    unless hasRemovedCol $
        txExecute_ "ALTER TABLE document_revisions ADD COLUMN removed_lines INTEGER NOT NULL DEFAULT 0 CHECK (removed_lines >= 0)"
    txExecute_ createRevisionsSnapshotLabelIndexSql

    diffUpdatesRev <- txFold_
        "SELECT id, diff FROM document_revisions WHERE diff <> ''"
        ([] :: [(Text, Int, Int)])
        ( \ acc (row :: DiffBackfillRow) -> do
            let (!addedCnt, !removedCnt) = countUnifiedDiffLines (UnifiedDiff row.rawDiff)
            if addedCnt > 0 || removedCnt > 0
                then pure ((row.revId, addedCnt, removedCnt) : acc)
                else pure acc
        )
    forM_ (reverse diffUpdatesRev) $ \ (rId, addedCnt, removedCnt) ->
        txExecute
            "UPDATE document_revisions SET added_lines = ?, removed_lines = ? WHERE id = ?"
            (addedCnt, removedCnt, rId)

    r1UpdatesRev <- txFold_
        "SELECT r.id, r.snapshot_body, d.body,\
        \ COALESCE((SELECT SUM(r2.added_lines - r2.removed_lines)\
        \           FROM document_revisions r2\
        \           WHERE r2.document_id = r.document_id AND r2.revision > 1), 0)\
        \ FROM document_revisions r\
        \ INNER JOIN documents d ON d.id = r.document_id\
        \ WHERE r.revision = 1 AND r.diff = ''"
        ([] :: [(Text, Int)])
        ( \ acc (row :: R1BackfillRow) -> do
            let !addedCnt = case row.snapshotBody of
                    Just snapBody -> length (splitTextLines snapBody)
                    Nothing       -> max 0 (length (splitTextLines row.currentBody) - row.netDelta)
            if addedCnt > 0
                then pure ((row.revId, addedCnt) : acc)
                else pure acc
        )
    forM_ (reverse r1UpdatesRev) $ \ (rId, addedCnt) ->
        txExecute
            "UPDATE document_revisions SET added_lines = ? WHERE id = ?"
            (addedCnt, rId)

migrateV14ToV15 :: StorageTx 'ReadWrite ()
migrateV14ToV15 = do
    hasRetentionCol <- hasTableColumnInTx "users" "trash_retention_days"
    unless hasRetentionCol $
        txExecute_
            "ALTER TABLE users ADD COLUMN trash_retention_days INTEGER\
            \ CHECK (trash_retention_days IS NULL OR (trash_retention_days >= 1 AND trash_retention_days <= 3650))"

migrateV15ToV16 :: StorageTx 'ReadWrite ()
migrateV15ToV16 = do
    txExecute_ createSessionsTableSql
    hasSessionIdCol <- hasTableColumnInTx "sessions" "session_id"
    unless hasSessionIdCol $
        txExecute_ "ALTER TABLE sessions ADD COLUMN session_id TEXT"
    hasUaCol <- hasTableColumnInTx "sessions" "user_agent_summary"
    unless hasUaCol $
        txExecute_ "ALTER TABLE sessions ADD COLUMN user_agent_summary TEXT"
    hasCreatedIpCol <- hasTableColumnInTx "sessions" "created_ip"
    unless hasCreatedIpCol $
        txExecute_ "ALTER TABLE sessions ADD COLUMN created_ip TEXT"
    hasLastSeenIpCol <- hasTableColumnInTx "sessions" "last_seen_ip"
    unless hasLastSeenIpCol $
        txExecute_ "ALTER TABLE sessions ADD COLUMN last_seen_ip TEXT"
    backfillMissingSessionIdsInTx
    txExecute_ createSessionsSessionIdIndexSql

migrateV16ToV17 :: StorageTx 'ReadWrite ()
migrateV16ToV17 = do
    txExecute_ createDocumentSharesTableSql
    txExecute_ createDocumentSharesTokenIndexSql
    txExecute_ createDocumentSharesOwnerIndexSql

migrateV17ToV18 :: StorageTx 'ReadWrite ()
migrateV17ToV18 = do
    backfillMissingSessionIdsInTx
    colRows <- txQuery_ "PRAGMA table_info(sessions)" :: StorageTx 'ReadWrite [TableInfoRow]
    let actualCols :: [(Text, Text, Int)]
        actualCols = map (\ r -> (r.colName, r.colType, r.notNull)) colRows

        expectedCols :: [(Text, Text, Int)]
        expectedCols =
            [ ("token_hash",         "TEXT", 1)
            , ("session_id",         "TEXT", 1)
            , ("user_id",            "TEXT", 1)
            , ("csrf_token",         "TEXT", 1)
            , ("created_at",         "TEXT", 1)
            , ("expires_at",         "TEXT", 1)
            , ("last_accessed_at",   "TEXT", 1)
            , ("user_agent_summary", "TEXT", 0)
            , ("created_ip",         "TEXT", 0)
            , ("last_seen_ip",       "TEXT", 0)
            ]
    unless (actualCols == expectedCols) $ do
        txExecute_ "DROP TABLE IF EXISTS sessions_v18_rebuild"
        txExecute_ (createSessionsTableSqlNamed "sessions_v18_rebuild")
        txExecute_
            "INSERT INTO sessions_v18_rebuild (\
            \ token_hash, session_id, user_id, csrf_token, created_at, expires_at,\
            \ last_accessed_at, user_agent_summary, created_ip, last_seen_ip)\
            \ SELECT token_hash, session_id, user_id, csrf_token, created_at, expires_at,\
            \        last_accessed_at, user_agent_summary, created_ip, last_seen_ip\
            \ FROM sessions"
        txExecute_ "DROP TABLE sessions"
        txExecute_ "ALTER TABLE sessions_v18_rebuild RENAME TO sessions"
        txExecute_ createSessionsUserIndexSql
        txExecute_ createSessionsExpiresIndexSql
        txExecute_ createSessionsSessionIdIndexSql

backfillMissingSessionIdsInTx :: StorageTx 'ReadWrite ()
backfillMissingSessionIdsInTx = do
    missingRows <- txQuery_
        "SELECT token_hash FROM sessions WHERE session_id IS NULL OR session_id = ''"
        :: StorageTx 'ReadWrite [Only Text]
    forM_ missingRows $ \ (Only tokHash) -> do
        rawUuid <- liftIO UUID4.nextRandom
        txExecute
            "UPDATE sessions SET session_id = ? WHERE token_hash = ?"
            (UUID.toText rawUuid, tokHash)
