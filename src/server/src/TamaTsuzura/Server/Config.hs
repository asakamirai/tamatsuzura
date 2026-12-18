{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}

module TamaTsuzura.Server.Config
    ( -- * 設定エラー型
      ConfigError(..)
      -- * 責務分離された設定型
    , HttpSecurityConfig(..)
    , defaultHttpSecurityConfig
    , AuthSessionConfig(..)
    , defaultAuthSessionConfig
    , AdminConfig(..)
      -- * ポート・シャットダウン設定
    , ServerPort
    , mkServerPort
    , serverPortValue
    , defaultServerPort
    , parsePortArgs
    , GracefulShutdownSeconds
    , minGracefulShutdownSeconds
    , maxGracefulShutdownSeconds
    , defaultGracefulShutdownSeconds
    , mkGracefulShutdownSeconds
    , gracefulShutdownSecondsValue
      -- * 環境変数・既定値定数
    , envDbPath
    , envDbBusyTimeoutMs
    , envDbPoolSize
    , envDbPoolAcquireTimeoutMs
    , envSqliteJournalMode
    , envGracefulShutdownSeconds
    , envAccessLog
    , envMaxDocumentsPerUser
    , envMaxRevisionsPerDocument
    , envMaxUserStorageBytes
    , envPort
    , envBindHost
    , envScriptName
    , envRemoteAddr
    , envStaticDir
    , envAllowRegistration
    , envSessionTtlSeconds
    , envMaxSessionsPerUser
    , envRateLimitIpv6PrefixBits
    , envCookieSecure
    , envCookieName
    , envCookiePath
    , envTrustProxyHeaders
    , envTrustedProxies
    , envPublicOrigin
    , envHstsIncludeSubDomains
    , envBuildCommit
    , envBuildCommitDate
    , envBuildBuiltAt
    , envDeployedAt
    , envHttps
    , envRequestScheme
    , defaultDbRelativePath
    , defaultBindHost
      -- * Warp / CGI / Admin ランタイム設定解決
    , RawWarpOptions(..)
    , emptyRawWarpOptions
    , WarpConfig(..)
    , CgiConfig(..)
    , parseWarpArgs
    , warpUsageText
    , resolveStorageConfigWithJournal
    , resolveStorageQuotas
    , resolveRateLimitIpv6PrefixBits
    , resolveAuthSessionConfig
    , resolveHttpSecurityConfig
    , resolveSystemVersionInfo
    , resolveWarpConfig
    , resolveCgiConfig
    , resolveAdminConfig
    , loadWarpConfig
    , loadCgiConfig
    , loadAdminConfig
      -- re-export
    , PoolSize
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
    , PublicOrigin
    , mkPublicOrigin
    , publicOriginScheme
    , publicOriginHost
    , publicOriginPort
    , publicOriginText
    ) where

import           Control.Exception               (IOException, try)
import           Control.Monad.IO.Class          (liftIO)
import           Control.Monad.Trans.Except      (ExceptT(..), except, runExceptT)
import qualified Data.Char                       as Char
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified System.Environment              as Env
import qualified System.OsPath                   as OS
import           TamaTsuzura.Common.Api          (SystemVersionInfo(..))
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Server.Auth.Cookie
    ( CookieName
    , CookiePath
    , CookieSecureMode(..)
    , RegistrationPolicy(..)
    , cookieNameText
    , defaultCookiePath
    , defaultSessionCookieName
    , mkCookieName
    , mkCookiePath
    )
import           TamaTsuzura.Server.Auth.Crypto  (PasswordHashParams, defaultPasswordHashParams)
import           TamaTsuzura.Server.Origin
    ( PublicOrigin
    , mkPublicOrigin
    , publicOriginHost
    , publicOriginPort
    , publicOriginScheme
    , publicOriginText
    )
import           TamaTsuzura.Server.Storage.Auth
    ( Ipv6RateLimitPrefixBits
    , MaxSessionsPerUser
    , SessionTtlSeconds
    , TrustedProxyRange
    , defaultIpv6RateLimitPrefixBits
    , defaultMaxSessionsPerUser
    , defaultSessionTtlSeconds
    , maxIpv6RateLimitPrefixBits
    , maxSessionsPerUser
    , maxSessionTtlSeconds
    , minIpv6RateLimitPrefixBits
    , minSessionsPerUser
    , minSessionTtlSeconds
    , mkIpv6RateLimitPrefixBits
    , mkMaxSessionsPerUser
    , mkSessionTtlSeconds
    , parseCanonicalIp
    , parseTrustedProxiesList
    )
import           TamaTsuzura.Server.Storage.Pool
    ( PoolAcquireTimeoutMs
    , PoolSize
    , defaultPoolAcquireTimeoutMs
    , defaultPoolSize
    , maxPoolAcquireTimeoutMs
    , maxPoolSize
    , minPoolAcquireTimeoutMs
    , minPoolSize
    , mkPoolAcquireTimeoutMs
    , mkPoolSize
    , poolAcquireTimeoutMsValue
    , poolSizeValue
    )
import           TamaTsuzura.Server.Storage.Types
    ( JournalMode(..)
    , StorageConfig(..)
    , StorageTarget(..)
    , UserStorageQuotas(..)
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultUserStorageQuotas
    , maxBusyTimeoutMs
    , maxDocumentsPerUserLimit
    , maxRevisionsPerDocumentLimit
    , maxUserStorageBytesLimit
    , minDocumentsPerUser
    , minRevisionsPerDocument
    , minUserStorageBytes
    , mkBusyTimeoutMs
    , mkUserStorageQuotas
    , parseJournalMode
    )
import           Text.Read                       (readMaybe)

-- | サーバ設定の解釈・検証で発生しうる構造化エラー型 (M77 RF-SRV-04)。
data ConfigError
    = ConfigUsageError !Text
      -- ^ CLI 引数の構文違反・未知オプション (利用法メッセージ)
    | ConfigDuplicateOption !Text
      -- ^ CLI フラグの重複指定 (フラグ名)
    | ConfigInvalidInteger !Text !Text
      -- ^ 整数パラメータの構文不正 (項目名, 入力値)
    | ConfigOutOfRange !Text !Integer !Integer !Text
      -- ^ 数値パラメータの範囲外 (項目名, 下限, 上限, 入力値)
    | ConfigInvalidBoolean !Text !Text
      -- ^ 真偽値パラメータの構文不正 (項目名, 入力値)
    | ConfigInvalidValue !Text !Text
      -- ^ 列挙値・ホスト・オリジン・Cookie 名等の不正値 (項目名, 詳細理由)
    | ConfigIncompatibleOptions !Text
      -- ^ 複数設定値の組み合わせ矛盾 (例: @__Host-@ + @CookieSecureNever@)
    | ConfigInvalidPath !Text !Text
      -- ^ ファイルシステムパス不正 (項目名, 詳細理由)
    deriving (Eq)

instance ToText ConfigError where
    toText (ConfigUsageError usage) = usage
    toText (ConfigDuplicateOption flagName) = "Duplicate option: " <> flagName
    toText (ConfigInvalidInteger itemName rawVal) =
        "Invalid " <> itemName <> " value: " <> rawVal
    toText (ConfigOutOfRange itemName minVal maxVal rawVal) =
        itemName
            <> " must be between "
            <> Txt.pack (show minVal)
            <> " and "
            <> Txt.pack (show maxVal)
            <> ", got "
            <> rawVal
    toText (ConfigInvalidBoolean itemName rawVal) =
        "Invalid boolean for "
            <> itemName
            <> ": "
            <> rawVal
            <> " (expected \"true\" or \"false\")"
    toText (ConfigInvalidValue itemName detail) =
        "Invalid " <> itemName <> " value: " <> detail
    toText (ConfigIncompatibleOptions detail) =
        "Invalid combination: " <> detail
    toText (ConfigInvalidPath itemName detail) =
        "Invalid " <> itemName <> ": " <> detail

instance Show ConfigError where
    show = Txt.unpack . toText

-- | HTTP リバースプロキシ・公開オリジン・HSTS のトランスポートセキュリティ設定 (M77 RF-SRV-04)。
data HttpSecurityConfig = HttpSecurityConfig
    { trustProxyHeaders     :: !Bool
      -- ^ @X-Forwarded-*@ ヘッダを信頼するか (安全側既定値: 'False')
    , trustedProxies        :: ![TrustedProxyRange]
      -- ^ 信頼するリバースプロキシ IP/CIDR 許可リスト
    , publicOrigin          :: !(Maybe PublicOrigin)
      -- ^ 明示的な公開オリジン (@Origin@ / @Referer@ 検証の正本)
    , hstsIncludeSubDomains :: !Bool
      -- ^ HTTPS 応答の HSTS へ @includeSubDomains@ を付与するか (既定 'False')
    } deriving (Eq, Show)

-- | 安全側既定の 'HttpSecurityConfig'。
defaultHttpSecurityConfig :: HttpSecurityConfig
defaultHttpSecurityConfig = HttpSecurityConfig
    { trustProxyHeaders     = False
    , trustedProxies        = []
    , publicOrigin          = Nothing
    , hstsIncludeSubDomains = False
    }

-- | ユーザー認証・セッション・Cookie・登録ポリシー設定 (M77 RF-SRV-04)。
data AuthSessionConfig = AuthSessionConfig
    { registrationPolicy      :: !RegistrationPolicy
      -- ^ 新規ユーザー登録の許可ポリシー
    , sessionTtl              :: !SessionTtlSeconds
      -- ^ SQLite セッションおよび Cookie @Max-Age@ の有効期間
    , maxSessionsPerUser      :: !MaxSessionsPerUser
      -- ^ 1 ユーザーあたり最大アクティブセッション数 (既定 30)
    , rateLimitIpv6PrefixBits :: !Ipv6RateLimitPrefixBits
      -- ^ IPv6 レート制限バケット集約プレフィックス長 (既定 /64)
    , cookieSecureMode        :: !CookieSecureMode
      -- ^ Cookie @Secure@ 属性付与モード
    , cookieName              :: !CookieName
      -- ^ セッション Cookie 名
    , cookiePath              :: !CookiePath
      -- ^ セッション Cookie @Path@ 属性
    , passwordHashParams      :: !PasswordHashParams
      -- ^ Argon2id パスワードハッシュ化コストパラメータ
    } deriving (Eq, Show)

-- | 本番環境向けの安全な既定 'AuthSessionConfig'。
defaultAuthSessionConfig :: AuthSessionConfig
defaultAuthSessionConfig = AuthSessionConfig
    { registrationPolicy      = RegistrationOpen
    , sessionTtl              = defaultSessionTtlSeconds
    , maxSessionsPerUser      = defaultMaxSessionsPerUser
    , rateLimitIpv6PrefixBits = defaultIpv6RateLimitPrefixBits
    , cookieSecureMode        = CookieSecureAuto
    , cookieName              = defaultSessionCookieName
    , cookiePath              = defaultCookiePath
    , passwordHashParams      = defaultPasswordHashParams
    }

-- | 管理 CLI (@tamatsuzura-admin@) 向けの検証済み設定。
data AdminConfig = AdminConfig
    { storage                 :: !StorageConfig
      -- ^ 対象 SQLite ストレージ設定
    , rateLimitIpv6PrefixBits :: !Ipv6RateLimitPrefixBits
      -- ^ @unlock-ip@ 等で用いる IPv6 レート制限プレフィックス長
    } deriving (Eq, Show)

-- | HTTP サーバの待受ポート番号 (1〜65535)。
newtype ServerPort = ServerPort
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText ServerPort where
    toText port = Txt.pack (show port.unWrap)

instance Show ServerPort where
    show = Txt.unpack . toText

-- | 1〜65535 の範囲を検証して 'ServerPort' を構築するスマートコンストラクタ。
mkServerPort :: Int -> Either Text ServerPort
mkServerPort port | port >= 1 && port <= 65535 = Right (ServerPort port)
                  | otherwise                  = Left ("Invalid port number: " <> Txt.pack (show port))

-- | 検証済み 'ServerPort' から生の 'Int' ポート番号を取り出す。
serverPortValue :: ServerPort -> Int
serverPortValue port = port.unWrap

-- | 開発用 Warp サーバの既定ポート番号 (8080)。
defaultServerPort :: ServerPort
defaultServerPort = ServerPort 8080

-- | Warp サーバのグレースフルシャットダウン待機上限秒数 (0〜'maxGracefulShutdownSeconds')。
newtype GracefulShutdownSeconds = GracefulShutdownSeconds
    { unWrap :: Int
    } deriving (Eq, Ord)

instance ToText GracefulShutdownSeconds where
    toText secs = Txt.pack (show secs.unWrap) <> "s"

instance Show GracefulShutdownSeconds where
    show = Txt.unpack . toText

-- | グレースフルシャットダウン待機秒数の下限 (0 秒)。
minGracefulShutdownSeconds :: Int
minGracefulShutdownSeconds = 0

-- | グレースフルシャットダウン待機秒数の上限 (300 秒 = 5 分)。
maxGracefulShutdownSeconds :: Int
maxGracefulShutdownSeconds = 300

-- | Warp 常駐モードの既定グレースフルシャットダウン待機秒数 (15 秒)。
defaultGracefulShutdownSeconds :: GracefulShutdownSeconds
defaultGracefulShutdownSeconds = GracefulShutdownSeconds 15

-- | 'minGracefulShutdownSeconds'〜'maxGracefulShutdownSeconds' の範囲を検証して 'GracefulShutdownSeconds' を構築する。
mkGracefulShutdownSeconds :: Int -> Either Text GracefulShutdownSeconds
mkGracefulShutdownSeconds secs
    | secs < minGracefulShutdownSeconds || secs > maxGracefulShutdownSeconds =
        Left
            ( "Graceful shutdown timeout must be between "
                <> Txt.pack (show minGracefulShutdownSeconds)
                <> " and "
                <> Txt.pack (show maxGracefulShutdownSeconds)
                <> " seconds, got "
                <> Txt.pack (show secs)
            )
    | otherwise = Right (GracefulShutdownSeconds secs)

-- | 検証済み 'GracefulShutdownSeconds' から生の秒数を取り出す。
gracefulShutdownSecondsValue :: GracefulShutdownSeconds -> Int
gracefulShutdownSecondsValue secs = secs.unWrap

-- | SQLite データベースファイルパスを指定する環境変数名。
envDbPath :: String
envDbPath = "TAMATSUZURA_DB_PATH"

-- | SQLite @PRAGMA busy_timeout@ (ミリ秒) を指定する環境変数名。
envDbBusyTimeoutMs :: String
envDbBusyTimeoutMs = "TAMATSUZURA_DB_BUSY_TIMEOUT_MS"

-- | Warp 常駐モードの SQLite 接続プール上限 (1〜64、既定 8) を指定する環境変数名。
envDbPoolSize :: String
envDbPoolSize = "TAMATSUZURA_DB_POOL_SIZE"

-- | Warp 常駐モードの SQLite 接続プール取得待機タイムアウト (ミリ秒) を指定する環境変数名。
envDbPoolAcquireTimeoutMs :: String
envDbPoolAcquireTimeoutMs = "TAMATSUZURA_DB_POOL_ACQUIRE_TIMEOUT_MS"

-- | SQLite ジャーナルモード (@wal@ / @delete@、既定 @wal@) を指定する環境変数名。
envSqliteJournalMode :: String
envSqliteJournalMode = "TAMATSUZURA_SQLITE_JOURNAL_MODE"

-- | Warp 常駐モードのグレースフルシャットダウン待機秒数 (0〜300、既定 15) を指定する環境変数名。
envGracefulShutdownSeconds :: String
envGracefulShutdownSeconds = "TAMATSUZURA_GRACEFUL_SHUTDOWN_SECONDS"

-- | Warp 常駐モードの構造化 JSONL アクセスログ出力可否を指定する環境変数名。
envAccessLog :: String
envAccessLog = "TAMATSUZURA_ACCESS_LOG"

-- | 1 ユーザーあたりの最大文書数を指定する環境変数名。
envMaxDocumentsPerUser :: String
envMaxDocumentsPerUser = "TAMATSUZURA_MAX_DOCUMENTS_PER_USER"

-- | 1 文書あたりの最大リビジョン数を指定する環境変数名。
envMaxRevisionsPerDocument :: String
envMaxRevisionsPerDocument = "TAMATSUZURA_MAX_REVISIONS_PER_DOCUMENT"

-- | 1 ユーザーあたりの合計保存バイト数上限を指定する環境変数名。
envMaxUserStorageBytes :: String
envMaxUserStorageBytes = "TAMATSUZURA_MAX_USER_STORAGE_BYTES"

-- | Warp サーバの待受ポートを指定する環境変数名。
envPort :: String
envPort = "PORT"

-- | Warp サーバのバインドホストを指定する環境変数名。
envBindHost :: String
envBindHost = "TAMATSUZURA_BIND_HOST"

-- | Warp サーバの既定バインドホスト (@127.0.0.1@ = ループバック限定)。
defaultBindHost :: Text
defaultBindHost = "127.0.0.1"

-- | CGI/1.1 のスクリプトマウントパスを示す標準環境変数名。
envScriptName :: String
envScriptName = "SCRIPT_NAME"

-- | CGI/1.1 の接続元ピア IP アドレスを示す標準環境変数名。
envRemoteAddr :: String
envRemoteAddr = "REMOTE_ADDR"

-- | Warp 開発サーバの静的アセット配信ディレクトリを指定する環境変数名。
envStaticDir :: String
envStaticDir = "TAMATSUZURA_STATIC_DIR"

-- | 新規ユーザー登録の可否を指定する環境変数名。
envAllowRegistration :: String
envAllowRegistration = "TAMATSUZURA_ALLOW_REGISTRATION"

-- | セッション有効期間 (秒) を指定する環境変数名。
envSessionTtlSeconds :: String
envSessionTtlSeconds = "TAMATSUZURA_SESSION_TTL_SECONDS"

-- | 1 ユーザーあたり最大アクティブセッション数を指定する環境変数名。
envMaxSessionsPerUser :: String
envMaxSessionsPerUser = "TAMATSUZURA_MAX_SESSIONS_PER_USER"

-- | IPv6 レート制限バケットのプレフィックス長を指定する環境変数名。
envRateLimitIpv6PrefixBits :: String
envRateLimitIpv6PrefixBits = "TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS"

-- | セッション Cookie の @Secure@ 属性付与方針を指定する環境変数名。
envCookieSecure :: String
envCookieSecure = "TAMATSUZURA_COOKIE_SECURE"

-- | セッション Cookie 名を指定する環境変数名。
envCookieName :: String
envCookieName = "TAMATSUZURA_COOKIE_NAME"

-- | セッション Cookie の @Path@ 属性を指定する環境変数名。
envCookiePath :: String
envCookiePath = "TAMATSUZURA_COOKIE_PATH"

-- | リバースプロキシの @X-Forwarded-*@ を信頼するかを指定する環境変数名。
envTrustProxyHeaders :: String
envTrustProxyHeaders = "TAMATSUZURA_TRUST_PROXY_HEADERS"

-- | 信頼するリバースプロキシの IP/CIDR カンマ区切り許可リストを指定する環境変数名。
envTrustedProxies :: String
envTrustedProxies = "TAMATSUZURA_TRUSTED_PROXIES"

-- | 明示的な公開オリジンを指定する環境変数名。
envPublicOrigin :: String
envPublicOrigin = "TAMATSUZURA_PUBLIC_ORIGIN"

-- | HSTS ヘッダへ @includeSubDomains@ を付与するかを指定する環境変数名。
envHstsIncludeSubDomains :: String
envHstsIncludeSubDomains = "TAMATSUZURA_HSTS_INCLUDE_SUBDOMAINS"

-- | デプロイ済みビルドの Git 短縮コミットハッシュを指定する環境変数名。
envBuildCommit :: String
envBuildCommit = "TAMATSUZURA_BUILD_COMMIT"

-- | デプロイ済みビルドの最終コミット日時を指定する環境変数名。
envBuildCommitDate :: String
envBuildCommitDate = "TAMATSUZURA_BUILD_COMMIT_DATE"

-- | ビルド日時を指定する環境変数名。
envBuildBuiltAt :: String
envBuildBuiltAt = "TAMATSUZURA_BUILD_BUILT_AT"

-- | デプロイ日時を指定する環境変数名。
envDeployedAt :: String
envDeployedAt = "TAMATSUZURA_DEPLOYED_AT"

-- | CGI/1.1 環境で HTTPS 接続を示す標準環境変数名。
envHttps :: String
envHttps = "HTTPS"

-- | Apache CGI 等でリクエストスキームを示す環境変数名。
envRequestScheme :: String
envRequestScheme = "REQUEST_SCHEME"

-- | 未指定時の既定相対 DB パス。
defaultDbRelativePath :: String
defaultDbRelativePath = "data/tamatsuzura.sqlite3"

-- | Warp エントリポイントのコマンドライン引数から解釈した生オプション。
data RawWarpOptions = RawWarpOptions
    { rawPort                    :: !(Maybe String)
    , rawBindHost                :: !(Maybe String)
    , rawDbPath                  :: !(Maybe String)
    , rawBusyTimeoutMs           :: !(Maybe String)
    , rawStaticDir               :: !(Maybe String)
    , rawDbPoolSize              :: !(Maybe String)
    , rawGracefulShutdownSeconds :: !(Maybe String)
    , rawAccessLog               :: !(Maybe Bool)
    } deriving (Eq, Show)

-- | 全項目未指定の 'RawWarpOptions'。
emptyRawWarpOptions :: RawWarpOptions
emptyRawWarpOptions = RawWarpOptions
    { rawPort                    = Nothing
    , rawBindHost                = Nothing
    , rawDbPath                  = Nothing
    , rawBusyTimeoutMs           = Nothing
    , rawStaticDir               = Nothing
    , rawDbPoolSize              = Nothing
    , rawGracefulShutdownSeconds = Nothing
    , rawAccessLog               = Nothing
    }

-- | Warp スタンドアロンサーバの検証済み起動設定。
data WarpConfig = WarpConfig
    { port                    :: !ServerPort
    , bindHost                :: !Text
    , storage                 :: !StorageConfig
    , dbPoolSize              :: !PoolSize
    , dbPoolAcquireTimeoutMs  :: !PoolAcquireTimeoutMs
    , gracefulShutdownSeconds :: !GracefulShutdownSeconds
    , accessLogEnabled        :: !Bool
    , staticDir               :: !(Maybe OS.OsPath)
    , auth                    :: !AuthSessionConfig
    , httpSecurity            :: !HttpSecurityConfig
    , versionInfo             :: !SystemVersionInfo
    } deriving (Eq, Show)

-- | CGI エントリポイントの検証済み実行設定。
data CgiConfig = CgiConfig
    { scriptName   :: !(Maybe Text)
    , remoteAddr   :: !(Maybe Text)
    , isHttps      :: !Bool
    , storage      :: !StorageConfig
    , auth         :: !AuthSessionConfig
    , httpSecurity :: !HttpSecurityConfig
    , versionInfo  :: !SystemVersionInfo
    } deriving (Eq, Show)

-- | コマンドライン引数から待受ポートのみを解釈する簡易パーサ。
parsePortArgs :: [String] -> Either ConfigError ServerPort
parsePortArgs []              = Right defaultServerPort
parsePortArgs ["--port", raw] = parseBoundedValue "port" 1 65535 mkServerPort raw
parsePortArgs _               = Left (ConfigUsageError "Usage: tamatsuzura-server [--port PORT]")

-- | Warp スタンドアロンサーバの利用法メッセージ。
warpUsageText :: Text
warpUsageText = "Usage: tamatsuzura-server [--port PORT] [--host HOST] [--db-path PATH] [--busy-timeout-ms MS] [--db-pool-size N] [--graceful-shutdown-seconds SEC] [--no-access-log] [--static-dir DIR]"

-- | Warp サーバの全コマンドライン引数を検証・解釈する。
parseWarpArgs :: [String] -> Either ConfigError RawWarpOptions
parseWarpArgs = go emptyRawWarpOptions
  where
    go :: RawWarpOptions -> [String] -> Either ConfigError RawWarpOptions
    go opts [] = Right opts
    go opts ("--port" : val : rest) =
        setOnce "--port" opts.rawPort (\ v -> opts { rawPort = Just v }) val rest
    go opts ("--host" : val : rest) =
        setOnce "--host" opts.rawBindHost (\ v -> opts { rawBindHost = Just v }) val rest
    go opts ("--db-path" : val : rest) =
        setOnce "--db-path" opts.rawDbPath (\ v -> opts { rawDbPath = Just v }) val rest
    go opts ("--busy-timeout-ms" : val : rest) =
        setOnce "--busy-timeout-ms" opts.rawBusyTimeoutMs (\ v -> opts { rawBusyTimeoutMs = Just v }) val rest
    go opts ("--db-pool-size" : val : rest) =
        setOnce "--db-pool-size" opts.rawDbPoolSize (\ v -> opts { rawDbPoolSize = Just v }) val rest
    go opts ("--graceful-shutdown-seconds" : val : rest) =
        setOnce "--graceful-shutdown-seconds" opts.rawGracefulShutdownSeconds (\ v -> opts { rawGracefulShutdownSeconds = Just v }) val rest
    go opts ("--no-access-log" : rest) =
        case opts.rawAccessLog of
            Just _  -> Left (ConfigDuplicateOption "--no-access-log")
            Nothing -> go opts { rawAccessLog = Just False } rest
    go opts ("--static-dir" : val : rest) =
        setOnce "--static-dir" opts.rawStaticDir (\ v -> opts { rawStaticDir = Just v }) val rest
    go _ _ = Left (ConfigUsageError warpUsageText)

    setOnce :: Text -> Maybe String -> (String -> RawWarpOptions) -> String -> [String] -> Either ConfigError RawWarpOptions
    setOnce flagName (Just _) _      _   _    = Left (ConfigDuplicateOption flagName)
    setOnce _        Nothing  update val rest = go (update val) rest

-- | 生の DB パス文字列・@busy_timeout@ 文字列・ジャーナルモード文字列から 'StorageConfig' を構築する。
resolveStorageConfigWithJournal ::
       Maybe String
    -> Maybe String
    -> Maybe String
    -> IO (Either ConfigError StorageConfig)
resolveStorageConfigWithJournal mRawDbPath mRawTimeout mRawJournal = runExceptT $ do
    timeout <- except $ parseOptionalBounded (Txt.pack envDbBusyTimeoutMs) defaultBusyTimeoutMs 0 maxBusyTimeoutMs mkBusyTimeoutMs mRawTimeout
    jMode   <- except $ resolveJournal mRawJournal
    rawPath <- except $ resolvePathString mRawDbPath
    osPath  <- encodeOsPathOrError "database path" rawPath
    pure StorageConfig
        { target        = StorageFile osPath
        , busyTimeoutMs = timeout
        , journalMode   = jMode
        , quotas        = defaultUserStorageQuotas
        }
  where
    resolvePathString :: Maybe String -> Either ConfigError String
    resolvePathString Nothing = Right defaultDbRelativePath
    resolvePathString (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) = Left (ConfigInvalidPath "database path" "must not be empty")
        | otherwise                           = Right raw

    resolveJournal :: Maybe String -> Either ConfigError JournalMode
    resolveJournal Nothing    = Right defaultJournalMode
    resolveJournal (Just raw) =
        either (Left . ConfigInvalidValue (Txt.pack envSqliteJournalMode)) Right (parseJournalMode (Txt.pack raw))

-- | 環境変数一覧からユーザー別ストレージクォータ ('UserStorageQuotas') を解決する。
resolveStorageQuotas :: [(String, String)] -> Either ConfigError UserStorageQuotas
resolveStorageQuotas envList = do
    maxDocs  <- parseOptionalBounded (Txt.pack envMaxDocumentsPerUser) defaultUserStorageQuotas.maxDocumentsPerUser minDocumentsPerUser maxDocumentsPerUserLimit Right (lookup envMaxDocumentsPerUser envList)
    maxRevs  <- parseOptionalBounded (Txt.pack envMaxRevisionsPerDocument) defaultUserStorageQuotas.maxRevisionsPerDocument minRevisionsPerDocument maxRevisionsPerDocumentLimit Right (lookup envMaxRevisionsPerDocument envList)
    maxBytes <- parseOptionalBounded (Txt.pack envMaxUserStorageBytes) defaultUserStorageQuotas.maxTotalStorageBytesPerUser minUserStorageBytes maxUserStorageBytesLimit Right (lookup envMaxUserStorageBytes envList)
    either (Left . ConfigInvalidValue "storage quotas") Right (mkUserStorageQuotas maxDocs maxRevs maxBytes)

-- | 環境変数文字列から IPv6 レート制限プレフィックス長 ('Ipv6RateLimitPrefixBits') を解決する。
resolveRateLimitIpv6PrefixBits :: Maybe String -> Either ConfigError Ipv6RateLimitPrefixBits
resolveRateLimitIpv6PrefixBits =
    parseOptionalBounded
        (Txt.pack envRateLimitIpv6PrefixBits)
        defaultIpv6RateLimitPrefixBits
        minIpv6RateLimitPrefixBits
        maxIpv6RateLimitPrefixBits
        mkIpv6RateLimitPrefixBits

-- | 環境変数一覧から認証・セッション・Cookie 設定 ('AuthSessionConfig') を解決する。
resolveAuthSessionConfig :: [(String, String)] -> Either ConfigError AuthSessionConfig
resolveAuthSessionConfig envList = do
    regPolicy <- resolveRegistrationPolicy (lookup envAllowRegistration envList)
    ttl       <- parseOptionalBounded (Txt.pack envSessionTtlSeconds) defaultSessionTtlSeconds minSessionTtlSeconds maxSessionTtlSeconds mkSessionTtlSeconds (lookup envSessionTtlSeconds envList)
    maxSess   <- parseOptionalBounded (Txt.pack envMaxSessionsPerUser) defaultMaxSessionsPerUser minSessionsPerUser maxSessionsPerUser mkMaxSessionsPerUser (lookup envMaxSessionsPerUser envList)
    ipv6Bits  <- resolveRateLimitIpv6PrefixBits (lookup envRateLimitIpv6PrefixBits envList)
    secMode   <- resolveCookieSecure (lookup envCookieSecure envList)
    ckName    <- resolveCookieName (lookup envCookieName envList)
    ckPath    <- resolveCookiePath (lookup envCookiePath envList)
    validateCookiePrefixCompatibility secMode ckName ckPath
    Right AuthSessionConfig
        { registrationPolicy      = regPolicy
        , sessionTtl              = ttl
        , maxSessionsPerUser      = maxSess
        , rateLimitIpv6PrefixBits = ipv6Bits
        , cookieSecureMode        = secMode
        , cookieName              = ckName
        , cookiePath              = ckPath
        , passwordHashParams      = defaultPasswordHashParams
        }
  where
    validateCookiePrefixCompatibility :: CookieSecureMode -> CookieName -> CookiePath -> Either ConfigError ()
    validateCookiePrefixCompatibility secMode name path
        | secMode == CookieSecureNever && requiresSecurePrefix (cookieNameText name) =
            Left $ ConfigIncompatibleOptions
                ( Txt.pack envCookieName
                    <> " with __Host- or __Secure- prefix cannot be used with "
                    <> Txt.pack envCookieSecure
                    <> "=never"
                )
        | isHostPrefix (cookieNameText name) && path /= defaultCookiePath =
            Left $ ConfigIncompatibleOptions
                ( Txt.pack envCookieName
                    <> " with __Host- prefix requires "
                    <> Txt.pack envCookiePath
                    <> "=/"
                )
        | otherwise = Right ()

    isHostPrefix :: Text -> Bool
    isHostPrefix rawName = Txt.isPrefixOf "__host-" (Txt.toLower rawName)

    requiresSecurePrefix :: Text -> Bool
    requiresSecurePrefix rawName =
        let lowered :: Text
            lowered = Txt.toLower rawName
        in  Txt.isPrefixOf "__host-" lowered || Txt.isPrefixOf "__secure-" lowered

    resolveRegistrationPolicy :: Maybe String -> Either ConfigError RegistrationPolicy
    resolveRegistrationPolicy Nothing    = Right defaultAuthSessionConfig.registrationPolicy
    resolveRegistrationPolicy (Just raw) = do
        allowed <- parseBoolEnv envAllowRegistration raw
        Right (if allowed then RegistrationOpen else RegistrationClosed)

    resolveCookieSecure :: Maybe String -> Either ConfigError CookieSecureMode
    resolveCookieSecure Nothing    = Right defaultAuthSessionConfig.cookieSecureMode
    resolveCookieSecure (Just raw) = case Txt.toLower (Txt.strip (Txt.pack raw)) of
        "auto"   -> Right CookieSecureAuto
        "always" -> Right CookieSecureAlways
        "never"  -> Right CookieSecureNever
        _        ->
            Left $ ConfigInvalidValue (Txt.pack envCookieSecure)
                (Txt.pack raw <> " (expected \"auto\", \"always\", or \"never\")")

    resolveCookieName :: Maybe String -> Either ConfigError CookieName
    resolveCookieName Nothing    = Right defaultSessionCookieName
    resolveCookieName (Just raw) =
        either (Left . ConfigInvalidValue (Txt.pack envCookieName)) Right (mkCookieName (Txt.pack raw))

    resolveCookiePath :: Maybe String -> Either ConfigError CookiePath
    resolveCookiePath Nothing    = Right defaultCookiePath
    resolveCookiePath (Just raw) =
        either (Left . ConfigInvalidValue (Txt.pack envCookiePath)) Right (mkCookiePath (Txt.pack raw))

-- | 環境変数一覧からリバースプロキシ・公開オリジン・HSTS 設定 ('HttpSecurityConfig') を解決する。
resolveHttpSecurityConfig :: [(String, String)] -> Either ConfigError HttpSecurityConfig
resolveHttpSecurityConfig envList = do
    trustHdrs <- maybe (Right defaultHttpSecurityConfig.trustProxyHeaders) (parseBoolEnv envTrustProxyHeaders) (lookup envTrustProxyHeaders envList)
    proxies   <- resolveTrustedProxies (lookup envTrustedProxies envList)
    pubOrigin <- resolvePublicOrigin (lookup envPublicOrigin envList)
    hstsSub   <- maybe (Right defaultHttpSecurityConfig.hstsIncludeSubDomains) (parseBoolEnv envHstsIncludeSubDomains) (lookup envHstsIncludeSubDomains envList)
    Right HttpSecurityConfig
        { trustProxyHeaders     = trustHdrs
        , trustedProxies        = proxies
        , publicOrigin          = pubOrigin
        , hstsIncludeSubDomains = hstsSub
        }
  where
    resolveTrustedProxies :: Maybe String -> Either ConfigError [TrustedProxyRange]
    resolveTrustedProxies Nothing    = Right []
    resolveTrustedProxies (Just raw) =
        either (Left . ConfigInvalidValue (Txt.pack envTrustedProxies)) Right (parseTrustedProxiesList (Txt.pack raw))

    resolvePublicOrigin :: Maybe String -> Either ConfigError (Maybe PublicOrigin)
    resolvePublicOrigin Nothing = Right Nothing
    resolvePublicOrigin (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) = Right Nothing
        | otherwise =
            either (Left . ConfigInvalidValue (Txt.pack envPublicOrigin)) (Right . Just) (mkPublicOrigin (Txt.pack raw))

-- | 環境変数一覧からサーバのビルド・デプロイバージョン情報 ('SystemVersionInfo') を解決する。
resolveSystemVersionInfo :: [(String, String)] -> SystemVersionInfo
resolveSystemVersionInfo envList = SystemVersionInfo
    { commit     = sanitizeMeta (lookup envBuildCommit envList)
    , commitDate = sanitizeMeta (lookup envBuildCommitDate envList)
    , builtAt    = sanitizeMeta (lookup envBuildBuiltAt envList)
    , deployedAt = sanitizeMeta (lookup envDeployedAt envList)
    }
  where
    maxMetaLength :: Int
    maxMetaLength = 128

    sanitizeMeta :: Maybe String -> Maybe Text
    sanitizeMeta Nothing    = Nothing
    sanitizeMeta (Just raw) =
        let trimmed :: Text
            trimmed = Txt.strip (Txt.pack raw)
        in  if Txt.null trimmed || Txt.length trimmed > maxMetaLength || Txt.any Char.isControl trimmed
                then Nothing
                else Just trimmed

-- | CLI 引数と環境変数一覧から Warp サーバ設定を解決する。
resolveWarpConfig ::
       [String]
    -> [(String, String)]
    -> IO (Either ConfigError WarpConfig)
resolveWarpConfig args envList = runExceptT $ do
    rawOpts        <- except (parseWarpArgs args)
    portVal        <- except $ parseOptionalBounded "port" defaultServerPort 1 65535 mkServerPort (firstJust rawOpts.rawPort (lookup envPort envList))
    bindHostVal    <- except $ resolveBindHost rawOpts.rawBindHost (lookup envBindHost envList)
    authCfg        <- except (resolveAuthSessionConfig envList)
    httpSecCfg     <- except (resolveHttpSecurityConfig envList)
    quotasCfg      <- except (resolveStorageQuotas envList)
    poolSz         <- except $ parseOptionalBounded (Txt.pack envDbPoolSize) defaultPoolSize minPoolSize maxPoolSize mkPoolSize (firstJust rawOpts.rawDbPoolSize (lookup envDbPoolSize envList))
    poolAcqTimeout <- except $ parseOptionalBounded (Txt.pack envDbPoolAcquireTimeoutMs) defaultPoolAcquireTimeoutMs minPoolAcquireTimeoutMs maxPoolAcquireTimeoutMs mkPoolAcquireTimeoutMs (lookup envDbPoolAcquireTimeoutMs envList)
    shutdownSec    <- except $ parseOptionalBounded (Txt.pack envGracefulShutdownSeconds) defaultGracefulShutdownSeconds minGracefulShutdownSeconds maxGracefulShutdownSeconds mkGracefulShutdownSeconds (firstJust rawOpts.rawGracefulShutdownSeconds (lookup envGracefulShutdownSeconds envList))
    accessLogOn    <- except $ resolveAccessLog rawOpts.rawAccessLog (lookup envAccessLog envList)
    storageCfg     <- ExceptT $ resolveStorageConfigWithJournal
        (firstJust rawOpts.rawDbPath (lookup envDbPath envList))
        (firstJust rawOpts.rawBusyTimeoutMs (lookup envDbBusyTimeoutMs envList))
        (lookup envSqliteJournalMode envList)
    mStaticOsDir   <- resolveStaticDir (firstJust rawOpts.rawStaticDir (lookup envStaticDir envList))
    pure WarpConfig
        { port                    = portVal
        , bindHost                = bindHostVal
        , storage                 = storageCfg { quotas = quotasCfg }
        , dbPoolSize              = poolSz
        , dbPoolAcquireTimeoutMs  = poolAcqTimeout
        , gracefulShutdownSeconds = shutdownSec
        , accessLogEnabled        = accessLogOn
        , staticDir               = mStaticOsDir
        , auth                    = authCfg
        , httpSecurity            = httpSecCfg
        , versionInfo             = resolveSystemVersionInfo envList
        }
  where
    resolveAccessLog :: Maybe Bool -> Maybe String -> Either ConfigError Bool
    resolveAccessLog (Just cliVal) _          = Right cliVal
    resolveAccessLog Nothing       Nothing    = Right True
    resolveAccessLog Nothing       (Just raw) = parseBoolEnv envAccessLog raw

    resolveBindHost :: Maybe String -> Maybe String -> Either ConfigError Text
    resolveBindHost mCli mEnv = case firstJust mCli mEnv of
        Nothing -> Right defaultBindHost
        Just raw ->
            let trimmed :: Text
                trimmed = Txt.strip (Txt.pack raw)
            in  if Txt.null trimmed || Txt.any Char.isControl trimmed || Txt.any Char.isSpace trimmed
                    then Left (ConfigInvalidValue "bind host" (Txt.pack raw))
                    else Right trimmed

    resolveStaticDir :: Maybe String -> ExceptT ConfigError IO (Maybe OS.OsPath)
    resolveStaticDir Nothing = pure Nothing
    resolveStaticDir (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) =
            except (Left (ConfigInvalidPath "static directory path" "must not be empty"))
        | otherwise = Just <$> encodeOsPathOrError "static directory path" raw

-- | CGI 環境変数一覧から CGI 実行設定を解決する。
resolveCgiConfig :: [(String, String)] -> IO (Either ConfigError CgiConfig)
resolveCgiConfig envList = runExceptT $ do
    authCfg    <- except (resolveAuthSessionConfig envList)
    httpSecCfg <- except (resolveHttpSecurityConfig envList)
    quotasCfg  <- except (resolveStorageQuotas envList)
    storageCfg <- ExceptT $ resolveStorageConfigWithJournal
        (lookup envDbPath envList)
        (lookup envDbBusyTimeoutMs envList)
        (lookup envSqliteJournalMode envList)
    pure CgiConfig
        { scriptName   = fmap Txt.pack (lookup envScriptName envList)
        , remoteAddr   = lookup envRemoteAddr envList >>= parseCanonicalIp . Txt.pack
        , isHttps      = detectCgiHttps envList
        , storage      = storageCfg { quotas = quotasCfg }
        , auth         = authCfg
        , httpSecurity = httpSecCfg
        , versionInfo  = resolveSystemVersionInfo envList
        }

-- | 管理 CLI 向けの DB パス上書きおよび環境変数一覧から 'AdminConfig' を解決する。
resolveAdminConfig :: Maybe String -> [(String, String)] -> IO (Either ConfigError AdminConfig)
resolveAdminConfig mDbPathOverride envList = runExceptT $ do
    ipv6Bits   <- except (resolveRateLimitIpv6PrefixBits (lookup envRateLimitIpv6PrefixBits envList))
    storageCfg <- ExceptT $ resolveStorageConfigWithJournal
        (firstJust mDbPathOverride (lookup envDbPath envList))
        (lookup envDbBusyTimeoutMs envList)
        (lookup envSqliteJournalMode envList)
    pure AdminConfig
        { storage                 = storageCfg
        , rateLimitIpv6PrefixBits = ipv6Bits
        }

-- | プロセスの CLI 引数および環境変数から Warp サーバ設定を読み込む。
loadWarpConfig :: IO (Either ConfigError WarpConfig)
loadWarpConfig = do
    args <- Env.getArgs
    envList <- Env.getEnvironment
    resolveWarpConfig args envList

-- | プロセスの環境変数から CGI 実行設定を読み込む。
loadCgiConfig :: IO (Either ConfigError CgiConfig)
loadCgiConfig = Env.getEnvironment >>= resolveCgiConfig

-- | プロセスの環境変数と任意 DB パス上書きから管理 CLI 設定を読み込む。
loadAdminConfig :: Maybe String -> IO (Either ConfigError AdminConfig)
loadAdminConfig mDbPathOverride = Env.getEnvironment >>= resolveAdminConfig mDbPathOverride

-- | 任意の整数範囲および検証コンストラクタに共通適用できる有界整数パーサ (M77 RF-SRV-04)。
parseOptionalBounded ::
       Integral n
    => Text
    -> a
    -> n
    -> n
    -> (n -> Either Text a)
    -> Maybe String
    -> Either ConfigError a
parseOptionalBounded _        defVal _      _      _     Nothing    = Right defVal
parseOptionalBounded itemName _      minVal maxVal build (Just raw) =
    parseBoundedValue itemName minVal maxVal build raw

parseBoundedValue ::
       Integral n
    => Text
    -> n
    -> n
    -> (n -> Either Text a)
    -> String
    -> Either ConfigError a
parseBoundedValue itemName minVal maxVal build raw =
    case parseStrictInteger raw of
        Nothing -> Left (ConfigInvalidInteger itemName (Txt.pack raw))
        Just n
            | n < toInteger minVal || n > toInteger maxVal ->
                Left (ConfigOutOfRange itemName (toInteger minVal) (toInteger maxVal) (Txt.pack raw))
            | otherwise ->
                either (Left . ConfigInvalidValue itemName) Right (build (fromInteger n))

encodeOsPathOrError :: Text -> String -> ExceptT ConfigError IO OS.OsPath
encodeOsPathOrError label rawPath = do
    -- 環境変数・CLI 引数は base が String で返すため、境界で OsPath へエンコードする
    eOsPath <- liftIO (try (OS.encodeFS rawPath) :: IO (Either IOException OS.OsPath))
    except $ case eOsPath of
        Left ioErr   -> Left (ConfigInvalidPath label (Txt.pack (show ioErr)))
        Right osPath -> Right osPath

detectCgiHttps :: [(String, String)] -> Bool
detectCgiHttps envList =
    isTruthyHttps (lookup envHttps envList)
        || isHttpsScheme (lookup envRequestScheme envList)
  where
    isTruthyHttps :: Maybe String -> Bool
    isTruthyHttps Nothing    = False
    isTruthyHttps (Just raw) =
        let lowered :: Text
            lowered = Txt.toLower (Txt.strip (Txt.pack raw))
        in  lowered == "on" || lowered == "1" || lowered == "true"

    isHttpsScheme :: Maybe String -> Bool
    isHttpsScheme Nothing    = False
    isHttpsScheme (Just raw) = Txt.toLower (Txt.strip (Txt.pack raw)) == "https"

parseBoolEnv :: String -> String -> Either ConfigError Bool
parseBoolEnv varName raw = case Txt.toLower (Txt.strip (Txt.pack raw)) of
    "true"  -> Right True
    "1"     -> Right True
    "false" -> Right False
    "0"     -> Right False
    _       -> Left (ConfigInvalidBoolean (Txt.pack varName) (Txt.pack raw))

parseStrictInteger :: String -> Maybe Integer
parseStrictInteger raw = case raw of
    ""               -> Nothing
    '-' : digits
        | not (null digits) && all Char.isDigit digits -> readMaybe raw
        | otherwise                                    -> Nothing
    digits
        | all Char.isDigit digits -> readMaybe raw
        | otherwise               -> Nothing

firstJust :: Maybe a -> Maybe a -> Maybe a
firstJust (Just x) _ = Just x
firstJust Nothing  y = y
