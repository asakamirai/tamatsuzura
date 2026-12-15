{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Pool
    ( -- * プールサイズ・タイムアウト設定
      PoolSize
    , minPoolSize
    , maxPoolSize
    , defaultPoolSize
    , mkPoolSize
    , poolSizeValue
    , PoolAcquireTimeoutMs
    , minPoolAcquireTimeoutMs
    , maxPoolAcquireTimeoutMs
    , defaultPoolAcquireTimeoutMs
    , mkPoolAcquireTimeoutMs
    , poolAcquireTimeoutMsValue
      -- * SQLite 接続プール
    , StoragePool
    , PoolMetrics(..)
    , newStoragePool
    , newStoragePoolWithTimeout
    , closeStoragePool
    , withStoragePool
    , withStoragePoolWithTimeout
    , withPooledConnection
    , withPooledRequestStorage
    , inspectPoolMetrics
    ) where

import           Control.Concurrent.MVar             (MVar, modifyMVar, newEmptyMVar, newMVar, putMVar, readMVar, takeMVar)
import           Control.Exception                   (SomeException, catch, finally, mask, onException, uninterruptibleMask_)
import           Control.Monad                       (forM_, unless, when)
import           Data.IORef                          (atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Maybe                          (fromMaybe)
import           Data.Sequence                       (Seq((:<|), Empty), (|>))
import qualified Data.Sequence                       as Seq
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import qualified Database.SQLite.Simple              as SQLite
import           System.Timeout                      (timeout)
import           TamaTsuzura.Common.Text             (ToText(..))
import           TamaTsuzura.Server.Storage.FileMode (setOwnerOnlyFileMode)
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , StorageRunner(..)
    , catchSqliteErrors
    , configureConnection
    , initializeSchema
    , prepareTargetPath
    )
import           TamaTsuzura.Server.Storage.Types
    ( StorageConfig(..)
    , StorageError(..)
    , StorageTarget(..)
    )

-- | Warp 常駐モード用の SQLite 接続プール上限 (1〜'maxPoolSize')。
-- 不正な値 (0 以下や過大なファイル記述子消費) を型で排除するためコンストラクタを非公開とする。
newtype PoolSize = PoolSize
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText PoolSize where
    toText sz = Txt.pack (show sz.unWrap)

instance Show PoolSize where
    show = Txt.unpack . toText

-- | 接続プールサイズの最小値 (1 本)。
minPoolSize :: Int
minPoolSize = 1

-- | 接続プールサイズの最大値 (64 本)。
maxPoolSize :: Int
maxPoolSize = 64

-- | Warp 常駐モードの既定 SQLite 接続プールサイズ (8 本)。
defaultPoolSize :: PoolSize
defaultPoolSize = PoolSize 8

-- | 'minPoolSize'〜'maxPoolSize' の範囲を検証して 'PoolSize' を構築する。
mkPoolSize :: Int -> Either Text PoolSize
mkPoolSize n
    | n < minPoolSize || n > maxPoolSize =
        Left
            ( "Database pool size must be between "
                <> Txt.pack (show minPoolSize)
                <> " and "
                <> Txt.pack (show maxPoolSize)
                <> ", got "
                <> Txt.pack (show n)
            )
    | otherwise = Right (PoolSize n)

-- | 検証済み 'PoolSize' から生の接続数上限を取り出す。
poolSizeValue :: PoolSize -> Int
poolSizeValue sz = sz.unWrap

-- | Warp 接続プールからの接続取得待機タイムアウト (ミリ秒、'minPoolAcquireTimeoutMs'〜'maxPoolAcquireTimeoutMs')。
-- 全接続が閉塞している状態で HTTP リクエストが永久ハングするのを防ぎ、超過時に HTTP 503 を返す。
newtype PoolAcquireTimeoutMs = PoolAcquireTimeoutMs
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText PoolAcquireTimeoutMs where
    toText t = Txt.pack (show t.unWrap) <> "ms"

instance Show PoolAcquireTimeoutMs where
    show = Txt.unpack . toText

-- | 接続取得待機タイムアウトの下限 (1 ms)。
minPoolAcquireTimeoutMs :: Int
minPoolAcquireTimeoutMs = 1

-- | 接続取得待機タイムアウトの上限 (5 分 = 300,000 ms)。
maxPoolAcquireTimeoutMs :: Int
maxPoolAcquireTimeoutMs = 300000

-- | 接続取得待機タイムアウトの既定値 (5,000 ms)。
defaultPoolAcquireTimeoutMs :: PoolAcquireTimeoutMs
defaultPoolAcquireTimeoutMs = PoolAcquireTimeoutMs 5000

-- | 'minPoolAcquireTimeoutMs'〜'maxPoolAcquireTimeoutMs' の範囲を検証して 'PoolAcquireTimeoutMs' を構築する。
mkPoolAcquireTimeoutMs :: Int -> Either Text PoolAcquireTimeoutMs
mkPoolAcquireTimeoutMs ms
    | ms < minPoolAcquireTimeoutMs || ms > maxPoolAcquireTimeoutMs =
        Left
            ( "Database pool acquire timeout must be between "
                <> Txt.pack (show minPoolAcquireTimeoutMs)
                <> " and "
                <> Txt.pack (show maxPoolAcquireTimeoutMs)
                <> " ms, got "
                <> Txt.pack (show ms)
            )
    | otherwise = Right (PoolAcquireTimeoutMs ms)

-- | 検証済み 'PoolAcquireTimeoutMs' から生のミリ秒値を取り出す。
poolAcquireTimeoutMsValue :: PoolAcquireTimeoutMs -> Int
poolAcquireTimeoutMsValue t = t.unWrap

-- | SQLite 接続プールの現在状態スナップショット (運用診断・単体テスト向け)。
data PoolMetrics = PoolMetrics
    { maxConnections        :: !Int
      -- ^ プール実効最大接続数 (インメモリ DB では常に 1)
    , idleConnections       :: !Int
      -- ^ 現在待機中のウォーム接続数
    , checkedOutConnections :: !Int
      -- ^ 現在リクエストへ貸出中 (オープン中含む) の接続数
    , closed                :: !Bool
      -- ^ プールがクローズ済みかどうか
    } deriving (Eq, Show)

data WaiterGrant
    = GrantHandle !StorageHandle
    | GrantOpenSlot
    | GrantClosed

data AcquireDecision
    = AcquireClosed
    | AcquireReady !StorageHandle
    | AcquireOpenNew
    | AcquireWait !(MVar WaiterGrant)

data PoolState = PoolState
    { idle    :: ![StorageHandle]
    , active  :: !Int
    , closed  :: !Bool
    , waiters :: !(Seq (MVar WaiterGrant))
    }

-- | Warp 常駐サーバ向けの SQLite 接続プール。
-- 接続ごとの PRAGMA 適用およびスキーマ初期化の繰り返しオーバーヘッドを削減し、
-- 並行リクエスト数を上限内に制御する。例外発生時および 'SqliteOperationError' 返却時は
-- 当該接続を破棄して汚染・破損接続の再利用を防ぐ。
-- またインメモリ DB ('StorageMemory') では実効上限を 1 に固定し、単一 DB を安全に直列共有する。
data StoragePool = StoragePool
    { config           :: !StorageConfig
    , effectiveMax     :: !Int
    , acquireTimeoutMs :: !PoolAcquireTimeoutMs
    , stateVar         :: !(MVar PoolState)
    }

-- | 既定の取得タイムアウト ('defaultPoolAcquireTimeoutMs') で SQLite 接続プールを初期化し、
-- 起動時に 1 本のウォーム接続を開いて PRAGMA 設定・スキーマ初期化を完了した状態でプールを作成する。
-- 初期化失敗時は即座に 'Left' を返し、接続リークを残さない。
newStoragePool :: PoolSize -> StorageConfig -> IO (Either StorageError StoragePool)
newStoragePool poolSz = newStoragePoolWithTimeout poolSz defaultPoolAcquireTimeoutMs

-- | 明示的な取得待機タイムアウトを指定して SQLite 接続プールを初期化する。
newStoragePoolWithTimeout ::
       PoolSize
    -> PoolAcquireTimeoutMs
    -> StorageConfig
    -> IO (Either StorageError StoragePool)
newStoragePoolWithTimeout poolSz acquireTimeout cfg =
    mask $ \ restore -> newStoragePoolWithRestore restore poolSz acquireTimeout cfg

newStoragePoolWithRestore ::
       (forall x. IO x -> IO x)
    -> PoolSize
    -> PoolAcquireTimeoutMs
    -> StorageConfig
    -> IO (Either StorageError StoragePool)
newStoragePoolWithRestore restore poolSz acquireTimeout cfg = do
    let cap :: Int
        cap = case cfg.target of
            StorageMemory -> 1
            StorageFile{} -> poolSizeValue poolSz
    eInitial <- openConfiguredHandleWithRestore restore cfg
    case eInitial of
        Left err -> pure (Left err)
        Right initialHandle -> do
            stVar <- newMVar PoolState
                { idle    = [initialHandle]
                , active  = 0
                , closed  = False
                , waiters = Seq.empty
                }
            pure $ Right StoragePool
                { config           = cfg
                , effectiveMax     = cap
                , acquireTimeoutMs = acquireTimeout
                , stateVar         = stVar
                }

-- | 接続プールをクローズし、アイドル中の全 SQLite 接続を閉じて待機中スレッドを起床させる。
-- すでに貸出中の接続は、各リクエスト完了時の返却タイミングで自動的に閉じられる。
closeStoragePool :: StoragePool -> IO ()
closeStoragePool pool = uninterruptibleMask_ $ do
    (idleHandles, waitingVars) <- modifyMVar pool.stateVar $ \ st ->
        pure
            ( st
                { idle    = []
                , closed  = True
                , waiters = Seq.empty
                }
            , (st.idle, st.waiters)
            )
    forM_ waitingVars (`putMVar` GrantClosed)
    forM_ idleHandles closeHandleQuietly

-- | 既定の取得タイムアウトを用いて 'StoragePool' のライフサイクルを管理しアクションを実行する。
-- 終了時 (正常・例外問わず) にすべてのアイドル接続を確実に閉じる。
withStoragePool ::
       PoolSize
    -> StorageConfig
    -> (StoragePool -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withStoragePool poolSz = withStoragePoolWithTimeout poolSz defaultPoolAcquireTimeoutMs

-- | 明示的な取得待機タイムアウトを指定して 'StoragePool' のライフサイクルを管理しアクションを実行する。
withStoragePoolWithTimeout ::
       PoolSize
    -> PoolAcquireTimeoutMs
    -> StorageConfig
    -> (StoragePool -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withStoragePoolWithTimeout poolSz acquireTimeout cfg action =
    mask $ \ restore -> do
        ePool <- newStoragePoolWithRestore restore poolSz acquireTimeout cfg
        case ePool of
            Left err   -> pure (Left err)
            Right pool -> restore (action pool) `finally` closeStoragePool pool

-- | プールから 1 本の 'StorageHandle' を借り出してアクションを実行し、
-- 正常終了時はプールへ返却、例外発生時または 'SqliteOperationError' 返却時は接続を破棄してクローズする。
withPooledConnection ::
       StoragePool
    -> (StorageHandle -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withPooledConnection pool action =
    mask $ \ restore -> do
        eHandle <- acquireHandle restore pool
        case eHandle of
            Left err -> pure (Left err)
            Right handle -> do
                res <- restore (action handle) `onException` discardConnection pool (Just handle)
                if shouldDiscardOnResult res
                    then discardConnection pool (Just handle)
                    else releaseConnection pool handle
                pure res

-- | 1 HTTP リクエストのスコープで接続プール経由の遅延取得型 'StorageRunner' を提供する。
-- DB を参照しないリクエストではプールから一切接続を借り出さず、
-- 初回 DB アクセス時のみ 1 本借り出して同一リクエスト内で再利用する。
-- リクエスト正常完了時は接続をプールへ返却し、例外中断時または 'SqliteOperationError' 返却時は接続を破棄して閉じる。
withPooledRequestStorage :: StoragePool -> (StorageRunner -> IO b) -> IO b
withPooledRequestStorage pool body = do
    handleRef <- newIORef (Nothing :: Maybe StorageHandle)
    let releaseIfHeld :: IO ()
        releaseIfHeld = uninterruptibleMask_ $ do
            mHandle <- atomicModifyIORef' handleRef (Nothing,)
            forM_ mHandle (releaseConnection pool)

        discardIfHeld :: IO ()
        discardIfHeld = uninterruptibleMask_ $ do
            mHandle <- atomicModifyIORef' handleRef (Nothing,)
            forM_ mHandle (discardConnection pool . Just)

        checkoutAndCache :: IO (Either StorageError StorageHandle)
        checkoutAndCache = mask $ \ restore -> do
            eHandle <- acquireHandle restore pool
            case eHandle of
                Left err -> pure (Left err)
                Right handle -> do
                    writeIORef handleRef (Just handle)
                    pure (Right handle)

        runWithCheckedOut :: StorageHandle -> (StorageHandle -> IO (Either StorageError a)) -> IO (Either StorageError a)
        runWithCheckedOut handle action = do
            res <- action handle `onException` discardIfHeld
            when (shouldDiscardOnResult res) discardIfHeld
            pure res

        runner :: StorageRunner
        runner = StorageRunner $ \ action -> do
            mExisting <- readIORef handleRef
            case mExisting of
                Just handle -> runWithCheckedOut handle action
                Nothing -> do
                    eHandle <- checkoutAndCache
                    case eHandle of
                        Left err     -> pure (Left err)
                        Right handle -> runWithCheckedOut handle action
    mask $ \ restore -> do
        res <- restore (body runner) `onException` discardIfHeld
        releaseIfHeld
        pure res

shouldDiscardOnResult :: Either StorageError a -> Bool
shouldDiscardOnResult (Left SqliteOperationError{}) = True
shouldDiscardOnResult _                             = False

-- | 接続プールの現在メトリクスを取得する。
inspectPoolMetrics :: StoragePool -> IO PoolMetrics
inspectPoolMetrics pool = do
    st <- readMVar pool.stateVar
    pure PoolMetrics
        { maxConnections        = pool.effectiveMax
        , idleConnections       = length st.idle
        , checkedOutConnections = st.active
        , closed                = st.closed
        }

acquireHandle :: (forall x. IO x -> IO x) -> StoragePool -> IO (Either StorageError StorageHandle)
acquireHandle restore pool = do
    decision <- modifyMVar pool.stateVar $ \ st ->
        if st.closed
            then pure (st, AcquireClosed)
            else case st.idle of
                h : rest ->
                    pure (st { idle = rest, active = st.active + 1 }, AcquireReady h)
                []
                    | st.active < pool.effectiveMax ->
                        pure (st { active = st.active + 1 }, AcquireOpenNew)
                    | otherwise -> do
                        waiterVar <- newEmptyMVar
                        pure (st { waiters = st.waiters |> waiterVar }, AcquireWait waiterVar)
    case decision of
        AcquireClosed ->
            pure (Left (SqliteOperationError "Storage connection pool is closed"))
        AcquireReady h ->
            pure (Right h)
        AcquireOpenNew ->
            openForReservedSlot restore pool
        AcquireWait waiterVar -> do
            -- acquireHandle は mask 下で実行されている。threaded RTS の System.Timeout.timeout は
            -- タイマー登録自体が割り込み可能であるため、onException を timeout の外側に配置し、
            -- 外部キャンセル時・タイムアウト時 (Nothing) の双方で cancelWaiter を漏れなく 1 回実行する。
            let timeoutMs :: Int
                timeoutMs = poolAcquireTimeoutMsValue pool.acquireTimeoutMs

                timeoutMicros :: Int
                timeoutMicros = timeoutMs * 1000
            mGrant <- timeout timeoutMicros (takeMVar waiterVar) `onException` cancelWaiter pool waiterVar
            case mGrant of
                Nothing -> do
                    cancelWaiter pool waiterVar
                    pure (Left (StoragePoolTimeout timeoutMs))
                Just GrantClosed ->
                    pure (Left (SqliteOperationError "Storage connection pool is closed"))
                Just (GrantHandle h) ->
                    pure (Right h)
                Just GrantOpenSlot ->
                    openForReservedSlot restore pool

openForReservedSlot :: (forall x. IO x -> IO x) -> StoragePool -> IO (Either StorageError StorageHandle)
openForReservedSlot restore pool = do
    eHandle <- openConfiguredHandleWithRestore restore pool.config `onException` discardConnection pool Nothing
    case eHandle of
        Left err -> do
            discardConnection pool Nothing
            pure (Left err)
        Right handle ->
            pure (Right handle)

cancelWaiter :: StoragePool -> MVar WaiterGrant -> IO ()
cancelWaiter pool waiterVar = uninterruptibleMask_ $ do
    wasQueued <- modifyMVar pool.stateVar $ \ st ->
        let filtered :: Seq (MVar WaiterGrant)
            filtered = Seq.filter (/= waiterVar) st.waiters
        in  if Seq.length filtered < Seq.length st.waiters
                then pure (st { waiters = filtered }, True)
                else pure (st, False)
    unless wasQueued $ do
        -- 既に別スレッドが waiters から取り出して putMVar する直前/直後であるため、
        -- 渡された所有権を受領して漏れなく返却／破棄する。
        grant <- takeMVar waiterVar
        case grant of
            GrantClosed   -> pure ()
            GrantHandle h -> releaseConnection pool h
            GrantOpenSlot -> discardConnection pool Nothing

releaseConnection :: StoragePool -> StorageHandle -> IO ()
releaseConnection pool handle = uninterruptibleMask_ $ do
    mCloseAction <- modifyMVar pool.stateVar $ \ st ->
        if st.closed
            then pure (st { active = max 0 (st.active - 1) }, Just (closeHandleQuietly handle))
            else case st.waiters of
                w :<| ws ->
                    pure (st { waiters = ws }, Just (putMVar w (GrantHandle handle)))
                Empty ->
                    pure (st { idle = handle : st.idle, active = max 0 (st.active - 1) }, Nothing)
    fromMaybe (pure ()) mCloseAction

discardConnection :: StoragePool -> Maybe StorageHandle -> IO ()
discardConnection pool mHandle = uninterruptibleMask_ $ do
    forM_ mHandle closeHandleQuietly
    mWake <- modifyMVar pool.stateVar $ \ st ->
        if st.closed
            then pure (st { active = max 0 (st.active - 1) }, Nothing)
            else case st.waiters of
                w :<| ws ->
                    pure (st { waiters = ws }, Just (putMVar w GrantOpenSlot))
                Empty ->
                    pure (st { active = max 0 (st.active - 1) }, Nothing)
    fromMaybe (pure ()) mWake

openConfiguredHandleWithRestore ::
       (forall x. IO x -> IO x)
    -> StorageConfig
    -> IO (Either StorageError StorageHandle)
openConfiguredHandleWithRestore restore cfg = catchSqliteErrors $ do
    (dbTargetStr, existedBefore) <- restore (prepareTargetPath cfg.target)
    conn <- SQLite.open dbTargetStr
    unless existedBefore $
        restore (setOwnerOnlyFileMode dbTargetStr) `onException` closeConnQuietly conn
    eRes <- restore (initConn conn) `onException` closeConnQuietly conn
    case eRes of
        Left err -> do
            closeConnQuietly conn
            pure (Left err)
        Right handle ->
            pure (Right handle)
  where
    initConn :: SQLite.Connection -> IO (Either StorageError StorageHandle)
    initConn conn = do
        eConfigured <- configureConnection cfg conn
        case eConfigured of
            Left err -> pure (Left err)
            Right () -> do
                eInitialized <- initializeSchema conn
                case eInitialized of
                    Left err -> pure (Left err)
                    Right () -> pure $ Right StorageHandle
                        { connection = conn
                        , quotas     = cfg.quotas
                        }

closeHandleQuietly :: StorageHandle -> IO ()
closeHandleQuietly handle = closeConnQuietly handle.connection

closeConnQuietly :: SQLite.Connection -> IO ()
closeConnQuietly conn =
    SQLite.close conn `catch` (\ (_ :: SomeException) -> pure ())
