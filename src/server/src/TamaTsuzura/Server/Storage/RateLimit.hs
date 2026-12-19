{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE TupleSections         #-}

module TamaTsuzura.Server.Storage.RateLimit
    ( -- * 構造化レート制限キー・設定型 (M77 RF-DB-05)
      BackoffLimitKey(..)
    , BurstLimitKey(..)
    , BurstLimitSpec(..)
    , IpRateLimitReceipt(..)
      -- * 純粋な指数バックオフ計算
    , loginRateLimitBackoffSeconds
    , rateLimitBackoffSecondsWithThreshold
      -- * SQLite レート制限検査・予約・解除
    , checkLoginRateLimit
    , checkLoginRateLimitAt
    , checkRateLimits
    , checkRateLimitsAt
    , reserveRateLimits
    , reserveRateLimitsAt
    , reserveAuthLimits
    , reserveAuthLimitsAt
    , releaseRateLimitSuccess
    , releaseRateLimitSuccessAt
    , releaseAuthSuccess
    , releaseAuthSuccessAt
    , recordLoginFailure
    , recordLoginFailureAt
    , recordRateLimitFailureWithThreshold
    , recordRateLimitFailureWithThresholdAt
    , clearLoginRateLimit
    , unlockUserRateLimits
    , unlockIpRateLimits
    , unlockIpRateLimitsWithPrefix
    , deleteUserRateLimitsInTx
    , purgeExpiredRateLimits
    , purgeExpiredRateLimitsAt
    ) where

import           Control.Monad                    (forM_)
import           Data.Int                         (Int64)
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import           Database.SQLite.Simple           (FromRow(..), field)
import           TamaTsuzura.Common.Auth          (Username)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (StorageError)
import           TamaTsuzura.Server.Storage.IpCidr
    ( Ipv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , resolveUnlockIpTargets
    )
import           TamaTsuzura.Server.Storage.Time
    ( truncateToMicros
    , unixMicrosToUtcTime
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txChanges
    , txExecute
    , txLiftEither
    , txQueryOptional
    )

-- | 指数バックオフ失敗累積レート制限 (@auth_backoff_limits@) の型安全キー (M77 RF-DB-05)。
-- 生文字列キーの暗黙共有と @substr/instr@ フルスキャンを廃止し、構造化列
-- @(kind, username, ip_bucket, token_hash)@ へ 1 対 1 で写像する。
data BackoffLimitKey
    = LoginUserIp !Text !Text
      -- ^ ログイン試行 (username, ipBucket)
    | LoginIpOnly !Text
      -- ^ ログイン IP スプレー対策 (ipBucket)
    | LoginUserOnly !Text
      -- ^ ログイン IP 分散総当たり対策 (username)
    | RegisterIpOnly !Text
      -- ^ 新規登録 IP スパム対策 (ipBucket)
    | PwChangeUserIp !Text !Text
      -- ^ パスワード変更 (username, ipBucket)
    | PwChangeUserOnly !Text
      -- ^ パスワード変更 IP 分散対策 (username)
    | DeleteAccountUserIp !Text !Text
      -- ^ アカウント削除 (username, ipBucket)
    | DeleteAccountUserOnly !Text
      -- ^ アカウント削除 IP 分散対策 (username)
    | ShareUnlockTokenIp !Text !Text
      -- ^ 公開共有パスコード解除 (tokenHash, ipBucket)
    | ShareUnlockIpOnly !Text
      -- ^ 公開共有パスコード解除 IP 単位 (ipBucket)
    | ShareUnlockTokenOnly !Text
      -- ^ 公開共有パスコード解除トークン単位 (tokenHash)
    deriving (Eq, Ord, Show)

-- | 成功時にもリセットされない固定窓バースト制限 (@auth_burst_limits@) の型安全キー (M77 RF-DB-05)。
data BurstLimitKey
    = Argon2IpBurst !Text
      -- ^ Argon2id 計算 IP バケット単位バースト (ipBucket)
    | Argon2UserBurst !Text
      -- ^ Argon2id 計算ユーザー単位バースト (username)
    | Argon2ShareBurst !Text
      -- ^ Argon2id 計算共有トークン単位バースト (tokenHash)
    deriving (Eq, Ord, Show)

-- | 成功時にもリセットされない固定窓バースト制限 (Argon2id 実行スロットリング等) の仕様。
data BurstLimitSpec = BurstLimitSpec
    { burstKey      :: !BurstLimitKey
      -- ^ @auth_burst_limits@ の構造化キー
    , maxRequests   :: !Int
      -- ^ ウィンドウ内に許可する最大実行回数 (1 以上)
    , windowSeconds :: !Int
      -- ^ 固定ウィンドウ幅 (秒、1 以上)
    } deriving (Eq, Show)

-- | ログイン事前予約時に記録した IP レート制限キーのスナップショット。
data IpRateLimitReceipt = IpRateLimitReceipt
    { ipKey              :: !BackoffLimitKey
      -- ^ 予約対象となった IP 単独バックオフキー ('LoginIpOnly' / 'ShareUnlockIpOnly')
    , threshold          :: !Int
      -- ^ 当該 IP キーのロック発動閾値
    , previousUpdatedAt  :: !(Maybe UTCTime)
      -- ^ 本予約の直前に記録されていた @updated_at@ (新規行だった場合は 'Nothing')
    , writtenUpdatedAt   :: !UTCTime
      -- ^ 本予約が書き込んだ @updated_at@
    , writtenLockedUntil :: !UTCTime
      -- ^ 本予約が書き込んだ @locked_until@
    } deriving (Eq, Show)

data KeyColumns = KeyColumns
    { colKind      :: !Text
    , colUsername  :: !Text
    , colIpBucket  :: !Text
    , colTokenHash :: !Text
    }

data BackoffDbRow = BackoffDbRow
    { failureCount :: !Int
    , lockedUntil  :: !Int64
    , updatedAt    :: !Int64
    }

instance FromRow BackoffDbRow where
    fromRow = BackoffDbRow <$> field <*> field <*> field

data BurstDbRow = BurstDbRow
    { requestCount    :: !Int
    , windowStartedAt :: !Int64
    }

instance FromRow BurstDbRow where
    fromRow = BurstDbRow <$> field <*> field

backoffKeyColumns :: BackoffLimitKey -> KeyColumns
backoffKeyColumns key = case key of
    LoginUserIp u ip         -> KeyColumns "login_user_ip" u ip ""
    LoginIpOnly ip           -> KeyColumns "login_ip" "" ip ""
    LoginUserOnly u          -> KeyColumns "login_user" u "" ""
    RegisterIpOnly ip        -> KeyColumns "register_ip" "" ip ""
    PwChangeUserIp u ip      -> KeyColumns "pwchange_user_ip" u ip ""
    PwChangeUserOnly u       -> KeyColumns "pwchange_user" u "" ""
    DeleteAccountUserIp u ip -> KeyColumns "delacct_user_ip" u ip ""
    DeleteAccountUserOnly u  -> KeyColumns "delacct_user" u "" ""
    ShareUnlockTokenIp t ip  -> KeyColumns "share_unlock_token_ip" "" ip t
    ShareUnlockIpOnly ip     -> KeyColumns "share_unlock_ip" "" ip ""
    ShareUnlockTokenOnly t   -> KeyColumns "share_unlock_token" "" "" t

burstKeyColumns :: BurstLimitKey -> KeyColumns
burstKeyColumns key = case key of
    Argon2IpBurst ip   -> KeyColumns "argon2_ip" "" ip ""
    Argon2UserBurst u  -> KeyColumns "argon2_user" u "" ""
    Argon2ShareBurst t -> KeyColumns "argon2_share" "" "" t

-- | 連続ログイン失敗回数に対する指数バックオフ待機時間 (秒) を返す純粋関数。
loginRateLimitBackoffSeconds :: Int -> Int
loginRateLimitBackoffSeconds = rateLimitBackoffSecondsWithThreshold 5

-- | 任意の閾値 (1 以上) に対する指数バックオフ待機時間 (秒) を返す純粋関数。
rateLimitBackoffSecondsWithThreshold :: Int -> Int -> Int
rateLimitBackoffSecondsWithThreshold rawThreshold failures =
    let threshold :: Int
        threshold = max 1 rawThreshold
    in  if failures < threshold
            then 0
            else
                let exponentVal :: Int
                    exponentVal = min 6 (failures - threshold)
                in  min 900 (15 * (2 ^ exponentVal))

-- | 現在時刻で複数レート制限キーのロック状態を単一読み取りトランザクションで確認する。
checkRateLimits :: StorageHandle -> [BackoffLimitKey] -> IO (Either StorageError (Maybe Int))
checkRateLimits handle keys = do
    now <- getCurrentTime
    checkRateLimitsAt handle keys now

-- | 明示的な現在時刻で複数レート制限キーのロック状態を確認する (決定論テスト向け)。
checkRateLimitsAt :: StorageHandle -> [BackoffLimitKey] -> UTCTime -> IO (Either StorageError (Maybe Int))
checkRateLimitsAt _      []   _   = pure (Right Nothing)
checkRateLimitsAt handle keys now =
    runReadTx handle $ do
        rows <- traverse fetchBackoffRowInTx keys
        txLiftEither (computeMaxBackoffRemain (truncateToMicros now) rows)

-- | 現在時刻で指定キーのログインレート制限ロック状態を確認する。
checkLoginRateLimit :: StorageHandle -> BackoffLimitKey -> IO (Either StorageError (Maybe Int))
checkLoginRateLimit handle rateKey = do
    now <- getCurrentTime
    checkLoginRateLimitAt handle rateKey now

-- | 明示的な現在時刻で指定キーのログインレート制限ロック状態を確認する (決定論テスト向け)。
checkLoginRateLimitAt :: StorageHandle -> BackoffLimitKey -> UTCTime -> IO (Either StorageError (Maybe Int))
checkLoginRateLimitAt handle rateKey = checkRateLimitsAt handle [rateKey]

-- | ログイン失敗を記録し、最新の連続失敗回数と指数バックオフを SQLite へ永続化する。
recordLoginFailure :: StorageHandle -> BackoffLimitKey -> IO (Either StorageError Int)
recordLoginFailure handle = recordRateLimitFailureWithThreshold handle 5

-- | 明示的な現在時刻でログイン失敗を記録する (決定論テスト向け)。
recordLoginFailureAt :: StorageHandle -> BackoffLimitKey -> UTCTime -> IO (Either StorageError Int)
recordLoginFailureAt handle = recordRateLimitFailureWithThresholdAt handle 5

-- | 任意の閾値を用いて指定キーのレート制限失敗カウンタを加算し、適用されたバックオフ秒数を返す。
recordRateLimitFailureWithThreshold :: StorageHandle -> Int -> BackoffLimitKey -> IO (Either StorageError Int)
recordRateLimitFailureWithThreshold handle threshold rateKey = do
    now <- getCurrentTime
    recordRateLimitFailureWithThresholdAt handle threshold rateKey now

-- | 明示的な現在時刻と任意の閾値でレート制限失敗を記録する (決定論テスト向け)。
recordRateLimitFailureWithThresholdAt ::
       StorageHandle
    -> Int
    -> BackoffLimitKey
    -> UTCTime
    -> IO (Either StorageError Int)
recordRateLimitFailureWithThresholdAt handle threshold rateKey now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            _ <- purgeStaleRateLimitsInTx nowTrunc
            mRow <- fetchBackoffRowInTx rateKey
            let nextCount :: Int
                nextCount = maybe 1 ((+ 1) . (.failureCount)) mRow

                backoffSec :: Int
                backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

                lockedUntil :: UTCTime
                lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
            upsertBackoffRowInTx rateKey nextCount lockedUntil nowTrunc
            pure backoffSec

-- | ログイン検証実行前に複数レート制限キーのロック判定と失敗枠の原子的予約を行う。
reserveRateLimits :: StorageHandle -> [(BackoffLimitKey, Int)] -> IO (Either StorageError (Maybe Int))
reserveRateLimits handle keyThresholds = do
    now <- getCurrentTime
    reserveRateLimitsAt handle keyThresholds now

-- | 明示的な現在時刻で複数レート制限キーのロック判定と枠予約を原子的に行う (決定論テスト向け)。
reserveRateLimitsAt :: StorageHandle -> [(BackoffLimitKey, Int)] -> UTCTime -> IO (Either StorageError (Maybe Int))
reserveRateLimitsAt _      []            _   = pure (Right Nothing)
reserveRateLimitsAt handle keyThresholds now =
    fmap (either Just (const Nothing)) <$> reserveAuthLimitsAt handle keyThresholds [] Nothing now

-- | 認証検証実行前に、失敗バックオフキー群と固定窓バースト制限キー群を原子的に 1 パスで検査・予約する。
reserveAuthLimits ::
       StorageHandle
    -> [(BackoffLimitKey, Int)]
    -> [BurstLimitSpec]
    -> Maybe BackoffLimitKey
    -> IO (Either StorageError (Either Int (Maybe IpRateLimitReceipt)))
reserveAuthLimits handle failureKeys burstSpecs mTrackIpKey = do
    now <- getCurrentTime
    reserveAuthLimitsAt handle failureKeys burstSpecs mTrackIpKey now

-- | 明示的な現在時刻で失敗バックオフ＋固定窓バースト制限を 1 パスで検査・予約する (二重 SELECT 廃止、M77 RF-DB-05)。
reserveAuthLimitsAt ::
       StorageHandle
    -> [(BackoffLimitKey, Int)]
    -> [BurstLimitSpec]
    -> Maybe BackoffLimitKey
    -> UTCTime
    -> IO (Either StorageError (Either Int (Maybe IpRateLimitReceipt)))
reserveAuthLimitsAt _ [] [] _ _ = pure (Right (Right Nothing))
reserveAuthLimitsAt handle failureKeys burstSpecs mTrackIpKey now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            _ <- purgeStaleRateLimitsInTx nowTrunc
            -- 1 パス読取: 全バックオフキー・全バーストキーを 1 回ずつだけ取得してロック検査と更新に再利用する
            fetchedBackoffs <- traverse (\ (k, th) -> (k, th,) <$> fetchBackoffRowInTx k) failureKeys
            fetchedBursts   <- traverse (\ spec -> (spec,) <$> fetchBurstRowInTx spec.burstKey) burstSpecs
            mBackoffRemain  <- txLiftEither (computeMaxBackoffRemain nowTrunc (map (\ (_, _, r) -> r) fetchedBackoffs))
            mTotalRemain    <- txLiftEither (computeMaxBurstRemain nowTrunc mBackoffRemain fetchedBursts)
            case mTotalRemain of
                Just remain -> pure (Left remain)
                Nothing -> do
                    mReceipt <- writeReservedBackoffs nowTrunc fetchedBackoffs
                    forM_ fetchedBursts (writeReservedBurst nowTrunc)
                    pure (Right mReceipt)
  where
    writeReservedBackoffs ::
           UTCTime
        -> [(BackoffLimitKey, Int, Maybe BackoffDbRow)]
        -> StorageTx 'ReadWrite (Maybe IpRateLimitReceipt)
    writeReservedBackoffs _        [] = pure Nothing
    writeReservedBackoffs nowTrunc ((rateKey, threshold, mRow) : rest) = do
        (prevCnt, mPrevUpdated) <- case mRow of
            Nothing -> pure (0 :: Int, Nothing)
            Just row -> do
                prevUpd <- txLiftEither (unixMicrosToUtcTime row.updatedAt)
                pure (row.failureCount, Just prevUpd)
        let nextCount :: Int
            nextCount = prevCnt + 1

            backoffSec :: Int
            backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

            lockedUntil :: UTCTime
            lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
        upsertBackoffRowInTx rateKey nextCount lockedUntil nowTrunc
        restReceipt <- writeReservedBackoffs nowTrunc rest
        if mTrackIpKey == Just rateKey
            then pure $ Just IpRateLimitReceipt
                { ipKey              = rateKey
                , threshold          = threshold
                , previousUpdatedAt  = mPrevUpdated
                , writtenUpdatedAt   = nowTrunc
                , writtenLockedUntil = lockedUntil
                }
            else pure restReceipt

    writeReservedBurst :: UTCTime -> (BurstLimitSpec, Maybe BurstDbRow) -> StorageTx 'ReadWrite ()
    writeReservedBurst nowTrunc (spec, mRow) = do
        let winSecs :: NominalDiffTime
            winSecs = fromIntegral (max 1 spec.windowSeconds)
        (nextCnt, nextWinStart, nextWinEnd) <- case mRow of
            Nothing ->
                pure (1 :: Int, nowTrunc, addUTCTime winSecs nowTrunc)
            Just row -> do
                winStart <- txLiftEither (unixMicrosToUtcTime row.windowStartedAt)
                let winEnd :: UTCTime
                    winEnd = addUTCTime winSecs winStart
                if winEnd > nowTrunc
                    then pure (row.requestCount + 1, winStart, winEnd)
                    else pure (1, nowTrunc, addUTCTime winSecs nowTrunc)
        upsertBurstRowInTx spec.burstKey nextCnt nextWinStart nextWinEnd

-- | ログイン成功時にユーザー別レート制限キーを削除し、IP レート制限キーの事前予約カウントを 1 減算する。
releaseRateLimitSuccess :: StorageHandle -> BackoffLimitKey -> BackoffLimitKey -> IO (Either StorageError ())
releaseRateLimitSuccess handle userIpKey ipOnlyKey = do
    now <- getCurrentTime
    releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now

-- | 明示的な現在時刻でログイン成功時のレート制限予約解除を行う (決定論テスト向け)。
releaseRateLimitSuccessAt :: StorageHandle -> BackoffLimitKey -> BackoffLimitKey -> UTCTime -> IO (Either StorageError ())
releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now =
    let nowUs :: Int64
        nowUs = utcTimeToUnixMicros now
    in  runImmediateTx handle $ do
            deleteBackoffRowInTx userIpKey
            mRow <- fetchBackoffRowInTx ipOnlyKey
            case mRow of
                Nothing -> pure ()
                Just row
                    | row.failureCount <= 1 ->
                        deleteBackoffRowInTx ipOnlyKey
                    | otherwise ->
                        let cols :: KeyColumns
                            cols = backoffKeyColumns ipOnlyKey
                        in  txExecute
                                "UPDATE auth_backoff_limits\
                                \ SET failure_count = ?, locked_until = ?\
                                \ WHERE kind = ? AND username = ? AND ip_bucket = ? AND token_hash = ?"
                                ( row.failureCount - 1
                                , nowUs
                                , cols.colKind
                                , cols.colUsername
                                , cols.colIpBucket
                                , cols.colTokenHash
                                )

-- | 認証成功時に指定された失敗キー群を削除し、IP レート制限キーを安全にロールバックする。
releaseAuthSuccess ::
       StorageHandle
    -> [BackoffLimitKey]
    -> Maybe IpRateLimitReceipt
    -> IO (Either StorageError ())
releaseAuthSuccess handle keysToClear mIpReceipt = do
    now <- getCurrentTime
    releaseAuthSuccessAt handle keysToClear mIpReceipt now

-- | 明示的な現在時刻で 'releaseAuthSuccess' を実行する (決定論テスト向け)。
releaseAuthSuccessAt ::
       StorageHandle
    -> [BackoffLimitKey]
    -> Maybe IpRateLimitReceipt
    -> UTCTime
    -> IO (Either StorageError ())
releaseAuthSuccessAt handle keysToClear mIpReceipt now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            forM_ keysToClear deleteBackoffRowInTx
            case mIpReceipt of
                Nothing -> pure ()
                Just receipt -> do
                    mRow <- fetchBackoffRowInTx receipt.ipKey
                    case mRow of
                        Nothing -> pure ()
                        Just row -> do
                            curLocked  <- txLiftEither (unixMicrosToUtcTime row.lockedUntil)
                            curUpdated <- txLiftEither (unixMicrosToUtcTime row.updatedAt)
                            if row.failureCount <= 1
                                then deleteBackoffRowInTx receipt.ipKey
                                else do
                                    let nextCnt :: Int
                                        nextCnt = row.failureCount - 1

                                        nextLocked :: UTCTime
                                        nextLocked
                                            | nextCnt >= receipt.threshold && curLocked > receipt.writtenLockedUntil =
                                                curLocked
                                            | otherwise =
                                                nowTrunc

                                        nextUpdated :: UTCTime
                                        nextUpdated
                                            | curUpdated == receipt.writtenUpdatedAt =
                                                fromMaybe curUpdated receipt.previousUpdatedAt
                                            | otherwise =
                                                curUpdated
                                    upsertBackoffRowInTx receipt.ipKey nextCnt nextLocked nextUpdated

-- | 指定 IP アドレスに紐づくすべてのレート制限レコードを既定 IPv6 プレフィックス (@/64@) で削除する。
unlockIpRateLimits :: StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimits = unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits

-- | 指定 IP アドレスに紐づくすべてのバックオフ／バースト制限レコードを
-- @ip_bucket@ 専用インデックス経由で削除する (フルスキャン撤廃、M77 RF-DB-05)。
unlockIpRateLimitsWithPrefix :: Ipv6RateLimitPrefixBits -> StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimitsWithPrefix prefixBits handle rawIp =
    let targets :: [Text]
        targets = resolveUnlockIpTargets prefixBits rawIp
    in  if null targets
            then pure (Right 0)
            else runImmediateTx handle (sum <$> mapM deleteIpTargetInTx targets)
  where
    deleteIpTargetInTx :: Text -> StorageTx 'ReadWrite Int
    deleteIpTargetInTx target = do
        txExecute "DELETE FROM auth_backoff_limits WHERE ip_bucket = ? AND ip_bucket <> ''" [target]
        c1 <- txChanges
        txExecute "DELETE FROM auth_burst_limits WHERE ip_bucket = ? AND ip_bucket <> ''" [target]
        c2 <- txChanges
        pure (c1 + c2)

-- | ログイン成功時に指定キーの失敗カウンタ・ロック状態をクリアする。
clearLoginRateLimit :: StorageHandle -> BackoffLimitKey -> IO (Either StorageError ())
clearLoginRateLimit handle rateKey =
    runImmediateTx handle (deleteBackoffRowInTx rateKey)

-- | 指定ユーザー名に紐づくすべてのバックオフ／バースト制限レコードを削除する。
unlockUserRateLimits :: StorageHandle -> Username -> IO (Either StorageError Int)
unlockUserRateLimits handle uname =
    runImmediateTx handle (deleteUserRateLimitsInTx (toText uname))

-- | 既存書き込みトランザクション内で指定ユーザー名に紐づくすべてのレート制限レコードを
-- @username@ 専用インデックス経由で削除し、削除件数を返す (M77 RF-DB-05)。
deleteUserRateLimitsInTx :: Text -> StorageTx 'ReadWrite Int
deleteUserRateLimitsInTx unameText = do
    txExecute "DELETE FROM auth_backoff_limits WHERE username = ? AND username <> ''" [unameText]
    c1 <- txChanges
    txExecute "DELETE FROM auth_burst_limits WHERE username = ? AND username <> ''" [unameText]
    c2 <- txChanges
    pure (c1 + c2)

-- | ロック期限切れかつ 24 時間以上更新されていないバックオフ行、およびウィンドウ終了済みバースト行を一括削除する。
purgeExpiredRateLimits :: StorageHandle -> IO (Either StorageError Int)
purgeExpiredRateLimits handle = do
    now <- getCurrentTime
    purgeExpiredRateLimitsAt handle now

-- | 明示的な現在時刻で古い期限切れレート制限レコードを一括削除する (決定論テスト向け)。
purgeExpiredRateLimitsAt :: StorageHandle -> UTCTime -> IO (Either StorageError Int)
purgeExpiredRateLimitsAt handle now =
    runImmediateTx handle (purgeStaleRateLimitsInTx (truncateToMicros now))

purgeStaleRateLimitsInTx :: UTCTime -> StorageTx 'ReadWrite Int
purgeStaleRateLimitsInTx nowTrunc = do
    let staleCutoffUs :: Int64
        staleCutoffUs = utcTimeToUnixMicros (addUTCTime (-86400) nowTrunc)

        nowUs :: Int64
        nowUs = utcTimeToUnixMicros nowTrunc
    txExecute
        "DELETE FROM auth_backoff_limits WHERE updated_at < ? AND locked_until <= ?"
        (staleCutoffUs, nowUs)
    c1 <- txChanges
    txExecute
        "DELETE FROM auth_burst_limits WHERE window_ends_at <= ?"
        [nowUs]
    c2 <- txChanges
    pure (c1 + c2)

fetchBackoffRowInTx :: BackoffLimitKey -> StorageTx m (Maybe BackoffDbRow)
fetchBackoffRowInTx key =
    let cols :: KeyColumns
        cols = backoffKeyColumns key
    in  txQueryOptional
            ("auth_backoff_limits key: " <> cols.colKind)
            "SELECT failure_count, locked_until, updated_at\
            \ FROM auth_backoff_limits\
            \ WHERE kind = ? AND username = ? AND ip_bucket = ? AND token_hash = ?"
            (cols.colKind, cols.colUsername, cols.colIpBucket, cols.colTokenHash)

fetchBurstRowInTx :: BurstLimitKey -> StorageTx m (Maybe BurstDbRow)
fetchBurstRowInTx key =
    let cols :: KeyColumns
        cols = burstKeyColumns key
    in  txQueryOptional
            ("auth_burst_limits key: " <> cols.colKind)
            "SELECT request_count, window_started_at\
            \ FROM auth_burst_limits\
            \ WHERE kind = ? AND username = ? AND ip_bucket = ? AND token_hash = ?"
            (cols.colKind, cols.colUsername, cols.colIpBucket, cols.colTokenHash)

upsertBackoffRowInTx :: BackoffLimitKey -> Int -> UTCTime -> UTCTime -> StorageTx 'ReadWrite ()
upsertBackoffRowInTx key nextCount lockedUntil updatedAt =
    let cols :: KeyColumns
        cols = backoffKeyColumns key
    in  txExecute
            "INSERT INTO auth_backoff_limits (kind, username, ip_bucket, token_hash, failure_count, locked_until, updated_at)\
            \ VALUES (?, ?, ?, ?, ?, ?, ?)\
            \ ON CONFLICT(kind, username, ip_bucket, token_hash) DO UPDATE SET\
            \   failure_count = excluded.failure_count,\
            \   locked_until  = excluded.locked_until,\
            \   updated_at    = excluded.updated_at"
            ( cols.colKind
            , cols.colUsername
            , cols.colIpBucket
            , cols.colTokenHash
            , nextCount
            , utcTimeToUnixMicros lockedUntil
            , utcTimeToUnixMicros updatedAt
            )

upsertBurstRowInTx :: BurstLimitKey -> Int -> UTCTime -> UTCTime -> StorageTx 'ReadWrite ()
upsertBurstRowInTx key nextCount winStart winEnd =
    let cols :: KeyColumns
        cols = burstKeyColumns key
    in  txExecute
            "INSERT INTO auth_burst_limits (kind, username, ip_bucket, token_hash, request_count, window_started_at, window_ends_at)\
            \ VALUES (?, ?, ?, ?, ?, ?, ?)\
            \ ON CONFLICT(kind, username, ip_bucket, token_hash) DO UPDATE SET\
            \   request_count     = excluded.request_count,\
            \   window_started_at = excluded.window_started_at,\
            \   window_ends_at    = excluded.window_ends_at"
            ( cols.colKind
            , cols.colUsername
            , cols.colIpBucket
            , cols.colTokenHash
            , nextCount
            , utcTimeToUnixMicros winStart
            , utcTimeToUnixMicros winEnd
            )

deleteBackoffRowInTx :: BackoffLimitKey -> StorageTx 'ReadWrite ()
deleteBackoffRowInTx key =
    let cols :: KeyColumns
        cols = backoffKeyColumns key
    in  txExecute
            "DELETE FROM auth_backoff_limits\
            \ WHERE kind = ? AND username = ? AND ip_bucket = ? AND token_hash = ?"
            (cols.colKind, cols.colUsername, cols.colIpBucket, cols.colTokenHash)

computeMaxBackoffRemain :: UTCTime -> [Maybe BackoffDbRow] -> Either StorageError (Maybe Int)
computeMaxBackoffRemain now = go Nothing
  where
    go :: Maybe Int -> [Maybe BackoffDbRow] -> Either StorageError (Maybe Int)
    go acc []             = Right acc
    go acc (Nothing : rs) = go acc rs
    go acc (Just row : rs) = do
        lockedUntil <- unixMicrosToUtcTime row.lockedUntil
        if lockedUntil > now
            then
                let remaining :: Int
                    remaining = max 1 (ceiling (diffUTCTime lockedUntil now))
                in  go (Just (maybe remaining (max remaining) acc)) rs
            else go acc rs

computeMaxBurstRemain ::
       UTCTime
    -> Maybe Int
    -> [(BurstLimitSpec, Maybe BurstDbRow)]
    -> Either StorageError (Maybe Int)
computeMaxBurstRemain now = go
  where
    go :: Maybe Int -> [(BurstLimitSpec, Maybe BurstDbRow)] -> Either StorageError (Maybe Int)
    go acc [] = Right acc
    go acc ((_, Nothing) : rs) = go acc rs
    go acc ((spec, Just row) : rs) = do
        winStart <- unixMicrosToUtcTime row.windowStartedAt
        let winEnd :: UTCTime
            winEnd = addUTCTime (fromIntegral (max 1 spec.windowSeconds)) winStart
        if winEnd > now && row.requestCount >= max 1 spec.maxRequests
            then
                let remaining :: Int
                    remaining = max 1 (ceiling (diffUTCTime winEnd now))
                in  go (Just (maybe remaining (max remaining) acc)) rs
            else go acc rs
