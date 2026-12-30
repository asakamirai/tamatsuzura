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
    , listDocumentStorageUsageInTx
    , listAdminDocumentStorageUsage
    ) where

import           Control.Monad                    (when)
import           Data.Int                         (Int64)
import           Data.Maybe                       (isJust)
import           Data.Text                        (Text)
import qualified Data.Text.Foreign                as TxtForeign
import           Database.SQLite.Simple           (FromRow(..), NamedParam(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , ListLimit
    , ListOffset
    , listLimitValue
    , listOffsetValue
    )
import           TamaTsuzura.Common.Auth
    ( DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentId
    , DocumentTitle
    , RevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , parseDocumentFormat
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , clampNonNegativeInt64
    , zeroNonNegativeInt
    , zeroNonNegativeInt64
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (QuotaKind(..), StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time  (unixMicrosToUtcTime)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txExecute
    , txExecute_
    , txLiftEither
    , txQuery
    , txQueryNamed
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Types
    ( AdminDocumentStorageReport(..)
    , AdminDocumentStorageRow(..)
    , StorageRecalculateReport(..)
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

data DocUsageTotalDbRow = DocUsageTotalDbRow
    { totalDocs  :: !Int
    , totalBytes :: !Int64
    }

instance FromRow DocUsageTotalDbRow where
    fromRow = DocUsageTotalDbRow <$> field <*> field

data DocStorageUsageDbRow = DocStorageUsageDbRow
    { docId        :: !Text
    , title        :: !Text
    , format       :: !Text
    , folder       :: !(Maybe Text)
    , deletedAt    :: !(Maybe Int64)
    , revision     :: !Int
    , updatedAt    :: !Int64
    , storageBytes :: !Int64
    , currentBytes :: !Int64
    }

instance FromRow DocStorageUsageDbRow where
    fromRow =
        DocStorageUsageDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data AdminDocStorageDbRow = AdminDocStorageDbRow
    { username     :: !Text
    , docId        :: !Text
    , title        :: !Text
    , deletedAt    :: !(Maybe Int64)
    , revision     :: !Int
    , storageBytes :: !Int64
    , currentBytes :: !Int64
    }

instance FromRow AdminDocStorageDbRow where
    fromRow =
        AdminDocStorageDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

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

-- | 追記型リビジョン番号と実存続リビジョン件数およびユーザー別総容量クォータを検証する。
-- 通常経路 (@currentRev < maxRevisionsPerDocument@) では O(1) 比較のみで追加クエリを発行せず、
-- リビジョン番号が上限以上となった場合のみ @document_revisions@ の実存続件数を照会することで、
-- 過去リビジョン削除 (M93) 後の継続保存と通常保存の負荷ゼロを両立する。
checkRevisionAndStorageQuotaInTx ::
       UserStorageQuotas
    -> UserId
    -> DocumentId
    -> RevisionNumber
    -> Bool
    -> Int64
    -> StorageTx m ()
checkRevisionAndStorageQuotaInTx quotas ownerId docId currentRev addsRevision deltaBytes
    | addsRevision && revisionNumberValue currentRev >= quotas.maxRevisionsPerDocument = do
        countRows <- txQuery
            "SELECT COUNT(*) FROM document_revisions WHERE document_id = ?"
            (Only (toText docId))
            :: StorageTx m [Only Int]
        let storedRevs :: Int
            storedRevs = case countRows of
                [Only n] -> n
                _        -> revisionNumberValue currentRev
        if storedRevs >= quotas.maxRevisionsPerDocument
            then txThrowError (UserQuotaExceeded (QuotaRevisionsPerDocument quotas.maxRevisionsPerDocument))
            else checkStorageDeltaQuotaInTx quotas ownerId deltaBytes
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

-- | 読み取り専用トランザクション内で指定ユーザーの文書別ストレージ使用量ランキングを取得する。
-- @documents.storage_bytes@ (現在本文＋全過去リビジョン＋リンク索引の既存 O(1) 累積カウンタ) を用いてソートし、
-- @current_bytes@ は返却対象ページの行に対してのみ算出するため @document_revisions@ を一切スキャンしない。
listDocumentStorageUsageInTx ::
       UserId
    -> DocumentStatusFilter
    -> ListLimit
    -> ListOffset
    -> StorageTx 'ReadOnly DocumentStorageUsageListResponse
listDocumentStorageUsageInTx ownerId statusFilter limit offset = do
    let statusClause :: Text
        statusClause = statusFilterSqlClause "deleted_at" statusFilter

        baseWhere :: Text
        baseWhere = " WHERE owner_id = :owner_id" <> statusClause

        ownerParam :: [NamedParam]
        ownerParam = [":owner_id" := toText ownerId]

        totalSql :: SQLite.Query
        totalSql = SQLite.Query
            ("SELECT COUNT(*), COALESCE(SUM(storage_bytes), 0) FROM documents" <> baseWhere)

    totalRows <- txQueryNamed totalSql ownerParam :: StorageTx 'ReadOnly [DocUsageTotalDbRow]
    let (totalCnt, totalBytes) = case totalRows of
            [row] -> (row.totalDocs, row.totalBytes)
            _     -> (0, 0)

    if totalCnt <= 0
        then
            pure DocumentStorageUsageListResponse
                { documents         = []
                , total             = zeroNonNegativeInt
                , totalStorageBytes = zeroNonNegativeInt64
                }
        else do
            let pageSql :: SQLite.Query
                pageSql = SQLite.Query
                    ( "SELECT d.id, d.title, d.format, d.folder, d.deleted_at, d.revision, d.updated_at,\
                      \       d.storage_bytes,\
                      \       LENGTH(CAST(d.title AS BLOB)) + LENGTH(CAST(d.body AS BLOB))\
                      \ FROM (\
                      \   SELECT seq_id\
                      \   FROM documents"
                        <> baseWhere
                        <> " ORDER BY storage_bytes DESC, updated_at DESC, id ASC\
                           \ LIMIT :limit OFFSET :offset\
                           \ ) top_docs\
                           \ INNER JOIN documents d ON d.seq_id = top_docs.seq_id\
                           \ ORDER BY d.storage_bytes DESC, d.updated_at DESC, d.id ASC"
                    )

                pageParams :: [NamedParam]
                pageParams =
                    ownerParam
                        <> [ ":limit"  := listLimitValue limit
                           , ":offset" := listOffsetValue offset
                           ]

            rows <- txQueryNamed pageSql pageParams :: StorageTx 'ReadOnly [DocStorageUsageDbRow]
            items <- txLiftEither (traverse decodeDocStorageUsageRow rows)
            pure DocumentStorageUsageListResponse
                { documents         = items
                , total             = clampNonNegativeInt totalCnt
                , totalStorageBytes = clampNonNegativeInt64 totalBytes
                }

-- | 管理 CLI (@storage-usage@) 向けに、指定ユーザーまたは全ユーザー横断の文書別ストレージ使用量ランキングを
-- 読み取り専用トランザクションで取得する (書き込みロック非取得)。
listAdminDocumentStorageUsage ::
       StorageHandle
    -> Maybe UserId
    -> DocumentStatusFilter
    -> ListLimit
    -> IO (Either StorageError AdminDocumentStorageReport)
listAdminDocumentStorageUsage handle mOwnerId statusFilter limit =
    runReadTx handle $ do
        let ownerCond :: Text
            ownerCond = case mOwnerId of
                Just _  -> "d.owner_id = :owner_id"
                Nothing -> "1 = 1"

            statusCond :: Text
            statusCond = statusFilterSqlClause "d.deleted_at" statusFilter

            whereSql :: Text
            whereSql = " WHERE " <> ownerCond <> statusCond

            ownerParams :: [NamedParam]
            ownerParams = case mOwnerId of
                Just uid -> [":owner_id" := toText uid]
                Nothing  -> []

            totalSql :: SQLite.Query
            totalSql = SQLite.Query
                ("SELECT COUNT(*), COALESCE(SUM(d.storage_bytes), 0) FROM documents d" <> whereSql)

        totalRows <- txQueryNamed totalSql ownerParams :: StorageTx 'ReadOnly [DocUsageTotalDbRow]
        let (totalCnt, totalBytes) = case totalRows of
                [row] -> (row.totalDocs, row.totalBytes)
                _     -> (0, 0)

        if totalCnt <= 0
            then
                pure AdminDocumentStorageReport
                    { totalDocuments    = 0
                    , totalStorageBytes = 0
                    , documents         = []
                    }
            else do
                let pageSql :: SQLite.Query
                    pageSql = SQLite.Query
                        ( "SELECT u.username, d.id, d.title, d.deleted_at, d.revision,\
                          \       d.storage_bytes,\
                          \       LENGTH(CAST(d.title AS BLOB)) + LENGTH(CAST(d.body AS BLOB))\
                          \ FROM (\
                          \   SELECT d.seq_id\
                          \   FROM documents d"
                            <> whereSql
                            <> " ORDER BY d.storage_bytes DESC, d.updated_at DESC, d.id ASC\
                               \ LIMIT :limit\
                               \ ) top_docs\
                               \ INNER JOIN documents d ON d.seq_id = top_docs.seq_id\
                               \ INNER JOIN users u ON u.id = d.owner_id\
                               \ ORDER BY d.storage_bytes DESC, d.updated_at DESC, d.id ASC"
                        )

                    pageParams :: [NamedParam]
                    pageParams = ownerParams <> [":limit" := listLimitValue limit]

                rows <- txQueryNamed pageSql pageParams :: StorageTx 'ReadOnly [AdminDocStorageDbRow]
                pure AdminDocumentStorageReport
                    { totalDocuments    = totalCnt
                    , totalStorageBytes = totalBytes
                    , documents         = map toAdminRow rows
                    }
  where
    toAdminRow :: AdminDocStorageDbRow -> AdminDocumentStorageRow
    toAdminRow row =
        let storageB :: Int64
            storageB = max 0 row.storageBytes

            currentB :: Int64
            currentB = max 0 row.currentBytes

            historyB :: Int64
            historyB = max 0 (storageB - currentB)
        in  AdminDocumentStorageRow
                { username     = row.username
                , docId        = row.docId
                , title        = row.title
                , isTrashed    = isJust row.deletedAt
                , revision     = row.revision
                , storageBytes = storageB
                , currentBytes = currentB
                , historyBytes = historyB
                }

statusFilterSqlClause :: Text -> DocumentStatusFilter -> Text
statusFilterSqlClause _          StatusAll     = ""
statusFilterSqlClause deletedCol StatusActive  = " AND " <> deletedCol <> " IS NULL"
statusFilterSqlClause deletedCol StatusTrashed = " AND " <> deletedCol <> " IS NOT NULL"

decodeDocStorageUsageRow :: DocStorageUsageDbRow -> Either StorageError DocumentStorageUsageItem
decodeDocStorageUsageRow row = do
    docIdVal     <- mapValidationToCorrupted "id" (mkDocumentId row.docId)
    titleVal     <- mapValidationToCorrupted "title" (mkDocumentTitle row.title)
    formatVal    <- mapValidationToCorrupted "format" (parseDocumentFormat row.format)
    folderVal    <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) row.folder
    revVal       <- mapValidationToCorrupted "revision" (mkRevisionNumber row.revision)
    deletedAtVal <- traverse unixMicrosToUtcTime row.deletedAt
    updatedAtVal <- unixMicrosToUtcTime row.updatedAt
    let storageB :: Int64
        storageB = max 0 row.storageBytes

        currentB :: Int64
        currentB = max 0 row.currentBytes

        historyB :: Int64
        historyB = max 0 (storageB - currentB)
    Right DocumentStorageUsageItem
        { id           = docIdVal
        , title        = titleVal
        , format       = formatVal
        , folder       = folderVal
        , deletedAt    = deletedAtVal
        , revision     = revVal
        , updatedAt    = updatedAtVal
        , storageBytes = clampNonNegativeInt64 storageB
        , currentBytes = clampNonNegativeInt64 currentB
        , historyBytes = clampNonNegativeInt64 historyB
        }
