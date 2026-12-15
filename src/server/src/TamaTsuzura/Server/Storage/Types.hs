{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Types
    ( -- * ストレージ接続設定
      StorageTarget(..)
    , JournalMode(..)
    , defaultJournalMode
    , journalModeToSql
    , parseJournalMode
    , BusyTimeoutMs
    , maxBusyTimeoutMs
    , mkBusyTimeoutMs
    , defaultBusyTimeoutMs
    , busyTimeoutMsValue
    , UserStorageQuotas(..)
    , defaultUserStorageQuotas
    , minDocumentsPerUser
    , maxDocumentsPerUserLimit
    , minRevisionsPerDocument
    , maxRevisionsPerDocumentLimit
    , minUserStorageBytes
    , maxUserStorageBytesLimit
    , mkUserStorageQuotas
    , StorageConfig(..)
    , defaultStorageConfig
    , inMemoryStorageConfig
      -- * ユーザー別ストレージ使用量カウンタ・再計算結果
    , UserStorageUsage(..)
    , totalStorageBytes
    , StorageRecalculateReport(..)
      -- * SQLite ランタイム設定診断・保守レポート
    , SqlitePragmas(..)
    , WalCheckpointMode(..)
    , defaultWalCheckpointMode
    , walCheckpointModeToSql
    , parseWalCheckpointMode
    , WalCheckpointReport(..)
    , DatabaseIntegrityReport(..)
    , UserDbInfoRow(..)
    , DatabaseInfoReport(..)
      -- * ストレージエラー型
    , StorageError(..)
    , storageErrorToApiError
    ) where

import           Control.Exception             (Exception)
import           Data.Int                      (Int64)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           System.OsPath                 (OsPath)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth       (SessionId, UserId, Username)
import           TamaTsuzura.Common.Document   (DocumentId, RevisionNumber)
import           TamaTsuzura.Common.Template   (TemplateId)
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation (ValidationError)

-- | SQLite データベースの接続先種別。
-- 本番・CGI・Warp ではエンコーディング安全な 'OsPath' でファイルパスを保持し、
-- 単体テスト用途に限りプロセス内限定のインメモリ DB を選択できるようにする。
data StorageTarget
    = StorageFile !OsPath
      -- ^ ファイルベース SQLite データベース
    | StorageMemory
      -- ^ インメモリ SQLite データベース (@:memory:@、接続単位で揮発)
    deriving (Eq, Show)

-- | SQLite ファイル DB のジャーナルモード。
-- 通常運用では高い読み取り並行性を持つ 'JournalWal' を既定とし、
-- WAL 共有メモリ (-shm) が使えない NFS 等の共有レンタルサーバ向けに 'JournalDelete' を選択できる。
data JournalMode
    = JournalWal
      -- ^ Write-Ahead Logging モード (既定値)
    | JournalDelete
      -- ^ 従来型ロールバックジャーナルモード (NFS 互換)
    deriving (Eq, Show)

-- | 既定の SQLite ジャーナルモード ('JournalWal')。
defaultJournalMode :: JournalMode
defaultJournalMode = JournalWal

-- | 'JournalMode' を SQLite PRAGMA 用の小文字トークンへ変換する。
journalModeToSql :: JournalMode -> Text
journalModeToSql JournalWal    = "wal"
journalModeToSql JournalDelete = "delete"

-- | 環境変数文字列から 'JournalMode' を解釈する (大文字小文字不問)。
parseJournalMode :: Text -> Either Text JournalMode
parseJournalMode raw = case Txt.toLower (Txt.strip raw) of
    "wal"    -> Right JournalWal
    "delete" -> Right JournalDelete
    other    -> Left ("Invalid SQLite journal mode (expected 'wal' or 'delete'): " <> other)

-- | SQLite の @PRAGMA busy_timeout@ に設定するロック待機時間 (ミリ秒、0〜'maxBusyTimeoutMs')。
-- 負数や極端に長い待機時間による CGI プロセス滞留を防ぐためコンストラクタを非公開とする。
newtype BusyTimeoutMs = BusyTimeoutMs
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText BusyTimeoutMs where
    toText timeout = Txt.pack (show timeout.unWrap) <> "ms"

instance Show BusyTimeoutMs where
    show = Txt.unpack . toText

-- | @busy_timeout@ の許容上限 (5 分 = 300,000 ms)。
maxBusyTimeoutMs :: Int
maxBusyTimeoutMs = 300000

-- | 0〜'maxBusyTimeoutMs' の範囲を検証して 'BusyTimeoutMs' を構築する。
-- @0@ はロック待機を行わず即座にエラーとする設定として許可する。
mkBusyTimeoutMs :: Int -> Either Text BusyTimeoutMs
mkBusyTimeoutMs ms
    | ms < 0 || ms > maxBusyTimeoutMs =
        Left
            ( "Busy timeout must be between 0 and "
                <> Txt.pack (show maxBusyTimeoutMs)
                <> " ms, got "
                <> Txt.pack (show ms)
            )
    | otherwise = Right (BusyTimeoutMs ms)

-- | CGI 並行アクセス時のロック競合を吸収するための既定待機時間 (5,000 ms)。
defaultBusyTimeoutMs :: BusyTimeoutMs
defaultBusyTimeoutMs = BusyTimeoutMs 5000

-- | 検証済み 'BusyTimeoutMs' から生のミリ秒値を取り出す。
busyTimeoutMsValue :: BusyTimeoutMs -> Int
busyTimeoutMsValue timeout = timeout.unWrap

-- | 1 ユーザーあたりのストレージ・文書数・リビジョン数クォータ設定。
-- 悪意ある反復保存によるディスク枯渇 (@SQLITE_FULL@) および巨大履歴蓄積を防止する。
data UserStorageQuotas = UserStorageQuotas
    { maxDocumentsPerUser         :: !Int
      -- ^ 1 ユーザーあたりの最大文書数 (稼働中＋ゴミ箱の合計、既定 5,000)
    , maxRevisionsPerDocument     :: !Int
      -- ^ 1 文書あたりの最大リビジョン数 (既定 5,000)
    , maxTotalStorageBytesPerUser :: !Int64
      -- ^ 1 ユーザーあたりの合計保存バイト数上限 (文書＋リビジョン履歴＋ユーザー設定合計、既定 256 MiB)
    } deriving (Eq, Show)

-- | ユーザーあたり最大文書数の下限 (1 件)。
minDocumentsPerUser :: Int
minDocumentsPerUser = 1

-- | ユーザーあたり最大文書数の上限 (1,000,000 件)。
maxDocumentsPerUserLimit :: Int
maxDocumentsPerUserLimit = 1000000

-- | 文書あたり最大リビジョン数の下限 (1 件)。
minRevisionsPerDocument :: Int
minRevisionsPerDocument = 1

-- | 文書あたり最大リビジョン数の上限 (1,000,000 件)。
maxRevisionsPerDocumentLimit :: Int
maxRevisionsPerDocumentLimit = 1000000

-- | ユーザーあたり最大総容量の下限 (1 KiB)。
minUserStorageBytes :: Int64
minUserStorageBytes = 1024

-- | ユーザーあたり最大総容量の上限 (100 GiB)。
maxUserStorageBytesLimit :: Int64
maxUserStorageBytesLimit = 100 * 1024 * 1024 * 1024

-- | 日常執筆を妨げずディスク枯渇を防ぐ既定クォータ (5,000 文書 / 5,000 リビジョン / 256 MiB)。
defaultUserStorageQuotas :: UserStorageQuotas
defaultUserStorageQuotas = UserStorageQuotas
    { maxDocumentsPerUser         = 5000
    , maxRevisionsPerDocument     = 5000
    , maxTotalStorageBytesPerUser = 256 * 1024 * 1024
    }

-- | 範囲を検証して 'UserStorageQuotas' を構築する。
mkUserStorageQuotas :: Int -> Int -> Int64 -> Either Text UserStorageQuotas
mkUserStorageQuotas maxDocs maxRevs maxBytes
    | maxDocs < minDocumentsPerUser || maxDocs > maxDocumentsPerUserLimit =
        Left ("Max documents per user must be between " <> Txt.pack (show minDocumentsPerUser) <> " and " <> Txt.pack (show maxDocumentsPerUserLimit))
    | maxRevs < minRevisionsPerDocument || maxRevs > maxRevisionsPerDocumentLimit =
        Left ("Max revisions per document must be between " <> Txt.pack (show minRevisionsPerDocument) <> " and " <> Txt.pack (show maxRevisionsPerDocumentLimit))
    | maxBytes < minUserStorageBytes || maxBytes > maxUserStorageBytesLimit =
        Left ("Max user storage bytes must be between " <> Txt.pack (show minUserStorageBytes) <> " and " <> Txt.pack (show maxUserStorageBytesLimit))
    | otherwise =
        Right UserStorageQuotas
            { maxDocumentsPerUser         = maxDocs
            , maxRevisionsPerDocument     = maxRevs
            , maxTotalStorageBytesPerUser = maxBytes
            }

-- | SQLite 永続化層の接続設定。
data StorageConfig = StorageConfig
    { target        :: !StorageTarget
      -- ^ SQLite データベースの接続先 (ファイルまたはインメモリ)
    , busyTimeoutMs :: !BusyTimeoutMs
      -- ^ ロック競合時の最大待機時間 (ミリ秒)
    , journalMode   :: !JournalMode
      -- ^ ファイル DB 適用時の @PRAGMA journal_mode@ (既定: 'JournalWal')
    , quotas        :: !UserStorageQuotas
      -- ^ ユーザー別の文書数・リビジョン数・総容量クォータ設定
    } deriving (Eq, Show)

-- | 指定した 'OsPath' を対象とし、既定の 'defaultBusyTimeoutMs' と 'defaultJournalMode' を用いるストレージ設定を生成する。
defaultStorageConfig :: OsPath -> StorageConfig
defaultStorageConfig path = StorageConfig
    { target        = StorageFile path
    , busyTimeoutMs = defaultBusyTimeoutMs
    , journalMode   = defaultJournalMode
    , quotas        = defaultUserStorageQuotas
    }

-- | テスト用のインメモリ SQLite ストレージ設定を生成する。
inMemoryStorageConfig :: StorageConfig
inMemoryStorageConfig = StorageConfig
    { target        = StorageMemory
    , busyTimeoutMs = defaultBusyTimeoutMs
    , journalMode   = defaultJournalMode
    , quotas        = defaultUserStorageQuotas
    }

-- | ユーザーごとの O(1) ストレージ使用量内訳 (UTF-8 バイト単位)。
-- 稼働中文書 (リビジョン履歴含む)・ゴミ箱文書 (リビジョン履歴含む)・ユーザー同期設定を分離保持し、
-- クォータ判定および将来の使用量可視化 UI (M71) で全 BLOB スキャンを不要とする。
data UserStorageUsage = UserStorageUsage
    { activeBytes      :: !Int64
      -- ^ 稼働中文書およびそのリビジョン履歴の合計 UTF-8 バイト数
    , trashedBytes     :: !Int64
      -- ^ ゴミ箱内文書およびそのリビジョン履歴の合計 UTF-8 バイト数
    , preferencesBytes :: !Int64
      -- ^ ユーザー同期設定 JSON (@user_preferences.preferences_json@) の UTF-8 バイト数
    } deriving (Eq, Show)

-- | 'UserStorageUsage' の総使用バイト数 (稼働中＋ゴミ箱＋ユーザー同期設定) を返す。
totalStorageBytes :: UserStorageUsage -> Int64
totalStorageBytes usage = usage.activeBytes + usage.trashedBytes + usage.preferencesBytes

-- | ストレージ使用量カウンタ整合性再計算 (@recalculate-storage@) の実行結果レポート。
data StorageRecalculateReport = StorageRecalculateReport
    { userCount            :: !Int
      -- ^ 再計算対象の総ユーザー数
    , documentCount        :: !Int
      -- ^ 再計算対象の総文書数
    , driftedUserCount     :: !Int
      -- ^ 再計算前にカウンタ不一致または欠損があったユーザー数
    , driftedDocumentCount :: !Int
      -- ^ 再計算前に @documents.storage_bytes@ 不一致があった文書数
    } deriving (Eq, Show)

-- | 接続中の SQLite に対して適用されている主要 PRAGMA 設定のスナップショット。
-- 運用診断および WAL / @busy_timeout@ / 外部キー / スキーマバージョンの自動テスト検証に用いる。
data SqlitePragmas = SqlitePragmas
    { journalMode   :: !Text
      -- ^ 現在の @PRAGMA journal_mode@ 値 (ファイル DB では @"wal"@)
    , busyTimeoutMs :: !Int
      -- ^ 現在の @PRAGMA busy_timeout@ 値 (ミリ秒)
    , foreignKeys   :: !Bool
      -- ^ 現在の @PRAGMA foreign_keys@ 有効状態
    , userVersion   :: !Int
      -- ^ 現在の @PRAGMA user_version@ (スキーマバージョン)
    } deriving (Eq, Show)

-- | @PRAGMA wal_checkpoint(...)@ のチェックポイント実行モード。
data WalCheckpointMode
    = WalCheckpointPassive
      -- ^ 他接続をブロックせず可能なフレームのみ書き戻す (既定・安全)
    | WalCheckpointFull
      -- ^ 実行中の読み取り・書き込みを待機し全フレームを書き戻す
    | WalCheckpointRestart
      -- ^ FULL に加え WAL の先頭から再利用できるよう待機する
    | WalCheckpointTruncate
      -- ^ RESTART に加え WAL ファイルを 0 バイトへ切り詰める (定期保守向け)
    deriving (Eq, Show)

-- | 既定の WAL チェックポイントモード ('WalCheckpointPassive')。
defaultWalCheckpointMode :: WalCheckpointMode
defaultWalCheckpointMode = WalCheckpointPassive

-- | 'WalCheckpointMode' を SQLite PRAGMA 用の大文字トークンへ変換する。
walCheckpointModeToSql :: WalCheckpointMode -> Text
walCheckpointModeToSql WalCheckpointPassive  = "PASSIVE"
walCheckpointModeToSql WalCheckpointFull     = "FULL"
walCheckpointModeToSql WalCheckpointRestart  = "RESTART"
walCheckpointModeToSql WalCheckpointTruncate = "TRUNCATE"

-- | CLI / 設定文字列から 'WalCheckpointMode' を解釈する (大文字小文字不問)。
parseWalCheckpointMode :: Text -> Either Text WalCheckpointMode
parseWalCheckpointMode raw = case Txt.toLower (Txt.strip raw) of
    "passive"  -> Right WalCheckpointPassive
    "full"     -> Right WalCheckpointFull
    "restart"  -> Right WalCheckpointRestart
    "truncate" -> Right WalCheckpointTruncate
    other      -> Left ("Invalid WAL checkpoint mode (expected passive, full, restart, or truncate): " <> other)

-- | @PRAGMA wal_checkpoint(...)@ の実行結果レポート。
data WalCheckpointReport = WalCheckpointReport
    { mode               :: !WalCheckpointMode
      -- ^ 実行したチェックポイントモード
    , busy               :: !Int
      -- ^ @0@: 完了、@1@: 他接続のロックにより中断または制限された
    , logFrames          :: !Int
      -- ^ WAL ファイル内の総フレーム数 (WAL 非使用時は @-1@)
    , checkpointedFrames :: !Int
      -- ^ 本体 DB へ書き戻されたフレーム数 (WAL 非使用時は @-1@)
    } deriving (Eq, Show)

-- | @PRAGMA integrity_check@ の検査結果レポート。
data DatabaseIntegrityReport = DatabaseIntegrityReport
    { isOk     :: !Bool
      -- ^ 返却行が @"ok"@ のみ 1 件であれば 'True'
    , messages :: ![Text]
      -- ^ @PRAGMA integrity_check@ が返した生メッセージ一覧
    } deriving (Eq, Show)

-- | @db-info@ サブコマンド向けのユーザー別使用量・文書件数行。
data UserDbInfoRow = UserDbInfoRow
    { username         :: !Text
      -- ^ ユーザー名
    , activeDocuments  :: !Int
      -- ^ 稼働中文書数
    , trashedDocuments :: !Int
      -- ^ ゴミ箱内文書数
    , usage            :: !UserStorageUsage
      -- ^ ユーザー別ストレージ使用量内訳 (UTF-8 バイト)
    } deriving (Eq, Show)

-- | @db-info@ サブコマンド向けのデータベース運用状態サマリレポート。
data DatabaseInfoReport = DatabaseInfoReport
    { pragmas              :: !SqlitePragmas
      -- ^ 主要 PRAGMA 値スナップショット
    , dbFileBytes          :: !(Maybe Int64)
      -- ^ 本体 SQLite ファイルサイズ (バイト、インメモリ DB または未存在時は 'Nothing')
    , walFileBytes         :: !(Maybe Int64)
      -- ^ @-wal@ サイドカーファイルサイズ (バイト、未存在時は 'Nothing')
    , shmFileBytes         :: !(Maybe Int64)
      -- ^ @-shm@ サイドカーファイルサイズ (バイト、未存在時は 'Nothing')
    , pageCount            :: !Int64
      -- ^ @PRAGMA page_count@
    , pageSize             :: !Int64
      -- ^ @PRAGMA page_size@ (バイト)
    , freelistCount        :: !Int64
      -- ^ @PRAGMA freelist_count@ (再利用待ち空きページ数)
    , userCount            :: !Int
      -- ^ 登録ユーザー数
    , documentCount        :: !Int
      -- ^ 総文書数 (稼働中＋ゴミ箱)
    , trashedDocumentCount :: !Int
      -- ^ ゴミ箱内文書数
    , activeSessionCount   :: !Int
      -- ^ 有効なアクティブセッション数
    , expiredSessionCount  :: !Int
      -- ^ 期限切れ未掃除セッション数
    , activeShareCount     :: !Int
      -- ^ 有効な公開共有リンク数
    , users                :: ![UserDbInfoRow]
      -- ^ ユーザー名昇順のユーザー別使用量一覧
    } deriving (Eq, Show)

-- | SQLite 永続化層で発生しうる失敗理由。
-- 例外を無秩序に送出せず、呼び出し側 (HTTP API 層など) が状態遷移・エラーコードへ
-- 機械的にマッピングできるよう ADT として表現する。
data StorageError
    = DocumentNotFound !DocumentId
      -- ^ 指定された文書が存在しない (HTTP 404 相当)
    | DocumentInTrash !DocumentId
      -- ^ ゴミ箱内の文書に対して編集などの稼働中限定操作を試みた (HTTP 409 相当)
    | DocumentNotTrashed !DocumentId
      -- ^ 稼働中の文書に対して完全削除を試みた (HTTP 409 相当)
    | DocumentIdAlreadyExists !DocumentId
      -- ^ 既に存在する文書 ID での新規作成を試みた (HTTP 409 相当)
    | TemplateNotFound !TemplateId
      -- ^ 指定された文書テンプレートが存在しない、または他ユーザー所有である (HTTP 404 相当)
    | TemplateQuotaExceeded !Int
      -- ^ ユーザーあたりのテンプレート登録数上限を超過した (上限件数、HTTP 413 相当)
    | RevisionNotFound !DocumentId !RevisionNumber
      -- ^ 指定された文書のリビジョン番号が存在しない (HTTP 404 相当)
    | RevisionConflict !DocumentId !RevisionNumber !RevisionNumber
      -- ^ 楽観的排他制御の @base_revision@ が現在の最新リビジョンと一致しない (文書 ID, 期待リビジョン, 現在リビジョン、HTTP 409 相当)
    | UpdatedAtConflict !DocumentId !UTCTime !UTCTime
      -- ^ 楽観的排他制御の @base_updated_at@ が現在の最新更新日時と一致しない (文書 ID, 期待日時, 現在日時、HTTP 409 相当)
    | PreferencesVersionConflict !Int !Int
      -- ^ ユーザー設定同期の楽観ロック @base_version@ が現在バージョンと一致しない (期待バージョン, 現在バージョン、HTTP 409 相当)
    | UsernameAlreadyExists !Username
      -- ^ 既に登録済みのユーザー名で新規登録を試みた (HTTP 409 相当)
    | UserIdAlreadyExists !UserId
      -- ^ 既に存在するユーザー ID での新規作成を試みた (HTTP 409 相当)
    | UserNotFound !UserId
      -- ^ 指定されたユーザーが存在しない (HTTP 404 相当)
    | SessionNotFound
      -- ^ 指定されたセッションが存在しない、または期限切れである (HTTP 401 相当)
    | ActiveSessionNotFound !SessionId
      -- ^ 個別失効対象のアクティブセッションが存在しない、または他ユーザー所有である (HTTP 404 相当)
    | CannotRevokeCurrentSession !SessionId
      -- ^ 現在ログイン中のセッション自身を個別失効しようとした (HTTP 409 相当、ログアウトを利用する)
    | SharedDocumentNotFound
      -- ^ 指定された公開共有トークンが存在しない、期限切れ、または対象文書がゴミ箱内である (HTTP 404 相当)
    | StorageValidationError !ValidationError
      -- ^ 永続化境界で検出したドメイン制約違反 (本文サイズ上限超過など)
    | UserQuotaExceeded !Text
      -- ^ ユーザー別の文書数・リビジョン数・総容量クォータを超過した (HTTP 413 相当)
    | RewindMemoryLimitExceeded !DocumentId !Int64
      -- ^ リビジョン巻き戻し時の累積差分読み込み量が安全上限を超過した (HTTP 413 相当)
    | UnsupportedSchemaVersion !Int !Int
      -- ^ 本バイナリが対応していないスキーマバージョンを検出した (検出値, 対応バージョン)
    | CorruptedData !Text
      -- ^ 永続化データがドメイン不変条件または期待形式を満たしていない
    | SqliteOperationError !Text
      -- ^ SQLite 接続・ロックタイムアウト・I/O 等のインフラ層エラー
    | StoragePoolTimeout !Int
      -- ^ 接続プールの接続取得タイムアウト超過 (待機時間ミリ秒、HTTP 503 相当)
    deriving (Eq)

instance ToText StorageError where
    toText (DocumentNotFound docId) =
        "Document not found: " <> toText docId
    toText (DocumentInTrash docId) =
        "Document is in trash and must be restored before editing: " <> toText docId
    toText (DocumentNotTrashed docId) =
        "Document must be moved to trash before permanent deletion: " <> toText docId
    toText (DocumentIdAlreadyExists docId) =
        "Document ID already exists: " <> toText docId
    toText (TemplateNotFound tplId) =
        "Template not found: " <> toText tplId
    toText (TemplateQuotaExceeded limit) =
        "Maximum template count reached (" <> Txt.pack (show limit) <> ")"
    toText (RevisionNotFound docId rev) =
        "Revision " <> toText rev <> " not found for document: " <> toText docId
    toText (RevisionConflict docId expectedRev actualRev) =
        "Revision conflict for document "
            <> toText docId
            <> ": expected base_revision "
            <> toText expectedRev
            <> ", current revision is "
            <> toText actualRev
    toText (UpdatedAtConflict docId expectedAt actualAt) =
        "Update timestamp conflict for document "
            <> toText docId
            <> ": expected base_updated_at "
            <> Txt.pack (show expectedAt)
            <> ", current updated_at is "
            <> Txt.pack (show actualAt)
    toText (PreferencesVersionConflict expectedVer actualVer) =
        "Preferences version conflict: expected base_version "
            <> Txt.pack (show expectedVer)
            <> ", current version is "
            <> Txt.pack (show actualVer)
    toText (UsernameAlreadyExists uname) =
        "Username is already registered: " <> toText uname
    toText (UserIdAlreadyExists uid) =
        "User ID already exists: " <> toText uid
    toText (UserNotFound uid) =
        "User not found: " <> toText uid
    toText SessionNotFound =
        "Session not found or expired"
    toText (ActiveSessionNotFound sid) =
        "Session not found: " <> toText sid
    toText (CannotRevokeCurrentSession _) =
        "Cannot revoke the current session; use logout instead"
    toText SharedDocumentNotFound =
        "Shared document not found or expired"
    toText (StorageValidationError err) =
        toText err
    toText (UserQuotaExceeded detail) =
        "Storage quota exceeded: " <> detail
    toText (RewindMemoryLimitExceeded docId maxBytes) =
        "Revision rewind memory limit exceeded for document "
            <> toText docId
            <> " (limit: "
            <> Txt.pack (show maxBytes)
            <> " bytes)"
    toText (UnsupportedSchemaVersion actual supported) =
        "Unsupported database schema version: "
            <> Txt.pack (show actual)
            <> " (supported version: "
            <> Txt.pack (show supported)
            <> ")"
    toText (CorruptedData detail) =
        "Corrupted storage data: " <> detail
    toText (SqliteOperationError detail) =
        "SQLite operation failed: " <> detail
    toText (StoragePoolTimeout timeoutMs) =
        "Timed out waiting for a database connection from the pool ("
            <> Txt.pack (show timeoutMs)
            <> "ms)"

instance Show StorageError where
    show = Txt.unpack . toText

instance Exception StorageError

-- | 'StorageError' をクライアント返却用の 'ApiError' へ変換する。
-- インフラ詳細 ('SqliteOperationError' / 'CorruptedData' / 'UnsupportedSchemaVersion') は
-- クライアントへ内部情報を漏洩させないよう汎用メッセージにマスクする。
storageErrorToApiError :: StorageError -> ApiError
storageErrorToApiError err@DocumentNotFound{}           = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@DocumentInTrash{}            = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "deleted_at"
    }
storageErrorToApiError err@DocumentNotTrashed{}         = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@DocumentIdAlreadyExists{}    = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@TemplateNotFound{}           = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@TemplateQuotaExceeded{}      = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RevisionNotFound{}           = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RevisionConflict{}           = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "base_revision"
    }
storageErrorToApiError err@UpdatedAtConflict{}          = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "base_updated_at"
    }
storageErrorToApiError err@PreferencesVersionConflict{} = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "base_version"
    }
storageErrorToApiError err@UsernameAlreadyExists{}      = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "username"
    }
storageErrorToApiError err@UserIdAlreadyExists{}        = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@UserNotFound{}               = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@SessionNotFound              = ApiError
    { code    = ErrUnauthorized
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@ActiveSessionNotFound{}      = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@CannotRevokeCurrentSession{} = ApiError
    { code    = ErrConflict
    , message = toText err
    , field   = Just "session_id"
    }
storageErrorToApiError err@SharedDocumentNotFound       = ApiError
    { code    = ErrNotFound
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError (StorageValidationError err)     =
    validationErrorToApiError err
storageErrorToApiError err@UserQuotaExceeded{}          = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RewindMemoryLimitExceeded{}  = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError UnsupportedSchemaVersion{}       = ApiError
    { code    = ErrInternalServer
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError CorruptedData{}                  = ApiError
    { code    = ErrInternalServer
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError SqliteOperationError{}           = ApiError
    { code    = ErrInternalServer
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError StoragePoolTimeout{}             = ApiError
    { code    = ErrServiceUnavailable
    , message = "Service temporarily unavailable"
    , field   = Nothing
    }
