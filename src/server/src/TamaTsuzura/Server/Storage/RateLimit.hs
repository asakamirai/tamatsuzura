{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.RateLimit
    ( -- * レート制限データ型
      BurstLimitSpec(..)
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

import           Control.Monad                    (foldM, forM_)
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Auth          (Username)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (StorageError)
import           TamaTsuzura.Server.Storage.IpCidr
    ( Ipv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , resolveUnlockIpTargets
    )
import           TamaTsuzura.Server.Storage.Time  (formatSqliteUtcTime, parseSqliteUtcTime, truncateToMicros)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txChanges
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryOptional
    )

data RateLimitCountUpdatedRow = RateLimitCountUpdatedRow
    { failureCount :: !Int
    , updatedAt    :: !Text
    }

instance FromRow RateLimitCountUpdatedRow where
    fromRow = RateLimitCountUpdatedRow <$> field <*> field

data RateLimitFullRow = RateLimitFullRow
    { failureCount :: !Int
    , lockedUntil  :: !Text
    , updatedAt    :: !Text
    }

instance FromRow RateLimitFullRow where
    fromRow = RateLimitFullRow <$> field <*> field <*> field

-- | 成功時にもリセットされない固定窓バースト制限 (Argon2id 実行スロットリング等) の仕様。
data BurstLimitSpec = BurstLimitSpec
    { rateKey       :: !Text
      -- ^ @auth_rate_limits@ のキー名
    , maxRequests   :: !Int
      -- ^ ウィンドウ内に許可する最大実行回数 (1 以上)
    , windowSeconds :: !Int
      -- ^ 固定ウィンドウ幅 (秒、1 以上)
    } deriving (Eq, Show)

-- | ログイン事前予約時に記録した IP レート制限キーのスナップショット。
data IpRateLimitReceipt = IpRateLimitReceipt
    { ipKey              :: !Text
      -- ^ 予約対象となった IP レート制限キー (@login-ip:<bucket>@)
    , threshold          :: !Int
      -- ^ 当該 IP キーのロック発動閾値
    , previousUpdatedAt  :: !(Maybe UTCTime)
      -- ^ 本予約の直前に記録されていた @updated_at@ (新規行だった場合は 'Nothing')
    , writtenUpdatedAt   :: !UTCTime
      -- ^ 本予約が書き込んだ @updated_at@
    , writtenLockedUntil :: !UTCTime
      -- ^ 本予約が書き込んだ @locked_until@
    } deriving (Eq, Show)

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
checkRateLimits :: StorageHandle -> [Text] -> IO (Either StorageError (Maybe Int))
checkRateLimits handle keys = do
    now <- getCurrentTime
    checkRateLimitsAt handle keys now

-- | 明示的な現在時刻で複数レート制限キーのロック状態を確認する (決定論テスト向け)。
checkRateLimitsAt :: StorageHandle -> [Text] -> UTCTime -> IO (Either StorageError (Maybe Int))
checkRateLimitsAt _      []   _   = pure (Right Nothing)
checkRateLimitsAt handle keys now =
    runReadTx handle (checkFailureKeysLockedInTx now Nothing keys)

-- | 現在時刻で指定キーのログインレート制限ロック状態を確認する。
checkLoginRateLimit :: StorageHandle -> Text -> IO (Either StorageError (Maybe Int))
checkLoginRateLimit handle rateKey = do
    now <- getCurrentTime
    checkLoginRateLimitAt handle rateKey now

-- | 明示的な現在時刻で指定キーのログインレート制限ロック状態を確認する (決定論テスト向け)。
checkLoginRateLimitAt :: StorageHandle -> Text -> UTCTime -> IO (Either StorageError (Maybe Int))
checkLoginRateLimitAt handle rateKey = checkRateLimitsAt handle [rateKey]

-- | ログイン失敗を記録し、最新の連続失敗回数と指数バックオフを SQLite へ永続化する。
recordLoginFailure :: StorageHandle -> Text -> IO (Either StorageError Int)
recordLoginFailure handle = recordRateLimitFailureWithThreshold handle 5

-- | 明示的な現在時刻でログイン失敗を記録する (決定論テスト向け)。
recordLoginFailureAt :: StorageHandle -> Text -> UTCTime -> IO (Either StorageError Int)
recordLoginFailureAt handle = recordRateLimitFailureWithThresholdAt handle 5

-- | 任意の閾値を用いて指定キーのレート制限失敗カウンタを加算し、適用されたバックオフ秒数を返す。
recordRateLimitFailureWithThreshold :: StorageHandle -> Int -> Text -> IO (Either StorageError Int)
recordRateLimitFailureWithThreshold handle threshold rateKey = do
    now <- getCurrentTime
    recordRateLimitFailureWithThresholdAt handle threshold rateKey now

-- | 明示的な現在時刻と任意の閾値でレート制限失敗を記録する (決定論テスト向け)。
recordRateLimitFailureWithThresholdAt :: StorageHandle -> Int -> Text -> UTCTime -> IO (Either StorageError Int)
recordRateLimitFailureWithThresholdAt handle threshold rateKey now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            _ <- purgeStaleRateLimitsInTx nowTrunc
            rows <- txQuery
                "SELECT failure_count FROM auth_rate_limits WHERE rate_key = ?"
                (Only rateKey)
                :: StorageTx 'ReadWrite [Only Int]
            let nextCount :: Int
                nextCount = case rows of
                    [Only prev] -> prev + 1
                    _           -> 1

                backoffSec :: Int
                backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

                lockedUntil :: UTCTime
                lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
            upsertRateLimitRowInTx rateKey nextCount lockedUntil nowTrunc
            pure backoffSec

-- | ログイン検証実行前に複数レート制限キーのロック判定と失敗枠の原子的予約を行う。
reserveRateLimits :: StorageHandle -> [(Text, Int)] -> IO (Either StorageError (Maybe Int))
reserveRateLimits handle keyThresholds = do
    now <- getCurrentTime
    reserveRateLimitsAt handle keyThresholds now

-- | 明示的な現在時刻で複数レート制限キーのロック判定と枠予約を原子的に行う (決定論テスト向け)。
reserveRateLimitsAt :: StorageHandle -> [(Text, Int)] -> UTCTime -> IO (Either StorageError (Maybe Int))
reserveRateLimitsAt _      []            _   = pure (Right Nothing)
reserveRateLimitsAt handle keyThresholds now =
    fmap (either Just (const Nothing)) <$> reserveAuthLimitsAt handle keyThresholds [] Nothing now

-- | 認証検証実行前に、失敗バックオフキー群と固定窓バースト制限キー群を原子的に検査・予約する。
reserveAuthLimits ::
       StorageHandle
    -> [(Text, Int)]
    -> [BurstLimitSpec]
    -> Maybe Text
    -> IO (Either StorageError (Either Int (Maybe IpRateLimitReceipt)))
reserveAuthLimits handle failureKeys burstSpecs mTrackIpKey = do
    now <- getCurrentTime
    reserveAuthLimitsAt handle failureKeys burstSpecs mTrackIpKey now

-- | 明示的な現在時刻で失敗バックオフ＋固定窓バースト制限を原子的に検査・予約する (決定論テスト向け)。
reserveAuthLimitsAt ::
       StorageHandle
    -> [(Text, Int)]
    -> [BurstLimitSpec]
    -> Maybe Text
    -> UTCTime
    -> IO (Either StorageError (Either Int (Maybe IpRateLimitReceipt)))
reserveAuthLimitsAt _ [] [] _ _ = pure (Right (Right Nothing))
reserveAuthLimitsAt handle failureKeys burstSpecs mTrackIpKey now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            _ <- purgeStaleRateLimitsInTx nowTrunc
            mFailRemain <- checkFailureKeysLockedInTx nowTrunc Nothing (map fst failureKeys)
            mBurstRemain <- foldM (checkBurstLocked nowTrunc) mFailRemain burstSpecs
            case mBurstRemain of
                Just remain -> pure (Left remain)
                Nothing -> do
                    mReceipt <- foldM (reserveFailureKey nowTrunc) Nothing failureKeys
                    forM_ burstSpecs (reserveBurstKey nowTrunc)
                    pure (Right mReceipt)
  where
    checkBurstLocked :: UTCTime -> Maybe Int -> BurstLimitSpec -> StorageTx 'ReadWrite (Maybe Int)
    checkBurstLocked nowTrunc acc spec = do
        mRow <- txQueryOptional
            ("auth_rate_limits key: " <> spec.rateKey)
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only spec.rateKey)
            :: StorageTx 'ReadWrite (Maybe RateLimitCountUpdatedRow)
        case mRow of
            Nothing -> pure acc
            Just row -> do
                winStart <- txLiftEither (parseSqliteUtcTime row.updatedAt)
                let winEnd :: UTCTime
                    winEnd = addUTCTime (fromIntegral (max 1 spec.windowSeconds)) winStart
                if winEnd > nowTrunc && row.failureCount >= max 1 spec.maxRequests
                    then
                        let remaining :: Int
                            remaining = max 1 (ceiling (diffUTCTime winEnd nowTrunc))
                        in  pure (Just (maybe remaining (max remaining) acc))
                    else pure acc

    reserveFailureKey ::
           UTCTime
        -> Maybe IpRateLimitReceipt
        -> (Text, Int)
        -> StorageTx 'ReadWrite (Maybe IpRateLimitReceipt)
    reserveFailureKey nowTrunc acc (rateKey, threshold) = do
        mRow <- txQueryOptional
            ("auth_rate_limits key: " <> rateKey)
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only rateKey)
            :: StorageTx 'ReadWrite (Maybe RateLimitCountUpdatedRow)
        (prevCnt, mPrevUpdated) <- case mRow of
            Nothing -> pure (0 :: Int, Nothing)
            Just row -> do
                prevUpd <- txLiftEither (parseSqliteUtcTime row.updatedAt)
                pure (row.failureCount, Just prevUpd)
        let nextCount :: Int
            nextCount = prevCnt + 1

            backoffSec :: Int
            backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

            lockedUntil :: UTCTime
            lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
        upsertRateLimitRowInTx rateKey nextCount lockedUntil nowTrunc
        if mTrackIpKey == Just rateKey
            then pure $ Just IpRateLimitReceipt
                { ipKey              = rateKey
                , threshold          = threshold
                , previousUpdatedAt  = mPrevUpdated
                , writtenUpdatedAt   = nowTrunc
                , writtenLockedUntil = lockedUntil
                }
            else pure acc

    reserveBurstKey :: UTCTime -> BurstLimitSpec -> StorageTx 'ReadWrite ()
    reserveBurstKey nowTrunc spec = do
        mRow <- txQueryOptional
            ("auth_rate_limits key: " <> spec.rateKey)
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only spec.rateKey)
            :: StorageTx 'ReadWrite (Maybe RateLimitCountUpdatedRow)
        let maxReqs :: Int
            maxReqs = max 1 spec.maxRequests

            winSecs :: NominalDiffTime
            winSecs = fromIntegral (max 1 spec.windowSeconds)
        (nextCnt, nextWinStart, nextLocked) <- case mRow of
            Nothing ->
                pure (1 :: Int, nowTrunc, if maxReqs <= 1 then addUTCTime winSecs nowTrunc else nowTrunc)
            Just row -> do
                winStart <- txLiftEither (parseSqliteUtcTime row.updatedAt)
                let winEnd :: UTCTime
                    winEnd = addUTCTime winSecs winStart
                if winEnd > nowTrunc
                    then
                        let c :: Int
                            c = row.failureCount + 1

                            locked :: UTCTime
                            locked = if c >= maxReqs then winEnd else nowTrunc
                        in  pure (c, winStart, locked)
                    else
                        let locked :: UTCTime
                            locked = if maxReqs <= 1 then addUTCTime winSecs nowTrunc else nowTrunc
                        in  pure (1, nowTrunc, locked)
        upsertRateLimitRowInTx spec.rateKey nextCnt nextLocked nextWinStart

-- | ログイン成功時にユーザー別レート制限キーを削除し、IP レート制限キーの事前予約カウントを 1 減算する。
releaseRateLimitSuccess :: StorageHandle -> Text -> Text -> IO (Either StorageError ())
releaseRateLimitSuccess handle userIpKey ipOnlyKey = do
    now <- getCurrentTime
    releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now

-- | 明示的な現在時刻でログイン成功時のレート制限予約解除を行う (決定論テスト向け)。
releaseRateLimitSuccessAt :: StorageHandle -> Text -> Text -> UTCTime -> IO (Either StorageError ())
releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now =
    let nowText :: Text
        nowText = formatSqliteUtcTime (truncateToMicros now)
    in  runImmediateTx handle $ do
            txExecute "DELETE FROM auth_rate_limits WHERE rate_key = ?" (Only userIpKey)
            rows <- txQuery
                "SELECT failure_count FROM auth_rate_limits WHERE rate_key = ?"
                (Only ipOnlyKey)
                :: StorageTx 'ReadWrite [Only Int]
            case rows of
                [Only cnt]
                    | cnt <= 1 ->
                        txExecute "DELETE FROM auth_rate_limits WHERE rate_key = ?" (Only ipOnlyKey)
                    | otherwise ->
                        txExecute
                            "UPDATE auth_rate_limits SET failure_count = ?, locked_until = ? WHERE rate_key = ?"
                            (cnt - 1, nowText, ipOnlyKey)
                _ -> pure ()

-- | 認証成功時に指定された失敗キー群を削除し、IP レート制限キーを安全にロールバックする。
releaseAuthSuccess ::
       StorageHandle
    -> [Text]
    -> Maybe IpRateLimitReceipt
    -> IO (Either StorageError ())
releaseAuthSuccess handle keysToClear mIpReceipt = do
    now <- getCurrentTime
    releaseAuthSuccessAt handle keysToClear mIpReceipt now

-- | 明示的な現在時刻で 'releaseAuthSuccess' を実行する (決定論テスト向け)。
releaseAuthSuccessAt ::
       StorageHandle
    -> [Text]
    -> Maybe IpRateLimitReceipt
    -> UTCTime
    -> IO (Either StorageError ())
releaseAuthSuccessAt handle keysToClear mIpReceipt now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runImmediateTx handle $ do
            forM_ keysToClear $ \ k ->
                txExecute "DELETE FROM auth_rate_limits WHERE rate_key = ?" (Only k)
            case mIpReceipt of
                Nothing -> pure ()
                Just receipt -> do
                    mRow <- txQueryOptional
                        ("auth_rate_limits key: " <> receipt.ipKey)
                        "SELECT failure_count, locked_until, updated_at FROM auth_rate_limits WHERE rate_key = ?"
                        (Only receipt.ipKey)
                        :: StorageTx 'ReadWrite (Maybe RateLimitFullRow)
                    case mRow of
                        Nothing -> pure ()
                        Just row -> do
                            curLocked  <- txLiftEither (parseSqliteUtcTime row.lockedUntil)
                            curUpdated <- txLiftEither (parseSqliteUtcTime row.updatedAt)
                            if row.failureCount <= 1
                                then txExecute "DELETE FROM auth_rate_limits WHERE rate_key = ?" (Only receipt.ipKey)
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
                                    txExecute
                                        "UPDATE auth_rate_limits SET failure_count = ?, locked_until = ?, updated_at = ? WHERE rate_key = ?"
                                        ( nextCnt
                                        , formatSqliteUtcTime nextLocked
                                        , formatSqliteUtcTime nextUpdated
                                        , receipt.ipKey
                                        )

-- | 指定 IP アドレスに紐づくすべてのレート制限レコードを既定 IPv6 プレフィックス (@/64@) で削除する。
unlockIpRateLimits :: StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimits = unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits

-- | 指定 IP アドレスに紐づくすべてのレート制限レコードを削除する。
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
        let loginIpKey :: Text
            loginIpKey = "login-ip:" <> target

            registerIpKey :: Text
            registerIpKey = "register-ip:" <> target

            argon2IpKey :: Text
            argon2IpKey = "argon2-ip:" <> target

            shareUnlockIpKey :: Text
            shareUnlockIpKey = "share-unlock-ip:" <> target
        txExecute
            "DELETE FROM auth_rate_limits\
            \ WHERE rate_key = ?\
            \    OR rate_key = ?\
            \    OR rate_key = ?\
            \    OR rate_key = ?\
            \    OR (substr(rate_key, 1, 6) = 'login:'\
            \        AND instr(substr(rate_key, 7), ':') > 0\
            \        AND substr(substr(rate_key, 7), instr(substr(rate_key, 7), ':') + 1) = ?)\
            \    OR (substr(rate_key, 1, 9) = 'pwchange:'\
            \        AND instr(substr(rate_key, 10), ':') > 0\
            \        AND substr(substr(rate_key, 10), instr(substr(rate_key, 10), ':') + 1) = ?)\
            \    OR (substr(rate_key, 1, 8) = 'delacct:'\
            \        AND instr(substr(rate_key, 9), ':') > 0\
            \        AND substr(substr(rate_key, 9), instr(substr(rate_key, 9), ':') + 1) = ?)\
            \    OR (substr(rate_key, 1, 13) = 'share-unlock:'\
            \        AND instr(substr(rate_key, 14), ':') > 0\
            \        AND substr(substr(rate_key, 14), instr(substr(rate_key, 14), ':') + 1) = ?)"
            ( (loginIpKey, registerIpKey, argon2IpKey, shareUnlockIpKey)
            SQLite.:.
              (target, target, target, target)
            )
        txChanges

-- | ログイン成功時に指定キーの失敗カウンタ・ロック状態をクリアする。
clearLoginRateLimit :: StorageHandle -> Text -> IO (Either StorageError ())
clearLoginRateLimit handle rateKey =
    runImmediateTx handle $
        txExecute "DELETE FROM auth_rate_limits WHERE rate_key = ?" (Only rateKey)

-- | 指定ユーザー名に紐づくすべてのレート制限レコードを削除する。
unlockUserRateLimits :: StorageHandle -> Username -> IO (Either StorageError Int)
unlockUserRateLimits handle uname =
    runImmediateTx handle (deleteUserRateLimitsInTx (toText uname))

-- | 既存書き込みトランザクション内で指定ユーザー名に紐づくすべてのレート制限レコードを削除し、削除件数を返す。
deleteUserRateLimitsInTx :: Text -> StorageTx 'ReadWrite Int
deleteUserRateLimitsInTx unameText = do
    let loginExact :: Text
        loginExact = "login:" <> unameText

        loginLow :: Text
        loginLow = "login:" <> unameText <> ":"

        loginHigh :: Text
        loginHigh = "login:" <> unameText <> ";"

        pwExact :: Text
        pwExact = "pwchange:" <> unameText

        pwLow :: Text
        pwLow = "pwchange:" <> unameText <> ":"

        pwHigh :: Text
        pwHigh = "pwchange:" <> unameText <> ";"

        delExact :: Text
        delExact = "delacct:" <> unameText

        delLow :: Text
        delLow = "delacct:" <> unameText <> ":"

        delHigh :: Text
        delHigh = "delacct:" <> unameText <> ";"

        loginUserKey :: Text
        loginUserKey = "login-user:" <> unameText

        pwUserKey :: Text
        pwUserKey = "pwchange-user:" <> unameText

        delUserKey :: Text
        delUserKey = "delacct-user:" <> unameText

        argon2UserKey :: Text
        argon2UserKey = "argon2-user:" <> unameText
    txExecute
        "DELETE FROM auth_rate_limits\
        \ WHERE rate_key = ? OR (rate_key >= ? AND rate_key < ?)\
        \    OR rate_key = ? OR (rate_key >= ? AND rate_key < ?)\
        \    OR rate_key = ? OR (rate_key >= ? AND rate_key < ?)\
        \    OR rate_key = ? OR rate_key = ? OR rate_key = ? OR rate_key = ?"
        ( ( loginExact
          , loginLow
          , loginHigh
          , pwExact
          , pwLow
          , pwHigh
          )
        SQLite.:.
          ( delExact
          , delLow
          , delHigh
          , loginUserKey
          , pwUserKey
          , delUserKey
          , argon2UserKey
          )
        )
    txChanges

-- | ロック期限切れかつ 24 時間以上更新されていない古いレート制限レコードを一括削除する。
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
    let staleCutoff :: Text
        staleCutoff = formatSqliteUtcTime (addUTCTime (-86400) nowTrunc)

        nowText :: Text
        nowText = formatSqliteUtcTime nowTrunc
    txExecute
        "DELETE FROM auth_rate_limits WHERE updated_at < ? AND locked_until <= ?"
        (staleCutoff, nowText)
    txChanges

upsertRateLimitRowInTx :: Text -> Int -> UTCTime -> UTCTime -> StorageTx 'ReadWrite ()
upsertRateLimitRowInTx rateKey nextCount lockedUntil updatedAt =
    txExecute
        "INSERT INTO auth_rate_limits (rate_key, failure_count, locked_until, updated_at)\
        \ VALUES (?, ?, ?, ?)\
        \ ON CONFLICT(rate_key) DO UPDATE SET\
        \   failure_count = excluded.failure_count,\
        \   locked_until  = excluded.locked_until,\
        \   updated_at    = excluded.updated_at"
        ( rateKey
        , nextCount
        , formatSqliteUtcTime lockedUntil
        , formatSqliteUtcTime updatedAt
        )

checkFailureKeysLockedInTx :: UTCTime -> Maybe Int -> [Text] -> StorageTx m (Maybe Int)
checkFailureKeysLockedInTx _   acc []       = pure acc
checkFailureKeysLockedInTx now acc (k : ks) = do
    mRow <- txQueryOptional
        ("auth_rate_limits key: " <> k)
        "SELECT locked_until FROM auth_rate_limits WHERE rate_key = ?"
        (Only k)
        :: StorageTx m (Maybe (Only Text))
    case mRow of
        Nothing -> checkFailureKeysLockedInTx now acc ks
        Just (Only rawLockedUntil) -> do
            lockedUntil <- txLiftEither (parseSqliteUtcTime rawLockedUntil)
            if lockedUntil > now
                then
                    let remaining :: Int
                        remaining = max 1 (ceiling (diffUTCTime lockedUntil now))

                        nextAcc :: Maybe Int
                        nextAcc = Just (maybe remaining (max remaining) acc)
                    in  checkFailureKeysLockedInTx now nextAcc ks
                else checkFailureKeysLockedInTx now acc ks
