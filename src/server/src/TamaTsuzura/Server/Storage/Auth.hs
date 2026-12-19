{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Auth
    ( -- * セッション有効期間・上限設定
      SessionTtlSeconds
    , minSessionTtlSeconds
    , maxSessionTtlSeconds
    , defaultSessionTtlSeconds
    , mkSessionTtlSeconds
    , sessionTtlSecondsValue
    , sessionTtlDiffTime
    , MaxSessionsPerUser
    , minSessionsPerUser
    , maxSessionsPerUser
    , defaultMaxSessionsPerUser
    , mkMaxSessionsPerUser
    , maxSessionsPerUserValue
      -- * 永続化ドメインレコード・セッションクライアントメタデータ
    , StoredUser(..)
    , StoredSession(..)
    , AuthenticatedSession(..)
    , SessionClientMeta(..)
    , mkSessionClientMeta
    , summarizeUserAgent
    , normalizeSessionIp
      -- * ユーザー永続化操作
    , createUser
    , createUserWith
    , getUserById
    , getUserByUsername
    , listUsers
    , updateUserDisplayName
    , updateUserPassword
    , changeUserPasswordAndRotateSession
    , changeUserPasswordAndRotateSessionWithMeta
    , deleteUserById
      -- * セッション永続化操作 (CGI 完全互換 SQLite バックエンド)
    , createSession
    , createSessionWith
    , createSessionWithLimit
    , registerUserWithSessionWithMeta
    , rotateLoginSessionWithMeta
    , logoutSession
    , lookupValidSession
    , lookupValidSessionAt
    , listUserActiveSessions
    , listUserActiveSessionsAt
    , touchSessionAt
    , touchSessionWithIpAt
    , deleteSession
    , deleteSessionByHash
    , deleteUserSessionById
    , deleteOtherUserSessions
    , deleteOtherUserSessionsAt
    , deleteUserSessions
    , purgeExpiredSessions
    , purgeExpiredSessionsAt
      -- re-export (IP / CIDR 正規化・信頼プロキシ判定)
    , Ipv6RateLimitPrefixBits
    , minIpv6RateLimitPrefixBits
    , maxIpv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , mkIpv6RateLimitPrefixBits
    , ipv6RateLimitPrefixBitsValue
    , parseCanonicalIp
    , normalizeIpAddress
    , rateLimitIpBucket
    , TrustedProxyRange
    , parseTrustedProxyRange
    , parseTrustedProxiesList
    , ipMatchesTrustedProxy
      -- re-export (ブルートフォース・Argon2id DoS 防御レート制限)
    , BackoffLimitKey(..)
    , BurstLimitKey(..)
    , BurstLimitSpec(..)
    , IpRateLimitReceipt(..)
    , loginRateLimitBackoffSeconds
    , rateLimitBackoffSecondsWithThreshold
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
    , purgeExpiredRateLimits
    , purgeExpiredRateLimitsAt
    ) where

import           Control.Monad                        (forM_, unless, when)
import           Control.Monad.IO.Class               (liftIO)
import           Data.Bifunctor                       (first)
import qualified Data.Char                            as Char
import           Data.Int                             (Int64)
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Data.Time.Clock                      (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)
import qualified Data.UUID                            as UUID
import qualified Data.UUID.V4                         as UUID4
import           Database.SQLite.Simple               (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple               as SQLite
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , CsrfToken
    , DisplayName
    , SessionId
    , UserId
    , UserProfile(..)
    , Username
    , mkCsrfToken
    , mkDisplayName
    , mkSessionId
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto
    ( PasswordHash
    , SessionToken
    , SessionTokenHash
    , generateCsrfToken
    , generateSessionToken
    , hashSessionToken
    , mkSessionTokenHash
    , parsePasswordHash
    , passwordHashToText
    )
import           TamaTsuzura.Server.Storage.Error     (StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.IpCidr
    ( Ipv6RateLimitPrefixBits
    , TrustedProxyRange
    , defaultIpv6RateLimitPrefixBits
    , ipMatchesTrustedProxy
    , ipv6RateLimitPrefixBitsValue
    , maxIpv6RateLimitPrefixBits
    , minIpv6RateLimitPrefixBits
    , mkIpv6RateLimitPrefixBits
    , normalizeIpAddress
    , parseCanonicalIp
    , parseTrustedProxiesList
    , parseTrustedProxyRange
    , rateLimitIpBucket
    )
import           TamaTsuzura.Server.Storage.RateLimit
    ( BackoffLimitKey(..)
    , BurstLimitKey(..)
    , BurstLimitSpec(..)
    , IpRateLimitReceipt(..)
    , checkLoginRateLimit
    , checkLoginRateLimitAt
    , checkRateLimits
    , checkRateLimitsAt
    , clearLoginRateLimit
    , deleteUserRateLimitsInTx
    , loginRateLimitBackoffSeconds
    , purgeExpiredRateLimits
    , purgeExpiredRateLimitsAt
    , rateLimitBackoffSecondsWithThreshold
    , recordLoginFailure
    , recordLoginFailureAt
    , recordRateLimitFailureWithThreshold
    , recordRateLimitFailureWithThresholdAt
    , releaseAuthSuccess
    , releaseAuthSuccessAt
    , releaseRateLimitSuccess
    , releaseRateLimitSuccessAt
    , reserveAuthLimits
    , reserveAuthLimitsAt
    , reserveRateLimits
    , reserveRateLimitsAt
    , unlockIpRateLimits
    , unlockIpRateLimitsWithPrefix
    , unlockUserRateLimits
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
    , txQuery
    , txQueryOptional
    , txQuery_
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Usage     (initUserStorageUsageInTx)

-- | セッションの有効期間 (秒、'minSessionTtlSeconds'〜'maxSessionTtlSeconds')。
newtype SessionTtlSeconds = SessionTtlSeconds
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText SessionTtlSeconds where
    toText ttl = Txt.pack (show ttl.unWrap) <> "s"

instance Show SessionTtlSeconds where
    show = Txt.unpack . toText

-- | セッション有効期間の下限 (60 秒 = 1 分)。
minSessionTtlSeconds :: Int
minSessionTtlSeconds = 60

-- | セッション有効期間の上限 (365 日)。
maxSessionTtlSeconds :: Int
maxSessionTtlSeconds = 365 * 24 * 60 * 60

-- | 既定のセッション有効期間 (7 日 = 604,800 秒)。
defaultSessionTtlSeconds :: SessionTtlSeconds
defaultSessionTtlSeconds = SessionTtlSeconds (7 * 24 * 60 * 60)

-- | 許容範囲内であることを検証して 'SessionTtlSeconds' を構築する。
mkSessionTtlSeconds :: Int -> Either Text SessionTtlSeconds
mkSessionTtlSeconds secs
    | secs < minSessionTtlSeconds || secs > maxSessionTtlSeconds =
        Left
            ( "Session TTL must be between "
                <> Txt.pack (show minSessionTtlSeconds)
                <> " and "
                <> Txt.pack (show maxSessionTtlSeconds)
                <> " seconds, got "
                <> Txt.pack (show secs)
            )
    | otherwise = Right (SessionTtlSeconds secs)

-- | 検証済み 'SessionTtlSeconds' から秒数を取り出す。
sessionTtlSecondsValue :: SessionTtlSeconds -> Int
sessionTtlSecondsValue ttl = ttl.unWrap

-- | 検証済み 'SessionTtlSeconds' を 'NominalDiffTime' へ変換する。
sessionTtlDiffTime :: SessionTtlSeconds -> NominalDiffTime
sessionTtlDiffTime ttl = fromIntegral ttl.unWrap

-- | 1 ユーザーあたり同時に保持可能なアクティブセッション数の上限。
newtype MaxSessionsPerUser = MaxSessionsPerUser
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText MaxSessionsPerUser where
    toText cap = Txt.pack (show cap.unWrap)

instance Show MaxSessionsPerUser where
    show = Txt.unpack . toText

-- | ユーザーあたり最大セッション数の下限 (1 件)。
minSessionsPerUser :: Int
minSessionsPerUser = 1

-- | ユーザーあたり最大セッション数の上限 (1000 件)。
maxSessionsPerUser :: Int
maxSessionsPerUser = 1000

-- | 既定のユーザーあたり最大アクティブセッション数 (30 件)。
defaultMaxSessionsPerUser :: MaxSessionsPerUser
defaultMaxSessionsPerUser = MaxSessionsPerUser 30

-- | 許容範囲内であることを検証して 'MaxSessionsPerUser' を構築する。
mkMaxSessionsPerUser :: Int -> Either Text MaxSessionsPerUser
mkMaxSessionsPerUser n
    | n < minSessionsPerUser || n > maxSessionsPerUser =
        Left
            ( "Max sessions per user must be between "
                <> Txt.pack (show minSessionsPerUser)
                <> " and "
                <> Txt.pack (show maxSessionsPerUser)
                <> ", got "
                <> Txt.pack (show n)
            )
    | otherwise = Right (MaxSessionsPerUser n)

-- | 検証済み 'MaxSessionsPerUser' から生の 'Int' を取り出す。
maxSessionsPerUserValue :: MaxSessionsPerUser -> Int
maxSessionsPerUserValue cap = cap.unWrap

-- | SQLite @users@ テーブルに保存されたユーザーレコード。
data StoredUser = StoredUser
    { profile      :: !UserProfile
      -- ^ クライアントへ公開可能なユーザープロフィール
    , passwordHash :: !PasswordHash
      -- ^ PHC 形式 Argon2id パスワードハッシュ
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC)
    } deriving (Eq, Show)

-- | SQLite @sessions@ テーブルに保存されたセッションレコード。
data StoredSession = StoredSession
    { tokenHash        :: !SessionTokenHash
      -- ^ 生セッショントークンの SHA-256 ダイジェスト (主キー、API 非公開)
    , sessionId        :: !SessionId
      -- ^ アクティブセッション管理 API・UI で使用する公開用セッション ID
    , userId           :: !UserId
      -- ^ 所有ユーザー ID
    , csrfToken        :: !CsrfToken
      -- ^ このセッションに紐づく CSRF 対策トークン
    , createdAt        :: !UTCTime
      -- ^ セッション作成日時 (UTC)
    , expiresAt        :: !UTCTime
      -- ^ セッション失効日時 (UTC)
    , lastAccessedAt   :: !UTCTime
      -- ^ 最終アクセス日時 (UTC)
    , userAgentSummary :: !(Maybe Text)
      -- ^ サニタイズ済み User-Agent 要約
    , createdIp        :: !(Maybe Text)
      -- ^ セッション作成時の送信元 IP アドレス
    , lastSeenIp       :: !(Maybe Text)
      -- ^ 最終アクセス時の送信元 IP アドレス
    } deriving (Eq, Show)

-- | セッション作成・ローテーション時に記録するクライアント環境メタデータ。
data SessionClientMeta = SessionClientMeta
    { userAgentSummary :: !(Maybe Text)
      -- ^ サニタイズ済み User-Agent 要約
    , clientIp         :: !(Maybe Text)
      -- ^ 正規化済みクライアント IP アドレス
    } deriving (Eq, Show)

emptySessionClientMeta :: SessionClientMeta
emptySessionClientMeta = SessionClientMeta
    { userAgentSummary = Nothing
    , clientIp         = Nothing
    }

-- | 生の @User-Agent@ 文字列およびクライアント IP からサニタイズ済みの 'SessionClientMeta' を構築する。
mkSessionClientMeta :: Maybe Text -> Maybe Text -> SessionClientMeta
mkSessionClientMeta mRawUa mRawIp = SessionClientMeta
    { userAgentSummary = summarizeUserAgent mRawUa
    , clientIp         = normalizeSessionIp mRawIp
    }

-- | 生の HTTP @User-Agent@ ヘッダから制御文字を除去し、有界なブラウザ／OS 要約へ変換する。
summarizeUserAgent :: Maybe Text -> Maybe Text
summarizeUserAgent Nothing = Nothing
summarizeUserAgent (Just rawUa) =
    let bounded :: Text
        bounded = Txt.take 512 rawUa

        cleaned :: Text
        cleaned = Txt.unwords (Txt.words (Txt.map replaceSpaceControl (Txt.filter isAllowedChar bounded)))

        lowered :: Text
        lowered = Txt.toLower cleaned

        mBrowser :: Maybe Text
        mBrowser
            | anyInfix ["edg/", "edga/", "edgios/", "edge/"] lowered = Just "Edge"
            | anyInfix ["opr/", "opera"] lowered                     = Just "Opera"
            | anyInfix ["firefox/", "fxios/"] lowered                = Just "Firefox"
            | anyInfix ["crios/", "chrome/", "chromium/", "headlesschrome/"] lowered = Just "Chrome"
            | Txt.isInfixOf "safari/" lowered                        = Just "Safari"
            | Txt.isInfixOf "playwright" lowered                     = Just "Playwright"
            | Txt.isInfixOf "curl/" lowered                          = Just "curl"
            | otherwise                                              = Nothing

        mOs :: Maybe Text
        mOs
            | Txt.isInfixOf "iphone" lowered             = Just "iPhone"
            | Txt.isInfixOf "ipad" lowered               = Just "iPad"
            | Txt.isInfixOf "android" lowered            = Just "Android"
            | Txt.isInfixOf "windows" lowered            = Just "Windows"
            | Txt.isInfixOf "cros" lowered               = Just "ChromeOS"
            | anyInfix ["macintosh", "mac os x"] lowered = Just "macOS"
            | Txt.isInfixOf "linux" lowered              = Just "Linux"
            | otherwise                                  = Nothing
    in  if Txt.null cleaned
            then Nothing
            else case (mBrowser, mOs) of
                (Just br, Just os)  -> Just (br <> " on " <> os)
                (Just br, Nothing)  -> Just br
                (Nothing, Just os)  -> Just ("Browser on " <> os)
                (Nothing, Nothing)  -> Just (Txt.take 64 cleaned)
  where
    replaceSpaceControl :: Char -> Char
    replaceSpaceControl '\r' = ' '
    replaceSpaceControl '\n' = ' '
    replaceSpaceControl '\t' = ' '
    replaceSpaceControl ch   = ch

    isAllowedChar :: Char -> Bool
    isAllowedChar '\r' = True
    isAllowedChar '\n' = True
    isAllowedChar '\t' = True
    isAllowedChar ch   = not (Char.isControl ch)

    anyInfix :: [Text] -> Text -> Bool
    anyInfix needles hay = any (`Txt.isInfixOf` hay) needles

-- | セッションメタデータ保存用にクライアント IP を正規化する。
normalizeSessionIp :: Maybe Text -> Maybe Text
normalizeSessionIp Nothing = Nothing
normalizeSessionIp (Just rawIp) =
    let trimmed :: Text
        trimmed = Txt.strip rawIp
    in  if Txt.null trimmed || Txt.toLower trimmed == "unknown"
            then Nothing
            else parseCanonicalIp trimmed

sanitizeStoredUaSummary :: Maybe Text -> Maybe Text
sanitizeStoredUaSummary Nothing = Nothing
sanitizeStoredUaSummary (Just rawSummary) =
    let cleaned :: Text
        cleaned = Txt.take 128 (Txt.unwords (Txt.words (Txt.filter (not . Char.isControl) rawSummary)))
    in  if Txt.null cleaned
            then Nothing
            else Just cleaned

-- | セッション検証に成功した際に返却する認証済みコンテキスト。
data AuthenticatedSession = AuthenticatedSession
    { session :: !StoredSession
      -- ^ 有効なセッションレコード
    , user    :: !UserProfile
      -- ^ セッション所有者の公開プロフィール
    } deriving (Eq, Show)

data UserDbRow = UserDbRow
    { userId       :: !Text
    , username     :: !Text
    , displayName  :: !(Maybe Text)
    , passwordHash :: !Text
    , createdAt    :: !Int64
    , updatedAt    :: !Int64
    }

instance FromRow UserDbRow where
    fromRow = UserDbRow <$> field <*> field <*> field <*> field <*> field <*> field

data SessionJoinDbRow = SessionJoinDbRow
    { tokenHash        :: !Text
    , sessionId        :: !Text
    , userId           :: !Text
    , csrfToken        :: !Text
    , sessionCreatedAt :: !Int64
    , sessionExpiresAt :: !Int64
    , lastAccessedAt   :: !Int64
    , userAgentSummary :: !(Maybe Text)
    , createdIp        :: !(Maybe Text)
    , lastSeenIp       :: !(Maybe Text)
    , username         :: !Text
    , displayName      :: !(Maybe Text)
    , userCreatedAt    :: !Int64
    }

instance FromRow SessionJoinDbRow where
    fromRow =
        SessionJoinDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data ActiveSessionDbRow = ActiveSessionDbRow
    { tokenHash        :: !Text
    , sessionId        :: !Text
    , createdAt        :: !Int64
    , lastAccessedAt   :: !Int64
    , expiresAt        :: !Int64
    , userAgentSummary :: !(Maybe Text)
    , createdIp        :: !(Maybe Text)
    , lastSeenIp       :: !(Maybe Text)
    }

instance FromRow ActiveSessionDbRow where
    fromRow =
        ActiveSessionDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

-- | 新しい UUIDv4 の 'UserId' と現在時刻を用いてユーザーを新規作成する。
createUser ::
       StorageHandle
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> IO (Either StorageError StoredUser)
createUser handle uname mDisplayName pwHash = do
    rawUuid <- UUID4.nextRandom
    now <- getCurrentTime
    case mkUserId (UUID.toText rawUuid) of
        Left err  -> pure (Left (StorageValidationError err))
        Right uid -> createUserWith handle uid now uname mDisplayName pwHash

-- | 明示的に指定した 'UserId' と作成日時を用いてユーザーを新規作成する。
createUserWith ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> IO (Either StorageError StoredUser)
createUserWith handle uid now uname mDisplayName pwHash =
    runImmediateTx handle (insertUserInTx uid now uname mDisplayName pwHash)

-- | ユーザー ID でユーザーを検索する。
getUserById ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError (Maybe StoredUser))
getUserById handle uid =
    runReadTx handle $ do
        mRow <- txQueryOptional
            ("user id=" <> toText uid)
            "SELECT id, username, display_name, password_hash, created_at, updated_at\
            \ FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadOnly (Maybe UserDbRow)
        traverse (txLiftEither . decodeUserRow) mRow

-- | 正規化済みユーザー名でユーザーを検索する。
getUserByUsername ::
       StorageHandle
    -> Username
    -> IO (Either StorageError (Maybe StoredUser))
getUserByUsername handle uname =
    runReadTx handle $ do
        mRow <- txQueryOptional
            ("user username=" <> toText uname)
            "SELECT id, username, display_name, password_hash, created_at, updated_at\
            \ FROM users WHERE username = ?"
            (Only (toText uname))
            :: StorageTx 'ReadOnly (Maybe UserDbRow)
        traverse (txLiftEither . decodeUserRow) mRow

-- | 全ユーザーを登録日時昇順・ユーザー名昇順で取得する (管理 CLI 向け)。
listUsers :: StorageHandle -> IO (Either StorageError [UserProfile])
listUsers handle =
    runReadTx handle $ do
        rows <- txQuery_
            "SELECT id, username, display_name, password_hash, created_at, updated_at\
            \ FROM users ORDER BY created_at ASC, username ASC"
            :: StorageTx 'ReadOnly [UserDbRow]
        users <- txLiftEither (traverse decodeUserRow rows)
        pure (map (.profile) users)

-- | 指定ユーザーの表示名を更新し、更新後の 'UserProfile' を返す。
updateUserDisplayName ::
       StorageHandle
    -> UserId
    -> Maybe DisplayName
    -> IO (Either StorageError UserProfile)
updateUserDisplayName handle uid mDisplayName = do
    now <- getCurrentTime
    runImmediateTx handle $ do
        mRow <- txQueryOptional
            ("user id=" <> toText uid)
            "SELECT id, username, display_name, password_hash, created_at, updated_at\
            \ FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite (Maybe UserDbRow)
        case mRow of
            Nothing -> txThrowError (UserNotFound uid)
            Just row -> do
                stored <- txLiftEither (decodeUserRow row)
                txExecute
                    "UPDATE users SET display_name = ?, updated_at = ? WHERE id = ?"
                    ( fmap toText mDisplayName
                    , utcTimeToUnixMicros (truncateToMicros now)
                    , toText uid
                    )
                pure UserProfile
                    { id          = stored.profile.id
                    , username    = stored.profile.username
                    , displayName = mDisplayName
                    , createdAt   = stored.profile.createdAt
                    }

-- | 指定ユーザーのパスワードハッシュを更新し、同一トランザクション内で全セッション失効およびレート制限解除を行う。
updateUserPassword ::
       StorageHandle
    -> UserId
    -> PasswordHash
    -> IO (Either StorageError ())
updateUserPassword handle uid newPwHash = do
    now <- getCurrentTime
    runImmediateTx handle $ do
        rows <- txQuery
            "SELECT username FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite [Only Text]
        case rows of
            [] -> txThrowError (UserNotFound uid)
            (Only rawUname : _) -> do
                txExecute
                    "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?"
                    ( passwordHashToText newPwHash
                    , utcTimeToUnixMicros (truncateToMicros now)
                    , toText uid
                    )
                txExecute "DELETE FROM sessions WHERE user_id = ?" (Only (toText uid))
                _ <- deleteUserRateLimitsInTx rawUname
                pure ()

-- | 指定ユーザーのパスワードハッシュを更新し、既存全セッション失効・新規セッション発行を原子的に行う。
changeUserPasswordAndRotateSession ::
       StorageHandle
    -> UserId
    -> PasswordHash
    -> SessionTtlSeconds
    -> IO (Either StorageError (UserProfile, SessionToken, StoredSession))
changeUserPasswordAndRotateSession handle uid newPwHash ttl =
    changeUserPasswordAndRotateSessionWithMeta handle uid newPwHash ttl emptySessionClientMeta

-- | クライアントメタデータ付きでパスワードハッシュ更新・全セッション失効・新規セッション発行を原子的に行う。
changeUserPasswordAndRotateSessionWithMeta ::
       StorageHandle
    -> UserId
    -> PasswordHash
    -> SessionTtlSeconds
    -> SessionClientMeta
    -> IO (Either StorageError (UserProfile, SessionToken, StoredSession))
changeUserPasswordAndRotateSessionWithMeta handle uid newPwHash ttl clientMeta = do
    rawToken <- generateSessionToken
    eCsrf <- generateCsrfToken
    case eCsrf of
        Left err ->
            pure (Left (CorruptedData ("Failed to generate CSRF token: " <> toText err)))
        Right csrf -> do
            now <- getCurrentTime
            let created :: UTCTime
                created = truncateToMicros now

                expires :: UTCTime
                expires = truncateToMicros (addUTCTime (sessionTtlDiffTime ttl) now)

                tokenHashVal :: SessionTokenHash
                tokenHashVal = hashSessionToken rawToken
            runImmediateTx handle $ do
                mRow <- txQueryOptional
                    ("user id=" <> toText uid)
                    "SELECT id, username, display_name, password_hash, created_at, updated_at\
                    \ FROM users WHERE id = ?"
                    (Only (toText uid))
                    :: StorageTx 'ReadWrite (Maybe UserDbRow)
                case mRow of
                    Nothing -> txThrowError (UserNotFound uid)
                    Just row -> do
                        stored <- txLiftEither (decodeUserRow row)
                        txExecute
                            "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?"
                            ( passwordHashToText newPwHash
                            , utcTimeToUnixMicros created
                            , toText uid
                            )
                        txExecute "DELETE FROM sessions WHERE user_id = ?" (Only (toText uid))
                        sess <- insertSessionWithLimitInTx defaultMaxSessionsPerUser tokenHashVal uid csrf created expires clientMeta
                        pure (stored.profile, rawToken, sess)

-- | 指定ユーザーを削除する (所有文書・タグ・リビジョン・セッションは ON DELETE CASCADE、レート制限も掃除)。
deleteUserById ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError ())
deleteUserById handle uid =
    runImmediateTx handle $ do
        rows <- txQuery
            "SELECT username FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite [Only Text]
        case rows of
            [] -> txThrowError (UserNotFound uid)
            (Only rawUname : _) -> do
                _ <- deleteUserRateLimitsInTx rawUname
                txExecute "DELETE FROM users WHERE id = ?" (Only (toText uid))

-- | 暗号乱数による生 'SessionToken' と 'CsrfToken' を発行し、SHA-256 ダイジェストを永続化する。
createSession ::
       StorageHandle
    -> UserId
    -> SessionTtlSeconds
    -> IO (Either StorageError (SessionToken, StoredSession))
createSession handle uid ttl = do
    rawToken <- generateSessionToken
    eCsrf <- generateCsrfToken
    case eCsrf of
        Left err ->
            pure (Left (CorruptedData ("Failed to generate CSRF token: " <> toText err)))
        Right csrf -> do
            now <- getCurrentTime
            let tokenHashVal :: SessionTokenHash
                tokenHashVal = hashSessionToken rawToken

                expiresAtVal :: UTCTime
                expiresAtVal = addUTCTime (sessionTtlDiffTime ttl) now
            eStored <- createSessionWith handle tokenHashVal uid csrf now expiresAtVal
            pure (fmap (rawToken,) eStored)

-- | 明示的なトークンハッシュ・CSRF トークン・作成/失効日時を指定して既定セッション上限でセッションを永続化する。
createSessionWith ::
       StorageHandle
    -> SessionTokenHash
    -> UserId
    -> CsrfToken
    -> UTCTime
    -> UTCTime
    -> IO (Either StorageError StoredSession)
createSessionWith handle =
    createSessionWithLimit handle defaultMaxSessionsPerUser

-- | 明示的な最大アクティブセッション数上限付きでセッションを永続化する。
createSessionWithLimit ::
       StorageHandle
    -> MaxSessionsPerUser
    -> SessionTokenHash
    -> UserId
    -> CsrfToken
    -> UTCTime
    -> UTCTime
    -> IO (Either StorageError StoredSession)
createSessionWithLimit handle maxSessions tokenHashVal uid csrf now expiresAtRaw =
    let created :: UTCTime
        created = truncateToMicros now

        expires :: UTCTime
        expires = truncateToMicros expiresAtRaw
    in  if expires <= created
            then pure (Left (CorruptedData "Session expiration timestamp must be strictly after creation timestamp"))
            else runImmediateTx handle $
                insertSessionWithLimitInTx maxSessions tokenHashVal uid csrf created expires emptySessionClientMeta

-- | クライアントメタデータ付きで新規ユーザー作成および初回セッション発行を原子的に行う。
registerUserWithSessionWithMeta ::
       StorageHandle
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> SessionTtlSeconds
    -> MaxSessionsPerUser
    -> Maybe SessionTokenHash
    -> SessionClientMeta
    -> IO (Either StorageError (StoredUser, SessionToken, StoredSession))
registerUserWithSessionWithMeta handle uname mDisplayName pwHash ttl maxSessions mOldSessionHash clientMeta = do
    rawUuid <- UUID4.nextRandom
    case mkUserId (UUID.toText rawUuid) of
        Left err  -> pure (Left (StorageValidationError err))
        Right uid -> do
            rawToken <- generateSessionToken
            eCsrf <- generateCsrfToken
            case eCsrf of
                Left err ->
                    pure (Left (CorruptedData ("Failed to generate CSRF token: " <> toText err)))
                Right csrf -> do
                    now <- getCurrentTime
                    let created :: UTCTime
                        created = truncateToMicros now

                        expires :: UTCTime
                        expires = truncateToMicros (addUTCTime (sessionTtlDiffTime ttl) created)

                        tokenHashVal :: SessionTokenHash
                        tokenHashVal = hashSessionToken rawToken
                    runImmediateTx handle $ do
                        storedUser <- insertUserInTx uid created uname mDisplayName pwHash
                        _ <- purgeExpiredSessionsInTx created
                        forM_ mOldSessionHash deleteSessionByHashInTx
                        sess <- insertSessionWithLimitInTx maxSessions tokenHashVal uid csrf created expires clientMeta
                        pure (storedUser, rawToken, sess)

-- | クライアントメタデータ付きでログイン時のセッションローテーションを原子的に行う。
rotateLoginSessionWithMeta ::
       StorageHandle
    -> UserId
    -> SessionTtlSeconds
    -> MaxSessionsPerUser
    -> Maybe SessionTokenHash
    -> SessionClientMeta
    -> IO (Either StorageError (SessionToken, StoredSession))
rotateLoginSessionWithMeta handle uid ttl maxSessions mOldSessionHash clientMeta = do
    rawToken <- generateSessionToken
    eCsrf <- generateCsrfToken
    case eCsrf of
        Left err ->
            pure (Left (CorruptedData ("Failed to generate CSRF token: " <> toText err)))
        Right csrf -> do
            now <- getCurrentTime
            let created :: UTCTime
                created = truncateToMicros now

                expires :: UTCTime
                expires = truncateToMicros (addUTCTime (sessionTtlDiffTime ttl) created)

                tokenHashVal :: SessionTokenHash
                tokenHashVal = hashSessionToken rawToken
            runImmediateTx handle $ do
                forM_ mOldSessionHash deleteSessionByHashInTx
                _ <- purgeExpiredSessionsInTx created
                sess <- insertSessionWithLimitInTx maxSessions tokenHashVal uid csrf created expires clientMeta
                pure (rawToken, sess)

-- | ログアウト時の対象セッション削除および期限切れセッション掃除を原子的に実行する。
logoutSession ::
       StorageHandle
    -> SessionTokenHash
    -> IO (Either StorageError ())
logoutSession handle tokenHashVal = do
    now <- getCurrentTime
    runImmediateTx handle $ do
        deleteSessionByHashInTx tokenHashVal
        _ <- purgeExpiredSessionsInTx (truncateToMicros now)
        pure ()

-- | Cookie から受け取った生 'SessionToken' を現在時刻で照合し、有効なセッションとユーザーを返す。
lookupValidSession ::
       StorageHandle
    -> SessionToken
    -> IO (Either StorageError (Maybe AuthenticatedSession))
lookupValidSession handle rawToken = do
    now <- getCurrentTime
    lookupValidSessionAt handle (hashSessionToken rawToken) now

-- | 指定した基準時刻 @now@ において有効 (@expires_at > now@) なセッションと所有ユーザーを取得する。
lookupValidSessionAt ::
       StorageHandle
    -> SessionTokenHash
    -> UTCTime
    -> IO (Either StorageError (Maybe AuthenticatedSession))
lookupValidSessionAt handle tokenHashVal now =
    runReadTx handle $ do
        let nowUs :: Int64
            nowUs = utcTimeToUnixMicros now
        mRow <- txQueryOptional
            ("session primary key: " <> toText tokenHashVal)
            "SELECT s.token_hash, s.session_id, s.user_id, s.csrf_token, s.created_at, s.expires_at, s.last_accessed_at,\
            \ s.user_agent_summary, s.created_ip, s.last_seen_ip,\
            \ u.username, u.display_name, u.created_at\
            \ FROM sessions s\
            \ INNER JOIN users u ON u.id = s.user_id\
            \ WHERE s.token_hash = ? AND s.expires_at > ?"
            (toText tokenHashVal, nowUs)
            :: StorageTx 'ReadOnly (Maybe SessionJoinDbRow)
        traverse (txLiftEither . decodeSessionJoinRow) mRow

-- | 指定ユーザーに属する現在時刻時点で有効なセッション一覧を取得する。
listUserActiveSessions ::
       StorageHandle
    -> UserId
    -> SessionTokenHash
    -> IO (Either StorageError [ActiveSessionInfo])
listUserActiveSessions handle uid currentTokenHash = do
    now <- getCurrentTime
    listUserActiveSessionsAt handle uid currentTokenHash now

-- | 明示的な基準時刻 @now@ で指定ユーザーの有効セッション一覧を取得する。
listUserActiveSessionsAt ::
       StorageHandle
    -> UserId
    -> SessionTokenHash
    -> UTCTime
    -> IO (Either StorageError [ActiveSessionInfo])
listUserActiveSessionsAt handle uid currentTokenHash now =
    runReadTx handle $ do
        let nowUs :: Int64
            nowUs = utcTimeToUnixMicros (truncateToMicros now)

            curHashText :: Text
            curHashText = toText currentTokenHash
        rows <- txQuery
            "SELECT token_hash, session_id, created_at, last_accessed_at, expires_at,\
            \ user_agent_summary, created_ip, last_seen_ip\
            \ FROM sessions\
            \ WHERE user_id = ? AND expires_at > ?\
            \ ORDER BY CASE WHEN token_hash = ? THEN 0 ELSE 1 END ASC,\
            \          last_accessed_at DESC, created_at DESC, session_id ASC"
            (toText uid, nowUs, curHashText)
            :: StorageTx 'ReadOnly [ActiveSessionDbRow]
        txLiftEither (traverse (decodeActiveSessionRow curHashText) rows)

-- | 有効なセッションの @last_accessed_at@ および延長後 @expires_at@ を更新する。
touchSessionAt ::
       StorageHandle
    -> SessionTokenHash
    -> UTCTime
    -> Maybe UTCTime
    -> IO (Either StorageError Bool)
touchSessionAt handle tokenHashVal now mNewExpiresAt =
    touchSessionWithIpAt handle tokenHashVal now mNewExpiresAt Nothing

-- | 有効なセッションの @last_accessed_at@・任意の延長後 @expires_at@・@last_seen_ip@ を更新する。
touchSessionWithIpAt ::
       StorageHandle
    -> SessionTokenHash
    -> UTCTime
    -> Maybe UTCTime
    -> Maybe Text
    -> IO (Either StorageError Bool)
touchSessionWithIpAt handle tokenHashVal now mNewExpiresAt mRawIp =
    let accessed :: UTCTime
        accessed = truncateToMicros now

        mNextExpires :: Maybe UTCTime
        mNextExpires = fmap truncateToMicros mNewExpiresAt

        mNormIp :: Maybe Text
        mNormIp = normalizeSessionIp mRawIp
    in  case mNextExpires of
            Just nextExp
                | nextExp <= accessed ->
                    pure (Left (CorruptedData "Extended session expiration timestamp must be strictly after access timestamp"))
            _ ->
                runImmediateTx handle $ do
                    let accessedUs :: Int64
                        accessedUs = utcTimeToUnixMicros accessed
                    case (mNextExpires, mNormIp) of
                        (Nothing, Nothing) ->
                            txExecute
                                "UPDATE sessions SET last_accessed_at = ?\
                                \ WHERE token_hash = ? AND expires_at > ?"
                                (accessedUs, toText tokenHashVal, accessedUs)
                        (Nothing, Just ip) ->
                            txExecute
                                "UPDATE sessions SET last_accessed_at = ?, last_seen_ip = ?\
                                \ WHERE token_hash = ? AND expires_at > ?"
                                (accessedUs, ip, toText tokenHashVal, accessedUs)
                        (Just nextExp, Nothing) ->
                            txExecute
                                "UPDATE sessions SET last_accessed_at = ?, expires_at = ?\
                                \ WHERE token_hash = ? AND expires_at > ?"
                                (accessedUs, utcTimeToUnixMicros nextExp, toText tokenHashVal, accessedUs)
                        (Just nextExp, Just ip) ->
                            txExecute
                                "UPDATE sessions SET last_accessed_at = ?, expires_at = ?, last_seen_ip = ?\
                                \ WHERE token_hash = ? AND expires_at > ?"
                                (accessedUs, utcTimeToUnixMicros nextExp, ip, toText tokenHashVal, accessedUs)
                    updatedRows <- txChanges
                    pure (updatedRows > 0)

-- | 生の 'SessionToken' に対応するセッションを冪等に削除する。
deleteSession ::
       StorageHandle
    -> SessionToken
    -> IO (Either StorageError ())
deleteSession handle rawToken =
    deleteSessionByHash handle (hashSessionToken rawToken)

-- | トークンハッシュに対応するセッションを冪等に削除する。
deleteSessionByHash ::
       StorageHandle
    -> SessionTokenHash
    -> IO (Either StorageError ())
deleteSessionByHash handle tokenHashVal =
    runImmediateTx handle (deleteSessionByHashInTx tokenHashVal)

-- | 指定ユーザーに属する特定の公開用 @session_id@ のセッションを個別失効させる。
deleteUserSessionById ::
       StorageHandle
    -> UserId
    -> SessionTokenHash
    -> SessionId
    -> IO (Either StorageError ())
deleteUserSessionById handle uid currentTokenHash targetSessionId =
    runImmediateTx handle $ do
        rows <- txQuery
            "SELECT token_hash FROM sessions WHERE user_id = ? AND session_id = ? LIMIT 1"
            (toText uid, toText targetSessionId)
            :: StorageTx 'ReadWrite [Only Text]
        case rows of
            [] -> txThrowError (ActiveSessionNotFound targetSessionId)
            (Only rawHash : _)
                | rawHash == toText currentTokenHash ->
                    txThrowError (CannotRevokeCurrentSession targetSessionId)
                | otherwise ->
                    txExecute
                        "DELETE FROM sessions WHERE user_id = ? AND session_id = ?"
                        (toText uid, toText targetSessionId)

-- | 指定ユーザーに属する「現在セッション以外」のすべての有効セッションを一括失効させる。
deleteOtherUserSessions ::
       StorageHandle
    -> UserId
    -> SessionTokenHash
    -> IO (Either StorageError Int)
deleteOtherUserSessions handle uid currentTokenHash = do
    now <- getCurrentTime
    deleteOtherUserSessionsAt handle uid currentTokenHash now

-- | 明示的な現在時刻基準で「現在セッション以外」の有効セッションを一括失効させる。
deleteOtherUserSessionsAt ::
       StorageHandle
    -> UserId
    -> SessionTokenHash
    -> UTCTime
    -> IO (Either StorageError Int)
deleteOtherUserSessionsAt handle uid currentTokenHash now =
    runImmediateTx handle $ do
        let nowUs :: Int64
            nowUs = utcTimeToUnixMicros (truncateToMicros now)
        txExecute
            "DELETE FROM sessions WHERE user_id = ? AND token_hash <> ? AND expires_at > ?"
            (toText uid, toText currentTokenHash, nowUs)
        revokedActive <- txChanges
        txExecute
            "DELETE FROM sessions WHERE user_id = ? AND expires_at <= ?"
            (toText uid, nowUs)
        pure revokedActive

-- | 指定ユーザーに属するすべてのセッションを一括失効させ、削除件数を返す。
deleteUserSessions ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError Int)
deleteUserSessions handle uid =
    runImmediateTx handle $ do
        txExecute "DELETE FROM sessions WHERE user_id = ?" (Only (toText uid))
        txChanges

-- | 現在時刻時点で失効済みのセッションを一括削除し、削除件数を返す。
purgeExpiredSessions :: StorageHandle -> IO (Either StorageError Int)
purgeExpiredSessions handle = do
    now <- getCurrentTime
    purgeExpiredSessionsAt handle now

-- | 指定時刻 @now@ 時点で失効済みのセッションを一括削除し、削除件数を返す。
purgeExpiredSessionsAt ::
       StorageHandle
    -> UTCTime
    -> IO (Either StorageError Int)
purgeExpiredSessionsAt handle now =
    runImmediateTx handle (purgeExpiredSessionsInTx now)

insertUserInTx ::
       UserId
    -> UTCTime
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> StorageTx 'ReadWrite StoredUser
insertUserInTx uid now uname mDisplayName pwHash = do
    idTaken <- userIdExistsInTx uid
    when idTaken $
        txThrowError (UserIdAlreadyExists uid)
    nameTaken <- usernameExistsInTx uname
    when nameTaken $
        txThrowError (UsernameAlreadyExists uname)
    let timestamp :: UTCTime
        timestamp = truncateToMicros now

        timestampUs :: Int64
        timestampUs = utcTimeToUnixMicros timestamp

        stored :: StoredUser
        stored = StoredUser
            { profile      = UserProfile
                { id          = uid
                , username    = uname
                , displayName = mDisplayName
                , createdAt   = timestamp
                }
            , passwordHash = pwHash
            , updatedAt    = timestamp
            }
    txExecute
        "INSERT INTO users\
        \ (id, username, display_name, password_hash, created_at, updated_at)\
        \ VALUES (?, ?, ?, ?, ?, ?)"
        ( toText uid
        , toText uname
        , fmap toText mDisplayName
        , passwordHashToText pwHash
        , timestampUs
        , timestampUs
        )
    initUserStorageUsageInTx uid
    pure stored

insertSessionWithLimitInTx ::
       MaxSessionsPerUser
    -> SessionTokenHash
    -> UserId
    -> CsrfToken
    -> UTCTime
    -> UTCTime
    -> SessionClientMeta
    -> StorageTx 'ReadWrite StoredSession
insertSessionWithLimitInTx maxSessions tokenHashVal uid csrf created expires clientMeta = do
    exists <- userIdExistsInTx uid
    unless exists $
        txThrowError (UserNotFound uid)
    rawSessionUuid <- liftIO UUID4.nextRandom
    sid <- txLiftEither $
        first (\ vErr -> CorruptedData ("Failed to generate SessionId: " <> toText vErr)) (mkSessionId (UUID.toText rawSessionUuid))
    let createdUs :: Int64
        createdUs = utcTimeToUnixMicros created

        expiresUs :: Int64
        expiresUs = utcTimeToUnixMicros expires

        cap :: Int
        cap = maxSessionsPerUserValue maxSessions

        mUa :: Maybe Text
        mUa = sanitizeStoredUaSummary clientMeta.userAgentSummary

        mIp :: Maybe Text
        mIp = normalizeSessionIp clientMeta.clientIp
    countRows <- txQuery
        "SELECT COUNT(*) FROM sessions WHERE user_id = ? AND expires_at > ?"
        (toText uid, createdUs)
        :: StorageTx 'ReadWrite [Only Int]
    let existingCount :: Int
        existingCount = case countRows of
            [Only n] -> n
            _        -> 0

        evictCount :: Int
        evictCount = existingCount - cap + 1
    when (evictCount > 0) $
        txExecute
            "DELETE FROM sessions\
            \ WHERE token_hash IN (\
            \   SELECT token_hash FROM sessions\
            \   WHERE user_id = ? AND expires_at > ?\
            \   ORDER BY last_accessed_at ASC, created_at ASC, token_hash ASC\
            \   LIMIT ?\
            \ )"
            (toText uid, createdUs, evictCount)
    let stored :: StoredSession
        stored = StoredSession
            { tokenHash        = tokenHashVal
            , sessionId        = sid
            , userId           = uid
            , csrfToken        = csrf
            , createdAt        = created
            , expiresAt        = expires
            , lastAccessedAt   = created
            , userAgentSummary = mUa
            , createdIp        = mIp
            , lastSeenIp       = mIp
            }
    txExecute
        "INSERT INTO sessions\
        \ (token_hash, session_id, user_id, csrf_token, created_at, expires_at, last_accessed_at, user_agent_summary, created_ip, last_seen_ip)\
        \ VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
        ( ( toText tokenHashVal
          , toText sid
          , toText uid
          , toText csrf
          , createdUs
          )
        SQLite.:.
          ( expiresUs
          , createdUs
          , mUa
          , mIp
          , mIp
          )
        )
    pure stored

deleteSessionByHashInTx :: SessionTokenHash -> StorageTx 'ReadWrite ()
deleteSessionByHashInTx tokenHashVal =
    txExecute "DELETE FROM sessions WHERE token_hash = ?" (Only (toText tokenHashVal))

purgeExpiredSessionsInTx :: UTCTime -> StorageTx 'ReadWrite Int
purgeExpiredSessionsInTx now = do
    txExecute "DELETE FROM sessions WHERE expires_at <= ?" (Only (utcTimeToUnixMicros now))
    txChanges

userIdExistsInTx :: UserId -> StorageTx m Bool
userIdExistsInTx uid = do
    rows <- txQuery "SELECT 1 FROM users WHERE id = ? LIMIT 1" (Only (toText uid)) :: StorageTx m [Only Int]
    pure (not (null rows))

usernameExistsInTx :: Username -> StorageTx m Bool
usernameExistsInTx uname = do
    rows <- txQuery "SELECT 1 FROM users WHERE username = ? LIMIT 1" (Only (toText uname)) :: StorageTx m [Only Int]
    pure (not (null rows))

decodeUserRow :: UserDbRow -> Either StorageError StoredUser
decodeUserRow row = do
    uid          <- mapValidationToCorrupted "users.id" (mkUserId row.userId)
    uname        <- decodeCanonicalUsername row.username
    mDisplayName <- traverse (mapValidationToCorrupted "users.display_name" . mkDisplayName) row.displayName
    pwHash       <- first (\ err -> CorruptedData ("Invalid users.password_hash in database: " <> toText err)) (parsePasswordHash row.passwordHash)
    createdAt    <- unixMicrosToUtcTime row.createdAt
    updatedAt    <- unixMicrosToUtcTime row.updatedAt
    Right StoredUser
        { profile      = UserProfile
            { id          = uid
            , username    = uname
            , displayName = mDisplayName
            , createdAt   = createdAt
            }
        , passwordHash = pwHash
        , updatedAt    = updatedAt
        }

decodeSessionJoinRow :: SessionJoinDbRow -> Either StorageError AuthenticatedSession
decodeSessionJoinRow row = do
    tokenHashVal     <- first (\ err -> CorruptedData ("Invalid sessions.token_hash in database: " <> err)) (mkSessionTokenHash row.tokenHash)
    sid              <- mapValidationToCorrupted "sessions.session_id" (mkSessionId row.sessionId)
    uid              <- mapValidationToCorrupted "sessions.user_id" (mkUserId row.userId)
    csrf             <- mapValidationToCorrupted "sessions.csrf_token" (mkCsrfToken row.csrfToken)
    sessionCreatedAt <- unixMicrosToUtcTime row.sessionCreatedAt
    sessionExpiresAt <- unixMicrosToUtcTime row.sessionExpiresAt
    lastAccessedAt   <- unixMicrosToUtcTime row.lastAccessedAt
    uname            <- decodeCanonicalUsername row.username
    mDisplayName     <- traverse (mapValidationToCorrupted "users.display_name" . mkDisplayName) row.displayName
    userCreatedAt    <- unixMicrosToUtcTime row.userCreatedAt
    Right AuthenticatedSession
        { session = StoredSession
            { tokenHash        = tokenHashVal
            , sessionId        = sid
            , userId           = uid
            , csrfToken        = csrf
            , createdAt        = sessionCreatedAt
            , expiresAt        = sessionExpiresAt
            , lastAccessedAt   = lastAccessedAt
            , userAgentSummary = row.userAgentSummary
            , createdIp        = row.createdIp
            , lastSeenIp       = row.lastSeenIp
            }
        , user    = UserProfile
            { id          = uid
            , username    = uname
            , displayName = mDisplayName
            , createdAt   = userCreatedAt
            }
        }

decodeActiveSessionRow :: Text -> ActiveSessionDbRow -> Either StorageError ActiveSessionInfo
decodeActiveSessionRow curHashText row = do
    sid            <- mapValidationToCorrupted "sessions.session_id" (mkSessionId row.sessionId)
    createdAt      <- unixMicrosToUtcTime row.createdAt
    lastAccessedAt <- unixMicrosToUtcTime row.lastAccessedAt
    expiresAt      <- unixMicrosToUtcTime row.expiresAt
    Right ActiveSessionInfo
        { sessionId        = sid
        , createdAt        = createdAt
        , lastAccessedAt   = lastAccessedAt
        , expiresAt        = expiresAt
        , userAgentSummary = row.userAgentSummary
        , createdIp        = row.createdIp
        , lastSeenIp       = row.lastSeenIp
        , isCurrent        = row.tokenHash == curHashText
        }

decodeCanonicalUsername :: Text -> Either StorageError Username
decodeCanonicalUsername rawUsername = do
    uname <- mapValidationToCorrupted "users.username" (mkUsername rawUsername)
    if toText uname == rawUsername
        then Right uname
        else Left (CorruptedData ("Non-canonical users.username in database: " <> rawUsername))
