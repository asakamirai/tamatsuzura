{-# LANGUAGE DataKinds                  #-}
{-# LANGUAGE DerivingStrategies         #-}
{-# LANGUAGE DuplicateRecordFields      #-}
{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE KindSignatures             #-}
{-# LANGUAGE NoFieldSelectors           #-}
{-# LANGUAGE OverloadedRecordDot        #-}
{-# LANGUAGE OverloadedStrings          #-}
{-# LANGUAGE ScopedTypeVariables        #-}

module TamaTsuzura.Server.Storage.Tx
    ( -- * ストレージハンドル・ランナー
      StorageHandle(..)
    , StorageRunner(..)
    , runStorageWith
      -- * ファントム型トランザクションモナド
    , TxMode(..)
    , TxConn
    , StorageTx
      -- * 読み取り系クエリプリミティブ (ReadOnly / ReadWrite 両対応)
    , txQuery
    , txQuery_
    , txQueryNamed
    , txQueryOptional
    , txQueryOptional_
    , txFold
    , txFold_
    , txWithReadConn
      -- * 書き込み系プリミティブ (ReadWrite 専用)
    , txExecute
    , txExecute_
    , txChanges
    , txLastInsertRowId
      -- * エラー持ち上げ・トランザクション実行
    , txLiftEither
    , txThrowError
    , runReadTx
    , runImmediateTx
    , runReadTxOnConn
    , runImmediateTxOnConn
    , runUntrackedOnHandle
    , catchSqliteErrors
      -- * 楽観的排他制御リトライコンビネータ
    , withOptimisticRetry
    ) where

import           Control.Exception                 (Handler(..), IOException, SomeException, catch, catches, mask, onException)
import           Control.Monad.Error.Class         (MonadError(..))
import           Control.Monad.IO.Class            (MonadIO(..))
import           Control.Monad.Trans.Except        (ExceptT(..), runExceptT)
import           Control.Monad.Trans.Reader        (ReaderT(..), ask)
import           Data.Int                          (Int64)
import           Data.Kind                         (Type)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Database.SQLite.Simple            as SQLite
import           TamaTsuzura.Server.Storage.Error  (StorageError(..))
import           TamaTsuzura.Server.Storage.Types  (UserStorageQuotas)

-- | 初期化済み SQLite 接続を内包するストレージハンドル。
-- 公開モジュール ('TamaTsuzura.Server.Storage' 等) ではコンストラクタを隠蔽し、
-- PRAGMA 設定・スキーマ初期化済みの状態だけを型で保証する。
--
-- __スレッド安全性に関する前提__: 1 つの 'StorageHandle' は排他機構を持たない単一の SQLite 接続に対応する。
-- 複数スレッドから同一ハンドルを同時に操作するとトランザクションが交錯するため、
-- Warp 常駐サーバでもリクエスト単位で 'withStorage' / プール借用を呼び出すか、外部で直列化して利用すること。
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

-- | SQLite トランザクションの読み書き権限を表すデータカインド。
data TxMode
    = ReadOnly
      -- ^ 読み取り専用トランザクション (@BEGIN@)。書き込みプリミティブの呼び出しはコンパイルエラーとなる
    | ReadWrite
      -- ^ 即時書き込みトランザクション (@BEGIN IMMEDIATE@)。読み取り・書き込み双方を許可する

-- | トランザクションモード @m@ をファントム型引数として持つ SQLite 接続ラッパ。
-- コンストラクタを非公開にすることで、トランザクション境界外からの不正な組み立てを防ぐ。
newtype TxConn (m :: TxMode) = TxConn
    { unWrap :: SQLite.Connection
    }

-- | SQLite トランザクション内の操作を表すファントム型モナド。
--
-- - 読み取りクエリは @StorageTx m a@ として多相に記述でき、'ReadOnly' / 'ReadWrite' 両方から呼び出せる。
-- - 書き込み操作は @StorageTx 'ReadWrite a@ に制約され、'runReadTx' 内から呼ぶとコンパイルエラーになる。
-- - エラーは 'ExceptT StorageError' で自動短絡され、'Left' 返却時は自動的に @ROLLBACK@ される。
newtype StorageTx (m :: TxMode) (a :: Type) = StorageTx
    { unWrap :: ReaderT (TxConn m) (ExceptT StorageError IO) a
    } deriving newtype (Functor, Applicative, Monad, MonadIO, MonadError StorageError)

-- | パラメータ付き SQL クエリを実行して結果行一覧を取得する (読み取り・書き込み両トランザクション対応)。
txQuery :: (SQLite.ToRow q, SQLite.FromRow r) => SQLite.Query -> q -> StorageTx m [r]
txQuery sql params = do
    conn <- askConn
    liftIO (SQLite.query conn sql params)

-- | パラメータ無し SQL クエリを実行して結果行一覧を取得する (読み取り・書き込み両トランザクション対応)。
txQuery_ :: SQLite.FromRow r => SQLite.Query -> StorageTx m [r]
txQuery_ sql = do
    conn <- askConn
    liftIO (SQLite.query_ conn sql)

-- | 名前付きパラメータ SQL クエリを実行して結果行一覧を取得する (読み取り・書き込み両トランザクション対応)。
txQueryNamed :: SQLite.FromRow r => SQLite.Query -> [SQLite.NamedParam] -> StorageTx m [r]
txQueryNamed sql params = do
    conn <- askConn
    liftIO (SQLite.queryNamed conn sql params)

-- | 一意キー検索向けの 0 件または 1 件クエリを実行する。
-- 結果が 0 件なら 'Nothing'、1 件なら 'Just'、2 件以上なら 'CorruptedData' を返す。
txQueryOptional :: (SQLite.ToRow q, SQLite.FromRow r) => Text -> SQLite.Query -> q -> StorageTx m (Maybe r)
txQueryOptional duplicateDesc sql params = do
    rows <- txQuery sql params
    case rows of
        []    -> pure Nothing
        [row] -> pure (Just row)
        _     -> throwError (CorruptedData ("Duplicate row for " <> duplicateDesc))

-- | パラメータ無しで 0 件または 1 件の結果行を取得する。2 件以上は 'CorruptedData' を返す。
txQueryOptional_ :: SQLite.FromRow r => Text -> SQLite.Query -> StorageTx m (Maybe r)
txQueryOptional_ duplicateDesc sql = do
    rows <- txQuery_ sql
    case rows of
        []    -> pure Nothing
        [row] -> pure (Just row)
        _     -> throwError (CorruptedData ("Duplicate row for " <> duplicateDesc))

-- | パラメータ付き SQL クエリ結果を 1 行ずつストリーミング畳み込みする。
txFold :: (SQLite.ToRow q, SQLite.FromRow r) => SQLite.Query -> q -> a -> (a -> r -> IO a) -> StorageTx m a
txFold sql params initAcc step = do
    conn <- askConn
    liftIO (SQLite.fold conn sql params initAcc step)

-- | パラメータ無し SQL クエリ結果を 1 行ずつストリーミング畳み込みする。
txFold_ :: SQLite.FromRow r => SQLite.Query -> a -> (a -> r -> IO a) -> StorageTx m a
txFold_ sql initAcc step = do
    conn <- askConn
    liftIO (SQLite.fold_ conn sql initAcc step)

-- | 読み取り専用用途で生接続を必要とする低レベル操作 (例外ハンドリング付き 'SQLite.fold' 等) を実行する。
-- 呼び出し側は本関数内で書き込み SQL を発行しない責務を負う。
txWithReadConn :: (SQLite.Connection -> IO (Either StorageError a)) -> StorageTx m a
txWithReadConn action = do
    conn <- askConn
    eRes <- liftIO (action conn)
    txLiftEither eRes

-- | パラメータ付き書き込み SQL (@INSERT@ / @UPDATE@ / @DELETE@) を実行する ('ReadWrite' 専用)。
txExecute :: SQLite.ToRow q => SQLite.Query -> q -> StorageTx 'ReadWrite ()
txExecute sql params = do
    conn <- askConn
    liftIO (SQLite.execute conn sql params)

-- | パラメータ無し書き込み SQL / DDL を実行する ('ReadWrite' 専用)。
txExecute_ :: SQLite.Query -> StorageTx 'ReadWrite ()
txExecute_ sql = do
    conn <- askConn
    liftIO (SQLite.execute_ conn sql)

-- | 直前の書き込み SQL で変更された行数を返す ('ReadWrite' 専用)。
txChanges :: StorageTx 'ReadWrite Int
txChanges = do
    conn <- askConn
    liftIO (SQLite.changes conn)

-- | 直前の @INSERT@ で採番された @rowid@ を返す ('ReadWrite' 専用)。
txLastInsertRowId :: StorageTx 'ReadWrite Int64
txLastInsertRowId = do
    conn <- askConn
    liftIO (SQLite.lastInsertRowId conn)

-- | 純粋な @Either StorageError a@ を 'StorageTx' モナドへ持ち上げる。
txLiftEither :: Either StorageError a -> StorageTx m a
txLiftEither (Left err)  = throwError err
txLiftEither (Right val) = pure val

-- | 'StorageError' を送出してトランザクションを短絡・ロールバックする。
txThrowError :: StorageError -> StorageTx m a
txThrowError = throwError

-- | 'StorageHandle' に対して SQLite 例外捕捉付きの読み取り専用トランザクション (@BEGIN@) を実行する。
runReadTx :: StorageHandle -> StorageTx 'ReadOnly a -> IO (Either StorageError a)
runReadTx handle = runReadTxOnConn handle.connection

-- | 'StorageHandle' に対して SQLite 例外捕捉付きの即時書き込みトランザクション (@BEGIN IMMEDIATE@) を実行する。
-- CGI 並行書き込みにおける DEFERRED 昇格時の即時 @SQLITE_BUSY@ を防ぐため、
-- 書き込みを伴う操作は必ず本関数を経由する。
runImmediateTx :: StorageHandle -> StorageTx 'ReadWrite a -> IO (Either StorageError a)
runImmediateTx handle = runImmediateTxOnConn handle.connection

-- | 生の 'SQLite.Connection' に対して SQLite 例外捕捉付きの読み取り専用トランザクションを実行する。
runReadTxOnConn :: SQLite.Connection -> StorageTx 'ReadOnly a -> IO (Either StorageError a)
runReadTxOnConn conn txAction =
    catchSqliteErrors $
        withTransactionSql "BEGIN" conn (runStorageTxInternal (TxConn conn) txAction)

-- | 生の 'SQLite.Connection' に対して SQLite 例外捕捉付きの即時書き込みトランザクションを実行する。
runImmediateTxOnConn :: SQLite.Connection -> StorageTx 'ReadWrite a -> IO (Either StorageError a)
runImmediateTxOnConn conn txAction =
    catchSqliteErrors $
        withTransactionSql "BEGIN IMMEDIATE" conn (runStorageTxInternal (TxConn conn) txAction)

-- | トランザクションを開始できない SQLite 操作 (@VACUUM@ / @VACUUM INTO@ / @PRAGMA wal_checkpoint@ 等) 向けに、
-- SQLite 例外捕捉のみを付与して接続操作を実行する。
runUntrackedOnHandle ::
       StorageHandle
    -> (SQLite.Connection -> IO (Either StorageError a))
    -> IO (Either StorageError a)
runUntrackedOnHandle handle action = catchSqliteErrors (action handle.connection)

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

-- | 楽観的排他制御の試行・リトライ・ロックフォールバックを共通化するコンビネータ。
-- @allowRetry@ が 'True' (呼び出し側が明示的な @base_revision@ / @base_updated_at@ を指定していない) の場合、
-- トランザクション外計算中に他リクエストが先に更新して 'RevisionConflict' が生じた際に最大 @maxAttempts@ 回まで
-- 楽観的試行をやり直し、使い切った場合のみ @lockedFallback@ で偽の 409 を防ぐ。
withOptimisticRetry ::
       forall a.
       Bool
    -> Int
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
    -> IO (Either StorageError a)
withOptimisticRetry allowRetry maxAttempts optimisticAction lockedFallback =
    go (max 1 maxAttempts)
  where
    go :: Int -> IO (Either StorageError a)
    go !remaining = do
        eRes <- optimisticAction
        case eRes of
            Left RevisionConflict{}
                | allowRetry ->
                    if remaining > 1
                        then go (remaining - 1)
                        else lockedFallback
            other -> pure other

askConn :: StorageTx m SQLite.Connection
askConn = StorageTx (fmap (.unWrap) ask)

runStorageTxInternal :: TxConn m -> StorageTx m a -> IO (Either StorageError a)
runStorageTxInternal txConn tx = runExceptT (runReaderT tx.unWrap txConn)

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

rollbackQuietly :: SQLite.Connection -> IO ()
rollbackQuietly conn =
    SQLite.execute_ conn "ROLLBACK" `catch` (\ (_ :: SomeException) -> pure ())
