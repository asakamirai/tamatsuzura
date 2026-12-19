{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Usage
    ( -- * バイト長計算ヘルパ (単一計上式)
      utf8ByteLen
    , documentContentDeltaBytes
    , revisionMetadataBytes
    , templateContentBytes
      -- * トランザクション内 O(1) 使用量・クォータ単一更新経路 (M77 RF-DB-07)
    , userStorageBytesInTx
    , getUserStorageUsageInTx
    , computeExactUserStorageBytesInTx
    , readDocumentStorageBytesInTx
    , initUserStorageUsageInTx
    , adjustUserStorageUsageInTx
    , adjustUserStorageUsageRawInTx
    , applyDocumentBytesDeltaInTx
    , setUserPreferencesBytesInTx
    , applyTemplateBytesDeltaInTx
    , recalculateStorageUsageInTx
    , checkCreateQuotaInTx
    , checkRevisionAndStorageQuotaInTx
    , checkStorageDeltaQuotaInTx
    , checkPreferencesQuotaInTx
      -- * 公開ストレージ操作
    , getUserStorageUsage
    , recalculateStorageUsage
    ) where

import           Control.Monad                    (when)
import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text.Foreign                as TxtForeign
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document      (DocumentBody, DocumentId, DocumentTitle, RevisionNumber, revisionNumberValue)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (QuotaKind(..), StorageError(..))
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txExecute
    , txExecute_
    , txQuery
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Types
    ( StorageRecalculateReport(..)
    , UserStorageQuotas(..)
    , UserStorageUsage(..)
    )

data UsageQuadRow = UsageQuadRow
    { activeBytes      :: !Int64
    , trashedBytes     :: !Int64
    , preferencesBytes :: !Int64
    , templatesBytes   :: !Int64
    }

instance FromRow UsageQuadRow where
    fromRow = UsageQuadRow <$> field <*> field <*> field <*> field

-- | 'Text' の UTF-8 バイト長を 'Int64' として返す。
utf8ByteLen :: Text -> Int64
utf8ByteLen = fromIntegral . TxtForeign.lengthWord8

-- | 文書タイトル・本文の更新前後における UTF-8 バイト増分を算出する。
documentContentDeltaBytes :: DocumentTitle -> DocumentBody -> DocumentTitle -> DocumentBody -> Int64
documentContentDeltaBytes oldTitle oldBody newTitle newBody =
    (utf8ByteLen (toText newTitle) + utf8ByteLen (toText newBody))
        - (utf8ByteLen (toText oldTitle) + utf8ByteLen (toText oldBody))

-- | リビジョンメタデータ (@note@ + @snapshot_label@) の合計 UTF-8 バイト数を算出する。
revisionMetadataBytes :: Maybe Text -> Maybe Text -> Int64
revisionMetadataBytes mNote mLabel =
    maybe 0 utf8ByteLen mNote + maybe 0 utf8ByteLen mLabel

-- | テンプレート 1 行分の計上対象 UTF-8 バイト数 (@name@ + @title_template@ + @body_template@ + @folder@ + @tags_json@) を算出する。
templateContentBytes :: Text -> Text -> Text -> Maybe Text -> Text -> Int64
templateContentBytes tplName titleTpl bodyTpl mFolder tagsJson =
    utf8ByteLen tplName
        + utf8ByteLen titleTpl
        + utf8ByteLen bodyTpl
        + maybe 0 utf8ByteLen mFolder
        + utf8ByteLen tagsJson

-- | 対象ユーザーの現在の総ストレージ使用量 (稼働中文書＋ゴミ箱文書＋同期設定＋テンプレートの UTF-8 バイト合計) を
-- @user_storage_usage@ の主キー参照により O(1) で取得する。
userStorageBytesInTx :: UserId -> StorageTx m Int64
userStorageBytesInTx ownerId = do
    rows <- txQuery
        "SELECT active_bytes + trashed_bytes + preferences_bytes + templates_bytes\
        \ FROM user_storage_usage\
        \ WHERE user_id = ?"
        (Only (toText ownerId))
        :: StorageTx m [Only Int64]
    pure $ case rows of
        [Only totalBytes] -> totalBytes
        _                 -> 0

-- | 対象ユーザーのストレージ使用量内訳 (稼働中・ゴミ箱・同期設定・テンプレート) を O(1) で取得する。
getUserStorageUsageInTx :: UserId -> StorageTx m UserStorageUsage
getUserStorageUsageInTx ownerId = do
    rows <- txQuery
        "SELECT active_bytes, trashed_bytes, preferences_bytes, templates_bytes\
        \ FROM user_storage_usage\
        \ WHERE user_id = ?"
        (Only (toText ownerId))
        :: StorageTx m [UsageQuadRow]
    pure $ case rows of
        [row] -> UserStorageUsage
            { activeBytes      = row.activeBytes
            , trashedBytes     = row.trashedBytes
            , preferencesBytes = row.preferencesBytes
            , templatesBytes   = row.templatesBytes
            }
        _ -> UserStorageUsage
            { activeBytes      = 0
            , trashedBytes     = 0
            , preferencesBytes = 0
            , templatesBytes   = 0
            }

-- | 対象ユーザーの正確なストレージ使用量を実データから直接集計する (整合性検証・単体テスト用の参照計算)。
-- 計上対象: @documents@ (title+body) + @document_revisions@ (title+diff+snapshot_body+note+snapshot_label)
-- + @document_links@ (target_doc_id+target_title_norm+snippet) + @user_preferences@ (preferences_json)
-- + @document_templates@ (name+title_template+body_template+folder+tags_json)。
computeExactUserStorageBytesInTx :: UserId -> StorageTx m Int64
computeExactUserStorageBytesInTx ownerId = do
    let uidTxt :: Text
        uidTxt = toText ownerId
    rows <- txQuery
        "SELECT COALESCE((SELECT SUM(LENGTH(CAST(title AS BLOB)) + LENGTH(CAST(body AS BLOB))) FROM documents WHERE owner_id = ?), 0)\
        \     + COALESCE((SELECT SUM(\
        \                   LENGTH(CAST(r.title AS BLOB))\
        \                 + LENGTH(CAST(r.diff AS BLOB))\
        \                 + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0)\
        \                 + COALESCE(LENGTH(CAST(r.note AS BLOB)), 0)\
        \                 + COALESCE(LENGTH(CAST(r.snapshot_label AS BLOB)), 0)\
        \                 )\
        \                 FROM document_revisions r\
        \                 INNER JOIN documents d ON d.id = r.document_id\
        \                 WHERE d.owner_id = ?), 0)\
        \     + COALESCE((SELECT SUM(\
        \                   COALESCE(LENGTH(CAST(l.target_doc_id AS BLOB)), 0)\
        \                 + COALESCE(LENGTH(CAST(l.target_title_norm AS BLOB)), 0)\
        \                 + LENGTH(CAST(l.snippet AS BLOB))\
        \                 )\
        \                 FROM document_links l\
        \                 WHERE l.owner_id = ?), 0)\
        \     + COALESCE((SELECT LENGTH(CAST(preferences_json AS BLOB)) FROM user_preferences WHERE user_id = ?), 0)\
        \     + COALESCE((SELECT SUM(\
        \                   LENGTH(CAST(t.name AS BLOB))\
        \                 + LENGTH(CAST(t.title_template AS BLOB))\
        \                 + LENGTH(CAST(t.body_template AS BLOB))\
        \                 + COALESCE(LENGTH(CAST(t.folder AS BLOB)), 0)\
        \                 + LENGTH(CAST(t.tags_json AS BLOB))\
        \                 )\
        \                 FROM document_templates t\
        \                 WHERE t.owner_id = ?), 0)"
        (uidTxt, uidTxt, uidTxt, uidTxt, uidTxt)
        :: StorageTx m [Only Int64]
    pure $ case rows of
        [Only totalBytes] -> totalBytes
        _                 -> 0

-- | 単一文書の @documents.storage_bytes@ を読み取る。
readDocumentStorageBytesInTx :: UserId -> DocumentId -> StorageTx m Int64
readDocumentStorageBytesInTx ownerId docId = do
    rows <- txQuery
        "SELECT storage_bytes FROM documents WHERE id = ? AND owner_id = ?"
        (toText docId, toText ownerId)
        :: StorageTx m [Only Int64]
    pure $ case rows of
        [Only bytes] -> bytes
        _            -> 0

-- | 新規ユーザー作成時に @user_storage_usage@ の初期カウンタ行 (0, 0, 0, 0) を冪等に用意する。
initUserStorageUsageInTx :: UserId -> StorageTx 'ReadWrite ()
initUserStorageUsageInTx ownerId =
    txExecute
        "INSERT OR IGNORE INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes, templates_bytes)\
        \ VALUES (?, 0, 0, 0, 0)"
        (Only (toText ownerId))

-- | 指定ユーザーの @active_bytes@・@trashed_bytes@・@preferences_bytes@ をトランザクション内で差分更新する。
adjustUserStorageUsageInTx :: UserId -> Int64 -> Int64 -> Int64 -> StorageTx 'ReadWrite ()
adjustUserStorageUsageInTx ownerId = adjustUserStorageUsageRawInTx (toText ownerId)

-- | 生の @user_id@ テキスト指定で @user_storage_usage@ の文書／設定カウンタを差分更新する。
adjustUserStorageUsageRawInTx :: Text -> Int64 -> Int64 -> Int64 -> StorageTx 'ReadWrite ()
adjustUserStorageUsageRawInTx rawOwnerId activeDelta trashedDelta prefsDelta =
    when (activeDelta /= 0 || trashedDelta /= 0 || prefsDelta /= 0) $ do
        txExecute
            "INSERT OR IGNORE INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes, templates_bytes)\
            \ VALUES (?, 0, 0, 0, 0)"
            (Only rawOwnerId)
        txExecute
            "UPDATE user_storage_usage\
            \ SET active_bytes      = MAX(0, active_bytes + ?),\
            \     trashed_bytes     = MAX(0, trashed_bytes + ?),\
            \     preferences_bytes = MAX(0, preferences_bytes + ?)\
            \ WHERE user_id = ?"
            (activeDelta, trashedDelta, prefsDelta, rawOwnerId)

-- | 文書単位の @documents.storage_bytes@ と @user_storage_usage@ ({active|trashed}_bytes) を
-- 単一経路で原子的に差分更新する (M77 RF-DB-07)。
applyDocumentBytesDeltaInTx :: UserId -> DocumentId -> Bool -> Int64 -> StorageTx 'ReadWrite ()
applyDocumentBytesDeltaInTx ownerId docId isTrashed deltaBytes =
    when (deltaBytes /= 0) $ do
        txExecute
            "UPDATE documents\
            \ SET storage_bytes = MAX(0, storage_bytes + ?)\
            \ WHERE id = ? AND owner_id = ?"
            (deltaBytes, toText docId, toText ownerId)
        if isTrashed
            then adjustUserStorageUsageInTx ownerId 0 deltaBytes 0
            else adjustUserStorageUsageInTx ownerId deltaBytes 0 0

-- | 指定ユーザーの @preferences_bytes@ を最新の正確な UTF-8 バイト数で設定する。
setUserPreferencesBytesInTx :: UserId -> Int64 -> StorageTx 'ReadWrite ()
setUserPreferencesBytesInTx ownerId newPrefsBytes = do
    let clampedBytes :: Int64
        clampedBytes = max 0 newPrefsBytes
    initUserStorageUsageInTx ownerId
    txExecute
        "UPDATE user_storage_usage SET preferences_bytes = ? WHERE user_id = ?"
        (clampedBytes, toText ownerId)

-- | 指定ユーザーの @templates_bytes@ をトランザクション内で差分更新する (M77 RF-DB-07)。
applyTemplateBytesDeltaInTx :: UserId -> Int64 -> StorageTx 'ReadWrite ()
applyTemplateBytesDeltaInTx ownerId deltaBytes =
    when (deltaBytes /= 0) $ do
        initUserStorageUsageInTx ownerId
        txExecute
            "UPDATE user_storage_usage\
            \ SET templates_bytes = MAX(0, templates_bytes + ?)\
            \ WHERE user_id = ?"
            (deltaBytes, toText ownerId)

-- | 全文書 (@documents.storage_bytes@) および全ユーザー (@user_storage_usage@) の使用バイトカウンタを
-- 実 BLOB データから再集計して修復し、修復件数を含むレポートを返す (管理 CLI 用)。
recalculateStorageUsageInTx :: StorageTx 'ReadWrite StorageRecalculateReport
recalculateStorageUsageInTx = do
    docDriftRows <- txQuery_
        "SELECT COUNT(*)\
        \ FROM documents d\
        \ WHERE d.storage_bytes <> (\
        \     LENGTH(CAST(d.title AS BLOB))\
        \   + LENGTH(CAST(d.body AS BLOB))\
        \   + COALESCE((SELECT SUM(\
        \                 LENGTH(CAST(r.title AS BLOB))\
        \               + LENGTH(CAST(r.diff AS BLOB))\
        \               + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(r.note AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(r.snapshot_label AS BLOB)), 0)\
        \               )\
        \               FROM document_revisions r\
        \               WHERE r.document_id = d.id), 0)\
        \   + COALESCE((SELECT SUM(\
        \                 COALESCE(LENGTH(CAST(l.target_doc_id AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(l.target_title_norm AS BLOB)), 0)\
        \               + LENGTH(CAST(l.snippet AS BLOB))\
        \               )\
        \               FROM document_links l\
        \               WHERE l.source_doc_id = d.id), 0)\
        \ )"
        :: StorageTx 'ReadWrite [Only Int]
    let driftedDocs :: Int
        driftedDocs = singleCount docDriftRows

    txExecute_
        "UPDATE documents\
        \ SET storage_bytes =\
        \     LENGTH(CAST(title AS BLOB))\
        \   + LENGTH(CAST(body AS BLOB))\
        \   + COALESCE((SELECT SUM(\
        \                 LENGTH(CAST(r.title AS BLOB))\
        \               + LENGTH(CAST(r.diff AS BLOB))\
        \               + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(r.note AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(r.snapshot_label AS BLOB)), 0)\
        \               )\
        \               FROM document_revisions r\
        \               WHERE r.document_id = documents.id), 0)\
        \   + COALESCE((SELECT SUM(\
        \                 COALESCE(LENGTH(CAST(l.target_doc_id AS BLOB)), 0)\
        \               + COALESCE(LENGTH(CAST(l.target_title_norm AS BLOB)), 0)\
        \               + LENGTH(CAST(l.snippet AS BLOB))\
        \               )\
        \               FROM document_links l\
        \               WHERE l.source_doc_id = documents.id), 0)"

    txExecute_ "DELETE FROM user_storage_usage WHERE user_id NOT IN (SELECT id FROM users)"

    userDriftRows <- txQuery_
        "SELECT COUNT(*)\
        \ FROM users u\
        \ LEFT JOIN user_storage_usage s ON s.user_id = u.id\
        \ WHERE s.user_id IS NULL\
        \    OR s.active_bytes <> COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0)\
        \    OR s.trashed_bytes <> COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0)\
        \    OR s.preferences_bytes <> COALESCE((SELECT LENGTH(CAST(p.preferences_json AS BLOB)) FROM user_preferences p WHERE p.user_id = u.id), 0)\
        \    OR s.templates_bytes <> COALESCE((SELECT SUM(\
        \         LENGTH(CAST(t.name AS BLOB))\
        \       + LENGTH(CAST(t.title_template AS BLOB))\
        \       + LENGTH(CAST(t.body_template AS BLOB))\
        \       + COALESCE(LENGTH(CAST(t.folder AS BLOB)), 0)\
        \       + LENGTH(CAST(t.tags_json AS BLOB))\
        \       ) FROM document_templates t WHERE t.owner_id = u.id), 0)"
        :: StorageTx 'ReadWrite [Only Int]
    let driftedUsers :: Int
        driftedUsers = singleCount userDriftRows

    txExecute_
        "INSERT INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes, templates_bytes)\
        \ SELECT u.id,\
        \        COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0),\
        \        COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0),\
        \        COALESCE((SELECT LENGTH(CAST(p.preferences_json AS BLOB)) FROM user_preferences p WHERE p.user_id = u.id), 0),\
        \        COALESCE((SELECT SUM(\
        \          LENGTH(CAST(t.name AS BLOB))\
        \        + LENGTH(CAST(t.title_template AS BLOB))\
        \        + LENGTH(CAST(t.body_template AS BLOB))\
        \        + COALESCE(LENGTH(CAST(t.folder AS BLOB)), 0)\
        \        + LENGTH(CAST(t.tags_json AS BLOB))\
        \        ) FROM document_templates t WHERE t.owner_id = u.id), 0)\
        \ FROM users u\
        \ WHERE 1 = 1\
        \ ON CONFLICT(user_id) DO UPDATE SET\
        \   active_bytes      = excluded.active_bytes,\
        \   trashed_bytes     = excluded.trashed_bytes,\
        \   preferences_bytes = excluded.preferences_bytes,\
        \   templates_bytes   = excluded.templates_bytes"

    userTotalRows <- txQuery_ "SELECT COUNT(*) FROM users" :: StorageTx 'ReadWrite [Only Int]
    docTotalRows  <- txQuery_ "SELECT COUNT(*) FROM documents" :: StorageTx 'ReadWrite [Only Int]
    pure StorageRecalculateReport
        { userCount            = singleCount userTotalRows
        , documentCount        = singleCount docTotalRows
        , driftedUserCount     = driftedUsers
        , driftedDocumentCount = driftedDocs
        }
  where
    singleCount :: [Only Int] -> Int
    singleCount [Only n] = n
    singleCount _        = 0

-- | 文書新規作成時の文書数上限およびユーザー総容量クォータを検証する。
checkCreateQuotaInTx :: UserStorageQuotas -> UserId -> Int64 -> StorageTx m ()
checkCreateQuotaInTx quotas ownerId addedBytes = do
    docRows <- txQuery
        "SELECT COUNT(*) FROM documents WHERE owner_id = ?"
        (Only (toText ownerId))
        :: StorageTx m [Only Int]
    let currentDocs :: Int
        currentDocs = case docRows of
            [Only n] -> n
            _        -> 0
    when (currentDocs >= quotas.maxDocumentsPerUser) $
        txThrowError (UserQuotaExceeded (QuotaDocumentsPerUser quotas.maxDocumentsPerUser))
    checkStorageDeltaQuotaInTx quotas ownerId addedBytes

-- | 追記型リビジョン番号 ('currentRev' == 既存リビジョン件数) とユーザー別総容量クォータを検証する。
checkRevisionAndStorageQuotaInTx ::
       UserStorageQuotas
    -> UserId
    -> RevisionNumber
    -> Bool
    -> Int64
    -> StorageTx m ()
checkRevisionAndStorageQuotaInTx quotas ownerId currentRev addsRevision deltaBytes
    | addsRevision && revisionNumberValue currentRev >= quotas.maxRevisionsPerDocument =
        txThrowError (UserQuotaExceeded (QuotaRevisionsPerDocument quotas.maxRevisionsPerDocument))
    | otherwise =
        checkStorageDeltaQuotaInTx quotas ownerId deltaBytes

-- | ユーザー総容量クォータに対して正のバイト増分 @deltaBytes@ を収容可能か検証する。
checkStorageDeltaQuotaInTx :: UserStorageQuotas -> UserId -> Int64 -> StorageTx m ()
checkStorageDeltaQuotaInTx quotas ownerId deltaBytes
    | deltaBytes <= 0 = pure ()
    | otherwise = do
        currentBytes <- userStorageBytesInTx ownerId
        when (currentBytes + deltaBytes > quotas.maxTotalStorageBytesPerUser) $
            txThrowError (UserQuotaExceeded (QuotaTotalStorageBytes quotas.maxTotalStorageBytesPerUser))

-- | ユーザー同期設定更新時の総容量クォータを検証する。
checkPreferencesQuotaInTx :: UserStorageQuotas -> UserId -> Int64 -> StorageTx m ()
checkPreferencesQuotaInTx = checkStorageDeltaQuotaInTx

-- | 指定ユーザーの O(1) ストレージ使用量内訳 (稼働中文書・ゴミ箱文書・同期設定・テンプレート) を取得する。
getUserStorageUsage :: StorageHandle -> UserId -> IO (Either StorageError UserStorageUsage)
getUserStorageUsage handle ownerId = runReadTx handle (getUserStorageUsageInTx ownerId)

-- | 全文書および全ユーザーのストレージ使用バイトカウンタを実データから再集計して修復する (管理 CLI 向け)。
recalculateStorageUsage :: StorageHandle -> IO (Either StorageError StorageRecalculateReport)
recalculateStorageUsage handle = runImmediateTx handle recalculateStorageUsageInTx
