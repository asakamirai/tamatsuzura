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

import           Control.Monad                     (forM_)
import           Data.Maybe                        (fromMaybe)
import           Data.Text                         (Text)
import           Data.Time.Clock                   (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import           TamaTsuzura.Common.Auth           (Username)
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.Storage.IpCidr
    ( Ipv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , resolveUnlockIpTargets
    )
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , formatSqliteUtcTime
    , parseSqliteUtcTime
    , runImmediateTx
    , runReadTx
    , truncateToMicros
    )
import           TamaTsuzura.Server.Storage.Types  (StorageError(..))

-- | 成功時にもリセットされない固定窓バースト制限 (Argon2id 実行スロットリング等) の仕様。
data BurstLimitSpec = BurstLimitSpec
    { rateKey       :: !Text
      -- ^ @auth_rate_limits@ のキー名 (例: @argon2-user:<uname>@, @argon2-ip:<bucket>@)
    , maxRequests   :: !Int
      -- ^ ウィンドウ内に許可する最大実行回数 (1 以上)
    , windowSeconds :: !Int
      -- ^ 固定ウィンドウ幅 (秒、1 以上)
    } deriving (Eq, Show)

-- | ログイン事前予約時に記録した IP レート制限キーのスナップショット。
-- 並行する失敗リクエストが延長した @locked_until@ を正常ログイン完了が誤って解除するレース、
-- および共有 NAT 環境で正常ログインが @updated_at@ を更新し続けて失敗カウンタが減衰しない問題を防ぐ。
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
-- 4 回目までは 0 秒、5 回目で 15 秒、以降倍増し最大 900 秒 (15 分) で頭打ちにする。
loginRateLimitBackoffSeconds :: Int -> Int
loginRateLimitBackoffSeconds = rateLimitBackoffSecondsWithThreshold 5

-- | 任意の閾値 (1 以上) に対する指数バックオフ待機時間 (秒) を返す純粋関数。
-- @threshold@ 回目の失敗で 15 秒、以降倍増し最大 900 秒 (15 分) で頭打ちにする。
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
-- いずれかがロック中の場合は最大の残り秒数 (@Just retryAfterSeconds@) を返す。
checkRateLimits :: StorageHandle -> [Text] -> IO (Either StorageError (Maybe Int))
checkRateLimits handle keys = do
    now <- getCurrentTime
    checkRateLimitsAt handle keys now

-- | 明示的な現在時刻で複数レート制限キーのロック状態を確認する (決定論テスト向け)。
checkRateLimitsAt :: StorageHandle -> [Text] -> UTCTime -> IO (Either StorageError (Maybe Int))
checkRateLimitsAt _      []   _   = pure (Right Nothing)
checkRateLimitsAt handle keys now =
    runReadTx handle (checkFailureKeysLockedInTx handle.connection now Nothing keys)

-- | 現在時刻で指定キーのログインレート制限ロック状態を確認する。
-- ロック中の場合は残り秒数 (@Just retryAfterSeconds@、最小 1 秒) を返す。
checkLoginRateLimit :: StorageHandle -> Text -> IO (Either StorageError (Maybe Int))
checkLoginRateLimit handle rateKey = do
    now <- getCurrentTime
    checkLoginRateLimitAt handle rateKey now

-- | 明示的な現在時刻で指定キーのログインレート制限ロック状態を確認する (決定論テスト向け)。
checkLoginRateLimitAt :: StorageHandle -> Text -> UTCTime -> IO (Either StorageError (Maybe Int))
checkLoginRateLimitAt handle rateKey = checkRateLimitsAt handle [rateKey]

-- | ログイン失敗を記録し、最新の連続失敗回数と指数バックオフを SQLite へ永続化する。
-- 24 時間以上更新のない古いレート制限レコードも同一トランザクション内で掃除する。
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
            _ <- purgeStaleRateLimitsInTx handle.connection nowTrunc
            rows <- SQLite.query
                handle.connection
                "SELECT failure_count FROM auth_rate_limits WHERE rate_key = ?"
                (Only rateKey)
                :: IO [Only Int]
            let nextCount :: Int
                nextCount = case rows of
                    [Only prev] -> prev + 1
                    _           -> 1

                backoffSec :: Int
                backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

                lockedUntil :: UTCTime
                lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
            upsertRateLimitRowInTx handle.connection rateKey nextCount lockedUntil nowTrunc
            pure (Right backoffSec)

-- | ログイン検証 (Argon2id) 実行前に複数レート制限キーのロック判定と失敗枠の原子的予約を
-- 単一 @BEGIN IMMEDIATE@ トランザクションで行う。
-- いずれかのキーがロック中であれば失敗回数を増やさず @Just retryAfterSeconds@ を返し、
-- ロック中でなければ全キーの失敗回数を 1 加算・必要に応じ @locked_until@ を設定して @Nothing@ を返す。
-- これにより CGI 同時バースト攻撃でも Argon2id 計算の並列実行を閾値以内に抑止する。
reserveRateLimits :: StorageHandle -> [(Text, Int)] -> IO (Either StorageError (Maybe Int))
reserveRateLimits handle keyThresholds = do
    now <- getCurrentTime
    reserveRateLimitsAt handle keyThresholds now

-- | 明示的な現在時刻で複数レート制限キーのロック判定と枠予約を原子的に行う (決定論テスト向け)。
reserveRateLimitsAt :: StorageHandle -> [(Text, Int)] -> UTCTime -> IO (Either StorageError (Maybe Int))
reserveRateLimitsAt _      []            _   = pure (Right Nothing)
reserveRateLimitsAt handle keyThresholds now =
    fmap (either Just (const Nothing)) <$> reserveAuthLimitsAt handle keyThresholds [] Nothing now

-- | 認証検証 (Argon2id) 実行前に、失敗バックオフキー群と成功時もリセットされない
-- 固定窓バースト制限キー群 (Argon2id 実行スロットリング) を単一 @BEGIN IMMEDIATE@ トランザクションで
-- 原子的に検査・予約する。
-- いずれかの制限に抵触した場合はカウンタを一切加算せず @Left retryAfterSeconds@ を返す。
-- 通過した場合は全キーを予約し、指定された IP レート制限キー用の 'IpRateLimitReceipt' を返す。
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
            _ <- purgeStaleRateLimitsInTx handle.connection nowTrunc
            eFailLock <- checkFailureKeysLockedInTx handle.connection nowTrunc Nothing (map fst failureKeys)
            case eFailLock of
                Left err -> pure (Left err)
                Right mFailRemain -> do
                    eBurstLock <- checkAllBurstLocked nowTrunc mFailRemain burstSpecs
                    case eBurstLock of
                        Left err -> pure (Left err)
                        Right (Just remain) -> pure (Right (Left remain))
                        Right Nothing -> do
                            eReceipt <- reserveFailureKeys nowTrunc Nothing failureKeys
                            case eReceipt of
                                Left err -> pure (Left err)
                                Right mReceipt -> do
                                    eBurstDone <- reserveBurstKeys nowTrunc burstSpecs
                                    pure $ case eBurstDone of
                                        Left err -> Left err
                                        Right () -> Right (Right mReceipt)
  where
    checkAllBurstLocked :: UTCTime -> Maybe Int -> [BurstLimitSpec] -> IO (Either StorageError (Maybe Int))
    checkAllBurstLocked _        acc []          = pure (Right acc)
    checkAllBurstLocked nowTrunc acc (spec : ss) = do
        rows <- SQLite.query
            handle.connection
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only spec.rateKey)
            :: IO [(Int, Text)]
        case rows of
            [] -> checkAllBurstLocked nowTrunc acc ss
            [(cnt, rawWinStart)] ->
                case parseSqliteUtcTime rawWinStart of
                    Left err -> pure (Left err)
                    Right winStart ->
                        let winEnd :: UTCTime
                            winEnd = addUTCTime (fromIntegral (max 1 spec.windowSeconds)) winStart
                        in  if winEnd > nowTrunc && cnt >= max 1 spec.maxRequests
                                then
                                    let remaining :: Int
                                        remaining = max 1 (ceiling (diffUTCTime winEnd nowTrunc))
                                        nextAcc :: Maybe Int
                                        nextAcc = Just (maybe remaining (max remaining) acc)
                                    in  checkAllBurstLocked nowTrunc nextAcc ss
                                else checkAllBurstLocked nowTrunc acc ss
            _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> spec.rateKey)))

    reserveFailureKeys ::
           UTCTime
        -> Maybe IpRateLimitReceipt
        -> [(Text, Int)]
        -> IO (Either StorageError (Maybe IpRateLimitReceipt))
    reserveFailureKeys _ acc [] = pure (Right acc)
    reserveFailureKeys nowTrunc acc ((rateKey, threshold) : rest) = do
        rows <- SQLite.query
            handle.connection
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only rateKey)
            :: IO [(Int, Text)]
        ePrev <- case rows of
            [] -> pure (Right (0 :: Int, Nothing))
            [(prevCnt, rawPrevUpdated)] ->
                pure (fmap (\ u -> (prevCnt, Just u)) (parseSqliteUtcTime rawPrevUpdated))
            _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> rateKey)))
        case ePrev of
            Left err -> pure (Left err)
            Right (prevCnt, mPrevUpdated) -> do
                let nextCount :: Int
                    nextCount = prevCnt + 1

                    backoffSec :: Int
                    backoffSec = rateLimitBackoffSecondsWithThreshold threshold nextCount

                    lockedUntil :: UTCTime
                    lockedUntil = addUTCTime (fromIntegral backoffSec) nowTrunc
                upsertRateLimitRowInTx handle.connection rateKey nextCount lockedUntil nowTrunc
                let nextAcc :: Maybe IpRateLimitReceipt
                    nextAcc
                        | mTrackIpKey == Just rateKey =
                            Just IpRateLimitReceipt
                                { ipKey              = rateKey
                                , threshold          = threshold
                                , previousUpdatedAt  = mPrevUpdated
                                , writtenUpdatedAt   = nowTrunc
                                , writtenLockedUntil = lockedUntil
                                }
                        | otherwise = acc
                reserveFailureKeys nowTrunc nextAcc rest

    reserveBurstKeys :: UTCTime -> [BurstLimitSpec] -> IO (Either StorageError ())
    reserveBurstKeys _ [] = pure (Right ())
    reserveBurstKeys nowTrunc (spec : rest) = do
        rows <- SQLite.query
            handle.connection
            "SELECT failure_count, updated_at FROM auth_rate_limits WHERE rate_key = ?"
            (Only spec.rateKey)
            :: IO [(Int, Text)]
        let maxReqs :: Int
            maxReqs = max 1 spec.maxRequests

            winSecs :: NominalDiffTime
            winSecs = fromIntegral (max 1 spec.windowSeconds)
        eState <- case rows of
            [] -> pure (Right (1 :: Int, nowTrunc, if maxReqs <= 1 then addUTCTime winSecs nowTrunc else nowTrunc))
            [(cnt, rawWinStart)] ->
                case parseSqliteUtcTime rawWinStart of
                    Left err -> pure (Left err)
                    Right winStart ->
                        let winEnd :: UTCTime
                            winEnd = addUTCTime winSecs winStart
                        in  if winEnd > nowTrunc
                                then
                                    let nextCnt :: Int
                                        nextCnt = cnt + 1

                                        nextLocked :: UTCTime
                                        nextLocked = if nextCnt >= maxReqs then winEnd else nowTrunc
                                    in  pure (Right (nextCnt, winStart, nextLocked))
                                else
                                    let nextLocked :: UTCTime
                                        nextLocked = if maxReqs <= 1 then addUTCTime winSecs nowTrunc else nowTrunc
                                    in  pure (Right (1, nowTrunc, nextLocked))
            _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> spec.rateKey)))
        case eState of
            Left err -> pure (Left err)
            Right (nextCnt, nextWinStart, nextLocked) -> do
                upsertRateLimitRowInTx handle.connection spec.rateKey nextCnt nextLocked nextWinStart
                reserveBurstKeys nowTrunc rest

-- | ログイン成功時にユーザー別レート制限キーを削除し、IP レート制限キーの事前予約カウントを 1 減算・ロック解除する。
-- レガシー互換用ヘルパであり、並行ロック保護および NAT 減衰保持を備えた 'releaseAuthSuccess' を優先して使用すること。
releaseRateLimitSuccess :: StorageHandle -> Text -> Text -> IO (Either StorageError ())
releaseRateLimitSuccess handle userIpKey ipOnlyKey = do
    now <- getCurrentTime
    releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now

-- | 明示的な現在時刻でログイン成功時のレート制限予約解除を行う (レガシー互換・決定論テスト向け)。
-- 並行する失敗リクエストのロック延長を保護する必要がある場合は 'releaseAuthSuccessAt' を使用すること。
-- 共有 NAT で失敗カウンタの減衰を阻害しないよう @updated_at@ は書き換えず保持する。
releaseRateLimitSuccessAt :: StorageHandle -> Text -> Text -> UTCTime -> IO (Either StorageError ())
releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now =
    let nowText :: Text
        nowText = formatSqliteUtcTime (truncateToMicros now)
    in  runImmediateTx handle $ do
            SQLite.execute
                handle.connection
                "DELETE FROM auth_rate_limits WHERE rate_key = ?"
                (Only userIpKey)
            rows <- SQLite.query
                handle.connection
                "SELECT failure_count FROM auth_rate_limits WHERE rate_key = ?"
                (Only ipOnlyKey)
                :: IO [Only Int]
            case rows of
                [Only cnt]
                    | cnt <= 1 ->
                        SQLite.execute
                            handle.connection
                            "DELETE FROM auth_rate_limits WHERE rate_key = ?"
                            (Only ipOnlyKey)
                    | otherwise ->
                        SQLite.execute
                            handle.connection
                            "UPDATE auth_rate_limits SET failure_count = ?, locked_until = ? WHERE rate_key = ?"
                            (cnt - 1, nowText, ipOnlyKey)
                _ -> pure ()
            pure (Right ())

-- | 認証成功時に指定された失敗キー群 (ユーザー+IP・IP 非依存ユーザーキー等) を削除し、
-- IP レート制限キーについては予約時スナップショット ('IpRateLimitReceipt') に基づいて安全にロールバックする。
-- 並行する失敗リクエストが @locked_until@ を本予約より先へ延長していた場合はロックを解除せず維持し、
-- また @updated_at@ を直前値へ戻すことで共有 NAT 環境での失敗カウンタ永続化を防ぐ。
-- 固定窓バースト制限キー (@argon2-*@) には一切触れない。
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
                SQLite.execute
                    handle.connection
                    "DELETE FROM auth_rate_limits WHERE rate_key = ?"
                    (Only k)
            case mIpReceipt of
                Nothing -> pure (Right ())
                Just receipt -> do
                    rows <- SQLite.query
                        handle.connection
                        "SELECT failure_count, locked_until, updated_at FROM auth_rate_limits WHERE rate_key = ?"
                        (Only receipt.ipKey)
                        :: IO [(Int, Text, Text)]
                    case rows of
                        [] -> pure (Right ())
                        [(curCnt, rawLockedUntil, rawUpdatedAt)] ->
                            case (parseSqliteUtcTime rawLockedUntil, parseSqliteUtcTime rawUpdatedAt) of
                                (Left err, _) -> pure (Left err)
                                (_, Left err) -> pure (Left err)
                                (Right curLocked, Right curUpdated)
                                    | curCnt <= 1 -> do
                                        SQLite.execute
                                            handle.connection
                                            "DELETE FROM auth_rate_limits WHERE rate_key = ?"
                                            (Only receipt.ipKey)
                                        pure (Right ())
                                    | otherwise -> do
                                        let nextCnt :: Int
                                            nextCnt = curCnt - 1

                                            -- 並行失敗が本予約より先のロックを書き込んでおり、かつ減算後も
                                            -- 閾値以上である場合はロックを維持してレースによる早期解除を防ぐ。
                                            nextLocked :: UTCTime
                                            nextLocked
                                                | nextCnt >= receipt.threshold && curLocked > receipt.writtenLockedUntil =
                                                    curLocked
                                                | otherwise =
                                                    nowTrunc

                                            -- 他リクエストが updated_at を上書きしていなければ予約前の失敗時刻へ戻し、
                                            -- 共有 NAT で正規ログインが失敗カウンタ寿命を無限延長する問題を防ぐ。
                                            nextUpdated :: UTCTime
                                            nextUpdated
                                                | curUpdated == receipt.writtenUpdatedAt =
                                                    fromMaybe curUpdated receipt.previousUpdatedAt
                                                | otherwise =
                                                    curUpdated
                                        SQLite.execute
                                            handle.connection
                                            "UPDATE auth_rate_limits SET failure_count = ?, locked_until = ?, updated_at = ? WHERE rate_key = ?"
                                            ( nextCnt
                                            , formatSqliteUtcTime nextLocked
                                            , formatSqliteUtcTime nextUpdated
                                            , receipt.ipKey
                                            )
                                        pure (Right ())
                        _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> receipt.ipKey)))

-- | 指定 IP アドレスに紐づくすべてのレート制限レコードを既定 IPv6 プレフィックス (@/64@) で削除する (管理 CLI @unlock-ip@ 向け)。
unlockIpRateLimits :: StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimits = unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits

-- | 指定 IP アドレス (単一 IP または IPv6 CIDR 表記) に紐づくすべてのレート制限レコードを削除する。
-- IPv6 プレフィックスバケット (例: @2001:db8:abcd:1234::/64@) とレガシー個別アドレスキーの双方を対象とし、
-- @login-ip:@ / @register-ip:@ / @argon2-ip:@ / @share-unlock-ip:@ / @login:<user>:@ / @pwchange:<user>:@ / @delacct:<user>:@ / @share-unlock:<tokHash>:@ を厳密一致で掃除する。
unlockIpRateLimitsWithPrefix :: Ipv6RateLimitPrefixBits -> StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimitsWithPrefix prefixBits handle rawIp =
    let targets :: [Text]
        targets = resolveUnlockIpTargets prefixBits rawIp
    in  if null targets
            then pure (Right 0)
            else runImmediateTx handle $ do
                totalDeleted <- sum <$> mapM (deleteIpTargetInTx handle.connection) targets
                pure (Right totalDeleted)
  where
    deleteIpTargetInTx :: SQLite.Connection -> Text -> IO Int
    deleteIpTargetInTx conn target = do
        let loginIpKey :: Text
            loginIpKey = "login-ip:" <> target

            registerIpKey :: Text
            registerIpKey = "register-ip:" <> target

            argon2IpKey :: Text
            argon2IpKey = "argon2-ip:" <> target

            shareUnlockIpKey :: Text
            shareUnlockIpKey = "share-unlock-ip:" <> target
        SQLite.execute
            conn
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
        SQLite.changes conn

-- | ログイン成功時に指定キーの失敗カウンタ・ロック状態をクリアする。
clearLoginRateLimit :: StorageHandle -> Text -> IO (Either StorageError ())
clearLoginRateLimit handle rateKey =
    runImmediateTx handle $ do
        SQLite.execute
            handle.connection
            "DELETE FROM auth_rate_limits WHERE rate_key = ?"
            (Only rateKey)
        pure (Right ())

-- | 指定ユーザー名に紐づくすべてのレート制限レコードを削除する (管理 CLI ロック解除向け)。
unlockUserRateLimits :: StorageHandle -> Username -> IO (Either StorageError Int)
unlockUserRateLimits handle uname =
    runImmediateTx handle $
        Right <$> deleteUserRateLimitsInTx handle.connection (toText uname)

-- | 既存書き込みトランザクション内で指定ユーザー名に紐づくすべてのレート制限レコードを削除し、削除件数を返す。
deleteUserRateLimitsInTx :: SQLite.Connection -> Text -> IO Int
deleteUserRateLimitsInTx conn unameText = do
    let loginExact :: Text
        loginExact = "login:" <> unameText

        loginLow :: Text
        loginLow = "login:" <> unameText <> ":"

        -- ASCII ':' (0x3A) の直後は ';' (0x3B) のため、LIKE ワイルドカード ('_', '%') 誤一致を避けつつ
        -- 主キー B-tree 範囲走査で "login:<username>:*" のみを厳密削除できる。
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
    SQLite.execute
        conn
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
    SQLite.changes conn

-- | ロック期限切れかつ 24 時間以上更新されていない古いレート制限レコードを一括削除する。
-- 直近の失敗カウンタ (1〜4 回) や 24 時間以内のバックオフ履歴は保護する。
purgeExpiredRateLimits :: StorageHandle -> IO (Either StorageError Int)
purgeExpiredRateLimits handle = do
    now <- getCurrentTime
    purgeExpiredRateLimitsAt handle now

-- | 明示的な現在時刻で古い期限切れレート制限レコードを一括削除する (決定論テスト向け)。
purgeExpiredRateLimitsAt :: StorageHandle -> UTCTime -> IO (Either StorageError Int)
purgeExpiredRateLimitsAt handle now =
    runImmediateTx handle $
        Right <$> purgeStaleRateLimitsInTx handle.connection (truncateToMicros now)

purgeStaleRateLimitsInTx :: SQLite.Connection -> UTCTime -> IO Int
purgeStaleRateLimitsInTx conn nowTrunc = do
    let staleCutoff :: Text
        staleCutoff = formatSqliteUtcTime (addUTCTime (-86400) nowTrunc)

        nowText :: Text
        nowText = formatSqliteUtcTime nowTrunc
    SQLite.execute
        conn
        "DELETE FROM auth_rate_limits WHERE updated_at < ? AND locked_until <= ?"
        (staleCutoff, nowText)
    SQLite.changes conn

upsertRateLimitRowInTx :: SQLite.Connection -> Text -> Int -> UTCTime -> UTCTime -> IO ()
upsertRateLimitRowInTx conn rateKey nextCount lockedUntil updatedAt =
    SQLite.execute
        conn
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

checkFailureKeysLockedInTx ::
       SQLite.Connection
    -> UTCTime
    -> Maybe Int
    -> [Text]
    -> IO (Either StorageError (Maybe Int))
checkFailureKeysLockedInTx _    _   acc []       = pure (Right acc)
checkFailureKeysLockedInTx conn now acc (k : ks) = do
    rows <- SQLite.query
        conn
        "SELECT locked_until FROM auth_rate_limits WHERE rate_key = ?"
        (Only k)
        :: IO [Only Text]
    case rows of
        [] -> checkFailureKeysLockedInTx conn now acc ks
        [Only rawLockedUntil] ->
            case parseSqliteUtcTime rawLockedUntil of
                Left err -> pure (Left err)
                Right lockedUntil
                    | lockedUntil > now ->
                        let remaining :: Int
                            remaining = max 1 (ceiling (diffUTCTime lockedUntil now))

                            nextAcc :: Maybe Int
                            nextAcc = Just (maybe remaining (max remaining) acc)
                        in  checkFailureKeysLockedInTx conn now nextAcc ks
                    | otherwise -> checkFailureKeysLockedInTx conn now acc ks
        _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> k)))
