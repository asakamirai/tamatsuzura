{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Schema
    ( -- * ストレージハンドル (内部共有)
      StorageHandle(..)
    , StorageRunner(..)
    , runStorageWith
      -- * スキーマバージョンと初期化
    , currentSchemaVersion
    , prepareTargetPath
    , configureConnection
    , synchronousPragmaForJournalMode
    , initializeSchema
    , checkStorageHealth
    , inspectPragmas
    , backupDatabase
    , walCheckpointDatabase
    , vacuumDatabase
    , checkDatabaseIntegrity
    , inspectDatabaseInfo
    , inspectDatabaseInfoAt
      -- * トランザクション・例外境界
    , withImmediateTransaction
    , withReadTransaction
    , runImmediateTx
    , runReadTx
    , catchSqliteErrors
      -- * SQLite 値変換ユーティリティ
    , truncateToMicros
    , formatSqliteUtcTime
    , parseSqliteUtcTime
    , asciiToLower
    , escapeLikePattern
    , mapValidationToCorrupted
      -- * O(1) ユーザー別ストレージ使用量カウンタ
    , userStorageBytesInTx
    , getUserStorageUsageInTx
    , computeExactUserStorageBytesInTx
    , initUserStorageUsageInTx
    , adjustUserStorageUsageInTx
    , adjustUserStorageUsageRawInTx
    , setUserPreferencesBytesInTx
    , recalculateStorageUsageInTx
      -- * ゴミ箱自動期限削除トランザクション補助 (M71 Phase 1)
    , trashRetentionCutoffSql
    , readUserTrashRetentionInTx
    , purgeExpiredTrashForRawOwnerWithDaysInTx
    , purgeExpiredTrashIfConfiguredInTx
      -- * FTS5 全文検索インデックス再構築
    , rebuildFtsIndexInTx
      -- * 文書間リンク索引同期・再構築 (M67 Phase 3)
    , syncDocumentLinksInTx
    , rebuildDocumentLinksIndexInTx
    ) where

import           Control.Exception                  (Handler(..), IOException, catches, finally, mask, onException, try)
import           Control.Monad                      (forM_, unless, void, when)
import           Data.Bifunctor                     (first)
import           Data.Either                        (fromRight)
import           Data.Int                           (Int64)
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           Data.Time.Clock
    ( UTCTime(..)
    , addUTCTime
    , diffTimeToPicoseconds
    , getCurrentTime
    , picosecondsToDiffTime
    )
import           Data.Time.Format                   (defaultTimeLocale, formatTime, parseTimeM)
import qualified Data.UUID                          as UUID
import qualified Data.UUID.V4                       as UUID4
import           Database.SQLite.Simple             (Only(..))
import qualified Database.SQLite.Simple             as SQLite
import qualified System.Directory.OsPath            as DirOS
import           System.OsPath                      (OsPath, (</>))
import qualified System.OsPath                      as OS
import           TamaTsuzura.Common.Auth            (UserId, validateTrashRetentionDays)
import           TamaTsuzura.Common.Diff
    ( UnifiedDiff(..)
    , countUnifiedDiffLines
    , splitTextLines
    )
import           TamaTsuzura.Common.DocLink
    ( ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Search          (normalizeSearchText)
import           TamaTsuzura.Common.Text            (ToText(..))
import           TamaTsuzura.Server.Storage.FileMode
    ( setOwnerOnlyDirMode
    , setOwnerOnlyFileMode
    )
import           TamaTsuzura.Common.Validation    (ValidationError)
import           TamaTsuzura.Server.Storage.Types
    ( DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , JournalMode(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , UserDbInfoRow(..)
    , UserStorageQuotas(..)
    , UserStorageUsage(..)
    , WalCheckpointMode(..)
    , WalCheckpointReport(..)
    , busyTimeoutMsValue
    , journalModeToSql
    , walCheckpointModeToSql
    )

-- | 初期化済み SQLite 接続を内包するストレージハンドル。
-- 公開モジュール ('TamaTsuzura.Server.Storage' 等) ではコンストラクタを隠蔽し、
-- PRAGMA 設定・スキーマ初期化済みの状態だけを型で保証する。
--
-- __スレッド安全性に関する前提__: 1 つの 'StorageHandle' は排他機構を持たない単一の SQLite 接続に対応する。
-- 複数スレッドから同一ハンドルを同時に操作するとトランザクションが交錯するため、
-- Warp 常駐サーバでもリクエスト単位で 'withStorage' を呼び出すか、外部で直列化して利用すること。
data StorageHandle = StorageHandle
    { connection :: !SQLite.Connection
      -- ^ 初期化済み SQLite 接続
    , quotas     :: !UserStorageQuotas
      -- ^ 当該ストレージ設定のユーザー別クォータ上限
    }

-- | 1 HTTP リクエスト内で単一の SQLite 接続 ('StorageHandle') を遅延初期化・再利用するためのランナー。
-- 初回 DB アクセス時のみ接続・PRAGMA 適用・スキーマ確認 (またはプールからの借用) を行い、
-- 同一リクエスト内の後続認証・ハンドラ・スライディングセッション延長で接続を共有する。
-- DB 非参照リクエストでは接続を開かず／借用しない。
newtype StorageRunner = StorageRunner
    { runWithStorage :: forall a. (StorageHandle -> IO (Either StorageError a)) -> IO (Either StorageError a)
      -- ^ 1 リクエスト内で共有される遅延取得済み 'StorageHandle' を用いて操作を実行する
    }

-- | 'StorageRunner' 経由で SQLite ストレージ操作を実行する。
-- 高ランクフィールドに対する 'OverloadedRecordDot' 制約を回避するためのヘルパ。
runStorageWith ::
       StorageRunner
    -> (StorageHandle -> IO (Either StorageError a))
    -> IO (Either StorageError a)
runStorageWith (StorageRunner fn) = fn

-- | 本バイナリが期待・サポートする SQLite スキーマバージョン (@PRAGMA user_version@)。
-- v4 で @documents.revision@ 列および追記型差分履歴テーブル @document_revisions@ を追加し、
-- v5 でリビジョンチェックポイント用の @document_revisions.snapshot_body@ 列および部分インデックスを追加し、
-- v6 で CGI 互換ブルートフォース防御テーブル @auth_rate_limits@ を追加し、
-- v7 でオフライン新規作成の冪等同期用 @documents.client_request_id@ 列および部分一意インデックスを追加し、
-- v8 で一覧ピン留め機能用の @documents.is_pinned@ 列およびピン優先ソート用インデックスを追加し、
-- v9 でユーザー別設定同期テーブル @user_preferences@ および文書別カーソル位置同期テーブル @user_cursor_positions@ を追加し、
-- v10 で O(1) ストレージ容量判定向けの @documents.storage_bytes@ 列およびユーザー別内訳カウンタテーブル @user_storage_usage@ を追加し、
-- v11 で FTS5 (@trigram case_sensitive 1@) 全文検索仮想テーブル @documents_fts@、@VACUUM@ 耐性用マッピング @document_fts_map@ および同期トリガを追加し、
-- v12 で文書テンプレート永続化テーブル @document_templates@ および更新日時順インデックスを追加し、
-- v13 で文書間リンク／バックリンク索引テーブル @document_links@ および各種検索インデックスを追加し、
-- v14 でリビジョンメモ (@note@)・名前付きスナップショットラベル (@snapshot_label@)・変更行数 (@added_lines@ / @removed_lines@) およびラベル部分インデックスを追加し、
-- v15 でユーザー別ゴミ箱自動期限削除保持日数 (@users.trash_retention_days@) を追加し、
-- v16 でアクティブセッション管理用の公開 @sessions.session_id@・@user_agent_summary@・@created_ip@・@last_seen_ip@ 列および一意インデックスを追加し、
-- v17 で読み取り専用公開共有リンクテーブル @document_shares@ およびトークン・所有者インデックスを追加した。
currentSchemaVersion :: Int
currentSchemaVersion = 17

-- | 実効 SQLite ジャーナルモードに応じた安全な @PRAGMA synchronous@ 文を選択する。
-- WAL 非対応環境 (一部 NFS 等) で @PRAGMA journal_mode = WAL@ が別モードへフォールバックした場合に
-- @synchronous = NORMAL@ が誤適用されてクラッシュ耐性が低下するのを防ぐため、
-- 実効値が @"wal"@ の場合のみ @NORMAL@ とし、それ以外は常に @FULL@ を返す。
synchronousPragmaForJournalMode :: Text -> SQLite.Query
synchronousPragmaForJournalMode effectiveMode
    | Txt.toLower effectiveMode == "wal" = "PRAGMA synchronous = NORMAL"
    | otherwise                          = "PRAGMA synchronous = FULL"

-- | @GET /api/health@ 向けの軽量 SQLite 疎通およびスキーマバージョン互換性検査を行う。
-- 書き込みロックを取得せず @SELECT 1@ と @PRAGMA user_version@ のみを確認する。
checkStorageHealth :: StorageHandle -> IO (Either StorageError ())
checkStorageHealth handle = catchSqliteErrors $ do
    rows <- SQLite.query_ handle.connection "SELECT 1" :: IO [Only Int]
    case rows of
        [Only 1] -> do
            eVer <- readSingleIntPragma handle.connection "PRAGMA user_version"
            case eVer of
                Left err -> pure (Left err)
                Right ver
                    | ver == currentSchemaVersion -> pure (Right ())
                    | otherwise ->
                        pure (Left (UnsupportedSchemaVersion ver currentSchemaVersion))
        _ ->
            pure (Left (SqliteOperationError "SQLite health probe query returned unexpected result"))

-- | 新規に開いた SQLite 接続へ CGI / Warp 運用で必須の PRAGMA 設定を適用する。
-- ロック競合時に後続 PRAGMA 自体が即座に @SQLITE_BUSY@ とならないよう、
-- 必ず @busy_timeout@ を最初に設定する。
-- また期待ジャーナルモードが既に有効なファイル DB に対して毎回 @PRAGMA journal_mode = ...@ を
-- 再発行して不要な書き込みロック競合を起こさないよう、現在値を確認してから切替え、
-- 切替後の実効ジャーナルモードを検証した上で @synchronous@ を適用する。
configureConnection :: StorageConfig -> SQLite.Connection -> IO (Either StorageError ())
configureConnection cfg conn = catchSqliteErrors $ do
    -- SQLite の PRAGMA 構文はバインドパラメータを受け付けないため、
    -- BusyTimeoutMs のスマートコンストラクタで範囲検証済みの整数値のみを埋め込む。
    let timeoutQuery :: SQLite.Query
        timeoutQuery = SQLite.Query ("PRAGMA busy_timeout = " <> Txt.pack (show (busyTimeoutMsValue cfg.busyTimeoutMs)))
    SQLite.execute_ conn timeoutQuery
    SQLite.execute_ conn "PRAGMA foreign_keys = ON"
    case cfg.target of
        StorageFile{} -> do
            eCurrentMode <- readSingleTextPragma conn "PRAGMA journal_mode"
            case eCurrentMode of
                Left err -> pure (Left err)
                Right currentMode -> do
                    let desiredMode :: Text
                        desiredMode = journalModeToSql cfg.journalMode

                        modePragma :: SQLite.Query
                        modePragma = case cfg.journalMode of
                            JournalWal    -> "PRAGMA journal_mode = WAL"
                            JournalDelete -> "PRAGMA journal_mode = DELETE"
                    eEffectiveMode <-
                        if Txt.toLower currentMode /= desiredMode
                            then readSingleTextPragma conn modePragma
                            else pure (Right currentMode)
                    case eEffectiveMode of
                        Left err -> pure (Left err)
                        Right effectiveMode -> do
                            SQLite.execute_ conn (synchronousPragmaForJournalMode effectiveMode)
                            pure (Right ())
        StorageMemory ->
            pure (Right ())

-- | データベーススキーマを冪等に初期化および段階マイグレーションする。
-- 読み取り専用リクエストが不要な書き込みロックを取らないよう、まずトランザクション外で
-- @PRAGMA user_version@ を確認する (ダブルチェックロッキング)。
-- 未初期化 (@0@) または移行対象バージョン (@4@〜@16@) の場合のみ @BEGIN IMMEDIATE@ トランザクションへ入り、
-- 再確認した上で初期スキーマ作成または段階マイグレーションを原子的に適用する。
initializeSchema :: SQLite.Connection -> IO (Either StorageError ())
initializeSchema conn = catchSqliteErrors $ do
    eVersion <- readSingleIntPragma conn "PRAGMA user_version"
    case eVersion of
        Left err -> pure (Left err)
        Right version
            | version == currentSchemaVersion ->
                pure (Right ())
            | version == 0 || (version >= 4 && version <= 16) ->
                withImmediateTransaction conn $ do
                    eRechecked <- readSingleIntPragma conn "PRAGMA user_version"
                    case eRechecked of
                        Left err -> pure (Left err)
                        Right rechecked
                            | rechecked == 0 -> do
                                applyInitialSchema conn
                                pure (Right ())
                            | rechecked == 4 -> do
                                migrateV4ToV5 conn
                                migrateV5ToV6 conn
                                migrateV6ToV7 conn
                                migrateV7ToV8 conn
                                migrateV8ToV9 conn
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 5 -> do
                                migrateV5ToV6 conn
                                migrateV6ToV7 conn
                                migrateV7ToV8 conn
                                migrateV8ToV9 conn
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 6 -> do
                                migrateV6ToV7 conn
                                migrateV7ToV8 conn
                                migrateV8ToV9 conn
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 7 -> do
                                migrateV7ToV8 conn
                                migrateV8ToV9 conn
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 8 -> do
                                migrateV8ToV9 conn
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 9 -> do
                                migrateV9ToV10 conn
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 10 -> do
                                migrateV10ToV11 conn
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 11 -> do
                                migrateV11ToV12 conn
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 12 -> do
                                migrateV12ToV13 conn
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 13 -> do
                                migrateV13ToV14 conn
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 14 -> do
                                migrateV14ToV15 conn
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 15 -> do
                                migrateV15ToV16 conn
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == 16 -> do
                                migrateV16ToV17 conn
                                pure (Right ())
                            | rechecked == currentSchemaVersion ->
                                pure (Right ())
                            | otherwise ->
                                pure (Left (UnsupportedSchemaVersion rechecked currentSchemaVersion))
            | otherwise ->
                pure (Left (UnsupportedSchemaVersion version currentSchemaVersion))

-- | SQLite の @VACUUM INTO ?@ を用いて、稼働中の WAL DB から一貫したスナップショットを
-- 指定先のファイルへ安全にオンラインバックアップする。既存パス (ファイル・ディレクトリ・シンボリックリンク) の上書きは行わない。
-- バックアップ作成中の露出を防ぐため、出力先と同一親ディレクトリに @0700@ の一時ディレクトリを作成し、
-- その内部へ @VACUUM INTO@ → @0600@ 権限設定 → 原子的リネームで配置する。
backupDatabase :: StorageHandle -> OsPath -> IO (Either StorageError ())
backupDatabase handle destPath = do
    exists <- DirOS.doesPathExist destPath
    if exists
        then pure (Left (SqliteOperationError "Backup destination path already exists"))
        else catchSqliteErrors $ do
            let parentDir :: OsPath
                parentDir = OS.takeDirectory destPath
            rawUuid <- UUID4.nextRandom
            stageDirName <- OS.encodeFS (".tamatsuzura-backup-" <> UUID.toString rawUuid)
            stageFileName <- OS.encodeFS "snapshot.sqlite3"
            let stageDir :: OsPath
                stageDir =
                    if parentDir == mempty
                        then stageDirName
                        else parentDir </> stageDirName

                stageFile :: OsPath
                stageFile = stageDir </> stageFileName
            stageDirStr <- OS.decodeFS stageDir
            stageFileStr <- OS.decodeFS stageFile
            DirOS.createDirectory stageDir
            setOwnerOnlyDirMode stageDirStr
            let cleanup :: IO ()
                cleanup = do
                    _ <- try (DirOS.removePathForcibly stageDir) :: IO (Either IOException ())
                    pure ()
            (`finally` cleanup) $ do
                SQLite.execute handle.connection "VACUUM INTO ?" (Only (Txt.pack stageFileStr))
                setOwnerOnlyFileMode stageFileStr
                existsNow <- DirOS.doesPathExist destPath
                if existsNow
                    then pure (Left (SqliteOperationError "Backup destination path already exists"))
                    else do
                        DirOS.renameFile stageFile destPath
                        pure (Right ())

-- | 'StorageTarget' に対応する SQLite 接続先文字列を準備し、
-- 新規作成する親ディレクトリへ @0700@ 権限を設定した上で既存の有無と併せて返す。
prepareTargetPath :: StorageTarget -> IO (String, Bool)
prepareTargetPath StorageMemory      = pure (":memory:", True)
prepareTargetPath (StorageFile path) = do
    let parentDir :: OsPath
        parentDir = OS.takeDirectory path
    unless (parentDir == mempty) $ do
        missingDirs <- collectMissingDirs parentDir
        DirOS.createDirectoryIfMissing True parentDir
        forM_ missingDirs $ \ createdDir -> do
            -- FileMode.setOwnerOnlyDirMode は POSIX/Windows ポータビリティのため FilePath を受け取る境界関数
            dirStr <- OS.decodeFS createdDir
            setOwnerOnlyDirMode dirStr
    existedBefore <- DirOS.doesFileExist path
    -- sqlite-simple の open には OsPath 版が存在しないため、境界でのみ String へ変換する
    decoded <- OS.decodeFS path
    pure (decoded, existedBefore)
  where
    -- 新規作成対象となる未存在親ディレクトリのみを列挙し、既存ディレクトリ (例: /tmp や group 権限の data/)
    -- のパーミッションを上書きせずに自動作成ディレクトリへ 0700 を適用する。
    collectMissingDirs :: OsPath -> IO [OsPath]
    collectMissingDirs dir
        | dir == mempty = pure []
        | otherwise = do
            exists <- DirOS.doesDirectoryExist dir
            if exists
                then pure []
                else do
                    let up :: OsPath
                        up = OS.takeDirectory dir
                    rest <-
                        if up == dir || up == mempty
                            then pure []
                            else collectMissingDirs up
                    pure (dir : rest)

-- | 接続中の SQLite における主要 PRAGMA 設定値を読み取る。
inspectPragmas :: SQLite.Connection -> IO (Either StorageError SqlitePragmas)
inspectPragmas conn = catchSqliteErrors $ do
    eJournal <- readSingleTextPragma conn "PRAGMA journal_mode"
    eTimeout <- readSingleIntPragma conn "PRAGMA busy_timeout"
    eForeign <- readSingleIntPragma conn "PRAGMA foreign_keys"
    eVersion <- readSingleIntPragma conn "PRAGMA user_version"
    pure $ do
        journal    <- eJournal
        timeout    <- eTimeout
        foreignVal <- eForeign
        version    <- eVersion
        Right SqlitePragmas
            { journalMode   = Txt.toLower journal
            , busyTimeoutMs = timeout
            , foreignKeys   = foreignVal /= 0
            , userVersion   = version
            }

-- | @PRAGMA wal_checkpoint(...)@ を実行して WAL フレームを本体データベースへ書き戻す (管理 CLI 向け)。
walCheckpointDatabase :: StorageHandle -> WalCheckpointMode -> IO (Either StorageError WalCheckpointReport)
walCheckpointDatabase handle cpMode = catchSqliteErrors $ do
    let pragmaSql :: SQLite.Query
        pragmaSql = SQLite.Query ("PRAGMA wal_checkpoint(" <> walCheckpointModeToSql cpMode <> ")")
    rows <- SQLite.query_ handle.connection pragmaSql :: IO [(Int, Int, Int)]
    pure $ case rows of
        [(busyVal, logVal, cpVal)] ->
            Right WalCheckpointReport
                { mode               = cpMode
                , busy               = busyVal
                , logFrames          = logVal
                , checkpointedFrames = cpVal
                }
        _ ->
            Left (SqliteOperationError "PRAGMA wal_checkpoint returned unexpected result")

-- | SQLite の @VACUUM@ を実行して削除済みページの領域回収および断片化解消を行う (管理 CLI 向け)。
-- @VACUUM@ はトランザクション外で実行する必要がある。
vacuumDatabase :: StorageHandle -> IO (Either StorageError ())
vacuumDatabase handle = catchSqliteErrors $ do
    SQLite.execute_ handle.connection "VACUUM"
    pure (Right ())

-- | SQLite の @PRAGMA integrity_check@ を実行し、データベースの物理・索引整合性を検証する (管理 CLI 向け)。
checkDatabaseIntegrity :: StorageHandle -> IO (Either StorageError DatabaseIntegrityReport)
checkDatabaseIntegrity handle = catchSqliteErrors $ do
    rows <- SQLite.query_ handle.connection "PRAGMA integrity_check" :: IO [Only Text]
    let msgs :: [Text]
        msgs = map (\ (Only m) -> m) rows

        ok :: Bool
        ok = case msgs of
            [single] -> Txt.toLower (Txt.strip single) == "ok"
            _        -> False
    pure $ Right DatabaseIntegrityReport
        { isOk     = ok
        , messages = msgs
        }

-- | 現在時刻基準で SQLite のファイルサイズ (本体 / @-wal@ / @-shm@)・PRAGMA・
-- ユーザー別ストレージ使用量・期限切れセッション数等の運用診断サマリを取得する (管理 CLI @db-info@ 向け)。
inspectDatabaseInfo :: StorageHandle -> StorageTarget -> IO (Either StorageError DatabaseInfoReport)
inspectDatabaseInfo handle target = do
    now <- getCurrentTime
    inspectDatabaseInfoAt handle target now

-- | 明示的な基準時刻で SQLite 運用診断サマリを取得する (決定論テスト向け)。
inspectDatabaseInfoAt ::
       StorageHandle
    -> StorageTarget
    -> UTCTime
    -> IO (Either StorageError DatabaseInfoReport)
inspectDatabaseInfoAt handle target now = do
    (mDbBytes, mWalBytes, mShmBytes) <- inspectTargetFileSizes target
    let nowSql :: Text
        nowSql = formatSqliteUtcTime (truncateToMicros now)
    runReadTx handle $ do
        ePragmas <- inspectPragmas handle.connection
        ePages <- readSingleInt64Pragma handle.connection "PRAGMA page_count"
        ePageSize <- readSingleInt64Pragma handle.connection "PRAGMA page_size"
        eFreelist <- readSingleInt64Pragma handle.connection "PRAGMA freelist_count"
        case (ePragmas, ePages, ePageSize, eFreelist) of
            (Right pragmasVal, Right pagesVal, Right pageSizeVal, Right freelistVal) -> do
                userCountRows <- SQLite.query_ handle.connection "SELECT COUNT(*) FROM users" :: IO [Only Int]
                docCountRows <- SQLite.query_
                    handle.connection
                    "SELECT COUNT(*), COALESCE(SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END), 0) FROM documents"
                    :: IO [(Int, Int)]
                sessCountRows <- SQLite.query
                    handle.connection
                    "SELECT COALESCE(SUM(CASE WHEN expires_at > ? THEN 1 ELSE 0 END), 0),\
                    \       COALESCE(SUM(CASE WHEN expires_at <= ? THEN 1 ELSE 0 END), 0)\
                    \ FROM sessions"
                    (nowSql, nowSql)
                    :: IO [(Int, Int)]
                shareCountRows <- SQLite.query
                    handle.connection
                    "SELECT COUNT(*)\
                    \ FROM document_shares s\
                    \ INNER JOIN documents d ON d.id = s.document_id\
                    \ WHERE d.deleted_at IS NULL\
                    \   AND (s.expires_at IS NULL OR s.expires_at > ?)"
                    (Only nowSql)
                    :: IO [Only Int]
                perUserRows <- SQLite.query_
                    handle.connection
                    "SELECT u.username,\
                    \       COALESCE((SELECT COUNT(*) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0),\
                    \       COALESCE((SELECT COUNT(*) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0),\
                    \       COALESCE(s.active_bytes, 0),\
                    \       COALESCE(s.trashed_bytes, 0),\
                    \       COALESCE(s.preferences_bytes, 0)\
                    \ FROM users u\
                    \ LEFT JOIN user_storage_usage s ON s.user_id = u.id\
                    \ ORDER BY u.username ASC"
                    :: IO [(Text, Int, Int, Int64, Int64, Int64)]
                let totalUsers :: Int
                    totalUsers = case userCountRows of
                        [Only n] -> n
                        _        -> 0

                    (totalDocs, trashedDocs) = case docCountRows of
                        [(d, t)] -> (d, t)
                        _        -> (0, 0)

                    (activeSessions, expiredSessions) = case sessCountRows of
                        [(a, e)] -> (a, e)
                        _        -> (0, 0)

                    activeShares :: Int
                    activeShares = case shareCountRows of
                        [Only n] -> n
                        _        -> 0

                    userInfoRows :: [UserDbInfoRow]
                    userInfoRows = map toUserRow perUserRows
                pure $ Right DatabaseInfoReport
                    { pragmas              = pragmasVal
                    , dbFileBytes          = mDbBytes
                    , walFileBytes         = mWalBytes
                    , shmFileBytes         = mShmBytes
                    , pageCount            = pagesVal
                    , pageSize             = pageSizeVal
                    , freelistCount        = freelistVal
                    , userCount            = totalUsers
                    , documentCount        = totalDocs
                    , trashedDocumentCount = trashedDocs
                    , activeSessionCount   = activeSessions
                    , expiredSessionCount  = expiredSessions
                    , activeShareCount     = activeShares
                    , users                = userInfoRows
                    }
            (Left err, _, _, _) -> pure (Left err)
            (_, Left err, _, _) -> pure (Left err)
            (_, _, Left err, _) -> pure (Left err)
            (_, _, _, Left err) -> pure (Left err)
  where
    inspectTargetFileSizes :: StorageTarget -> IO (Maybe Int64, Maybe Int64, Maybe Int64)
    inspectTargetFileSizes StorageMemory = pure (Nothing, Nothing, Nothing)
    inspectTargetFileSizes (StorageFile dbPath) = do
        eWalSuffix <- try (OS.encodeFS "-wal") :: IO (Either IOException OsPath)
        eShmSuffix <- try (OS.encodeFS "-shm") :: IO (Either IOException OsPath)
        mDb  <- readOptionalFileSize dbPath
        mWal <- either (const (pure Nothing)) (\ suf -> readOptionalFileSize (dbPath <> suf)) eWalSuffix
        mShm <- either (const (pure Nothing)) (\ suf -> readOptionalFileSize (dbPath <> suf)) eShmSuffix
        pure (mDb, mWal, mShm)

    readOptionalFileSize :: OsPath -> IO (Maybe Int64)
    readOptionalFileSize p = do
        eSize <- try $ do
            exists <- DirOS.doesFileExist p
            if exists
                then Just . fromIntegral <$> DirOS.getFileSize p
                else pure Nothing
            :: IO (Either IOException (Maybe Int64))
        pure (fromRight Nothing eSize)

    toUserRow :: (Text, Int, Int, Int64, Int64, Int64) -> UserDbInfoRow
    toUserRow (uname, activeDocs, trashedDocs, activeB, trashedB, prefsB) = UserDbInfoRow
        { username         = uname
        , activeDocuments  = activeDocs
        , trashedDocuments = trashedDocs
        , usage            = UserStorageUsage
            { activeBytes      = activeB
            , trashedBytes     = trashedB
            , preferencesBytes = prefsB
            }
        }

-- | 書き込みを伴う操作向けに @BEGIN IMMEDIATE@ トランザクションで実行する。
-- SQLite の @DEFERRED@ トランザクションでは読み取りから書き込みへの昇格時に
-- @busy_timeout@ を待たず即時 @SQLITE_BUSY@ となる場合があるため、CGI 並行書き込みでは
-- 常に @BEGIN IMMEDIATE@ を用いる。アクションが 'Left' または例外で終了した場合、
-- および @COMMIT@ 失敗時は確実にロールバックを試みる。
withImmediateTransaction ::
       SQLite.Connection
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
withImmediateTransaction = withTransactionSql "BEGIN IMMEDIATE"

-- | 複数クエリ間で一貫したスナップショットを得るための読み取り専用トランザクション。
-- 書き込みロックを取得せず読み取りスナップショットを固定し、終了時に必ずトランザクションを閉じる。
withReadTransaction ::
       SQLite.Connection
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
withReadTransaction = withTransactionSql "BEGIN"

-- | 'StorageHandle' に対して SQLite 例外捕捉付きの @BEGIN IMMEDIATE@ トランザクションを実行する。
runImmediateTx ::
       StorageHandle
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
runImmediateTx handle = catchSqliteErrors . withImmediateTransaction handle.connection

-- | 'StorageHandle' に対して SQLite 例外捕捉付きの読み取り専用トランザクションを実行する。
runReadTx ::
       StorageHandle
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
runReadTx handle = catchSqliteErrors . withReadTransaction handle.connection

withTransactionSql ::
       SQLite.Query
    -> SQLite.Connection
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
withTransactionSql beginSql conn action =
    mask $ \ restore -> do
        SQLite.execute_ conn beginSql
        eRes <- restore action `onException` rollbackQuietly conn
        case eRes of
            Right val -> do
                SQLite.execute_ conn "COMMIT" `onException` rollbackQuietly conn
                pure (Right val)
            Left err  -> do
                rollbackQuietly conn
                pure (Left err)

-- | SQLite ドライバおよびファイル I/O の同期例外を捕捉し、'SqliteOperationError' へ変換する。
-- 非同期例外は捕捉せずそのまま伝播させる。
catchSqliteErrors :: IO (Either StorageError a) -> IO (Either StorageError a)
catchSqliteErrors action =
    catches
        action
        [ Handler handleSqlError
        , Handler handleFormatError
        , Handler handleResultError
        , Handler handleIoException
        ]
  where
    handleSqlError :: SQLite.SQLError -> IO (Either StorageError a)
    handleSqlError err = pure (Left (SqliteOperationError (Txt.pack (show err))))

    handleFormatError :: SQLite.FormatError -> IO (Either StorageError a)
    handleFormatError err = pure (Left (SqliteOperationError (Txt.pack (show err))))

    handleResultError :: SQLite.ResultError -> IO (Either StorageError a)
    handleResultError err = pure (Left (SqliteOperationError (Txt.pack (show err))))

    handleIoException :: IOException -> IO (Either StorageError a)
    handleIoException err = pure (Left (SqliteOperationError (Txt.pack (show err))))

-- | 'UTCTime' をマイクロ秒精度へ切り捨てる。
-- SQLite 保存形式 (6 桁マイクロ秒固定) とメモリ上の戻り値精度を一致させ、
-- 保存直後のエンティティと再取得結果が厳密同値になる不変条件を保つ。
truncateToMicros :: UTCTime -> UTCTime
truncateToMicros utc =
    let micros :: Integer
        micros = diffTimeToPicoseconds utc.utctDayTime `div` 1000000
    in  UTCTime utc.utctDay (picosecondsToDiffTime (micros * 1000000))

-- | 'UTCTime' を SQLite の @TEXT@ 比較で時系列順と辞書順が完全に一致する
-- 固定長 ISO 8601 UTC 文字列 (@YYYY-MM-DDTHH:MM:SS.ffffffZ@) へ変換する。
formatSqliteUtcTime :: UTCTime -> Text
formatSqliteUtcTime utc =
    let truncated :: UTCTime
        truncated = truncateToMicros utc

        dateAndSec :: Text
        dateAndSec = Txt.pack (formatTime defaultTimeLocale "%04Y-%m-%dT%H:%M:%S." truncated)

        microsPart :: Text
        microsPart = Txt.take 6 (Txt.pack (formatTime defaultTimeLocale "%q" truncated))
    in  dateAndSec <> microsPart <> "Z"

-- | SQLite に保存された ISO 8601 UTC 文字列から 'UTCTime' を復元する。
parseSqliteUtcTime :: Text -> Either StorageError UTCTime
parseSqliteUtcTime raw =
    case parseTimeM False defaultTimeLocale "%Y-%m-%dT%H:%M:%S%QZ" (Txt.unpack raw) of
        Just utc -> Right utc
        Nothing  -> Left (CorruptedData ("Invalid UTC timestamp in database: " <> raw))

-- | ASCII 大文字 (@A@〜@Z@) のみを小文字へ変換する。
-- SQLite 標準の @lower()@ およびオンライン／オフライン共通の 'normalizeSearchText' へ委譲し、
-- 全角英大文字 (@Ａ@ 等) やアクセント付き大文字 (@É@ 等) での照合不一致を防ぐ。
asciiToLower :: Text -> Text
asciiToLower = normalizeSearchText

-- | 部分一致検索の入力テキストを SQLite の @LIKE ... ESCAPE '\'@ 用パターンへ安全に変換する。
-- 入力中の @%@・@_@・@\@ をすべてエスケープし、前後にワイルドカード @%@ を付与する。
escapeLikePattern :: Text -> Text
escapeLikePattern raw = "%" <> Txt.concatMap escapeChar raw <> "%"
  where
    escapeChar :: Char -> Text
    escapeChar '\\' = "\\\\"
    escapeChar '%'  = "\\%"
    escapeChar '_'  = "\\_"
    escapeChar ch   = Txt.singleton ch

-- | DB から読み出した値のドメイン検証エラーを 'CorruptedData' へ変換する。
mapValidationToCorrupted :: Text -> Either ValidationError a -> Either StorageError a
mapValidationToCorrupted columnName =
    first (\ err -> CorruptedData ("Invalid " <> columnName <> " in database: " <> toText err))

-- | 対象ユーザーの現在の総ストレージ使用量 (稼働中文書＋ゴミ箱文書＋ユーザー同期設定の UTF-8 バイト合計) を
-- @user_storage_usage@ の主キー参照により O(1) で取得する (@BEGIN IMMEDIATE@ 中の全 BLOB フルスキャンを廃止)。
userStorageBytesInTx :: SQLite.Connection -> UserId -> IO Int64
userStorageBytesInTx conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT active_bytes + trashed_bytes + preferences_bytes\
        \ FROM user_storage_usage\
        \ WHERE user_id = ?"
        (Only (toText ownerId))
        :: IO [Only Int64]
    pure $ case rows of
        [Only totalBytes] -> totalBytes
        _                 -> 0

-- | 対象ユーザーのストレージ使用量内訳 (稼働中・ゴミ箱・ユーザー同期設定) を O(1) で取得する。
getUserStorageUsageInTx :: SQLite.Connection -> UserId -> IO UserStorageUsage
getUserStorageUsageInTx conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT active_bytes, trashed_bytes, preferences_bytes\
        \ FROM user_storage_usage\
        \ WHERE user_id = ?"
        (Only (toText ownerId))
        :: IO [(Int64, Int64, Int64)]
    pure $ case rows of
        [(activeB, trashedB, prefsB)] -> UserStorageUsage
            { activeBytes      = activeB
            , trashedBytes     = trashedB
            , preferencesBytes = prefsB
            }
        _ -> UserStorageUsage
            { activeBytes      = 0
            , trashedBytes     = 0
            , preferencesBytes = 0
            }

-- | 対象ユーザーの正確なストレージ使用量を文書・リビジョン・設定の実データから直接集計する
-- (整合性検証・単体テスト用の参照計算)。通常の書き込みトランザクションでは O(1) の 'userStorageBytesInTx' を用いる。
computeExactUserStorageBytesInTx :: SQLite.Connection -> UserId -> IO Int64
computeExactUserStorageBytesInTx conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT COALESCE((SELECT SUM(LENGTH(CAST(title AS BLOB)) + LENGTH(CAST(body AS BLOB))) FROM documents WHERE owner_id = ?), 0)\
        \     + COALESCE((SELECT SUM(LENGTH(CAST(r.title AS BLOB)) + LENGTH(CAST(r.diff AS BLOB)) + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0))\
        \                 FROM document_revisions r\
        \                 INNER JOIN documents d ON d.id = r.document_id\
        \                 WHERE d.owner_id = ?), 0)\
        \     + COALESCE((SELECT LENGTH(CAST(preferences_json AS BLOB)) FROM user_preferences WHERE user_id = ?), 0)"
        (toText ownerId, toText ownerId, toText ownerId)
        :: IO [Only Int64]
    pure $ case rows of
        [Only totalBytes] -> totalBytes
        _                 -> 0

-- | 新規ユーザー作成時に @user_storage_usage@ の初期カウンタ行 (0, 0, 0) を冪等に用意する。
initUserStorageUsageInTx :: SQLite.Connection -> UserId -> IO ()
initUserStorageUsageInTx conn ownerId =
    SQLite.execute
        conn
        "INSERT OR IGNORE INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes)\
        \ VALUES (?, 0, 0, 0)"
        (Only (toText ownerId))

-- | 指定ユーザーの @active_bytes@・@trashed_bytes@・@preferences_bytes@ をトランザクション内で差分更新する。
-- 全差分が 0 の場合は不要な書き込みを行わない。
adjustUserStorageUsageInTx :: SQLite.Connection -> UserId -> Int64 -> Int64 -> Int64 -> IO ()
adjustUserStorageUsageInTx conn ownerId = adjustUserStorageUsageRawInTx conn (toText ownerId)

-- | 生の @user_id@ テキスト指定で @user_storage_usage@ を差分更新する (@purgeTrashedDocumentsAt@ 向け)。
adjustUserStorageUsageRawInTx :: SQLite.Connection -> Text -> Int64 -> Int64 -> Int64 -> IO ()
adjustUserStorageUsageRawInTx conn rawOwnerId activeDelta trashedDelta prefsDelta =
    when (activeDelta /= 0 || trashedDelta /= 0 || prefsDelta /= 0) $ do
        SQLite.execute
            conn
            "INSERT OR IGNORE INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes)\
            \ VALUES (?, 0, 0, 0)"
            (Only rawOwnerId)
        SQLite.execute
            conn
            "UPDATE user_storage_usage\
            \ SET active_bytes      = MAX(0, active_bytes + ?),\
            \     trashed_bytes     = MAX(0, trashed_bytes + ?),\
            \     preferences_bytes = MAX(0, preferences_bytes + ?)\
            \ WHERE user_id = ?"
            (activeDelta, trashedDelta, prefsDelta, rawOwnerId)

-- | 指定ユーザーの @preferences_bytes@ を最新の正確な UTF-8 バイト数で設定する。
setUserPreferencesBytesInTx :: SQLite.Connection -> UserId -> Int64 -> IO ()
setUserPreferencesBytesInTx conn ownerId newPrefsBytes = do
    let clampedBytes :: Int64
        clampedBytes = max 0 newPrefsBytes
    initUserStorageUsageInTx conn ownerId
    SQLite.execute
        conn
        "UPDATE user_storage_usage SET preferences_bytes = ? WHERE user_id = ?"
        (clampedBytes, toText ownerId)

-- | 全文書 (@documents.storage_bytes@) および全ユーザー (@user_storage_usage@) の使用バイトカウンタを
-- 実 BLOB データから再集計して修復し、修復件数を含むレポートを返す (v9→v10 移行および管理 CLI 用)。
recalculateStorageUsageInTx :: SQLite.Connection -> IO StorageRecalculateReport
recalculateStorageUsageInTx conn = do
    docDriftRows <- SQLite.query_
        conn
        "SELECT COUNT(*)\
        \ FROM documents d\
        \ WHERE d.storage_bytes <> (\
        \     LENGTH(CAST(d.title AS BLOB))\
        \   + LENGTH(CAST(d.body AS BLOB))\
        \   + COALESCE((SELECT SUM(LENGTH(CAST(r.title AS BLOB)) + LENGTH(CAST(r.diff AS BLOB)) + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0))\
        \               FROM document_revisions r\
        \               WHERE r.document_id = d.id), 0)\
        \ )"
        :: IO [Only Int]
    let driftedDocs :: Int
        driftedDocs = case docDriftRows of
            [Only n] -> n
            _        -> 0

    SQLite.execute_
        conn
        "UPDATE documents\
        \ SET storage_bytes =\
        \     LENGTH(CAST(title AS BLOB))\
        \   + LENGTH(CAST(body AS BLOB))\
        \   + COALESCE((SELECT SUM(LENGTH(CAST(r.title AS BLOB)) + LENGTH(CAST(r.diff AS BLOB)) + COALESCE(LENGTH(CAST(r.snapshot_body AS BLOB)), 0))\
        \               FROM document_revisions r\
        \               WHERE r.document_id = documents.id), 0)"

    SQLite.execute_
        conn
        "DELETE FROM user_storage_usage WHERE user_id NOT IN (SELECT id FROM users)"

    userDriftRows <- SQLite.query_
        conn
        "SELECT COUNT(*)\
        \ FROM users u\
        \ LEFT JOIN user_storage_usage s ON s.user_id = u.id\
        \ WHERE s.user_id IS NULL\
        \    OR s.active_bytes <> COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0)\
        \    OR s.trashed_bytes <> COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0)\
        \    OR s.preferences_bytes <> COALESCE((SELECT LENGTH(CAST(p.preferences_json AS BLOB)) FROM user_preferences p WHERE p.user_id = u.id), 0)"
        :: IO [Only Int]
    let driftedUsers :: Int
        driftedUsers = case userDriftRows of
            [Only n] -> n
            _        -> 0

    SQLite.execute_
        conn
        "INSERT INTO user_storage_usage (user_id, active_bytes, trashed_bytes, preferences_bytes)\
        \ SELECT u.id,\
        \        COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NULL), 0),\
        \        COALESCE((SELECT SUM(d.storage_bytes) FROM documents d WHERE d.owner_id = u.id AND d.deleted_at IS NOT NULL), 0),\
        \        COALESCE((SELECT LENGTH(CAST(p.preferences_json AS BLOB)) FROM user_preferences p WHERE p.user_id = u.id), 0)\
        \ FROM users u\
        \ WHERE 1 = 1\
        \ ON CONFLICT(user_id) DO UPDATE SET\
        \   active_bytes      = excluded.active_bytes,\
        \   trashed_bytes     = excluded.trashed_bytes,\
        \   preferences_bytes = excluded.preferences_bytes"

    userTotalRows <- SQLite.query_ conn "SELECT COUNT(*) FROM users" :: IO [Only Int]
    docTotalRows  <- SQLite.query_ conn "SELECT COUNT(*) FROM documents" :: IO [Only Int]
    let totalUsers :: Int
        totalUsers = case userTotalRows of
            [Only n] -> n
            _        -> 0

        totalDocs :: Int
        totalDocs = case docTotalRows of
            [Only n] -> n
            _        -> 0
    pure StorageRecalculateReport
        { userCount            = totalUsers
        , documentCount        = totalDocs
        , driftedUserCount     = driftedUsers
        , driftedDocumentCount = driftedDocs
        }

-- | ゴミ箱保持日数および基準 UTC 時刻から、削除対象となる @deleted_at <= cutoff@ の SQLite 文字列を算出する。
trashRetentionCutoffSql :: Int -> UTCTime -> Text
trashRetentionCutoffSql days now =
    formatSqliteUtcTime (truncateToMicros (addUTCTime (negate (fromIntegral days * 86400)) now))

-- | トランザクション内で指定ユーザーの @users.trash_retention_days@ を読み取り検証する。
readUserTrashRetentionInTx :: SQLite.Connection -> UserId -> IO (Either StorageError (Maybe Int))
readUserTrashRetentionInTx conn ownerId = do
    rows <- SQLite.query
        conn
        "SELECT trash_retention_days FROM users WHERE id = ? LIMIT 1"
        (Only (toText ownerId))
        :: IO [Only (Maybe Int)]
    pure $ case rows of
        [] -> Left (UserNotFound ownerId)
        (Only mDays : _) ->
            mapValidationToCorrupted "trash_retention_days" (validateTrashRetentionDays mDays)

-- | 生の @owner_id@ テキスト・検証済み保持日数・基準時刻で期限切れゴミ箱文書を完全削除し、
-- @user_storage_usage.trashed_bytes@ を差分減算したうえで削除件数を返す。
purgeExpiredTrashForRawOwnerWithDaysInTx :: SQLite.Connection -> Text -> Int -> UTCTime -> IO Int
purgeExpiredTrashForRawOwnerWithDaysInTx conn rawOwnerId days now = do
    let cutoffSql :: Text
        cutoffSql = trashRetentionCutoffSql days now
    freedRows <- SQLite.query
        conn
        "SELECT COALESCE(SUM(storage_bytes), 0)\
        \ FROM documents\
        \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ?"
        (rawOwnerId, cutoffSql)
        :: IO [Only Int64]
    let freedBytes :: Int64
        freedBytes = case freedRows of
            [Only b] -> b
            _        -> 0
    SQLite.execute
        conn
        "DELETE FROM documents\
        \ WHERE owner_id = ? AND deleted_at IS NOT NULL AND deleted_at <= ?"
        (rawOwnerId, cutoffSql)
    deletedCount <- SQLite.changes conn
    when (freedBytes > 0) $
        adjustUserStorageUsageRawInTx conn rawOwnerId 0 (negate freedBytes) 0
    pure deletedCount

-- | 対象ユーザーに @trash_retention_days@ が有効化されていれば期限切れゴミ箱を遅延パージし、削除件数を返す。
-- 書き込みトランザクション内で容量クォータ超過時の再試行パスとして共有する。
purgeExpiredTrashIfConfiguredInTx :: SQLite.Connection -> UserId -> UTCTime -> IO Int
purgeExpiredTrashIfConfiguredInTx conn ownerId now = do
    eRet <- readUserTrashRetentionInTx conn ownerId
    case eRet of
        Right (Just days) ->
            purgeExpiredTrashForRawOwnerWithDaysInTx conn (toText ownerId) days now
        _ ->
            pure 0

-- | 全文書の FTS5 検索インデックス (@document_fts_map@ および @documents_fts@) を
-- @documents@ テーブルから一貫した状態で再構築し、索引化した文書件数を返す。
rebuildFtsIndexInTx :: SQLite.Connection -> IO Int
rebuildFtsIndexInTx conn = do
    SQLite.execute_ conn "DELETE FROM documents_fts"
    SQLite.execute_ conn "DELETE FROM document_fts_map"
    SQLite.execute_
        conn
        "INSERT INTO document_fts_map (document_id)\
        \ SELECT id FROM documents ORDER BY id ASC"
    SQLite.execute_
        conn
        "INSERT INTO documents_fts (rowid, title, body, folder)\
        \ SELECT m.fts_rowid, lower(d.title), lower(d.body), lower(COALESCE(d.folder, ''))\
        \ FROM documents d\
        \ INNER JOIN document_fts_map m ON m.document_id = d.id"
    rows <- SQLite.query_ conn "SELECT COUNT(*) FROM document_fts_map" :: IO [Only Int]
    pure $ case rows of
        [Only n] -> n
        _        -> 0

-- | 単一文書の @document_links@ 索引行を現在の形式・本文から原子的に差し替える (M67 Phase 3)。
syncDocumentLinksInTx ::
       SQLite.Connection
    -> UserId
    -> DocumentId
    -> DocumentFormat
    -> DocumentBody
    -> IO ()
syncDocumentLinksInTx conn ownerId docId fmt body =
    syncDocumentLinksRawInTx conn (toText ownerId) (toText docId) fmt (toText body)

syncDocumentLinksRawInTx ::
       SQLite.Connection
    -> Text
    -> Text
    -> DocumentFormat
    -> Text
    -> IO ()
syncDocumentLinksRawInTx conn ownerTxt docTxt fmt bodyTxt = do
    SQLite.execute
        conn
        "DELETE FROM document_links WHERE source_doc_id = ?"
        (Only docTxt)
    let links :: [(ExtractedDocLink, Text)]
        links = extractDocumentLinksWithSnippets fmt bodyTxt
    forM_ links $ \ (linkTarget, snip) -> case linkTarget of
        LinkByDocId targetDocId ->
            SQLite.execute
                conn
                "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                \ VALUES (?, ?, ?, NULL, ?)"
                (docTxt, ownerTxt, toText targetDocId, snip)
        LinkByTitle targetTitle ->
            let normTitle :: Text
                normTitle = normalizeDocLinkTitle targetTitle
            in  unless (Txt.null normTitle) $
                    SQLite.execute
                        conn
                        "INSERT INTO document_links (source_doc_id, owner_id, target_doc_id, target_title_norm, snippet)\
                        \ VALUES (?, ?, NULL, ?, ?)"
                        (docTxt, ownerTxt, normTitle, snip)

-- | 全文書の @document_links@ 索引を @documents@ テーブルから無損失再構築する (M67 Phase 3)。
rebuildDocumentLinksIndexInTx :: SQLite.Connection -> IO Int
rebuildDocumentLinksIndexInTx conn = do
    SQLite.execute_ conn "DELETE FROM document_links"
    rows <- SQLite.query_
        conn
        "SELECT id, owner_id, format, body FROM documents ORDER BY id ASC"
        :: IO [(Text, Text, Text, Text)]
    forM_ rows $ \ (docTxt, ownerTxt, rawFmt, bodyTxt) ->
        case parseDocumentFormat rawFmt of
            Right fmt -> syncDocumentLinksRawInTx conn ownerTxt docTxt fmt bodyTxt
            Left _    -> pure ()
    pure (length rows)

applyInitialSchema :: SQLite.Connection -> IO ()
applyInitialSchema conn = do
    SQLite.execute_ conn createUsersTableSql
    SQLite.execute_ conn createSessionsTableSql
    SQLite.execute_ conn createDocumentsTableSql
    SQLite.execute_ conn createDocumentTagsTableSql
    SQLite.execute_ conn createDocumentRevisionsTableSql
    SQLite.execute_ conn createOwnerDeletedUpdatedIndexSql
    SQLite.execute_ conn createOwnerDeletedPinnedUpdatedIndexSql
    SQLite.execute_ conn createOwnerFolderIndexSql
    SQLite.execute_ conn createOwnerClientRequestIdIndexSql
    SQLite.execute_ conn createTagIndexSql
    SQLite.execute_ conn createRevisionsParentIndexSql
    SQLite.execute_ conn createRevisionsCheckpointIndexSql
    SQLite.execute_ conn createRevisionsSnapshotLabelIndexSql
    SQLite.execute_ conn createSessionsUserIndexSql
    SQLite.execute_ conn createSessionsExpiresIndexSql
    SQLite.execute_ conn createSessionsSessionIdIndexSql
    SQLite.execute_ conn createAuthRateLimitsTableSql
    SQLite.execute_ conn createAuthRateLimitsLockedIndexSql
    SQLite.execute_ conn createUserPreferencesTableSql
    SQLite.execute_ conn createUserCursorPositionsTableSql
    SQLite.execute_ conn createUserCursorPositionsUpdatedIndexSql
    SQLite.execute_ conn createUserCursorPositionsDocumentIndexSql
    SQLite.execute_ conn createUserStorageUsageTableSql
    SQLite.execute_ conn createDocumentFtsMapTableSql
    SQLite.execute_ conn createDocumentsFtsTableSql
    SQLite.execute_ conn createDocumentsFtsInsertTriggerSql
    SQLite.execute_ conn createDocumentsFtsUpdateTriggerSql
    SQLite.execute_ conn createDocumentsFtsDeleteTriggerSql
    SQLite.execute_ conn createDocumentTemplatesTableSql
    SQLite.execute_ conn createDocumentTemplatesOwnerUpdatedIndexSql
    SQLite.execute_ conn createDocumentLinksTableSql
    SQLite.execute_ conn createDocumentLinksOwnerTargetIdIndexSql
    SQLite.execute_ conn createDocumentLinksOwnerTargetTitleIndexSql
    SQLite.execute_ conn createDocumentLinksSourceIndexSql
    SQLite.execute_ conn createDocumentSharesTableSql
    SQLite.execute_ conn createDocumentSharesTokenIndexSql
    SQLite.execute_ conn createDocumentSharesOwnerIndexSql
    SQLite.execute_ conn (SQLite.Query ("PRAGMA user_version = " <> Txt.pack (show currentSchemaVersion)))

-- | v4 スキーマから v5 スキーマへ既存データを無損失で段階マイグレーションする。
migrateV4ToV5 :: SQLite.Connection -> IO ()
migrateV4ToV5 conn = do
    hasSnapshotCol <- hasTableColumn conn "document_revisions" "snapshot_body"
    unless hasSnapshotCol $
        SQLite.execute_ conn "ALTER TABLE document_revisions ADD COLUMN snapshot_body TEXT"
    SQLite.execute_ conn createRevisionsCheckpointIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 5"

-- | v5 スキーマから v6 スキーマへブルートフォース防御テーブルを追加する。
migrateV5ToV6 :: SQLite.Connection -> IO ()
migrateV5ToV6 conn = do
    SQLite.execute_ conn createAuthRateLimitsTableSql
    SQLite.execute_ conn createAuthRateLimitsLockedIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 6"

-- | v6 スキーマから v7 スキーマへオフライン新規作成の冪等同期用列および部分一意インデックスを追加する。
migrateV6ToV7 :: SQLite.Connection -> IO ()
migrateV6ToV7 conn = do
    hasClientReqCol <- hasTableColumn conn "documents" "client_request_id"
    unless hasClientReqCol $
        SQLite.execute_ conn "ALTER TABLE documents ADD COLUMN client_request_id TEXT"
    SQLite.execute_ conn createOwnerClientRequestIdIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 7"

-- | v7 スキーマから v8 スキーマへピン留めフラグ列 (@is_pinned@) およびピン優先ソート用インデックスを追加する。
migrateV7ToV8 :: SQLite.Connection -> IO ()
migrateV7ToV8 conn = do
    hasPinnedCol <- hasTableColumn conn "documents" "is_pinned"
    unless hasPinnedCol $
        SQLite.execute_ conn "ALTER TABLE documents ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0 CHECK (is_pinned IN (0, 1))"
    SQLite.execute_ conn createOwnerDeletedPinnedUpdatedIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 8"

-- | v8 スキーマから v9 スキーマへユーザー設定同期テーブル (@user_preferences@) および
-- 文書別カーソル位置同期テーブル (@user_cursor_positions@) を追加する。
migrateV8ToV9 :: SQLite.Connection -> IO ()
migrateV8ToV9 conn = do
    SQLite.execute_ conn createUserPreferencesTableSql
    SQLite.execute_ conn createUserCursorPositionsTableSql
    SQLite.execute_ conn createUserCursorPositionsUpdatedIndexSql
    SQLite.execute_ conn createUserCursorPositionsDocumentIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 9"

-- | v9 スキーマから v10 スキーマへ文書別使用バイト列 (@documents.storage_bytes@) および
-- ユーザー別使用量内訳カウンタテーブル (@user_storage_usage@) を追加し、既存データから初期値を無損失集計する。
migrateV9ToV10 :: SQLite.Connection -> IO ()
migrateV9ToV10 conn = do
    hasStorageBytesCol <- hasTableColumn conn "documents" "storage_bytes"
    unless hasStorageBytesCol $
        SQLite.execute_ conn "ALTER TABLE documents ADD COLUMN storage_bytes INTEGER NOT NULL DEFAULT 0 CHECK (storage_bytes >= 0)"
    SQLite.execute_ conn createUserStorageUsageTableSql
    void (recalculateStorageUsageInTx conn)
    SQLite.execute_ conn "PRAGMA user_version = 10"

-- | v10 スキーマから v11 スキーマへ FTS5 (@trigram case_sensitive 1@) 全文検索仮想テーブル、
-- @VACUUM@ 耐性用の @INTEGER PRIMARY KEY@ マッピングテーブル @document_fts_map@、
-- および @documents@ 同期トリガを追加し、既存全文書の検索インデックスを再構築する。
migrateV10ToV11 :: SQLite.Connection -> IO ()
migrateV10ToV11 conn = do
    SQLite.execute_ conn createDocumentFtsMapTableSql
    SQLite.execute_ conn createDocumentsFtsTableSql
    SQLite.execute_ conn createDocumentsFtsInsertTriggerSql
    SQLite.execute_ conn createDocumentsFtsUpdateTriggerSql
    SQLite.execute_ conn createDocumentsFtsDeleteTriggerSql
    void (rebuildFtsIndexInTx conn)
    SQLite.execute_ conn "PRAGMA user_version = 11"

-- | v11 スキーマから v12 スキーマへ文書テンプレートテーブル (@document_templates@) および
-- 所有者・更新日時降順インデックスを追加する (M66 Phase 3)。
migrateV11ToV12 :: SQLite.Connection -> IO ()
migrateV11ToV12 conn = do
    SQLite.execute_ conn createDocumentTemplatesTableSql
    SQLite.execute_ conn createDocumentTemplatesOwnerUpdatedIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 12"

-- | v12 スキーマから v13 スキーマへ文書間リンク索引テーブル (@document_links@) および
-- バックリンク検索インデックスを追加し、既存全文書のリンク索引を構築する (M67 Phase 3)。
migrateV12ToV13 :: SQLite.Connection -> IO ()
migrateV12ToV13 conn = do
    SQLite.execute_ conn createDocumentLinksTableSql
    SQLite.execute_ conn createDocumentLinksOwnerTargetIdIndexSql
    SQLite.execute_ conn createDocumentLinksOwnerTargetTitleIndexSql
    SQLite.execute_ conn createDocumentLinksSourceIndexSql
    void (rebuildDocumentLinksIndexInTx conn)
    SQLite.execute_ conn "PRAGMA user_version = 13"

-- | v13 スキーマから v14 スキーマへ @document_revisions@ の任意メモ (@note@)・
-- 名前付きスナップショットラベル (@snapshot_label@)・変更行数 (@added_lines@ / @removed_lines@) 列および
-- 部分インデックスを追加し、既存リビジョンの変更行数を無損失でバックフィルする (M68 Phase 1)。
migrateV13ToV14 :: SQLite.Connection -> IO ()
migrateV13ToV14 conn = do
    hasNoteCol <- hasTableColumn conn "document_revisions" "note"
    unless hasNoteCol $
        SQLite.execute_ conn "ALTER TABLE document_revisions ADD COLUMN note TEXT"
    hasLabelCol <- hasTableColumn conn "document_revisions" "snapshot_label"
    unless hasLabelCol $
        SQLite.execute_ conn "ALTER TABLE document_revisions ADD COLUMN snapshot_label TEXT"
    hasAddedCol <- hasTableColumn conn "document_revisions" "added_lines"
    unless hasAddedCol $
        SQLite.execute_ conn "ALTER TABLE document_revisions ADD COLUMN added_lines INTEGER NOT NULL DEFAULT 0 CHECK (added_lines >= 0)"
    hasRemovedCol <- hasTableColumn conn "document_revisions" "removed_lines"
    unless hasRemovedCol $
        SQLite.execute_ conn "ALTER TABLE document_revisions ADD COLUMN removed_lines INTEGER NOT NULL DEFAULT 0 CHECK (removed_lines >= 0)"
    SQLite.execute_ conn createRevisionsSnapshotLabelIndexSql

    -- 既存の保存済み diff 行を 1 行ずつストリーム処理して (added, removed) をバックフィルする
    SQLite.fold_
        conn
        "SELECT id, diff FROM document_revisions WHERE diff <> ''"
        ()
        ( \ () (revId :: Text, rawDiff :: Text) -> do
            let !(addedCnt, removedCnt) = countUnifiedDiffLines (UnifiedDiff rawDiff)
            when (addedCnt > 0 || removedCnt > 0) $
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET added_lines = ?, removed_lines = ? WHERE id = ?"
                    (addedCnt, removedCnt, revId)
        )

    -- 初版 r1 で diff が空の行を 1 行ずつストリーム処理して追加行数をバックフィルする。
    -- snapshot_body が NULL の複数リビジョン文書では、L(N) - L(1) = SUM_{k=2..N}(added_k - removed_k) の
    -- 望遠和恒等式を用いて r2..rN の集計値と現在本文行数から r1 の行数を復元する。
    SQLite.fold_
        conn
        "SELECT r.id, r.snapshot_body, d.body,\
        \ COALESCE((SELECT SUM(r2.added_lines - r2.removed_lines)\
        \           FROM document_revisions r2\
        \           WHERE r2.document_id = r.document_id AND r2.revision > 1), 0)\
        \ FROM document_revisions r\
        \ INNER JOIN documents d ON d.id = r.document_id\
        \ WHERE r.revision = 1 AND r.diff = ''"
        ()
        ( \ () (revId :: Text, mSnapBody :: Maybe Text, curDocBody :: Text, netDelta :: Int) -> do
            let !addedCnt = case mSnapBody of
                    Just snapBody -> length (splitTextLines snapBody)
                    Nothing       -> max 0 (length (splitTextLines curDocBody) - netDelta)
            when (addedCnt > 0) $
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET added_lines = ? WHERE id = ?"
                    (addedCnt, revId)
        )

    SQLite.execute_ conn "PRAGMA user_version = 14"

-- | v14 スキーマから v15 スキーマへ @users@ テーブルのゴミ箱自動期限削除保持日数列
-- (@trash_retention_days@) を追加する (M71 Phase 1)。
migrateV14ToV15 :: SQLite.Connection -> IO ()
migrateV14ToV15 conn = do
    hasRetentionCol <- hasTableColumn conn "users" "trash_retention_days"
    unless hasRetentionCol $
        SQLite.execute_
            conn
            "ALTER TABLE users ADD COLUMN trash_retention_days INTEGER\
            \ CHECK (trash_retention_days IS NULL OR (trash_retention_days >= 1 AND trash_retention_days <= 3650))"
    SQLite.execute_ conn "PRAGMA user_version = 15"

-- | v15 スキーマから v16 スキーマへ @sessions@ テーブルの公開用 @session_id@・@user_agent_summary@・
-- @created_ip@・@last_seen_ip@ 列および一意インデックスを追加し、既存セッション行へ UUIDv4 の @session_id@ を
-- 無損失バックフィルする (M71 Phase 2)。
migrateV15ToV16 :: SQLite.Connection -> IO ()
migrateV15ToV16 conn = do
    SQLite.execute_ conn createSessionsTableSql
    hasSessionIdCol <- hasTableColumn conn "sessions" "session_id"
    unless hasSessionIdCol $
        SQLite.execute_ conn "ALTER TABLE sessions ADD COLUMN session_id TEXT"
    hasUaCol <- hasTableColumn conn "sessions" "user_agent_summary"
    unless hasUaCol $
        SQLite.execute_ conn "ALTER TABLE sessions ADD COLUMN user_agent_summary TEXT"
    hasCreatedIpCol <- hasTableColumn conn "sessions" "created_ip"
    unless hasCreatedIpCol $
        SQLite.execute_ conn "ALTER TABLE sessions ADD COLUMN created_ip TEXT"
    hasLastSeenIpCol <- hasTableColumn conn "sessions" "last_seen_ip"
    unless hasLastSeenIpCol $
        SQLite.execute_ conn "ALTER TABLE sessions ADD COLUMN last_seen_ip TEXT"

    -- 既存セッション行へ公開用 session_id (UUIDv4) を採番する (token_hash を絶対に API へ露出しないため)
    missingRows <- SQLite.query_
        conn
        "SELECT token_hash FROM sessions WHERE session_id IS NULL OR session_id = ''"
        :: IO [Only Text]
    forM_ missingRows $ \ (Only tokHash) -> do
        rawUuid <- UUID4.nextRandom
        SQLite.execute
            conn
            "UPDATE sessions SET session_id = ? WHERE token_hash = ?"
            (UUID.toText rawUuid, tokHash)

    SQLite.execute_ conn createSessionsSessionIdIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 16"

-- | v16 スキーマから v17 スキーマへ読み取り専用公開共有リンクテーブル (@document_shares@) および
-- トークン一意インデックス・所有者インデックスを追加する (M71 Phase 3)。
migrateV16ToV17 :: SQLite.Connection -> IO ()
migrateV16ToV17 conn = do
    SQLite.execute_ conn createDocumentSharesTableSql
    SQLite.execute_ conn createDocumentSharesTokenIndexSql
    SQLite.execute_ conn createDocumentSharesOwnerIndexSql
    SQLite.execute_ conn "PRAGMA user_version = 17"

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

createDocumentSharesTokenIndexSql :: SQLite.Query
createDocumentSharesTokenIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_document_shares_token\
    \ ON document_shares (token)"

createDocumentSharesOwnerIndexSql :: SQLite.Query
createDocumentSharesOwnerIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_shares_owner\
    \ ON document_shares (owner_id)"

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

createDocumentLinksOwnerTargetIdIndexSql :: SQLite.Query
createDocumentLinksOwnerTargetIdIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_owner_target_id\
    \ ON document_links (owner_id, target_doc_id)\
    \ WHERE target_doc_id IS NOT NULL"

createDocumentLinksOwnerTargetTitleIndexSql :: SQLite.Query
createDocumentLinksOwnerTargetTitleIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_owner_target_title\
    \ ON document_links (owner_id, target_title_norm)\
    \ WHERE target_title_norm IS NOT NULL"

createDocumentLinksSourceIndexSql :: SQLite.Query
createDocumentLinksSourceIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_links_source\
    \ ON document_links (source_doc_id)"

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

createDocumentTemplatesOwnerUpdatedIndexSql :: SQLite.Query
createDocumentTemplatesOwnerUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_templates_owner_updated\
    \ ON document_templates (owner_id, updated_at DESC, id ASC)"

createDocumentFtsMapTableSql :: SQLite.Query
createDocumentFtsMapTableSql =
    -- documents テーブルは TEXT 主キーであり VACUUM 時に暗黙 rowid が再採番されうるため、
    -- VACUUM 後も不変な明示 INTEGER PRIMARY KEY (fts_rowid) で FTS5 行と 1 対 1 結合する。
    "CREATE TABLE IF NOT EXISTS document_fts_map (\
    \ fts_rowid INTEGER PRIMARY KEY AUTOINCREMENT,\
    \ document_id TEXT NOT NULL UNIQUE,\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE\
    \)"

createDocumentsFtsTableSql :: SQLite.Query
createDocumentsFtsTableSql =
    -- SQLite 標準 lower() (ASCII 大文字小文字無視) および 1〜2 文字 LIKE フォールバック・
    -- クライアント側オフライン検索と正規化仕様を完全一致させるため、
    -- trigram トークナイザは case_sensitive 1 とし、トリガ側で lower() 済み文字列を格納する。
    "CREATE VIRTUAL TABLE IF NOT EXISTS documents_fts USING fts5(\
    \ title,\
    \ body,\
    \ folder,\
    \ tokenize='trigram case_sensitive 1'\
    \)"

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

createDocumentsFtsUpdateTriggerSql :: SQLite.Query
createDocumentsFtsUpdateTriggerSql =
    -- is_pinned / deleted_at / storage_bytes のみ更新される軽量操作で数 MB 本文を再トークナイズしないよう
    -- title / body / folder の変化時に限定して FTS5 行を更新する。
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

createDocumentsFtsDeleteTriggerSql :: SQLite.Query
createDocumentsFtsDeleteTriggerSql =
    -- BEFORE DELETE 時点で document_fts_map の行を参照して FTS5 エントリを O(log N) 削除する
    -- (直後の行削除で ON DELETE CASCADE により document_fts_map 側も自動削除される)。
    "CREATE TRIGGER IF NOT EXISTS trg_documents_fts_bd\
    \ BEFORE DELETE ON documents\
    \ BEGIN\
    \   DELETE FROM documents_fts\
    \   WHERE rowid = (SELECT fts_rowid FROM document_fts_map WHERE document_id = OLD.id);\
    \ END"

createUserStorageUsageTableSql :: SQLite.Query
createUserStorageUsageTableSql =
    "CREATE TABLE IF NOT EXISTS user_storage_usage (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ active_bytes INTEGER NOT NULL DEFAULT 0 CHECK (active_bytes >= 0),\
    \ trashed_bytes INTEGER NOT NULL DEFAULT 0 CHECK (trashed_bytes >= 0),\
    \ preferences_bytes INTEGER NOT NULL DEFAULT 0 CHECK (preferences_bytes >= 0),\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

createUserPreferencesTableSql :: SQLite.Query
createUserPreferencesTableSql =
    "CREATE TABLE IF NOT EXISTS user_preferences (\
    \ user_id TEXT PRIMARY KEY NOT NULL,\
    \ preferences_json TEXT NOT NULL,\
    \ version INTEGER NOT NULL DEFAULT 1 CHECK (version >= 1),\
    \ updated_at TEXT NOT NULL,\
    \ FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE\
    \)"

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

createUserCursorPositionsUpdatedIndexSql :: SQLite.Query
createUserCursorPositionsUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_user_cursor_positions_user_updated\
    \ ON user_cursor_positions (user_id, updated_at DESC, document_id ASC)"

createUserCursorPositionsDocumentIndexSql :: SQLite.Query
createUserCursorPositionsDocumentIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_user_cursor_positions_document\
    \ ON user_cursor_positions (document_id)"

createAuthRateLimitsTableSql :: SQLite.Query
createAuthRateLimitsTableSql =
    "CREATE TABLE IF NOT EXISTS auth_rate_limits (\
    \ rate_key TEXT PRIMARY KEY NOT NULL,\
    \ failure_count INTEGER NOT NULL CHECK (failure_count >= 0),\
    \ locked_until TEXT NOT NULL,\
    \ updated_at TEXT NOT NULL\
    \)"

createAuthRateLimitsLockedIndexSql :: SQLite.Query
createAuthRateLimitsLockedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_auth_rate_limits_updated_at\
    \ ON auth_rate_limits (updated_at)"

hasTableColumn :: SQLite.Connection -> Text -> Text -> IO Bool
hasTableColumn conn tableName colName = do
    rows <- SQLite.query_ conn (SQLite.Query ("PRAGMA table_info(" <> tableName <> ")"))
        :: IO [(Int, Text, Text, Int, Maybe Text, Int)]
    pure (any (\ (_, name, _, _, _, _) -> name == colName) rows)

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

createDocumentTagsTableSql :: SQLite.Query
createDocumentTagsTableSql =
    "CREATE TABLE IF NOT EXISTS document_tags (\
    \ document_id TEXT NOT NULL,\
    \ tag TEXT NOT NULL,\
    \ PRIMARY KEY (document_id, tag),\
    \ FOREIGN KEY (document_id) REFERENCES documents(id) ON DELETE CASCADE\
    \)"

createDocumentRevisionsTableSql :: SQLite.Query
createDocumentRevisionsTableSql =
    -- parent_revision_id に ON DELETE CASCADE を付けると 1,000 超の深いリビジョン連鎖削除時に
    -- SQLite のトリガ再帰上限 (SQLITE_MAX_TRIGGER_DEPTH = 1000) へ到達して失敗するため、
    -- DEFERRABLE INITIALLY DEFERRED とし、document_id 側の一括 CASCADE 削除時は安全に通過させつつ
    -- 個別リビジョンの不正削除は外部キー制約で防止する。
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

createSessionsTableSql :: SQLite.Query
createSessionsTableSql =
    "CREATE TABLE IF NOT EXISTS sessions (\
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

createOwnerDeletedUpdatedIndexSql :: SQLite.Query
createOwnerDeletedUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_deleted_updated\
    \ ON documents (owner_id, deleted_at, updated_at DESC, id ASC)"

createOwnerDeletedPinnedUpdatedIndexSql :: SQLite.Query
createOwnerDeletedPinnedUpdatedIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_deleted_pinned_updated\
    \ ON documents (owner_id, deleted_at, is_pinned DESC, updated_at DESC, id ASC)"

createOwnerFolderIndexSql :: SQLite.Query
createOwnerFolderIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_documents_owner_folder\
    \ ON documents (owner_id, folder) WHERE folder IS NOT NULL"

createOwnerClientRequestIdIndexSql :: SQLite.Query
createOwnerClientRequestIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_documents_owner_client_request_id\
    \ ON documents (owner_id, client_request_id) WHERE client_request_id IS NOT NULL"

createTagIndexSql :: SQLite.Query
createTagIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_tags_tag\
    \ ON document_tags (tag, document_id)"

createRevisionsParentIndexSql :: SQLite.Query
createRevisionsParentIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_parent\
    \ ON document_revisions (parent_revision_id) WHERE parent_revision_id IS NOT NULL"

createRevisionsCheckpointIndexSql :: SQLite.Query
createRevisionsCheckpointIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_checkpoint\
    \ ON document_revisions (document_id, revision) WHERE snapshot_body IS NOT NULL"

createRevisionsSnapshotLabelIndexSql :: SQLite.Query
createRevisionsSnapshotLabelIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_document_revisions_snapshot_label\
    \ ON document_revisions (document_id, revision DESC) WHERE snapshot_label IS NOT NULL"

createSessionsUserIndexSql :: SQLite.Query
createSessionsUserIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_user_id\
    \ ON sessions (user_id)"

createSessionsExpiresIndexSql :: SQLite.Query
createSessionsExpiresIndexSql =
    "CREATE INDEX IF NOT EXISTS idx_sessions_expires_at\
    \ ON sessions (expires_at)"

createSessionsSessionIdIndexSql :: SQLite.Query
createSessionsSessionIdIndexSql =
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_session_id\
    \ ON sessions (session_id)"

readSingleIntPragma :: SQLite.Connection -> SQLite.Query -> IO (Either StorageError Int)
readSingleIntPragma conn pragmaSql = do
    rows <- SQLite.query_ conn pragmaSql :: IO [Only Int]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery pragmaSql))

readSingleInt64Pragma :: SQLite.Connection -> SQLite.Query -> IO (Either StorageError Int64)
readSingleInt64Pragma conn pragmaSql = do
    rows <- SQLite.query_ conn pragmaSql :: IO [Only Int64]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery pragmaSql))

readSingleTextPragma :: SQLite.Connection -> SQLite.Query -> IO (Either StorageError Text)
readSingleTextPragma conn pragmaSql = do
    rows <- SQLite.query_ conn pragmaSql :: IO [Only Text]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData ("Unexpected result row count for pragma: " <> SQLite.fromQuery pragmaSql))

rollbackQuietly :: SQLite.Connection -> IO ()
rollbackQuietly conn = do
    -- SQLite が既に自動ロールバック済みの場合に ROLLBACK の失敗で元の例外を隠蔽しないよう握りつぶす
    _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
    pure ()
