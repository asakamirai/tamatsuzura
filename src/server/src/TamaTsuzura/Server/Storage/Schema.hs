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
      -- * テーブル・インデックス・トリガ DDL (新世代 v20)
    , createUsersTableSql
    , createSessionsTableSql
    , createDocumentsTableSql
    , createDocumentTagsTableSql
    , createDocumentRevisionsTableSql
    , createDocumentsActivePinnedUpdatedIndexSql
    , createDocumentsTrashedDeletedIndexSql
    , createDocumentsOwnerDeletedFolderIndexSql
    , createOwnerClientRequestIdIndexSql
    , createDocumentTagsOwnerTagLowerIndexSql
    , createDocumentTagsOwnerTagIndexSql
    , createRevisionsParentIndexSql
    , createRevisionsCheckpointIndexSql
    , createRevisionsSnapshotLabelIndexSql
    , createSessionsUserExpiresIndexSql
    , createSessionsExpiresIndexSql
    , createAuthBackoffLimitsTableSql
    , createAuthBackoffLimitsUsernameIndexSql
    , createAuthBackoffLimitsIpBucketIndexSql
    , createAuthBackoffLimitsExpiryIndexSql
    , createAuthBurstLimitsTableSql
    , createAuthBurstLimitsUsernameIndexSql
    , createAuthBurstLimitsIpBucketIndexSql
    , createAuthBurstLimitsWindowEndIndexSql
    , createUserPreferencesTableSql
    , createUserCursorPositionsTableSql
    , createUserCursorPositionsUpdatedIndexSql
    , createUserCursorPositionsDocumentIndexSql
    , createUserStorageUsageTableSql
    , createDocumentsFtsTableSql
    , createDocumentsFtsInsertTriggerSql
    , createDocumentsFtsUpdateTriggerSql
    , createDocumentsFtsDeleteTriggerSql
    , createDocumentTemplatesTableSql
    , createDocumentTemplatesOwnerUpdatedIndexSql
    , createDocumentLinksTableSql
    , createDocumentLinksUniqueTargetIdIndexSql
    , createDocumentLinksUniqueTargetTitleIndexSql
    , createDocumentLinksOwnerTargetIdIndexSql
    , createDocumentLinksOwnerTargetTitleIndexSql
    , createDocumentLinksSourceIndexSql
    , createDocumentSharesTableSql
    , createDocumentSharesOwnerIndexSql
    ) where

import qualified Data.Text                     as Txt
import qualified Database.SQLite.Simple        as SQLite
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Server.Storage.Tx (StorageTx, TxMode(..), txExecute_)

-- | SQLite スキーマバージョン番号 (@PRAGMA user_version@)。
newtype SchemaVersion = SchemaVersion
    { unWrap :: Int
      -- ^ 正の整数スキーマバージョン番号
    } deriving (Eq, Ord)

instance ToText SchemaVersion where
    toText ver = Txt.pack (show ver.unWrap)

instance Show SchemaVersion where
    show = Txt.unpack . toText

-- | 新世代 SQLite スキーマとして直接受け入れる最古バージョン (v19、M77 Phase 2)。
-- v18 以前の旧世代 DB はサイレント破壊を防ぎバックアップ移行手順を案内する安全エラーガードで拒否する。
minSupportedSchemaVersion :: Int
minSupportedSchemaVersion = 19

-- | 本バイナリが期待・サポートする SQLite スキーマバージョン (@PRAGMA user_version@ = 20)。
currentSchemaVersion :: Int
currentSchemaVersion = 20

-- | 未初期化 DB (@user_version = 0@ かつ空テーブル) に対して新世代 v20 スキーマの
-- 全テーブル・索引・外部コンテンツ FTS5 トリガを一括適用する。
applyInitialSchema :: StorageTx 'ReadWrite ()
applyInitialSchema = do
    txExecute_ createUsersTableSql
    txExecute_ createSessionsTableSql
    txExecute_ createSessionsUserExpiresIndexSql
    txExecute_ createSessionsExpiresIndexSql
    txExecute_ createDocumentsTableSql
    txExecute_ createDocumentsActivePinnedUpdatedIndexSql
    txExecute_ createDocumentsTrashedDeletedIndexSql
    txExecute_ createDocumentsOwnerDeletedFolderIndexSql
    txExecute_ createOwnerClientRequestIdIndexSql
    txExecute_ createDocumentTagsTableSql
    txExecute_ createDocumentTagsOwnerTagLowerIndexSql
    txExecute_ createDocumentTagsOwnerTagIndexSql
    txExecute_ createDocumentRevisionsTableSql
    txExecute_ createRevisionsParentIndexSql
    txExecute_ createRevisionsCheckpointIndexSql
    txExecute_ createRevisionsSnapshotLabelIndexSql
    txExecute_ createAuthBackoffLimitsTableSql
    txExecute_ createAuthBackoffLimitsUsernameIndexSql
    txExecute_ createAuthBackoffLimitsIpBucketIndexSql
    txExecute_ createAuthBackoffLimitsExpiryIndexSql
    txExecute_ createAuthBurstLimitsTableSql
    txExecute_ createAuthBurstLimitsUsernameIndexSql
    txExecute_ createAuthBurstLimitsIpBucketIndexSql
    txExecute_ createAuthBurstLimitsWindowEndIndexSql
    txExecute_ createUserPreferencesTableSql
    txExecute_ createUserCursorPositionsTableSql
    txExecute_ createUserCursorPositionsUpdatedIndexSql
    txExecute_ createUserCursorPositionsDocumentIndexSql
    txExecute_ createUserStorageUsageTableSql
    txExecute_ createDocumentsFtsTableSql
    txExecute_ createDocumentsFtsInsertTriggerSql
    txExecute_ createDocumentsFtsUpdateTriggerSql
    txExecute_ createDocumentsFtsDeleteTriggerSql
    txExecute_ createDocumentTemplatesTableSql
    txExecute_ createDocumentTemplatesOwnerUpdatedIndexSql
    txExecute_ createDocumentLinksTableSql
    txExecute_ createDocumentLinksUniqueTargetIdIndexSql
    txExecute_ createDocumentLinksUniqueTargetTitleIndexSql
    txExecute_ createDocumentLinksOwnerTargetIdIndexSql
    txExecute_ createDocumentLinksOwnerTargetTitleIndexSql
    txExecute_ createDocumentLinksSourceIndexSql
    txExecute_ createDocumentSharesTableSql
    txExecute_ createDocumentSharesOwnerIndexSql
    txExecute_ (SQLite.Query ("PRAGMA user_version = " <> Txt.pack (show currentSchemaVersion)))

-- | @users@ テーブル DDL (全時刻 Unix マイクロ秒 INTEGER)。
createUsersTableSql :: SQLite.Query
createUsersTableSql =
    "CREATE TABLE IF NOT EXISTS users (\
    \ id TEXT PRIMARY KEY NOT NULL CHECK (length(id) >= 1 AND length(id) <= 64),\
    \ username TEXT NOT NULL UNIQUE CHECK (username = lower(username) AND username = trim(username) AND length(username) >= 1),\
    \ display_name TEXT,\
    \ password_hash TEXT NOT NULL CHECK (length(password_hash) >= 1),\
    \ created_at INTEGER NOT NULL,\
    \ updated_at INTEGER NOT NULL,\
    \ trash_retention_days INTEGER CHECK (trash_retention_days IS NULL OR (trash_retention_days >= 1 AND trash_retention_days <= 3650))\
    \)"

-- | @sessions@ テーブル DDL (@session_id@ UNIQUE・@expires_at > created_at@・SHA-256 64 桁 hex 制約)。
createSessionsTableSql :: SQLite.Query
createSessionsTableSql =
    "CREATE TABLE IF NOT EXISTS sessions (\
    \ token_hash TEXT PRIMARY KEY NOT NULL CHECK (length(token_hash) = 64 AND token_hash NOT GLOB '*[^0-9a-f]*'),\
    \ session_id TEXT NOT NULL UNIQUE CHECK (length(session_id) >= 1 AND length(session_id) <= 64),\
    \ user_id TEXT NOT NULL,\
    \ csrf_token TEXT NOT NULL CHECK (length(csrf_token) >= 1),\
    \ created_at INTEGER NOT NULL,\
    \ expires_at INTEGER NOT NULL,\
    \ last_accessed_at INTEGER NOT NULL,\
    \ user_agent_summary TEXT,\
    \ created_ip TEXT,\
    \ last_seen_ip TEXT,\
    \ CHECK (expires_at > created_at),\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @sessions (user_id, expires_at)@ 複合インデックス DDL。
createSessionsUserExpiresIndexSql :: SQLite.Query
createSessionsUserExpiresIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_user_expires\
    \ ON sessions (user_id, expires_at)"

-- | @sessions (expires_at)@ 期限切れパージ用インデックス DDL。
createSessionsExpiresIndexSql :: SQLite.Query
createSessionsExpiresIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_expires_at\
    \ ON sessions (expires_at)"

-- | @documents@ テーブル DDL (案 B: 明示 @seq_id INTEGER PRIMARY KEY@・@VIRTUAL@ 生成列・複合 FK ターゲット・ゴミ箱ピン禁止)。
createDocumentsTableSql :: SQLite.Query
createDocumentsTableSql =
    "CREATE TABLE IF NOT EXISTS documents (\
    \ seq_id INTEGER PRIMARY KEY,\
    \ id TEXT NOT NULL UNIQUE CHECK (length(id) >= 1 AND length(id) <= 64),\
    \ owner_id TEXT NOT NULL,\
    \ title TEXT NOT NULL,\
    \ body TEXT NOT NULL,\
    \ title_lower TEXT GENERATED ALWAYS AS (lower(title)) VIRTUAL,\
    \ body_lower TEXT GENERATED ALWAYS AS (lower(body)) VIRTUAL,\
    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
    \ folder TEXT,\
    \ is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1)),\
    \ revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),\
    \ created_at INTEGER NOT NULL,\
    \ updated_at INTEGER NOT NULL,\
    \ deleted_at INTEGER,\
    \ client_request_id TEXT,\
    \ storage_bytes INTEGER NOT NULL DEFAULT 0 CHECK (storage_bytes >= 0),\
    \ CHECK (deleted_at IS NULL OR is_pinned = 0),\
    \ UNIQUE (id, owner_id),\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | 稼働中文書一覧向けのピン優先更新順部分インデックス DDL。
createDocumentsActivePinnedUpdatedIndexSql :: SQLite.Query
createDocumentsActivePinnedUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_active_pinned_updated\
    \ ON documents (owner_id, is_pinned DESC, updated_at DESC, id ASC)\
    \ WHERE deleted_at IS NULL"

-- | ゴミ箱文書一覧および自動期限パージ向けの部分インデックス DDL。
createDocumentsTrashedDeletedIndexSql :: SQLite.Query
createDocumentsTrashedDeletedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_trashed_deleted\
    \ ON documents (owner_id, deleted_at DESC, id ASC)\
    \ WHERE deleted_at IS NOT NULL"

-- | フォルダ一覧集計・フォルダ語句検索 (FTS5 分離後)・フォルダ一括リネーム向けのカバリングインデックス DDL。
createDocumentsOwnerDeletedFolderIndexSql :: SQLite.Query
createDocumentsOwnerDeletedFolderIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_deleted_folder\
    \ ON documents (owner_id, deleted_at, folder)"

-- | @documents (owner_id, client_request_id)@ 冪等キー部分一意インデックス DDL。
createOwnerClientRequestIdIndexSql :: SQLite.Query
createOwnerClientRequestIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_documents_owner_client_request_id\
    \ ON documents (owner_id, client_request_id)\
    \ WHERE client_request_id IS NOT NULL"

-- | @document_tags@ テーブル DDL (所有者付き複合 FK・@tag_lower STORED@ 生成列)。
createDocumentTagsTableSql :: SQLite.Query
createDocumentTagsTableSql =
    "CREATE TABLE IF NOT EXISTS document_tags (\
    \ document_id TEXT NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ tag TEXT NOT NULL CHECK (length(tag) >= 1),\
    \ tag_lower TEXT GENERATED ALWAYS AS (lower(tag)) STORED,\
    \ PRIMARY KEY (document_id, tag),\
    \ FOREIGN KEY (document_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE\
    \)"

-- | 所有者スコープ小文字タグ検索用インデックス DDL。
createDocumentTagsOwnerTagLowerIndexSql :: SQLite.Query
createDocumentTagsOwnerTagLowerIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_tags_owner_tag_lower\
    \ ON document_tags (owner_id, tag_lower, document_id)"

-- | 所有者スコープ厳密タグ絞込・一覧集計・リネーム用インデックス DDL。
createDocumentTagsOwnerTagIndexSql :: SQLite.Query
createDocumentTagsOwnerTagIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_tags_owner_tag\
    \ ON document_tags (owner_id, tag, document_id)"

-- | @document_revisions@ テーブル DDL (v20: 過去リビジョン削除後の最古残存版で @parent_revision_id IS NULL@ を許容)。
createDocumentRevisionsTableSql :: SQLite.Query
createDocumentRevisionsTableSql =
    -- parent_revision_id は深いリビジョン連鎖の CASCADE 削除で SQLite 再帰上限 (1000) を
    -- 踏まないよう DEFERRABLE INITIALLY DEFERRED を維持する。
    "CREATE TABLE IF NOT EXISTS document_revisions (\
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
    \ CHECK (revision > 1 OR parent_revision_id IS NULL),\
    \ UNIQUE (document_id, revision),\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE,\
    \ FOREIGN KEY (parent_revision_id) REFERENCES document_revisions(id) DEFERRABLE INITIALLY DEFERRED\
    \)"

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

-- | 指数バックオフ失敗累積レート制限テーブル (@auth_backoff_limits@) DDL (M77 RF-DB-05)。
createAuthBackoffLimitsTableSql :: SQLite.Query
createAuthBackoffLimitsTableSql =
    "CREATE TABLE IF NOT EXISTS auth_backoff_limits (\
    \ kind TEXT NOT NULL CHECK (kind IN (\
    \   'login_user_ip', 'login_ip', 'login_user', 'register_ip',\
    \   'pwchange_user_ip', 'pwchange_user',\
    \   'delacct_user_ip', 'delacct_user',\
    \   'share_unlock_token_ip', 'share_unlock_ip', 'share_unlock_token'\
    \ )),\
    \ username TEXT NOT NULL DEFAULT '',\
    \ ip_bucket TEXT NOT NULL DEFAULT '',\
    \ token_hash TEXT NOT NULL DEFAULT '',\
    \ failure_count INTEGER NOT NULL CHECK (failure_count >= 0),\
    \ locked_until INTEGER NOT NULL,\
    \ updated_at INTEGER NOT NULL,\
    \ PRIMARY KEY (kind, username, ip_bucket, token_hash)\
    \)"

-- | @auth_backoff_limits@ のユーザー名部分インデックス DDL (@unlock-user@ / ユーザー削除の O(log N) 化)。
createAuthBackoffLimitsUsernameIndexSql :: SQLite.Query
createAuthBackoffLimitsUsernameIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_backoff_limits_username\
    \ ON auth_backoff_limits (username) WHERE username <> ''"

-- | @auth_backoff_limits@ の IP バケット部分インデックス DDL (@unlock-ip@ のフルスキャン撤廃)。
createAuthBackoffLimitsIpBucketIndexSql :: SQLite.Query
createAuthBackoffLimitsIpBucketIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_backoff_limits_ip_bucket\
    \ ON auth_backoff_limits (ip_bucket) WHERE ip_bucket <> ''"

-- | @auth_backoff_limits@ の期限切れ掃除用カバリングインデックス DDL。
createAuthBackoffLimitsExpiryIndexSql :: SQLite.Query
createAuthBackoffLimitsExpiryIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_backoff_limits_expiry\
    \ ON auth_backoff_limits (updated_at, locked_until)"

-- | 成功時非リセットの固定窓バースト制限テーブル (@auth_burst_limits@) DDL (M77 RF-DB-05)。
createAuthBurstLimitsTableSql :: SQLite.Query
createAuthBurstLimitsTableSql =
    "CREATE TABLE IF NOT EXISTS auth_burst_limits (\
    \ kind TEXT NOT NULL CHECK (kind IN ('argon2_ip', 'argon2_user', 'argon2_share')),\
    \ username TEXT NOT NULL DEFAULT '',\
    \ ip_bucket TEXT NOT NULL DEFAULT '',\
    \ token_hash TEXT NOT NULL DEFAULT '',\
    \ request_count INTEGER NOT NULL CHECK (request_count >= 0),\
    \ window_started_at INTEGER NOT NULL,\
    \ window_ends_at INTEGER NOT NULL CHECK (window_ends_at >= window_started_at),\
    \ PRIMARY KEY (kind, username, ip_bucket, token_hash)\
    \)"

-- | @auth_burst_limits@ のユーザー名部分インデックス DDL。
createAuthBurstLimitsUsernameIndexSql :: SQLite.Query
createAuthBurstLimitsUsernameIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_burst_limits_username\
    \ ON auth_burst_limits (username) WHERE username <> ''"

-- | @auth_burst_limits@ の IP バケット部分インデックス DDL。
createAuthBurstLimitsIpBucketIndexSql :: SQLite.Query
createAuthBurstLimitsIpBucketIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_burst_limits_ip_bucket\
    \ ON auth_burst_limits (ip_bucket) WHERE ip_bucket <> ''"

-- | @auth_burst_limits@ の期限切れウィンドウ掃除用インデックス DDL。
createAuthBurstLimitsWindowEndIndexSql :: SQLite.Query
createAuthBurstLimitsWindowEndIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_burst_limits_window_end\
    \ ON auth_burst_limits (window_ends_at)"

-- | @user_preferences@ テーブル DDL (@json_valid@ オブジェクト制約付き)。
createUserPreferencesTableSql :: SQLite.Query
createUserPreferencesTableSql =
    "CREATE TABLE IF NOT EXISTS user_preferences (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ preferences_json TEXT NOT NULL CHECK (json_valid(preferences_json) AND json_type(preferences_json) = 'object'),\
    \ version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),\
    \ updated_at INTEGER NOT NULL,\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @user_cursor_positions@ テーブル DDL (複合 FK による所有者一致強制)。
createUserCursorPositionsTableSql :: SQLite.Query
createUserCursorPositionsTableSql =
    "CREATE TABLE IF NOT EXISTS user_cursor_positions (\
    \ user_id TEXT NOT NULL,\
    \ document_id TEXT NOT NULL,\
    \ cursor_offset INTEGER NOT NULL CHECK (cursor_offset >= 0),\
    \ scroll_top INTEGER NOT NULL CHECK (scroll_top >= 0),\
    \ updated_at INTEGER NOT NULL,\
    \ PRIMARY KEY (user_id, document_id),\
    \ FOREIGN KEY (document_id, user_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE\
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

-- | @user_storage_usage@ テーブル DDL (@templates_bytes@ 計上列追加、M77 RF-DB-07)。
createUserStorageUsageTableSql :: SQLite.Query
createUserStorageUsageTableSql =
    "CREATE TABLE IF NOT EXISTS user_storage_usage (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ active_bytes INTEGER NOT NULL DEFAULT 0 CHECK (active_bytes >= 0),\
    \ trashed_bytes INTEGER NOT NULL DEFAULT 0 CHECK (trashed_bytes >= 0),\
    \ preferences_bytes INTEGER NOT NULL DEFAULT 0 CHECK (preferences_bytes >= 0),\
    \ templates_bytes INTEGER NOT NULL DEFAULT 0 CHECK (templates_bytes >= 0),\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | 案 B 外部コンテンツ FTS5 仮想テーブル DDL (M77 RF-DB-04)。
-- @documents.title_lower@ / @documents.body_lower@ の VIRTUAL 生成列と @seq_id@ を参照し、
-- @%_content@ の本文二重保持および中間テーブル @document_fts_map@ を完全廃止する。
createDocumentsFtsTableSql :: SQLite.Query
createDocumentsFtsTableSql =
    "CREATE VIRTUAL TABLE IF NOT EXISTS documents_fts USING fts5(\
    \ title_lower,\
    \ body_lower,\
    \ content='documents',\
    \ content_rowid='seq_id',\
    \ tokenize='trigram case_sensitive 1'\
    \)"

-- | @documents@ 挿入時 外部コンテンツ FTS5 同期トリガ DDL。
createDocumentsFtsInsertTriggerSql :: SQLite.Query
createDocumentsFtsInsertTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_ai\
    \ AFTER INSERT ON documents\
    \ BEGIN\
    \   INSERT INTO documents_fts (rowid, title_lower, body_lower)\
    \   VALUES (NEW.seq_id, NEW.title_lower, NEW.body_lower);\
    \ END"

-- | @documents@ タイトル・本文更新時 外部コンテンツ FTS5 @'delete'@＋再挿入同期トリガ DDL。
-- @folder@ 更新はトリガ対象外とし、フォルダ一括リネーム・移動時の再トークナイズを構造的に排除する。
createDocumentsFtsUpdateTriggerSql :: SQLite.Query
createDocumentsFtsUpdateTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_au\
    \ AFTER UPDATE OF title, body ON documents\
    \ WHEN OLD.title IS NOT NEW.title OR OLD.body IS NOT NEW.body\
    \ BEGIN\
    \   INSERT INTO documents_fts (documents_fts, rowid, title_lower, body_lower)\
    \   VALUES ('delete', OLD.seq_id, OLD.title_lower, OLD.body_lower);\
    \   INSERT INTO documents_fts (rowid, title_lower, body_lower)\
    \   VALUES (NEW.seq_id, NEW.title_lower, NEW.body_lower);\
    \ END"

-- | @documents@ 削除時 外部コンテンツ FTS5 @'delete'@ 同期トリガ DDL。
createDocumentsFtsDeleteTriggerSql :: SQLite.Query
createDocumentsFtsDeleteTriggerSql =
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_ad\
    \ AFTER DELETE ON documents\
    \ BEGIN\
    \   INSERT INTO documents_fts (documents_fts, rowid, title_lower, body_lower)\
    \   VALUES ('delete', OLD.seq_id, OLD.title_lower, OLD.body_lower);\
    \ END"

-- | @document_templates@ テーブル DDL (@json_valid@ 配列制約付き)。
createDocumentTemplatesTableSql :: SQLite.Query
createDocumentTemplatesTableSql =
    "CREATE TABLE IF NOT EXISTS document_templates (\
    \ id TEXT PRIMARY KEY NOT NULL CHECK (length(id) >= 1 AND length(id) <= 64),\
    \ owner_id TEXT NOT NULL,\
    \ name TEXT NOT NULL CHECK (length(name) >= 1),\
    \ title_template TEXT NOT NULL DEFAULT '',\
    \ body_template TEXT NOT NULL DEFAULT '',\
    \ format TEXT NOT NULL CHECK (format IN ('markdown', 'plain_text')),\
    \ folder TEXT,\
    \ tags_json TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(tags_json) AND json_type(tags_json) = 'array'),\
    \ created_at INTEGER NOT NULL,\
    \ updated_at INTEGER NOT NULL,\
    \ FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

-- | @document_templates@ 更新日時降順インデックス DDL。
createDocumentTemplatesOwnerUpdatedIndexSql :: SQLite.Query
createDocumentTemplatesOwnerUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_templates_owner_updated\
    \ ON document_templates (owner_id, updated_at DESC, id ASC)"

-- | @document_links@ テーブル DDL (PK・複合 FK・ID/タイトル排他 CHECK 制約付き)。
createDocumentLinksTableSql :: SQLite.Query
createDocumentLinksTableSql =
    "CREATE TABLE IF NOT EXISTS document_links (\
    \ link_id INTEGER PRIMARY KEY,\
    \ source_doc_id TEXT NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ target_doc_id TEXT,\
    \ target_title_norm TEXT,\
    \ snippet TEXT NOT NULL DEFAULT '',\
    \ CHECK (\
    \   (target_doc_id IS NOT NULL AND length(target_doc_id) > 0 AND target_title_norm IS NULL)\
    \   OR (target_doc_id IS NULL AND target_title_norm IS NOT NULL AND length(target_title_norm) > 0)\
    \ ),\
    \ FOREIGN KEY (source_doc_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE\
    \)"

-- | @document_links@ ID リンク重複防止用部分一意インデックス DDL。
createDocumentLinksUniqueTargetIdIndexSql :: SQLite.Query
createDocumentLinksUniqueTargetIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_document_links_unique_target_id\
    \ ON document_links (source_doc_id, target_doc_id)\
    \ WHERE target_doc_id IS NOT NULL"

-- | @document_links@ タイトルリンク重複防止用部分一意インデックス DDL。
createDocumentLinksUniqueTargetTitleIndexSql :: SQLite.Query
createDocumentLinksUniqueTargetTitleIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_document_links_unique_target_title\
    \ ON document_links (source_doc_id, target_title_norm)\
    \ WHERE target_title_norm IS NOT NULL"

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

-- | @document_shares@ テーブル DDL (複合 FK・@token@ 単一 UNIQUE 制約、重複 @idx_document_shares_token@ 廃止)。
createDocumentSharesTableSql :: SQLite.Query
createDocumentSharesTableSql =
    "CREATE TABLE IF NOT EXISTS document_shares (\
    \ document_id TEXT PRIMARY KEY NOT NULL,\
    \ owner_id TEXT NOT NULL,\
    \ token TEXT NOT NULL UNIQUE CHECK (length(token) >= 32),\
    \ expires_at INTEGER,\
    \ passcode_hash TEXT,\
    \ created_at INTEGER NOT NULL,\
    \ updated_at INTEGER NOT NULL,\
    \ FOREIGN KEY (document_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE\
    \)"

-- | @document_shares.owner_id@ インデックス DDL。
createDocumentSharesOwnerIndexSql :: SQLite.Query
createDocumentSharesOwnerIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_shares_owner\
    \ ON document_shares (owner_id)"
