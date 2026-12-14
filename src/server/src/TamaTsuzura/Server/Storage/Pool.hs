{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Pool
    ( -- * プールサイズ設定
      PoolSize
    , minPoolSize
    , maxPoolSize
    , defaultPoolSize
    , mkPoolSize
    , poolSizeValue
      -- * SQLite 接続プール
    , StoragePool
    , PoolMetrics(..)
    , newStoragePool
    , closeStoragePool
    , withStoragePool
    , withPooledConnection
    , withPooledRequestStorage
    , inspectPoolMetrics
    ) where

import           Control.Concurrent.MVar             (MVar, modifyMVar, newEmptyMVar, newMVar, putMVar, readMVar, takeMVar)
import           Control.Exception                   (SomeException, catch, finally, mask, onException, uninterruptibleMask_)
import           Control.Monad                       (forM_, unless)
import           Data.IORef                          (atomicModifyIORef', newIORef, readIORef, writeIORef)
import           Data.Maybe                          (fromMaybe)
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import qualified Database.SQLite.Simple              as SQLite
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
    , waiters :: ![MVar WaiterGrant]
    }

-- | Warp 常駐サーバ向けの SQLite 接続プール。
-- 接続ごとの PRAGMA 適用およびスキーマ初期化の繰り返しオーバーヘッドを削減し、
-- 並行リクエスト数を上限内に制御する。例外発生時は当該接続を破棄して汚染接続の再利用を防ぐ。
-- またインメモリ DB ('StorageMemory') では実効上限を 1 に固定し、単一 DB を安全に直列共有する。
data StoragePool = StoragePool
    { config       :: !StorageConfig
    , effectiveMax :: !Int
    , stateVar     :: !(MVar PoolState)
    }

-- | SQLite 接続プールを初期化し、起動時に 1 本のウォーム接続を開いて PRAGMA 設定・
-- スキーマ初期化を完了した状態でプールを作成する。
-- 初期化失敗時は即座に 'Left' を返し、接続リークを残さない。
newStoragePool :: PoolSize -> StorageConfig -> IO (Either StorageError StoragePool)
newStoragePool poolSz cfg =
    mask $ \ restore -> newStoragePoolWithRestore restore poolSz cfg

newStoragePoolWithRestore ::
       (forall x. IO x -> IO x)
    -> PoolSize
    -> StorageConfig
    -> IO (Either StorageError StoragePool)
newStoragePoolWithRestore restore poolSz cfg = do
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
                , waiters = []
                }
            pure $ Right StoragePool
                { config       = cfg
                , effectiveMax = cap
                , stateVar     = stVar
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
                , waiters = []
                }
            , (st.idle, st.waiters)
            )
    forM_ waitingVars (`putMVar` GrantClosed)
    forM_ idleHandles closeHandleQuietly

-- | 'StoragePool' のライフサイクルを 'bracket' で管理してアクションを実行する。
-- 終了時 (正常・例外問わず) にすべてのアイドル接続を確実に閉じる。
withStoragePool ::
       PoolSize
    -> StorageConfig
    -> (StoragePool -> IO (Either StorageError a))
    -> IO (Either StorageError a)
withStoragePool poolSz cfg action =
    mask $ \ restore -> do
        ePool <- newStoragePoolWithRestore restore poolSz cfg
        case ePool of
            Left err   -> pure (Left err)
            Right pool -> restore (action pool) `finally` closeStoragePool pool

-- | プールから 1 本の 'StorageHandle' を借り出してアクションを実行し、
-- 正常終了時はプールへ返却、例外発生時は接続を破棄してクローズする。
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
                releaseConnection pool handle
                pure res

-- | 1 HTTP リクエストのスコープで接続プール経由の遅延取得型 'StorageRunner' を提供する。
-- DB を参照しないリクエストではプールから一切接続を借り出さず、
-- 初回 DB アクセス時のみ 1 本借り出して同一リクエスト内で再利用する。
-- リクエスト正常完了時は接続をプールへ返却し、例外中断時は接続を破棄して閉じる。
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

        runner :: StorageRunner
        runner = StorageRunner $ \ action -> do
            mExisting <- readIORef handleRef
            case mExisting of
                Just handle -> action handle
                Nothing -> do
                    eHandle <- checkoutAndCache
                    case eHandle of
                        Left err     -> pure (Left err)
                        Right handle -> action handle
    mask $ \ restore -> do
        res <- restore (body runner) `onException` discardIfHeld
        releaseIfHeld
        pure res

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
                        pure (st { waiters = st.waiters <> [waiterVar] }, AcquireWait waiterVar)
    case decision of
        AcquireClosed ->
            pure (Left (SqliteOperationError "Storage connection pool is closed"))
        AcquireReady h ->
            pure (Right h)
        AcquireOpenNew ->
            openForReservedSlot restore pool
        AcquireWait waiterVar -> do
            -- acquireHandle は mask 下で実行されており、takeMVar はブロック中のみ非同期例外で
            -- 割り込み可能かつ値取得後はマスク状態を維持するため、restore で包まずに
            -- 取得直後〜返却間のデッドロック／ハンドルリーク窓を完全に排除する。
            grant <- takeMVar waiterVar `onException` cancelWaiter pool waiterVar
            case grant of
                GrantClosed    -> pure (Left (SqliteOperationError "Storage connection pool is closed"))
                GrantHandle h  -> pure (Right h)
                GrantOpenSlot  -> openForReservedSlot restore pool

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
        if waiterVar `elem` st.waiters
            then pure (st { waiters = filter (/= waiterVar) st.waiters }, True)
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
                w : ws ->
                    pure (st { waiters = ws }, Just (putMVar w (GrantHandle handle)))
                [] ->
                    pure (st { idle = handle : st.idle, active = max 0 (st.active - 1) }, Nothing)
    fromMaybe (pure ()) mCloseAction

discardConnection :: StoragePool -> Maybe StorageHandle -> IO ()
discardConnection pool mHandle = uninterruptibleMask_ $ do
    forM_ mHandle closeHandleQuietly
    mWake <- modifyMVar pool.stateVar $ \ st ->
        if st.closed
            then pure (st { active = max 0 (st.active - 1) }, Nothing)
            else case st.waiters of
                w : ws ->
                    pure (st { waiters = ws }, Just (putMVar w GrantOpenSlot))
                [] ->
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
