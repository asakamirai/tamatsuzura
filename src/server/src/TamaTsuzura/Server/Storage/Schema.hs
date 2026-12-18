{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Schema
    ( -- * スキーマバージョン定義
      SchemaVersion(..)
    , minSupportedSchemaVersion
    , currentSchemaVersion
      -- * 初期スキーマ一括適用
    , applyInitialSchema
      -- * テーブル・インデックス・トリガ DDL
    , createUsersTableSql
    , createSessionsTableSql
    , createSessionsTableSqlNamed
    , createDocumentsTableSql
    , createDocumentTagsTableSql
    , createDocumentRevisionsTableSql
    , createOwnerDeletedUpdatedIndexSql
    , createOwnerDeletedPinnedUpdatedIndexSql
    , createOwnerFolderIndexSql
    , createOwnerClientRequestIdIndexSql
    , createTagIndexSql
    , createRevisionsParentIndexSql
    , createRevisionsCheckpointIndexSql
    , createRevisionsSnapshotLabelIndexSql
    , createSessionsUserIndexSql
    , createSessionsExpiresIndexSql
    , createSessionsSessionIdIndexSql
    , createAuthRateLimitsTableSql
    , createAuthRateLimitsLockedIndexSql
    , createUserPreferencesTableSql
    , createUserCursorPositionsTableSql
    , createUserCursorPositionsUpdatedIndexSql
    , createUserCursorPositionsDocumentIndexSql
    , createUserStorageUsageTableSql
    , createDocumentFtsMapTableSql
    , createDocumentsFtsTableSql
    , createDocumentsFtsInsertTriggerSql
    , createDocumentsFtsUpdateTriggerSql
    , createDocumentsFtsDeleteTriggerSql
    , createDocumentTemplatesTableSql
    , createDocumentTemplatesOwnerUpdatedIndexSql
    , createDocumentLinksTableSql
    , createDocumentLinksOwnerTargetIdIndexSql
    , createDocumentLinksOwnerTargetTitleIndexSql
    , createDocumentLinksSourceIndexSql
    , createDocumentSharesTableSql
    , createDocumentSharesTokenIndexSql
    , createDocumentSharesOwnerIndexSql
    ) where

import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import qualified Database.SQLite.Simple         as SQLite
import           TamaTsuzura.Common.Text        (ToText(..))
import           TamaTsuzura.Server.Storage.Tx  (StorageTx, TxMode(..), txExecute_)

-- | SQLite スキーマバージョン番号 (@PRAGMA user_version@)。
newtype SchemaVersion = SchemaVersion
    { unWrap :: Int
      -- ^ 正の整数スキーマバージョン番号
    } deriving (Eq, Ord)

instance ToText SchemaVersion where
    toText ver = Txt.pack (show ver.unWrap)

instance Show SchemaVersion where
    show = Txt.unpack . toText

-- | 自動マイグレーションで受け入れる最古の SQLite スキーマバージョン (v4)。
minSupportedSchemaVersion :: Int
minSupportedSchemaVersion = 4

-- | 本バイナリが期待・サポートする SQLite スキーマバージョン (@PRAGMA user_version@)。
currentSchemaVersion :: Int
currentSchemaVersion = 18

-- | 未初期化 DB (@user_version = 0@) に対して最新スキーマの全テーブル・索引・トリガを一括適用する。
applyInitialSchema :: StorageTx 'ReadWrite ()
applyInitialSchema = do
    txExecute_ createUsersTableSql
    txExecute_ createSessionsTableSql
    txExecute_ createDocumentsTableSql
    txExecute_ createDocumentTagsTableSql
    txExecute_ createDocumentRevisionsTableSql
    txExecute_ createOwnerDeletedUpdatedIndexSql
    txExecute_ createOwnerDeletedPinnedUpdatedIndexSql
    txExecute_ createOwnerFolderIndexSql
    txExecute_ createOwnerClientRequestIdIndexSql
    txExecute_ createTagIndexSql
    txExecute_ createRevisionsParentIndexSql
    txExecute_ createRevisionsCheckpointIndexSql
    txExecute_ createRevisionsSnapshotLabelIndexSql
    txExecute_ createSessionsUserIndexSql
    txExecute_ createSessionsExpiresIndexSql
    txExecute_ createSessionsSessionIdIndexSql
    txExecute_ createAuthRateLimitsTableSql
    txExecute_ createAuthRateLimitsLockedIndexSql
    txExecute_ createUserPreferencesTableSql
    txExecute_ createUserCursorPositionsTableSql
    txExecute_ createUserCursorPositionsUpdatedIndexSql
    txExecute_ createUserCursorPositionsDocumentIndexSql
    txExecute_ createUserStorageUsageTableSql
    txExecute_ createDocumentFtsMapTableSql
    txExecute_ createDocumentsFtsTableSql
    txExecute_ createDocumentsFtsInsertTriggerSql
    txExecute_ createDocumentsFtsUpdateTriggerSql
    txExecute_ createDocumentsFtsDeleteTriggerSql
    txExecute_ createDocumentTemplatesTableSql
    txExecute_ createDocumentTemplatesOwnerUpdatedIndexSql
    txExecute_ createDocumentLinksTableSql
    txExecute_ createDocumentLinksOwnerTargetIdIndexSql
    txExecute_ createDocumentLinksOwnerTargetTitleIndexSql
    txExecute_ createDocumentLinksSourceIndexSql
    txExecute_ createDocumentSharesTableSql
    txExecute_ createDocumentSharesTokenIndexSql
    txExecute_ createDocumentSharesOwnerIndexSql
    txExecute_ (SQLite.Query ("PRAGMA user_version = " <> Txt.pack (show currentSchemaVersion)))

-- | @document_shares@ テーブル DDL。
createDocumentSharesTableSql :: SQLite.Query
createDocumentSharesTableSql =
    "CREATE TABLE IF NOT EXISTS document_shares (\
    \ document_id TEXT PRIMARY KEY NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ token TEXT NOT NULL UNIQUE,\
    \ expires_at TEXT,\
    \ passcode_hash TEXT,\
    \ created_at TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL,\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @document_shares.token@ 一意インデックス DDL。
createDocumentSharesTokenIndexSql :: SQLite.Query
createDocumentSharesTokenIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_document_shares_token\
    \ ON document_shares (token)"

-- | @document_shares.owner_id@ インデックス DDL。
createDocumentSharesOwnerIndexSql :: SQLite.Query
createDocumentSharesOwnerIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_shares_owner\
    \ ON document_shares (owner_id)"

-- | @document_links@ テーブル DDL。
createDocumentLinksTableSql :: SQLite.Query
createDocumentLinksTableSql =
    "CREATE TABLE IF NOT EXISTS document_links (\
    \ source_doc_id TEXT NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ target_doc_id TEXT,\
    \ target_title_norm TEXT,\
    \ snippet TEXT NOT NULL DEFAULT '',\
    \ FOREIGN KEY (source_doc_id) REFERENCES documents(id) ON DELETE CASCADE,\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @document_links (owner_id, target_doc_id)@ 部分インデックス DDL。
createDocumentLinksOwnerTargetIdIndexSql :: SQLite.Query
createDocumentLinksOwnerTargetIdIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_owner_target_id\
    \ ON document_links (owner_id, target_doc_id)\
    \ WHERE target_doc_id IS NOT NULL"

-- | @document_links (owner_id, target_title_norm)@ 部分インデックス DDL。
createDocumentLinksOwnerTargetTitleIndexSql :: SQLite.Query
createDocumentLinksOwnerTargetTitleIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_owner_target_title\
    \ ON document_links (owner_id, target_title_norm)\
    \ WHERE target_title_norm IS NOT NULL"

-- | @document_links (source_doc_id)@ インデックス DDL。
createDocumentLinksSourceIndexSql :: SQLite.Query
createDocumentLinksSourceIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_source\
    \ ON document_links (source_doc_id)"

-- | @document_templates@ テーブル DDL。
createDocumentTemplatesTableSql :: SQLite.Query
createDocumentTemplatesTableSql =
    "CREATE TABLE IF NOT EXISTS document_templates (\
    \ id TEXT PRIMARY KEY NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ name TEXT NOT NULL,\
    \ title_template TEXT NOT NULL DEFAULT '',\
    \ body_template TEXT NOT NULL DEFAULT '',\
    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
    \ folder TEXT,\
    \ tags_json TEXT NOT NULL DEFAULT '[]',\
    \ created_at TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL,\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @document_templates@ 更新日時降順インデックス DDL。
createDocumentTemplatesOwnerUpdatedIndexSql :: SQLite.Query
createDocumentTemplatesOwnerUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_templates_owner_updated\
    \ ON document_templates (owner_id, updated_at DESC, id ASC)"

-- | @document_fts_map@ テーブル DDL。
createDocumentFtsMapTableSql :: SQLite.Query
createDocumentFtsMapTableSql =
    "CREATE TABLE IF NOT EXISTS document_fts_map (\
    \ fts_rowid INTEGER PRIMARY KEY AUTOINCREMENT,\
    \ document_id TEXT NOT NULL UNIQUE,\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE\
    \)"

-- | @documents_fts@ FTS5 仮想テーブル DDL。
createDocumentsFtsTableSql :: SQLite.Query
createDocumentsFtsTableSql =
    "CREATE VIRTUAL TABLE IF NOT EXISTS documents_fts USING fts5(\
    \ title,\
    \ body,\
    \ folder,\
    \ tokenize='trigram case_sensitive 1'\
    \)"

-- | @documents@ 挿入時 FTS5 同期トリガ DDL。
createDocumentsFtsInsertTriggerSql :: SQLite.Query
createDocumentsFtsInsertTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_ai\
    \ AFTER INSERT ON documents\
    \ BEGIN\
    \   INSERT INTO document_fts_map (document_id) VALUES (NEW.id);\
    \   INSERT INTO documents_fts (rowid, title, body, folder)\
    \   VALUES (\
    \     (SELECT fts_rowid FROM document_fts_map WHERE document_id = NEW.id),\
    \     lower(NEW.title),\
    \     lower(NEW.body),\
    \     lower(COALESCE(NEW.folder, ''))\
    \   );\
    \ END"

-- | @documents@ 更新時 FTS5 同期トリガ DDL。
createDocumentsFtsUpdateTriggerSql :: SQLite.Query
createDocumentsFtsUpdateTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_au\
    \ AFTER UPDATE OF title, body, folder ON documents\
    \ WHEN OLD.title IS NOT NEW.title OR OLD.body IS NOT NEW.body OR OLD.folder IS NOT NEW.folder\
    \ BEGIN\
    \   UPDATE documents_fts\
    \   SET title = lower(NEW.title),\
    \       body = lower(NEW.body),\
    \       folder = lower(COALESCE(NEW.folder, ''))\
    \   WHERE rowid = (SELECT fts_rowid FROM document_fts_map WHERE document_id = NEW.id);\
    \ END"

-- | @documents@ 削除時 FTS5 同期トリガ DDL。
createDocumentsFtsDeleteTriggerSql :: SQLite.Query
createDocumentsFtsDeleteTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_bd\
    \ BEFORE DELETE ON documents\
    \ BEGIN\
    \   DELETE FROM documents_fts\
    \   WHERE rowid = (SELECT fts_rowid FROM document_fts_map WHERE document_id = OLD.id);\
    \ END"

-- | @user_storage_usage@ テーブル DDL。
createUserStorageUsageTableSql :: SQLite.Query
createUserStorageUsageTableSql =
    "CREATE TABLE IF NOT EXISTS user_storage_usage (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ active_bytes INTEGER NOT NULL DEFAULT 0 CHECK (active_bytes >= 0),\
    \ trashed_bytes INTEGER NOT NULL DEFAULT 0 CHECK (trashed_bytes >= 0),\
    \ preferences_bytes INTEGER NOT NULL DEFAULT 0 CHECK (preferences_bytes >= 0),\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @user_preferences@ テーブル DDL。
createUserPreferencesTableSql :: SQLite.Query
createUserPreferencesTableSql =
    "CREATE TABLE IF NOT EXISTS user_preferences (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ preferences_json TEXT NOT NULL,\
    \ version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),\
    \ updated_at TEXT NOT NULL,\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @user_cursor_positions@ テーブル DDL。
createUserCursorPositionsTableSql :: SQLite.Query
createUserCursorPositionsTableSql =
    "CREATE TABLE IF NOT EXISTS user_cursor_positions (\
    \ user_id TEXT NOT NULL,\
    \ document_id TEXT NOT NULL,\
    \ cursor_offset INTEGER NOT NULL CHECK (cursor_offset >= 0),\
    \ scroll_top INTEGER NOT NULL CHECK (scroll_top >= 0),\
    \ updated_at TEXT NOT NULL,\
    \ PRIMARY KEY (user_id, document_id),\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE\
    \)"

-- | @user_cursor_positions@ 更新日時降順インデックス DDL。
createUserCursorPositionsUpdatedIndexSql :: SQLite.Query
createUserCursorPositionsUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_user_cursor_positions_user_updated\
    \ ON user_cursor_positions (user_id, updated_at DESC, document_id ASC)"

-- | @user_cursor_positions@ 文書インデックス DDL。
createUserCursorPositionsDocumentIndexSql :: SQLite.Query
createUserCursorPositionsDocumentIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_user_cursor_positions_document\
    \ ON user_cursor_positions (document_id)"

-- | @auth_rate_limits@ テーブル DDL。
createAuthRateLimitsTableSql :: SQLite.Query
createAuthRateLimitsTableSql =
    "CREATE TABLE IF NOT EXISTS auth_rate_limits (\
    \ rate_key TEXT PRIMARY KEY NOT NULL,\
    \ failure_count INTEGER NOT NULL CHECK (failure_count >= 0),\
    \ locked_until TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL\
    \)"

-- | @auth_rate_limits.updated_at@ インデックス DDL。
createAuthRateLimitsLockedIndexSql :: SQLite.Query
createAuthRateLimitsLockedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_rate_limits_updated_at\
    \ ON auth_rate_limits (updated_at)"

-- | @documents@ テーブル DDL。
createDocumentsTableSql :: SQLite.Query
createDocumentsTableSql =
    "CREATE TABLE IF NOT EXISTS documents (\
    \ id TEXT PRIMARY KEY NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ title TEXT NOT NULL,\
    \ body TEXT NOT NULL,\
    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
    \ folder TEXT,\
    \ is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),\
    \ revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),\
    \ created_at TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL,\
    \ deleted_at TEXT,\
    \ client_request_id TEXT,\
    \ storage_bytes INTEGER NOT NULL DEFAULT 0 CHECK (storage_bytes >= 0),\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @document_tags@ テーブル DDL。
createDocumentTagsTableSql :: SQLite.Query
createDocumentTagsTableSql =
    "CREATE TABLE IF NOT EXISTS document_tags (\
    \ document_id TEXT NOT NULL,\
    \ tag TEXT NOT NULL,\
    \ PRIMARY KEY (document_id, tag),\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE\
    \)"

-- | @document_revisions@ テーブル DDL。
createDocumentRevisionsTableSql :: SQLite.Query
createDocumentRevisionsTableSql =
    -- parent_revision_id に ON DELETE CASCADE を付けると 1,000 超の深いリビジョン連鎖削除時に
    -- SQLite のトリガ再帰上限 (SQLITE_MAX_TRIGGER_DEPTH = 1000) へ到達して失敗するため、
    -- DEFERRABLE INITIALLY DEFERRED として安全に CASCADE 削除を通過させつつ個別不正削除を防ぐ。
    "CREATE TABLE IF NOT EXISTS document_revisions (\
    \ id TEXT PRIMARY KEY NOT NULL,\
    \ document_id TEXT NOT NULL,\
    \ revision INTEGER NOT NULL CHECK (revision >= 1),\
    \ parent_revision_id TEXT,\
    \ title TEXT NOT NULL,\
    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
    \ diff TEXT NOT NULL,\
    \ content_hash TEXT NOT NULL CHECK (length(content_hash) = 64 AND content_hash NOT GLOB '*[^0-9a-f]*'),\
    \ created_at TEXT NOT NULL,\
    \ snapshot_body TEXT,\
    \ note TEXT,\
    \ snapshot_label TEXT,\
    \ added_lines INTEGER NOT NULL DEFAULT 0 CHECK (added_lines >= 0),\
    \ removed_lines INTEGER NOT NULL DEFAULT 0 CHECK (removed_lines >= 0),\
    \ CHECK ((revision = 1 AND parent_revision_id IS NULL) OR (revision > 1 AND parent_revision_id IS NOT NULL)),\
    \ UNIQUE (document_id, revision),\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
    \ FOREIGN KEY (parent_revision_id) REFERENCES document_revisions(id) DEFERRABLE INITIALLY DEFERRED\
    \)"

-- | @users@ テーブル DDL。
createUsersTableSql :: SQLite.Query
createUsersTableSql =
    "CREATE TABLE IF NOT EXISTS users (\
    \ id TEXT PRIMARY KEY NOT NULL,\
    \ username TEXT NOT NULL UNIQUE CHECK (username = lower(username) AND username = trim(username)),\
    \ display_name TEXT,\
    \ password_hash TEXT NOT NULL,\
    \ created_at TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL,\
    \ trash_retention_days INTEGER CHECK (trash_retention_days IS NULL OR (trash_retention_days >= 1 AND trash_retention_days <= 3650))\
    \)"

-- | @sessions@ テーブル DDL。
createSessionsTableSql :: SQLite.Query
createSessionsTableSql = createSessionsTableSqlNamed "sessions"

-- | 任意テーブル名での @sessions@ スキーマ DDL (マイグレーション再構築用)。
createSessionsTableSqlNamed :: Text -> SQLite.Query
createSessionsTableSqlNamed tableName =
    SQLite.Query
        ( "CREATE TABLE IF NOT EXISTS "
            <> tableName
            <> " (\
            \ token_hash TEXT PRIMARY KEY NOT NULL,\
            \ session_id TEXT NOT NULL,\
            \ user_id TEXT NOT NULL,\
            \ csrf_token TEXT NOT NULL,\
            \ created_at TEXT NOT NULL,\
            \ expires_at TEXT NOT NULL,\
            \ last_accessed_at TEXT NOT NULL,\
            \ user_agent_summary TEXT,\
            \ created_ip TEXT,\
            \ last_seen_ip TEXT,\
            \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
            \)"
        )

-- | @documents (owner_id, deleted_at, updated_at, id)@ インデックス DDL。
createOwnerDeletedUpdatedIndexSql :: SQLite.Query
createOwnerDeletedUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_deleted_updated\
    \ ON documents (owner_id, deleted_at, updated_at DESC, id ASC)"

-- | @documents@ ピン優先更新順インデックス DDL。
createOwnerDeletedPinnedUpdatedIndexSql :: SQLite.Query
createOwnerDeletedPinnedUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_deleted_pinned_updated\
    \ ON documents (owner_id, deleted_at, is_pinned DESC, updated_at DESC, id ASC)"

-- | @documents (owner_id, folder)@ 部分インデックス DDL。
createOwnerFolderIndexSql :: SQLite.Query
createOwnerFolderIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_folder\
    \ ON documents (owner_id, folder) WHERE folder IS NOT NULL"

-- | @documents (owner_id, client_request_id)@ 部分一意インデックス DDL。
createOwnerClientRequestIdIndexSql :: SQLite.Query
createOwnerClientRequestIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_documents_owner_client_request_id\
    \ ON documents (owner_id, client_request_id) WHERE client_request_id IS NOT NULL"

-- | @document_tags (tag, document_id)@ インデックス DDL。
createTagIndexSql :: SQLite.Query
createTagIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_tags_tag\
    \ ON document_tags (tag, document_id)"

-- | @document_revisions (parent_revision_id)@ 部分インデックス DDL。
createRevisionsParentIndexSql :: SQLite.Query
createRevisionsParentIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_parent\
    \ ON document_revisions (parent_revision_id) WHERE parent_revision_id IS NOT NULL"

-- | @document_revisions@ チェックポイント部分インデックス DDL。
createRevisionsCheckpointIndexSql :: SQLite.Query
createRevisionsCheckpointIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_checkpoint\
    \ ON document_revisions (document_id, revision) WHERE snapshot_body IS NOT NULL"

-- | @document_revisions@ 名前付きスナップショット部分インデックス DDL。
createRevisionsSnapshotLabelIndexSql :: SQLite.Query
createRevisionsSnapshotLabelIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_snapshot_label\
    \ ON document_revisions (document_id, revision DESC) WHERE snapshot_label IS NOT NULL"

-- | @sessions (user_id)@ インデックス DDL。
createSessionsUserIndexSql :: SQLite.Query
createSessionsUserIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_user_id\
    \ ON sessions (user_id)"

-- | @sessions (expires_at)@ インデックス DDL。
createSessionsExpiresIndexSql :: SQLite.Query
createSessionsExpiresIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_expires_at\
    \ ON sessions (expires_at)"

-- | @sessions (session_id)@ 一意インデックス DDL。
createSessionsSessionIdIndexSql :: SQLite.Query
createSessionsSessionIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_session_id\
    \ ON sessions (session_id)"
