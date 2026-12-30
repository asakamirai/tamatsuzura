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
    , AdminDocumentStorageRow(..)
    , AdminDocumentStorageReport(..)
    , AdminPruneRevisionsPolicy(..)
    , AdminPruneRevisionsReport(..)
      -- re-export
    , QuotaKind(..)
    , StorageError(..)
    , isInternalStorageError
    , mapValidationToCorrupted
    , storageErrorToApiError
    ) where

import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           System.OsPath                    (OsPath)
import           TamaTsuzura.Common.Quantity      (PositiveInt)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error
    ( QuotaKind(..)
    , StorageError(..)
    , isInternalStorageError
    , mapValidationToCorrupted
    , storageErrorToApiError
    )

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
-- 稼働中文書 (リビジョン履歴・メモ・ラベル・リンク含む)・ゴミ箱文書・ユーザー同期設定・
-- 文書テンプレートを分離保持し、クォータ判定および使用量可視化 UI で全 BLOB スキャンを不要とする。
data UserStorageUsage = UserStorageUsage
    { activeBytes      :: !Int64
      -- ^ 稼働中文書およびそのリビジョン履歴・リンクの合計 UTF-8 バイト数
    , trashedBytes     :: !Int64
      -- ^ ゴミ箱内文書およびそのリビジョン履歴・リンクの合計 UTF-8 バイト数
    , preferencesBytes :: !Int64
      -- ^ ユーザー同期設定 JSON (@user_preferences.preferences_json@) の UTF-8 バイト数
    , templatesBytes   :: !Int64
      -- ^ 文書テンプレート (@document_templates@) の合計 UTF-8 バイト数
    } deriving (Eq, Show)

-- | 'UserStorageUsage' の総使用バイト数 (稼働中＋ゴミ箱＋ユーザー同期設定＋テンプレート) を返す。
totalStorageBytes :: UserStorageUsage -> Int64
totalStorageBytes usage =
    usage.activeBytes + usage.trashedBytes + usage.preferencesBytes + usage.templatesBytes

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

-- | @storage-usage@ 管理 CLI 向けの文書別ストレージ使用量行。
data AdminDocumentStorageRow = AdminDocumentStorageRow
    { username     :: !Text
      -- ^ 所有ユーザー名
    , docId        :: !Text
      -- ^ 文書 ID
    , title        :: !Text
      -- ^ 文書タイトル
    , isTrashed    :: !Bool
      -- ^ ゴミ箱内文書かどうか
    , revision     :: !Int
      -- ^ 現在の最新リビジョン番号 (総リビジョン件数)
    , storageBytes :: !Int64
      -- ^ 過去リビジョン・リンク索引を含む文書総使用バイト数
    , currentBytes :: !Int64
      -- ^ 現在のタイトルおよび本文の UTF-8 バイト数
    , historyBytes :: !Int64
      -- ^ 過去リビジョンおよびリンク索引等の差分バイト数
    } deriving (Eq, Show)

-- | @storage-usage@ 管理 CLI 向けの文書別ストレージ使用量レポート。
data AdminDocumentStorageReport = AdminDocumentStorageReport
    { totalDocuments    :: !Int
      -- ^ 指定条件に一致する総文書数
    , totalStorageBytes :: !Int64
      -- ^ 指定条件に一致する全文書の @storage_bytes@ 合計
    , documents         :: ![AdminDocumentStorageRow]
      -- ^ @storage_bytes@ 降順の上位文書一覧
    } deriving (Eq, Show)

-- | @prune-revisions@ 管理 CLI の過去リビジョン削除基準。
-- いずれの基準でも各文書の最新リビジョン (@documents.revision@) は常に保護される。
data AdminPruneRevisionsPolicy
    = AdminPruneKeepLatest !PositiveInt
      -- ^ 各文書で直近 N 版を残してそれ以前を削除する
    | AdminPruneOlderThanDays !PositiveInt
      -- ^ 指定日数 (1..3650) より古い過去リビジョンを削除する (最新リビジョンは保護)
    deriving (Eq, Show)

-- | @prune-revisions@ 管理 CLI の実行結果レポート。
data AdminPruneRevisionsReport = AdminPruneRevisionsReport
    { scannedDocuments      :: !Int
      -- ^ 検査対象となった文書件数
    , affectedDocuments     :: !Int
      -- ^ 1 件以上の過去リビジョンが削除された (または @dry_run@ で削除予定の) 文書件数
    , deletedRevisions      :: !Int
      -- ^ 削除された (または削除予定の) 過去リビジョン総件数
    , deletedNamedSnapshots :: !Int
      -- ^ 削除対象に含まれる名前付きスナップショット総件数
    , freedBytes            :: !Int64
      -- ^ 削減された (または削減見込みの) 合計 UTF-8 バイト数
    , dryRun                :: !Bool
      -- ^ ドライラン実行であったかどうか
    } deriving (Eq, Show)
