{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Auth
    ( -- * セッション有効期間・上限・IPv6 レート制限設定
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
    , Ipv6RateLimitPrefixBits
    , minIpv6RateLimitPrefixBits
    , maxIpv6RateLimitPrefixBits
    , defaultIpv6RateLimitPrefixBits
    , mkIpv6RateLimitPrefixBits
    , ipv6RateLimitPrefixBitsValue
      -- * 永続化ドメインレコード
    , StoredUser(..)
    , StoredSession(..)
    , AuthenticatedSession(..)
      -- * ユーザー永続化操作
    , createUser
    , createUserWith
    , getUserById
    , getUserByUsername
    , listUsers
    , updateUserDisplayName
    , updateUserPassword
    , changeUserPasswordAndRotateSession
    , deleteUserById
      -- * セッション永続化操作 (CGI 完全互換 SQLite バックエンド)
    , createSession
    , createSessionWith
    , createSessionWithLimit
    , registerUserWithSession
    , registerUserWithSessionWithLimit
    , rotateLoginSession
    , rotateLoginSessionWithLimit
    , logoutSession
    , lookupValidSession
    , lookupValidSessionAt
    , touchSessionAt
    , deleteSession
    , deleteSessionByHash
    , deleteUserSessions
    , purgeExpiredSessions
    , purgeExpiredSessionsAt
      -- * ブルートフォース・Argon2id DoS 防御 (CGI 互換 SQLite レート制限)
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
    , parseCanonicalIp
    , normalizeIpAddress
    , rateLimitIpBucket
    , TrustedProxyRange
    , parseTrustedProxyRange
    , parseTrustedProxiesList
    , ipMatchesTrustedProxy
    , purgeExpiredRateLimits
    , purgeExpiredRateLimitsAt
    ) where

import           Control.Monad                     (forM_, when)
import           Data.Bifunctor                    (first)
import           Data.Bits                         (shiftL, shiftR, (.&.), (.|.))
import qualified Data.Char                         as Char
import           Data.Maybe                        (fromMaybe)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import           Data.Time.Clock                   (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Data.Word                         (Word16, Word32)
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import           Numeric                           (readHex, showHex)
import           TamaTsuzura.Common.Auth
    ( CsrfToken
    , DisplayName
    , UserId
    , UserProfile(..)
    , Username
    , mkCsrfToken
    , mkDisplayName
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Common.Validation     (ValidationError)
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
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , catchSqliteErrors
    , formatSqliteUtcTime
    , parseSqliteUtcTime
    , truncateToMicros
    , withImmediateTransaction
    , withReadTransaction
    )
import           TamaTsuzura.Server.Storage.Types  (StorageError(..))
import           Text.Read                         (readMaybe)

-- | セッションの有効期間 (秒、'minSessionTtlSeconds'〜'maxSessionTtlSeconds')。
-- 0 以下や極端に長いセッション寿命による不正状態を型レベルで防ぐためコンストラクタを非公開とする。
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
-- Cookie を捨てた反復ログインによる @sessions@ テーブル無制限肥大化を防ぐため型レベルで範囲を強制する。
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

-- | IPv6 アドレスをレート制限バケットへ集約する際のプレフィックス長 (32〜128 ビット、既定 64)。
-- 一般的な ISP / VPS から割り当てられる @/64@ 範囲内の下位 64 ビットローテーションによる
-- レート制限回避および @auth_rate_limits@ 肥大化を防止する。
newtype Ipv6RateLimitPrefixBits = Ipv6RateLimitPrefixBits
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText Ipv6RateLimitPrefixBits where
    toText bits = "/" <> Txt.pack (show bits.unWrap)

instance Show Ipv6RateLimitPrefixBits where
    show = Txt.unpack . toText

-- | IPv6 レート制限プレフィックス長の下限 (32 ビット)。
minIpv6RateLimitPrefixBits :: Int
minIpv6RateLimitPrefixBits = 32

-- | IPv6 レート制限プレフィックス長の上限 (128 ビット = 個別アドレス)。
maxIpv6RateLimitPrefixBits :: Int
maxIpv6RateLimitPrefixBits = 128

-- | 既定の IPv6 レート制限プレフィックス長 (@/64@)。
defaultIpv6RateLimitPrefixBits :: Ipv6RateLimitPrefixBits
defaultIpv6RateLimitPrefixBits = Ipv6RateLimitPrefixBits 64

-- | 許容範囲内であることを検証して 'Ipv6RateLimitPrefixBits' を構築する。
mkIpv6RateLimitPrefixBits :: Int -> Either Text Ipv6RateLimitPrefixBits
mkIpv6RateLimitPrefixBits bits
    | bits < minIpv6RateLimitPrefixBits || bits > maxIpv6RateLimitPrefixBits =
        Left
            ( "IPv6 rate-limit prefix bits must be between "
                <> Txt.pack (show minIpv6RateLimitPrefixBits)
                <> " and "
                <> Txt.pack (show maxIpv6RateLimitPrefixBits)
                <> ", got "
                <> Txt.pack (show bits)
            )
    | otherwise = Right (Ipv6RateLimitPrefixBits bits)

-- | 検証済み 'Ipv6RateLimitPrefixBits' から生のビット数を取り出す。
ipv6RateLimitPrefixBitsValue :: Ipv6RateLimitPrefixBits -> Int
ipv6RateLimitPrefixBitsValue bits = bits.unWrap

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

-- | SQLite @users@ テーブルに保存されたユーザーレコード。
-- 認証検証に必要な 'PasswordHash' を含むため、HTTP レスポンスには必ず @profile@ のみを渡すこと。
data StoredUser = StoredUser
    { profile      :: !UserProfile
      -- ^ クライアントへ公開可能なユーザープロフィール
    , passwordHash :: !PasswordHash
      -- ^ PHC 形式 Argon2id パスワードハッシュ
    , updatedAt    :: !UTCTime
      -- ^ 最終更新日時 (UTC)
    } deriving (Eq, Show)

-- | SQLite @sessions@ テーブルに保存されたセッションレコード。
-- 生セッショントークンは保持せず、SHA-256 ダイジェスト ('SessionTokenHash') のみを保持する。
data StoredSession = StoredSession
    { tokenHash      :: !SessionTokenHash
      -- ^ 生セッショントークンの SHA-256 ダイジェスト (主キー)
    , userId         :: !UserId
      -- ^ 所有ユーザー ID
    , csrfToken      :: !CsrfToken
      -- ^ このセッションに紐づく CSRF 対策トークン
    , createdAt      :: !UTCTime
      -- ^ セッション作成日時 (UTC)
    , expiresAt      :: !UTCTime
      -- ^ セッション失効日時 (UTC、@expiresAt <= now@ で失効とみなす)
    , lastAccessedAt :: !UTCTime
      -- ^ 最終アクセス日時 (UTC)
    } deriving (Eq, Show)

-- | セッション検証に成功した際に返却する認証済みコンテキスト。
data AuthenticatedSession = AuthenticatedSession
    { session :: !StoredSession
      -- ^ 有効なセッションレコード
    , user    :: !UserProfile
      -- ^ セッション所有者の公開プロフィール
    } deriving (Eq, Show)

type UserRow = (Text, Text, Maybe Text, Text, Text, Text)

type SessionJoinRow = (Text, Text, Text, Text, Text, Text, Text, Maybe Text, Text)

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
-- 重複 ID は 'UserIdAlreadyExists'、重複ユーザー名 (小文字正規化済み) は 'UsernameAlreadyExists' を返す。
createUserWith ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> IO (Either StorageError StoredUser)
createUserWith handle uid now uname mDisplayName pwHash =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $
            insertUserInTx handle.connection uid now uname mDisplayName pwHash

-- | ユーザー ID でユーザーを検索する。存在しない場合は @Right Nothing@ を返す。
getUserById ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError (Maybe StoredUser))
getUserById handle uid =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT id, username, display_name, password_hash, created_at, updated_at\
                \ FROM users WHERE id = ?"
                (Only (toText uid))
                :: IO [UserRow]
            pure (decodeOptionalUserRow ("id=" <> toText uid) rows)

-- | 正規化済みユーザー名でユーザーを検索する。存在しない場合は @Right Nothing@ を返す。
getUserByUsername ::
       StorageHandle
    -> Username
    -> IO (Either StorageError (Maybe StoredUser))
getUserByUsername handle uname =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT id, username, display_name, password_hash, created_at, updated_at\
                \ FROM users WHERE username = ?"
                (Only (toText uname))
                :: IO [UserRow]
            pure (decodeOptionalUserRow ("username=" <> toText uname) rows)

-- | 全ユーザーを登録日時昇順・ユーザー名昇順で取得する (管理 CLI 向け)。
listUsers :: StorageHandle -> IO (Either StorageError [UserProfile])
listUsers handle =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            rows <- SQLite.query_
                handle.connection
                "SELECT id, username, display_name, password_hash, created_at, updated_at\
                \ FROM users ORDER BY created_at ASC, username ASC"
                :: IO [UserRow]
            pure (fmap (map (.profile)) (traverse decodeUserRow rows))

-- | 指定ユーザーの表示名を更新し、更新後の 'UserProfile' を返す。
updateUserDisplayName ::
       StorageHandle
    -> UserId
    -> Maybe DisplayName
    -> IO (Either StorageError UserProfile)
updateUserDisplayName handle uid mDisplayName = do
    now <- getCurrentTime
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT id, username, display_name, password_hash, created_at, updated_at\
                \ FROM users WHERE id = ?"
                (Only (toText uid))
                :: IO [UserRow]
            case decodeOptionalUserRow ("id=" <> toText uid) rows of
                Left err            -> pure (Left err)
                Right Nothing       -> pure (Left (UserNotFound uid))
                Right (Just stored) -> do
                    SQLite.execute
                        handle.connection
                        "UPDATE users SET display_name = ?, updated_at = ? WHERE id = ?"
                        ( fmap toText mDisplayName
                        , formatSqliteUtcTime (truncateToMicros now)
                        , toText uid
                        )
                    pure (Right stored.profile { displayName = mDisplayName })

-- | 指定ユーザーのパスワードハッシュを更新し、同一トランザクション内で全セッション失効およびレート制限解除を行う。
updateUserPassword ::
       StorageHandle
    -> UserId
    -> PasswordHash
    -> IO (Either StorageError ())
updateUserPassword handle uid newPwHash = do
    now <- getCurrentTime
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT username FROM users WHERE id = ?"
                (Only (toText uid))
                :: IO [Only Text]
            case rows of
                [] -> pure (Left (UserNotFound uid))
                (Only rawUname : _) -> do
                    SQLite.execute
                        handle.connection
                        "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?"
                        ( passwordHashToText newPwHash
                        , formatSqliteUtcTime (truncateToMicros now)
                        , toText uid
                        )
                    SQLite.execute
                        handle.connection
                        "DELETE FROM sessions WHERE user_id = ?"
                        (Only (toText uid))
                    _ <- deleteUserRateLimitsInTx handle.connection rawUname
                    pure (Right ())

-- | 指定ユーザーのパスワードハッシュを更新し、既存全セッションを失効させたうえで
-- 現在端末向けの新規セッション・CSRF トークンを単一の @BEGIN IMMEDIATE@ トランザクションで原子的に発行し、
-- トランザクション内の最新 'UserProfile' と併せて返す。
changeUserPasswordAndRotateSession ::
       StorageHandle
    -> UserId
    -> PasswordHash
    -> SessionTtlSeconds
    -> IO (Either StorageError (UserProfile, SessionToken, StoredSession))
changeUserPasswordAndRotateSession handle uid newPwHash ttl = do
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
            catchSqliteErrors $
                withImmediateTransaction handle.connection $ do
                    rows <- SQLite.query
                        handle.connection
                        "SELECT id, username, display_name, password_hash, created_at, updated_at\
                        \ FROM users WHERE id = ?"
                        (Only (toText uid))
                        :: IO [UserRow]
                    case decodeOptionalUserRow ("id=" <> toText uid) rows of
                        Left err            -> pure (Left err)
                        Right Nothing       -> pure (Left (UserNotFound uid))
                        Right (Just stored) -> do
                            SQLite.execute
                                handle.connection
                                "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?"
                                ( passwordHashToText newPwHash
                                , formatSqliteUtcTime created
                                , toText uid
                                )
                            SQLite.execute
                                handle.connection
                                "DELETE FROM sessions WHERE user_id = ?"
                                (Only (toText uid))
                            eSess <- insertSessionInTx handle.connection tokenHashVal uid csrf created expires
                            pure $ case eSess of
                                Left err    -> Left err
                                Right sess  -> Right (stored.profile, rawToken, sess)

-- | 指定ユーザーを削除する (所有文書・タグ・リビジョン・セッションは ON DELETE CASCADE、レート制限も併せて掃除)。
deleteUserById ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError ())
deleteUserById handle uid =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            rows <- SQLite.query
                handle.connection
                "SELECT username FROM users WHERE id = ?"
                (Only (toText uid))
                :: IO [Only Text]
            case rows of
                [] -> pure (Left (UserNotFound uid))
                (Only rawUname : _) -> do
                    _ <- deleteUserRateLimitsInTx handle.connection rawUname
                    SQLite.execute
                        handle.connection
                        "DELETE FROM users WHERE id = ?"
                        (Only (toText uid))
                    pure (Right ())

-- | 暗号乱数による生 'SessionToken' と 'CsrfToken' を発行し、
-- トークンの SHA-256 ダイジェストを SQLite へ永続化する。
-- 返却される生 'SessionToken' は @HttpOnly@ Cookie 設定にのみ使用し、DB・ログへは保存しない。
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
            pure $ case eStored of
                Left err     -> Left err
                Right stored -> Right (rawToken, stored)

-- | 明示的なトークンハッシュ・CSRF トークン・作成/失効日時を指定して既定セッション上限でセッションを永続化する。
-- 対象ユーザーが存在しない場合は外部キーエラーではなく 'UserNotFound' を返す。
-- 失効日時が作成日時以前の場合は不変条件違反として 'CorruptedData' を返し、不正なセッション永続化を防ぐ。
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
-- 超過分は @last_accessed_at@ が最古のセッションから自動追い出しする。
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
            else catchSqliteErrors $
                withImmediateTransaction handle.connection $
                    insertSessionWithLimitInTx handle.connection maxSessions tokenHashVal uid csrf created expires

-- | 新規ユーザー作成・期限切れセッション掃除・任意の前セッション失効・新規セッション発行を
-- 単一の @BEGIN IMMEDIATE@ トランザクションで原子的に実行する (既定セッション上限)。
-- セッション作成失敗時に孤立ユーザー行が残留する事態を防ぎ、CGI 環境でのロック競合回数を最小化する。
registerUserWithSession ::
       StorageHandle
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> SessionTtlSeconds
    -> Maybe SessionTokenHash
    -> IO (Either StorageError (StoredUser, SessionToken, StoredSession))
registerUserWithSession handle uname mDisplayName pwHash ttl =
    registerUserWithSessionWithLimit handle uname mDisplayName pwHash ttl defaultMaxSessionsPerUser

-- | ユーザーあたり最大セッション数上限を指定して新規ユーザー作成および初回セッション発行を原子的に行う。
registerUserWithSessionWithLimit ::
       StorageHandle
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> SessionTtlSeconds
    -> MaxSessionsPerUser
    -> Maybe SessionTokenHash
    -> IO (Either StorageError (StoredUser, SessionToken, StoredSession))
registerUserWithSessionWithLimit handle uname mDisplayName pwHash ttl maxSessions mOldSessionHash = do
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
                    catchSqliteErrors $
                        withImmediateTransaction handle.connection $ do
                            eUser <- insertUserInTx handle.connection uid created uname mDisplayName pwHash
                            case eUser of
                                Left err -> pure (Left err)
                                Right storedUser -> do
                                    _ <- purgeExpiredSessionsInTx handle.connection created
                                    forM_ mOldSessionHash (deleteSessionByHashInTx handle.connection)
                                    eSession <- insertSessionWithLimitInTx handle.connection maxSessions tokenHashVal uid csrf created expires
                                    pure (fmap (storedUser, rawToken,) eSession)

-- | ログイン成功時の旧セッション失効・期限切れセッション掃除・新セッション発行を
-- 単一の @BEGIN IMMEDIATE@ トランザクションで原子的に実行する (既定セッション上限)。
-- 新セッション作成に失敗した場合は旧セッション削除もロールバックされる。
rotateLoginSession ::
       StorageHandle
    -> UserId
    -> SessionTtlSeconds
    -> Maybe SessionTokenHash
    -> IO (Either StorageError (SessionToken, StoredSession))
rotateLoginSession handle uid ttl =
    rotateLoginSessionWithLimit handle uid ttl defaultMaxSessionsPerUser

-- | ユーザーあたり最大セッション数上限を指定してログイン時のセッションローテーションを原子的に行う。
rotateLoginSessionWithLimit ::
       StorageHandle
    -> UserId
    -> SessionTtlSeconds
    -> MaxSessionsPerUser
    -> Maybe SessionTokenHash
    -> IO (Either StorageError (SessionToken, StoredSession))
rotateLoginSessionWithLimit handle uid ttl maxSessions mOldSessionHash = do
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
            catchSqliteErrors $
                withImmediateTransaction handle.connection $ do
                    forM_ mOldSessionHash (deleteSessionByHashInTx handle.connection)
                    _ <- purgeExpiredSessionsInTx handle.connection created
                    eSession <- insertSessionWithLimitInTx handle.connection maxSessions tokenHashVal uid csrf created expires
                    pure (fmap (rawToken,) eSession)

-- | ログアウト時の対象セッション削除および期限切れセッション掃除を
-- 単一の @BEGIN IMMEDIATE@ トランザクションで原子的に実行する。
logoutSession ::
       StorageHandle
    -> SessionTokenHash
    -> IO (Either StorageError ())
logoutSession handle tokenHashVal = do
    now <- getCurrentTime
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            deleteSessionByHashInTx handle.connection tokenHashVal
            _ <- purgeExpiredSessionsInTx handle.connection (truncateToMicros now)
            pure (Right ())

-- | Cookie から受け取った生 'SessionToken' を現在時刻で照合し、有効なセッションとユーザーを返す。
-- 読み取り専用トランザクションのみを使用し、認証済み GET リクエストで SQLite 書き込みロックを取得しない。
lookupValidSession ::
       StorageHandle
    -> SessionToken
    -> IO (Either StorageError (Maybe AuthenticatedSession))
lookupValidSession handle rawToken = do
    now <- getCurrentTime
    lookupValidSessionAt handle (hashSessionToken rawToken) now

-- | 指定した基準時刻 @now@ において有効 (@expires_at > now@) なセッションと所有ユーザーを取得する。
-- 未存在または失効済みの場合は @Right Nothing@ を返す。
lookupValidSessionAt ::
       StorageHandle
    -> SessionTokenHash
    -> UTCTime
    -> IO (Either StorageError (Maybe AuthenticatedSession))
lookupValidSessionAt handle tokenHashVal now =
    catchSqliteErrors $
        withReadTransaction handle.connection $ do
            let nowText :: Text
                nowText = formatSqliteUtcTime now
            rows <- SQLite.query
                handle.connection
                "SELECT s.token_hash, s.user_id, s.csrf_token, s.created_at, s.expires_at, s.last_accessed_at,\
                \ u.username, u.display_name, u.created_at\
                \ FROM sessions s\
                \ INNER JOIN users u ON u.id = s.user_id\
                \ WHERE s.token_hash = ? AND s.expires_at > ?"
                (toText tokenHashVal, nowText)
                :: IO [SessionJoinRow]
            pure $ case rows of
                []    -> Right Nothing
                [row] -> Just <$> decodeSessionJoinRow row
                _     -> Left (CorruptedData ("Duplicate primary key for session: " <> toText tokenHashVal))

-- | 有効なセッションの @last_accessed_at@ (および必要に応じて延長後の @expires_at@) を更新する。
-- セッションが存在しないか既に失効済み (@expires_at <= now@) の場合は @Right False@ を返す。
touchSessionAt ::
       StorageHandle
    -> SessionTokenHash
    -> UTCTime
    -> Maybe UTCTime
    -> IO (Either StorageError Bool)
touchSessionAt handle tokenHashVal now mNewExpiresAt =
    let accessed :: UTCTime
        accessed = truncateToMicros now

        mNextExpires :: Maybe UTCTime
        mNextExpires = fmap truncateToMicros mNewExpiresAt
    in  case mNextExpires of
            Just nextExp
                | nextExp <= accessed ->
                    pure (Left (CorruptedData "Extended session expiration timestamp must be strictly after access timestamp"))
            _ ->
                catchSqliteErrors $
                    withImmediateTransaction handle.connection $ do
                        let accessedText :: Text
                            accessedText = formatSqliteUtcTime accessed
                        case mNextExpires of
                            Nothing ->
                                SQLite.execute
                                    handle.connection
                                    "UPDATE sessions SET last_accessed_at = ?\
                                    \ WHERE token_hash = ? AND expires_at > ?"
                                    (accessedText, toText tokenHashVal, accessedText)
                            Just nextExp ->
                                SQLite.execute
                                    handle.connection
                                    "UPDATE sessions SET last_accessed_at = ?, expires_at = ?\
                                    \ WHERE token_hash = ? AND expires_at > ?"
                                    (accessedText, formatSqliteUtcTime nextExp, toText tokenHashVal, accessedText)
                        updatedRows <- SQLite.changes handle.connection
                        pure (Right (updatedRows > 0))

-- | 生の 'SessionToken' に対応するセッションを冪等に削除 (ログアウト) する。
deleteSession ::
       StorageHandle
    -> SessionToken
    -> IO (Either StorageError ())
deleteSession handle rawToken =
    deleteSessionByHash handle (hashSessionToken rawToken)

-- | トークンハッシュに対応するセッションを冪等に削除する。
-- 対象行が既に存在しない場合でもエラーにせず @Right ()@ を返す。
deleteSessionByHash ::
       StorageHandle
    -> SessionTokenHash
    -> IO (Either StorageError ())
deleteSessionByHash handle tokenHashVal =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            deleteSessionByHashInTx handle.connection tokenHashVal
            pure (Right ())

-- | 指定ユーザーに属するすべてのセッションを一括失効させ、削除件数を返す。
deleteUserSessions ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError Int)
deleteUserSessions handle uid =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            SQLite.execute
                handle.connection
                "DELETE FROM sessions WHERE user_id = ?"
                (Only (toText uid))
            deleted <- SQLite.changes handle.connection
            pure (Right deleted)

-- | 現在時刻時点で失効済み (@expires_at <= now@) のセッションを一括削除し、削除件数を返す。
purgeExpiredSessions :: StorageHandle -> IO (Either StorageError Int)
purgeExpiredSessions handle = do
    now <- getCurrentTime
    purgeExpiredSessionsAt handle now

-- | 指定時刻 @now@ 時点で失効済み (@expires_at <= now@) のセッションを一括削除し、削除件数を返す。
-- CGI 環境では常駐バッチを持たないため、ログイン・登録時などの書き込み経路から適宜呼び出す設計とする。
purgeExpiredSessionsAt ::
       StorageHandle
    -> UTCTime
    -> IO (Either StorageError Int)
purgeExpiredSessionsAt handle now =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $
            Right <$> purgeExpiredSessionsInTx handle.connection now

insertUserInTx ::
       SQLite.Connection
    -> UserId
    -> UTCTime
    -> Username
    -> Maybe DisplayName
    -> PasswordHash
    -> IO (Either StorageError StoredUser)
insertUserInTx conn uid now uname mDisplayName pwHash = do
    idTaken <- userIdExists conn uid
    if idTaken
        then pure (Left (UserIdAlreadyExists uid))
        else do
            nameTaken <- usernameExists conn uname
            if nameTaken
                then pure (Left (UsernameAlreadyExists uname))
                else do
                    let timestamp :: UTCTime
                        timestamp = truncateToMicros now

                        timestampText :: Text
                        timestampText = formatSqliteUtcTime timestamp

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
                    SQLite.execute
                        conn
                        "INSERT INTO users\
                        \ (id, username, display_name, password_hash, created_at, updated_at)\
                        \ VALUES (?, ?, ?, ?, ?, ?)"
                        ( toText uid
                        , toText uname
                        , fmap toText mDisplayName
                        , passwordHashToText pwHash
                        , timestampText
                        , timestampText
                        )
                    pure (Right stored)

insertSessionInTx ::
       SQLite.Connection
    -> SessionTokenHash
    -> UserId
    -> CsrfToken
    -> UTCTime
    -> UTCTime
    -> IO (Either StorageError StoredSession)
insertSessionInTx conn = insertSessionWithLimitInTx conn defaultMaxSessionsPerUser

insertSessionWithLimitInTx ::
       SQLite.Connection
    -> MaxSessionsPerUser
    -> SessionTokenHash
    -> UserId
    -> CsrfToken
    -> UTCTime
    -> UTCTime
    -> IO (Either StorageError StoredSession)
insertSessionWithLimitInTx conn maxSessions tokenHashVal uid csrf created expires = do
    exists <- userIdExists conn uid
    if not exists
        then pure (Left (UserNotFound uid))
        else do
            let createdText :: Text
                createdText = formatSqliteUtcTime created

                expiresText :: Text
                expiresText = formatSqliteUtcTime expires

                cap :: Int
                cap = maxSessionsPerUserValue maxSessions

            -- 当該ユーザーの有効セッション件数 (expires_at > created) を検査し、
            -- 上限以上なら last_accessed_at 最古の有効セッションから追い出す。
            -- (失効済みセッションの物理掃除は register/rotate/logout/purgeExpiredSessions に委ね、
            -- 低レベル createSessionWith の決定論テスト互換性を維持する。)
            countRows <- SQLite.query
                conn
                "SELECT COUNT(*) FROM sessions WHERE user_id = ? AND expires_at > ?"
                (toText uid, createdText)
                :: IO [Only Int]
            let existingCount :: Int
                existingCount = case countRows of
                    [Only n] -> n
                    _        -> 0

                evictCount :: Int
                evictCount = existingCount - cap + 1
            when (evictCount > 0) $
                SQLite.execute
                    conn
                    "DELETE FROM sessions\
                    \ WHERE token_hash IN (\
                    \   SELECT token_hash FROM sessions\
                    \   WHERE user_id = ? AND expires_at > ?\
                    \   ORDER BY last_accessed_at ASC, created_at ASC, token_hash ASC\
                    \   LIMIT ?\
                    \ )"
                    (toText uid, createdText, evictCount)

            let stored :: StoredSession
                stored = StoredSession
                    { tokenHash      = tokenHashVal
                    , userId         = uid
                    , csrfToken      = csrf
                    , createdAt      = created
                    , expiresAt      = expires
                    , lastAccessedAt = created
                    }
            SQLite.execute
                conn
                "INSERT INTO sessions\
                \ (token_hash, user_id, csrf_token, created_at, expires_at, last_accessed_at)\
                \ VALUES (?, ?, ?, ?, ?, ?)"
                ( toText tokenHashVal
                , toText uid
                , toText csrf
                , createdText
                , expiresText
                , createdText
                )
            pure (Right stored)

deleteSessionByHashInTx :: SQLite.Connection -> SessionTokenHash -> IO ()
deleteSessionByHashInTx conn tokenHashVal =
    SQLite.execute
        conn
        "DELETE FROM sessions WHERE token_hash = ?"
        (Only (toText tokenHashVal))

purgeExpiredSessionsInTx :: SQLite.Connection -> UTCTime -> IO Int
purgeExpiredSessionsInTx conn now = do
    SQLite.execute
        conn
        "DELETE FROM sessions WHERE expires_at <= ?"
        (Only (formatSqliteUtcTime now))
    SQLite.changes conn

userIdExists :: SQLite.Connection -> UserId -> IO Bool
userIdExists conn uid = do
    rows <- SQLite.query
        conn
        "SELECT 1 FROM users WHERE id = ? LIMIT 1"
        (Only (toText uid))
        :: IO [Only Int]
    pure (not (null rows))

usernameExists :: SQLite.Connection -> Username -> IO Bool
usernameExists conn uname = do
    rows <- SQLite.query
        conn
        "SELECT 1 FROM users WHERE username = ? LIMIT 1"
        (Only (toText uname))
        :: IO [Only Int]
    pure (not (null rows))

decodeOptionalUserRow :: Text -> [UserRow] -> Either StorageError (Maybe StoredUser)
decodeOptionalUserRow _ []          = Right Nothing
decodeOptionalUserRow _ [row]       = Just <$> decodeUserRow row
decodeOptionalUserRow keyDesc _     = Left (CorruptedData ("Duplicate user row for " <> keyDesc))

decodeUserRow :: UserRow -> Either StorageError StoredUser
decodeUserRow (rawId, rawUsername, mRawDisplayName, rawPwHash, rawCreatedAt, rawUpdatedAt) = do
    uid          <- mapValidationToCorrupted "users.id" (mkUserId rawId)
    uname        <- decodeCanonicalUsername rawUsername
    mDisplayName <- traverse (mapValidationToCorrupted "users.display_name" . mkDisplayName) mRawDisplayName
    pwHash       <- first (\ err -> CorruptedData ("Invalid users.password_hash in database: " <> toText err)) (parsePasswordHash rawPwHash)
    createdAt    <- parseSqliteUtcTime rawCreatedAt
    updatedAt    <- parseSqliteUtcTime rawUpdatedAt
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

decodeSessionJoinRow :: SessionJoinRow -> Either StorageError AuthenticatedSession
decodeSessionJoinRow
    ( rawTokenHash
    , rawUserId
    , rawCsrfToken
    , rawSessionCreatedAt
    , rawSessionExpiresAt
    , rawLastAccessedAt
    , rawUsername
    , mRawDisplayName
    , rawUserCreatedAt
    ) = do
    tokenHashVal     <- first (\ err -> CorruptedData ("Invalid sessions.token_hash in database: " <> err)) (mkSessionTokenHash rawTokenHash)
    uid              <- mapValidationToCorrupted "sessions.user_id" (mkUserId rawUserId)
    csrf             <- mapValidationToCorrupted "sessions.csrf_token" (mkCsrfToken rawCsrfToken)
    sessionCreatedAt <- parseSqliteUtcTime rawSessionCreatedAt
    sessionExpiresAt <- parseSqliteUtcTime rawSessionExpiresAt
    lastAccessedAt   <- parseSqliteUtcTime rawLastAccessedAt
    uname            <- decodeCanonicalUsername rawUsername
    mDisplayName     <- traverse (mapValidationToCorrupted "users.display_name" . mkDisplayName) mRawDisplayName
    userCreatedAt    <- parseSqliteUtcTime rawUserCreatedAt
    Right AuthenticatedSession
        { session = StoredSession
            { tokenHash      = tokenHashVal
            , userId         = uid
            , csrfToken      = csrf
            , createdAt      = sessionCreatedAt
            , expiresAt      = sessionExpiresAt
            , lastAccessedAt = lastAccessedAt
            }
        , user    = UserProfile
            { id          = uid
            , username    = uname
            , displayName = mDisplayName
            , createdAt   = userCreatedAt
            }
        }

decodeCanonicalUsername :: Text -> Either StorageError Username
decodeCanonicalUsername rawUsername = do
    uname <- mapValidationToCorrupted "users.username" (mkUsername rawUsername)
    if toText uname == rawUsername
        then Right uname
        else Left (CorruptedData ("Non-canonical users.username in database: " <> rawUsername))

mapValidationToCorrupted :: Text -> Either ValidationError a -> Either StorageError a
mapValidationToCorrupted columnName =
    first (\ err -> CorruptedData ("Invalid " <> columnName <> " in database: " <> toText err))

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
    catchSqliteErrors $
        withReadTransaction handle.connection $
            go Nothing keys
  where
    go :: Maybe Int -> [Text] -> IO (Either StorageError (Maybe Int))
    go acc [] = pure (Right acc)
    go acc (k : ks) = do
        rows <- SQLite.query
            handle.connection
            "SELECT locked_until FROM auth_rate_limits WHERE rate_key = ?"
            (Only k)
            :: IO [Only Text]
        case rows of
            [] -> go acc ks
            [Only rawLockedUntil] ->
                case parseSqliteUtcTime rawLockedUntil of
                    Left err -> pure (Left err)
                    Right lockedUntil
                        | lockedUntil > now ->
                            let remaining :: Int
                                remaining = max 1 (ceiling (diffUTCTime lockedUntil now))
                                nextAcc :: Maybe Int
                                nextAcc = Just (maybe remaining (max remaining) acc)
                            in  go nextAcc ks
                        | otherwise -> go acc ks
            _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> k)))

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

        staleCutoff :: Text
        staleCutoff = formatSqliteUtcTime (addUTCTime (-86400) nowTrunc)
    in  catchSqliteErrors $
            withImmediateTransaction handle.connection $ do
                SQLite.execute
                    handle.connection
                    "DELETE FROM auth_rate_limits WHERE updated_at < ? AND locked_until <= ?"
                    (staleCutoff, formatSqliteUtcTime nowTrunc)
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
                SQLite.execute
                    handle.connection
                    "INSERT INTO auth_rate_limits (rate_key, failure_count, locked_until, updated_at)\
                    \ VALUES (?, ?, ?, ?)\
                    \ ON CONFLICT(rate_key) DO UPDATE SET\
                    \   failure_count = excluded.failure_count,\
                    \   locked_until  = excluded.locked_until,\
                    \   updated_at    = excluded.updated_at"
                    ( rateKey
                    , nextCount
                    , formatSqliteUtcTime lockedUntil
                    , formatSqliteUtcTime nowTrunc
                    )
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

        nowText :: Text
        nowText = formatSqliteUtcTime nowTrunc

        staleCutoff :: Text
        staleCutoff = formatSqliteUtcTime (addUTCTime (-86400) nowTrunc)
    in  catchSqliteErrors $
            withImmediateTransaction handle.connection $ do
                SQLite.execute
                    handle.connection
                    "DELETE FROM auth_rate_limits WHERE updated_at < ? AND locked_until <= ?"
                    (staleCutoff, nowText)
                eFailLock <- checkAllFailureLocked nowTrunc Nothing (map fst failureKeys)
                case eFailLock of
                    Left err -> pure (Left err)
                    Right mFailRemain -> do
                        eBurstLock <- checkAllBurstLocked nowTrunc mFailRemain burstSpecs
                        case eBurstLock of
                            Left err -> pure (Left err)
                            Right (Just remain) -> pure (Right (Left remain))
                            Right Nothing -> do
                                eReceipt <- reserveFailureKeys nowTrunc nowText Nothing failureKeys
                                case eReceipt of
                                    Left err -> pure (Left err)
                                    Right mReceipt -> do
                                        eBurstDone <- reserveBurstKeys nowTrunc burstSpecs
                                        pure $ case eBurstDone of
                                            Left err -> Left err
                                            Right () -> Right (Right mReceipt)
  where
    checkAllFailureLocked :: UTCTime -> Maybe Int -> [Text] -> IO (Either StorageError (Maybe Int))
    checkAllFailureLocked _        acc []       = pure (Right acc)
    checkAllFailureLocked nowTrunc acc (k : ks) = do
        rows <- SQLite.query
            handle.connection
            "SELECT locked_until FROM auth_rate_limits WHERE rate_key = ?"
            (Only k)
            :: IO [Only Text]
        case rows of
            [] -> checkAllFailureLocked nowTrunc acc ks
            [Only rawLockedUntil] ->
                case parseSqliteUtcTime rawLockedUntil of
                    Left err -> pure (Left err)
                    Right lockedUntil
                        | lockedUntil > nowTrunc ->
                            let remaining :: Int
                                remaining = max 1 (ceiling (diffUTCTime lockedUntil nowTrunc))
                                nextAcc :: Maybe Int
                                nextAcc = Just (maybe remaining (max remaining) acc)
                            in  checkAllFailureLocked nowTrunc nextAcc ks
                        | otherwise -> checkAllFailureLocked nowTrunc acc ks
            _ -> pure (Left (CorruptedData ("Duplicate auth_rate_limits key: " <> k)))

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
        -> Text
        -> Maybe IpRateLimitReceipt
        -> [(Text, Int)]
        -> IO (Either StorageError (Maybe IpRateLimitReceipt))
    reserveFailureKeys _ _ acc [] = pure (Right acc)
    reserveFailureKeys nowTrunc nowText acc ((rateKey, threshold) : rest) = do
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
                SQLite.execute
                    handle.connection
                    "INSERT INTO auth_rate_limits (rate_key, failure_count, locked_until, updated_at)\
                    \ VALUES (?, ?, ?, ?)\
                    \ ON CONFLICT(rate_key) DO UPDATE SET\
                    \   failure_count = excluded.failure_count,\
                    \   locked_until  = excluded.locked_until,\
                    \   updated_at    = excluded.updated_at"
                    ( rateKey
                    , nextCount
                    , formatSqliteUtcTime lockedUntil
                    , nowText
                    )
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
                reserveFailureKeys nowTrunc nowText nextAcc rest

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
                SQLite.execute
                    handle.connection
                    "INSERT INTO auth_rate_limits (rate_key, failure_count, locked_until, updated_at)\
                    \ VALUES (?, ?, ?, ?)\
                    \ ON CONFLICT(rate_key) DO UPDATE SET\
                    \   failure_count = excluded.failure_count,\
                    \   locked_until  = excluded.locked_until,\
                    \   updated_at    = excluded.updated_at"
                    ( spec.rateKey
                    , nextCnt
                    , formatSqliteUtcTime nextLocked
                    , formatSqliteUtcTime nextWinStart
                    )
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
releaseRateLimitSuccessAt handle userIpKey ipOnlyKey now = do
    let nowText :: Text
        nowText = formatSqliteUtcTime (truncateToMicros now)
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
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
    in  catchSqliteErrors $
            withImmediateTransaction handle.connection $ do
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

-- | 生の IP アドレス文字列 (IPv4 / IPv6 / IPv4 射影 IPv6 / 角括弧付き IPv6) を厳格に検証し、
-- 正規化済み文字列 (IPv4 は先頭ゼロなし 10 進、IPv6 は RFC 5952、@::ffff:a.b.c.d@ は IPv4 へ正規化) を返す。
-- 不正な表記 (@":::::::"@, @"1::2::3"@, @"001.2.3.4"@, @"[192.0.2.1]"@ 等) は 'Nothing' を返す。
parseCanonicalIp :: Text -> Maybe Text
parseCanonicalIp raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)
    in  case Txt.stripPrefix "[" stripped of
            Just rest -> do
                inner <- Txt.stripSuffix "]" rest
                canonicalizeIpv6 inner
            Nothing ->
                case parseStrictIpv4 stripped of
                    Just ipv4 -> Just ipv4
                    Nothing   -> canonicalizeIpv6 stripped
  where
    canonicalizeIpv6 :: Text -> Maybe Text
    canonicalizeIpv6 txt = case parseIpv6Groups txt of
        Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] -> Just (formatIpv4FromWords hi lo)
        Just groups                          -> Just (formatRfc5952 groups)
        Nothing                              -> Nothing

-- | IP アドレス文字列を正規化する。
-- IPv6 アドレス（角括弧 @[...]@・先頭ゼロ・展開表記・IPv4 埋め込み表記を含む）は
-- RFC 5952 の正規表現（@::ffff:a.b.c.d@ は IPv4 へ統一）に変換する。
-- これにより @resolveClientIp@ で記録したレート制限キーと管理 CLI @unlock-ip@ 入力の表記ゆれを解消する。
normalizeIpAddress :: Text -> Text
normalizeIpAddress raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)

        fallback :: Text
        fallback = case Txt.stripPrefix "[" stripped of
            Just rest -> fromMaybe stripped (Txt.stripSuffix "]" rest)
            Nothing   -> stripped
    in  fromMaybe fallback (parseCanonicalIp stripped)

-- | レート制限キー用の IP バケット文字列を生成する。
-- IPv4 (および @::ffff:a.b.c.d@) はそのまま単一アドレスとして扱い、
-- IPv6 は指定された 'Ipv6RateLimitPrefixBits' (既定 @/64@) へ下位ビットをマスクして集約する
-- (@prefixBits == 128@ の場合はサフィックス無しの正規化 IPv6 アドレスを返す)。
rateLimitIpBucket :: Ipv6RateLimitPrefixBits -> Text -> Text
rateLimitIpBucket prefixBits raw =
    let stripped :: Text
        stripped = Txt.toLower (Txt.strip raw)

        bits :: Int
        bits = ipv6RateLimitPrefixBitsValue prefixBits
    in  case parseCanonicalIp stripped of
            Nothing -> normalizeIpAddress stripped
            Just canonical ->
                case parseIpv6Groups canonical of
                    Just groups
                        | bits >= 128 -> canonical
                        | otherwise   ->
                            formatRfc5952 (maskIpv6Groups bits groups) <> "/" <> Txt.pack (show bits)
                    Nothing -> canonical

maskIpv6Groups :: Int -> [Word16] -> [Word16]
maskIpv6Groups prefixBits = zipWith maskGroup [0 :: Int ..]
  where
    maskGroup :: Int -> Word16 -> Word16
    maskGroup idx word =
        let remBits :: Int
            remBits = prefixBits - idx * 16
        in  if remBits <= 0
                then 0
                else if remBits >= 16
                    then word
                    else
                        let mask :: Word16
                            mask = shiftL (0xFFFF :: Word16) (16 - remBits)
                        in  word .&. mask

parseStrictIpv4 :: Text -> Maybe Text
parseStrictIpv4 txt = do
    (oa, ob, oc, od) <- parseStrictIpv4Octets txt
    Just
        ( Txt.pack (show oa)
            <> "."
            <> Txt.pack (show ob)
            <> "."
            <> Txt.pack (show oc)
            <> "."
            <> Txt.pack (show od)
        )

parseStrictIpv4Octets :: Text -> Maybe (Int, Int, Int, Int)
parseStrictIpv4Octets txt = case Txt.splitOn "." txt of
    [a, b, c, d] -> do
        oa <- parseStrictIpv4Octet a
        ob <- parseStrictIpv4Octet b
        oc <- parseStrictIpv4Octet c
        od <- parseStrictIpv4Octet d
        Just (oa, ob, oc, od)
    _ -> Nothing

ipv4OctetsToWord32 :: (Int, Int, Int, Int) -> Word32
ipv4OctetsToWord32 (a, b, c, d) =
    (fromIntegral a `shiftL` 24)
        .|. (fromIntegral b `shiftL` 16)
        .|. (fromIntegral c `shiftL` 8)
        .|. fromIntegral d

maskIpv4Word32 :: Int -> Word32 -> Word32
maskIpv4Word32 bits w
    | bits <= 0  = 0
    | bits >= 32 = w
    | otherwise  = w .&. shiftL (0xFFFFFFFF :: Word32) (32 - bits)

-- | 信頼するリバースプロキシの IP アドレスまたは CIDR 範囲。
-- @TAMATSUZURA_TRUSTED_PROXIES@ で指定されたプロキシからの接続のみ @X-Forwarded-*@ を信頼し、
-- 多段プロキシ構成での右→左ストリップに用いる。
data TrustedProxyRange
    = TrustedIpv4 !Word32 !Int
      -- ^ マスク済み IPv4 ネットワーク部とプレフィックス長 (0..32)
    | TrustedIpv6 ![Word16] !Int
      -- ^ マスク済み IPv6 8 グループとプレフィックス長 (0..128)
    deriving (Eq, Show)

-- | 単一の IP アドレスまたは CIDR 表記 (IPv4 / IPv6) を厳格にパースして 'TrustedProxyRange' を構築する。
parseTrustedProxyRange :: Text -> Either Text TrustedProxyRange
parseTrustedProxyRange raw =
    let trimmed :: Text
        trimmed = Txt.toLower (Txt.strip raw)
    in  if Txt.null trimmed
            then Left "Trusted proxy entry must not be empty"
            else case Txt.splitOn "/" trimmed of
                [addrPart] ->
                    case parseStrictIpv4Octets addrPart of
                        Just octets -> Right (TrustedIpv4 (ipv4OctetsToWord32 octets) 32)
                        Nothing ->
                            case parseIpv6Groups (stripOptionalBrackets addrPart) of
                                Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] ->
                                    Right (TrustedIpv4 (ipv4WordsToWord32 hi lo) 32)
                                Just groups ->
                                    Right (TrustedIpv6 groups 128)
                                Nothing ->
                                    Left ("Invalid trusted proxy IP address: " <> raw)
                [addrPart, maskPart] ->
                    case parseStrictIpv4Octets addrPart of
                        Just octets ->
                            case parsePrefixInt 0 32 maskPart of
                                Just bits -> Right (TrustedIpv4 (maskIpv4Word32 bits (ipv4OctetsToWord32 octets)) bits)
                                Nothing   -> Left ("Invalid IPv4 CIDR prefix length: " <> raw)
                        Nothing ->
                            case parseIpv6Groups (stripOptionalBrackets addrPart) of
                                Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo] ->
                                    case parsePrefixInt 0 128 maskPart of
                                        Just bits
                                            | bits >= 96 ->
                                                let v4Bits :: Int
                                                    v4Bits = bits - 96
                                                in  Right (TrustedIpv4 (maskIpv4Word32 v4Bits (ipv4WordsToWord32 hi lo)) v4Bits)
                                            | otherwise ->
                                                Right (TrustedIpv6 (maskIpv6Groups bits [0, 0, 0, 0, 0, 0xFFFF, hi, lo]) bits)
                                        Nothing ->
                                            Left ("Invalid IPv6 CIDR prefix length: " <> raw)
                                Just groups ->
                                    case parsePrefixInt 0 128 maskPart of
                                        Just bits -> Right (TrustedIpv6 (maskIpv6Groups bits groups) bits)
                                        Nothing   -> Left ("Invalid IPv6 CIDR prefix length: " <> raw)
                                Nothing ->
                                    Left ("Invalid trusted proxy CIDR entry: " <> raw)
                _ -> Left ("Malformed trusted proxy CIDR entry: " <> raw)
  where
    stripOptionalBrackets :: Text -> Text
    stripOptionalBrackets t = case Txt.stripPrefix "[" t of
        Just rest -> fromMaybe t (Txt.stripSuffix "]" rest)
        Nothing   -> t

    ipv4WordsToWord32 :: Word16 -> Word16 -> Word32
    ipv4WordsToWord32 hi lo = (fromIntegral hi `shiftL` 16) .|. fromIntegral lo

    parsePrefixInt :: Int -> Int -> Text -> Maybe Int
    parsePrefixInt minVal maxVal s
        | Txt.null s || Txt.length s > 3 || not (Txt.all Char.isDigit s) = Nothing
        | Txt.length s > 1 && Txt.isPrefixOf "0" s                       = Nothing
        | otherwise = case readMaybe (Txt.unpack s) :: Maybe Int of
            Just n | n >= minVal && n <= maxVal -> Just n
            _                                   -> Nothing

-- | カンマ区切りの信頼プロキシ一覧文字列をすべて検証して 'TrustedProxyRange' リストへ変換する。
-- 空文字列・空白のみの場合は空リスト (未設定) を返す。
parseTrustedProxiesList :: Text -> Either Text [TrustedProxyRange]
parseTrustedProxiesList raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right []
            else traverse parseTrustedProxyRange (Txt.splitOn "," trimmed)

-- | 正規化済み (または生) IP アドレスがいずれかの 'TrustedProxyRange' に含まれるかを判定する。
-- @::ffff:a.b.c.d@ は IPv4 として照合するため、デュアルスタック環境のループバック／内部プロキシも一致する。
ipMatchesTrustedProxy :: [TrustedProxyRange] -> Text -> Bool
ipMatchesTrustedProxy ranges rawIp =
    case parseCanonicalIp rawIp of
        Nothing -> False
        Just canonical ->
            case parseStrictIpv4Octets canonical of
                Just octets ->
                    let addr32 :: Word32
                        addr32 = ipv4OctetsToWord32 octets
                    in  any (matchesV4 addr32) ranges
                Nothing ->
                    case parseIpv6Groups canonical of
                        Just groups -> any (matchesV6 groups) ranges
                        Nothing     -> False
  where
    matchesV4 :: Word32 -> TrustedProxyRange -> Bool
    matchesV4 addr32 (TrustedIpv4 net bits) = maskIpv4Word32 bits addr32 == net
    matchesV4 _      TrustedIpv6{}          = False

    matchesV6 :: [Word16] -> TrustedProxyRange -> Bool
    matchesV6 groups (TrustedIpv6 net bits) = maskIpv6Groups bits groups == net
    matchesV6 _      TrustedIpv4{}          = False

parseStrictIpv4Octet :: Text -> Maybe Int
parseStrictIpv4Octet o
    | Txt.null o || Txt.length o > 3 || not (Txt.all Char.isDigit o) = Nothing
    | Txt.length o > 1 && Txt.isPrefixOf "0" o                       = Nothing
    | otherwise =
        let val :: Int
            val = Txt.foldl' (\ acc ch -> acc * 10 + Char.digitToInt ch) 0 o
        in  if val <= 255 then Just val else Nothing

formatIpv4FromWords :: Word16 -> Word16 -> Text
formatIpv4FromWords hi lo =
    let a :: Word16
        a = hi `shiftR` 8

        b :: Word16
        b = hi .&. 0xFF

        c :: Word16
        c = lo `shiftR` 8

        d :: Word16
        d = lo .&. 0xFF
    in  Txt.pack (show a)
            <> "."
            <> Txt.pack (show b)
            <> "."
            <> Txt.pack (show c)
            <> "."
            <> Txt.pack (show d)

parseIpv6Groups :: Text -> Maybe [Word16]
parseIpv6Groups txt
    | Txt.count ":" txt < 2 = Nothing
    | otherwise = case Txt.splitOn "::" txt of
        [single] -> do
            gs <- parsePartGroups True single
            if length gs == 8 then Just gs else Nothing
        [leftTxt, rightTxt] -> do
            leftGs <- if Txt.null leftTxt then Just [] else parsePartGroups False leftTxt
            rightGs <- if Txt.null rightTxt then Just [] else parsePartGroups True rightTxt
            let missing :: Int
                missing = 8 - length leftGs - length rightGs
            if missing >= 1
                then Just (leftGs <> replicate missing 0 <> rightGs)
                else Nothing
        _ -> Nothing
  where
    parsePartGroups :: Bool -> Text -> Maybe [Word16]
    parsePartGroups allowIpv4 part = go (Txt.splitOn ":" part)
      where
        go :: [Text] -> Maybe [Word16]
        go [] = Just []
        go [lastSeg]
            | allowIpv4 && Txt.any (== '.') lastSeg = parseEmbeddedIpv4 lastSeg
        go (seg : rest) = do
            w <- parseHexGroup seg
            ws <- go rest
            Just (w : ws)

    parseHexGroup :: Text -> Maybe Word16
    parseHexGroup seg
        | Txt.null seg || Txt.length seg > 4 || not (Txt.all Char.isHexDigit seg) = Nothing
        | otherwise = case readHex (Txt.unpack seg) of
            [(val, "")] | val <= (0xFFFF :: Int) -> Just (fromIntegral val)
            _                                    -> Nothing

    parseEmbeddedIpv4 :: Text -> Maybe [Word16]
    parseEmbeddedIpv4 raw4 = case Txt.splitOn "." raw4 of
        [a, b, c, d] -> do
            oa <- parseStrictIpv4Octet a
            ob <- parseStrictIpv4Octet b
            oc <- parseStrictIpv4Octet c
            od <- parseStrictIpv4Octet d
            Just [fromIntegral (oa * 256 + ob), fromIntegral (oc * 256 + od)]
        _ -> Nothing

formatRfc5952 :: [Word16] -> Text
formatRfc5952 groups =
    let (bestStart, bestLen) = findLongestZeroRun groups
    in  if bestLen < 2
            then Txt.intercalate ":" (map formatHex groups)
            else
                let prefix :: [Text]
                    prefix = map formatHex (take bestStart groups)
                    suffix :: [Text]
                    suffix = map formatHex (drop (bestStart + bestLen) groups)
                in  Txt.intercalate ":" prefix <> "::" <> Txt.intercalate ":" suffix
  where
    formatHex :: Word16 -> Text
    formatHex w = Txt.pack (showHex w "")

    findLongestZeroRun :: [Word16] -> (Int, Int)
    findLongestZeroRun = go (0 :: Int) Nothing (0 :: Int, 0 :: Int)
      where
        go :: Int -> Maybe (Int, Int) -> (Int, Int) -> [Word16] -> (Int, Int)
        go _ mCur best [] = pickBest mCur best
        go idx mCur best (g : gs)
            | g == 0 =
                let nextCur :: (Int, Int)
                    nextCur = case mCur of
                        Nothing           -> (idx, 1)
                        Just (start, len) -> (start, len + 1)
                in  go (idx + 1) (Just nextCur) best gs
            | otherwise =
                go (idx + 1) Nothing (pickBest mCur best) gs

        pickBest :: Maybe (Int, Int) -> (Int, Int) -> (Int, Int)
        pickBest Nothing best = best
        pickBest (Just (cStart, cLen)) best@(_, bLen)
            | cLen > bLen = (cStart, cLen)
            | otherwise   = best

-- | 指定 IP アドレスに紐づくすべてのレート制限レコードを既定 IPv6 プレフィックス (@/64@) で削除する (管理 CLI @unlock-ip@ 向け)。
unlockIpRateLimits :: StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimits = unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits

-- | 指定 IP アドレス (単一 IP または IPv6 CIDR 表記) に紐づくすべてのレート制限レコードを削除する。
-- IPv6 プレフィックスバケット (例: @2001:db8:abcd:1234::/64@) とレガシー個別アドレスキーの双方を対象とし、
-- @login-ip:@ / @register-ip:@ / @argon2-ip:@ / @login:<user>:@ / @pwchange:<user>:@ を厳密一致で掃除する。
unlockIpRateLimitsWithPrefix :: Ipv6RateLimitPrefixBits -> StorageHandle -> Text -> IO (Either StorageError Int)
unlockIpRateLimitsWithPrefix prefixBits handle rawIp =
    let targets :: [Text]
        targets = resolveUnlockIpTargets prefixBits rawIp
    in  if null targets
            then pure (Right 0)
            else catchSqliteErrors $
                withImmediateTransaction handle.connection $ do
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
        SQLite.execute
            conn
            "DELETE FROM auth_rate_limits\
            \ WHERE rate_key = ?\
            \    OR rate_key = ?\
            \    OR rate_key = ?\
            \    OR (substr(rate_key, 1, 6) = 'login:'\
            \        AND instr(substr(rate_key, 7), ':') > 0\
            \        AND substr(substr(rate_key, 7), instr(substr(rate_key, 7), ':') + 1) = ?)\
            \    OR (substr(rate_key, 1, 9) = 'pwchange:'\
            \        AND instr(substr(rate_key, 10), ':') > 0\
            \        AND substr(substr(rate_key, 10), instr(substr(rate_key, 10), ':') + 1) = ?)"
            (loginIpKey, registerIpKey, argon2IpKey, target, target)
        SQLite.changes conn

resolveUnlockIpTargets :: Ipv6RateLimitPrefixBits -> Text -> [Text]
resolveUnlockIpTargets prefixBits raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then []
            else case Txt.splitOn "/" trimmed of
                [rawAddr, rawMask] ->
                    case (parseIpv6Groups (stripBrackets (Txt.toLower rawAddr)), parseMaskBits rawMask) of
                        (Just [0, 0, 0, 0, 0, 0xFFFF, hi, lo], Just 128) ->
                            [formatIpv4FromWords hi lo]
                        (Just groups, Just bits)
                            | bits == 128 -> [formatRfc5952 groups]
                            | otherwise   ->
                                [formatRfc5952 (maskIpv6Groups bits groups) <> "/" <> Txt.pack (show bits)]
                        _ -> [normalizeIpAddress trimmed]
                _ ->
                    let exactTarget :: Text
                        exactTarget = normalizeIpAddress trimmed

                        bucketTarget :: Text
                        bucketTarget = rateLimitIpBucket prefixBits trimmed
                    in  if exactTarget == bucketTarget
                            then [exactTarget]
                            else [exactTarget, bucketTarget]
  where
    stripBrackets :: Text -> Text
    stripBrackets t = case Txt.stripPrefix "[" t of
        Just rest -> fromMaybe t (Txt.stripSuffix "]" rest)
        Nothing   -> t

    parseMaskBits :: Text -> Maybe Int
    parseMaskBits s
        | Txt.null s || Txt.length s > 3 || not (Txt.all Char.isDigit s) = Nothing
        | otherwise = case readMaybe (Txt.unpack s) :: Maybe Int of
            Just n | n >= 1 && n <= 128 -> Just n
            _                           -> Nothing

-- | ログイン成功時に指定キーの失敗カウンタ・ロック状態をクリアする。
clearLoginRateLimit :: StorageHandle -> Text -> IO (Either StorageError ())
clearLoginRateLimit handle rateKey =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            SQLite.execute
                handle.connection
                "DELETE FROM auth_rate_limits WHERE rate_key = ?"
                (Only rateKey)
            pure (Right ())

-- | 指定ユーザー名に紐づくすべてのレート制限レコードを削除する (管理 CLI ロック解除向け)。
unlockUserRateLimits :: StorageHandle -> Username -> IO (Either StorageError Int)
unlockUserRateLimits handle uname =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            cnt <- deleteUserRateLimitsInTx handle.connection (toText uname)
            pure (Right cnt)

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

        loginUserKey :: Text
        loginUserKey = "login-user:" <> unameText

        pwUserKey :: Text
        pwUserKey = "pwchange-user:" <> unameText

        argon2UserKey :: Text
        argon2UserKey = "argon2-user:" <> unameText
    SQLite.execute
        conn
        "DELETE FROM auth_rate_limits\
        \ WHERE rate_key = ? OR (rate_key >= ? AND rate_key < ?)\
        \    OR rate_key = ? OR (rate_key >= ? AND rate_key < ?)\
        \    OR rate_key = ? OR rate_key = ? OR rate_key = ?"
        ( loginExact
        , loginLow
        , loginHigh
        , pwExact
        , pwLow
        , pwHigh
        , loginUserKey
        , pwUserKey
        , argon2UserKey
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
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now

        nowText :: Text
        nowText = formatSqliteUtcTime nowTrunc

        staleCutoff :: Text
        staleCutoff = formatSqliteUtcTime (addUTCTime (-86400) nowTrunc)
    in  catchSqliteErrors $
            withImmediateTransaction handle.connection $ do
                SQLite.execute
                    handle.connection
                    "DELETE FROM auth_rate_limits WHERE updated_at < ? AND locked_until <= ?"
                    (staleCutoff, nowText)
                Right <$> SQLite.changes handle.connection
