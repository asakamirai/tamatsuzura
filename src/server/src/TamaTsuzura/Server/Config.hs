{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Config
    ( -- * ポート・シャットダウン設定
      ServerPort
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
      -- * Warp / CGI ランタイム設定
    , RawWarpOptions(..)
    , emptyRawWarpOptions
    , WarpConfig(..)
    , CgiConfig(..)
    , parseWarpArgs
    , warpUsageText
    , resolveStorageConfig
    , resolveStorageConfigWithJournal
    , resolveStorageQuotas
    , resolveRateLimitIpv6PrefixBits
    , resolveAuthConfig
    , resolveSystemVersionInfo
    , resolveWarpConfig
    , resolveCgiConfig
    , loadWarpConfig
    , loadCgiConfig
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
    ) where

import           Control.Exception                (IOException, try)
import qualified Data.Char                        as Char
import           Data.Int                         (Int64)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified System.Environment               as Env
import qualified System.OsPath                    as OS
import           TamaTsuzura.Common.Api           (SystemVersionInfo(..))
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Auth.Cookie
    ( AuthConfig(..)
    , CookieName
    , CookiePath
    , CookieSecureMode(..)
    , PublicOrigin
    , RegistrationPolicy(..)
    , cookieNameText
    , defaultAuthConfig
    , defaultCookiePath
    , defaultSessionCookieName
    , mkCookieName
    , mkCookiePath
    , mkPublicOrigin
    )
import           TamaTsuzura.Server.Auth.Crypto   (defaultPasswordHashParams)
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
    ( BusyTimeoutMs
    , JournalMode(..)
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
import           Text.Read                        (readMaybe)

-- | HTTP サーバの待受ポート番号 (1〜65535)。
-- 不正なポート番号の構築を型レベルで防ぐためコンストラクタは非公開とし、'mkServerPort' を経由する。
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
-- @0@ は即座に終了する設定として許可する。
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

-- | Warp 常駐モードの SQLite 接続プール取得待機タイムアウト (ミリ秒、1〜300000、既定 5000) を指定する環境変数名。
envDbPoolAcquireTimeoutMs :: String
envDbPoolAcquireTimeoutMs = "TAMATSUZURA_DB_POOL_ACQUIRE_TIMEOUT_MS"

-- | SQLite ジャーナルモード (@wal@ / @delete@、既定 @wal@) を指定する環境変数名。
envSqliteJournalMode :: String
envSqliteJournalMode = "TAMATSUZURA_SQLITE_JOURNAL_MODE"

-- | Warp 常駐モードのグレースフルシャットダウン待機秒数 (0〜300、既定 15) を指定する環境変数名。
envGracefulShutdownSeconds :: String
envGracefulShutdownSeconds = "TAMATSUZURA_GRACEFUL_SHUTDOWN_SECONDS"

-- | Warp 常駐モードの構造化 JSONL アクセスログ出力可否 (@true@ / @false@、既定 @true@) を指定する環境変数名。
envAccessLog :: String
envAccessLog = "TAMATSUZURA_ACCESS_LOG"

-- | 1 ユーザーあたりの最大文書数 (既定 5,000) を指定する環境変数名。
envMaxDocumentsPerUser :: String
envMaxDocumentsPerUser = "TAMATSUZURA_MAX_DOCUMENTS_PER_USER"

-- | 1 文書あたりの最大リビジョン数 (既定 5,000) を指定する環境変数名。
envMaxRevisionsPerDocument :: String
envMaxRevisionsPerDocument = "TAMATSUZURA_MAX_REVISIONS_PER_DOCUMENT"

-- | 1 ユーザーあたりの合計保存バイト数上限 (既定 256 MiB) を指定する環境変数名。
envMaxUserStorageBytes :: String
envMaxUserStorageBytes = "TAMATSUZURA_MAX_USER_STORAGE_BYTES"

-- | Warp サーバの待受ポートを指定する環境変数名。
envPort :: String
envPort = "PORT"

-- | Warp サーバのバインドホストを指定する環境変数名 (例: @127.0.0.1@, @*@)。
envBindHost :: String
envBindHost = "TAMATSUZURA_BIND_HOST"

-- | Warp サーバの既定バインドホスト (@127.0.0.1@ = ループバック限定)。
-- コンテナや外部公開が必要な場合は @--host 0.0.0.0@ または @TAMATSUZURA_BIND_HOST=0.0.0.0@ を明示指定する。
defaultBindHost :: Text
defaultBindHost = "127.0.0.1"

-- | CGI/1.1 のスクリプトマウントパスを示す標準環境変数名。
envScriptName :: String
envScriptName = "SCRIPT_NAME"

-- | CGI/1.1 の接続元ピア IP アドレスを示す標準環境変数名 (IPv6 を含む正確なピア IP 解決に利用)。
envRemoteAddr :: String
envRemoteAddr = "REMOTE_ADDR"

-- | Warp 開発サーバの静的アセット配信ディレクトリを指定する環境変数名。
envStaticDir :: String
envStaticDir = "TAMATSUZURA_STATIC_DIR"

-- | 新規ユーザー登録の可否 (@true@ / @false@、既定 @true@) を指定する環境変数名。
envAllowRegistration :: String
envAllowRegistration = "TAMATSUZURA_ALLOW_REGISTRATION"

-- | セッション有効期間 (秒、既定 604800 = 7 日) を指定する環境変数名。
envSessionTtlSeconds :: String
envSessionTtlSeconds = "TAMATSUZURA_SESSION_TTL_SECONDS"

-- | 1 ユーザーあたり最大アクティブセッション数 (1〜1000、既定 30) を指定する環境変数名。
envMaxSessionsPerUser :: String
envMaxSessionsPerUser = "TAMATSUZURA_MAX_SESSIONS_PER_USER"

-- | IPv6 レート制限バケットのプレフィックス長 (32〜128、既定 64) を指定する環境変数名。
envRateLimitIpv6PrefixBits :: String
envRateLimitIpv6PrefixBits = "TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS"

-- | セッション Cookie の @Secure@ 属性付与方針 (@auto@ / @always@ / @never@、既定 @auto@) を指定する環境変数名。
envCookieSecure :: String
envCookieSecure = "TAMATSUZURA_COOKIE_SECURE"

-- | セッション Cookie 名 (既定 @tamatsuzura_session@) を指定する環境変数名。
envCookieName :: String
envCookieName = "TAMATSUZURA_COOKIE_NAME"

-- | セッション Cookie の @Path@ 属性 (既定 @/@) を指定する環境変数名。
envCookiePath :: String
envCookiePath = "TAMATSUZURA_COOKIE_PATH"

-- | リバースプロキシの @X-Forwarded-Proto@ / @X-Forwarded-Host@ / @X-Forwarded-Port@ / @X-Forwarded-For@ を信頼するか (@true@ / @false@、既定 @false@) を指定する環境変数名。
envTrustProxyHeaders :: String
envTrustProxyHeaders = "TAMATSUZURA_TRUST_PROXY_HEADERS"

-- | 信頼するリバースプロキシの IP/CIDR カンマ区切り許可リストを指定する環境変数名。
envTrustedProxies :: String
envTrustedProxies = "TAMATSUZURA_TRUSTED_PROXIES"

-- | 明示的な公開オリジン (@http(s)://host[:port]@) を指定する環境変数名 (@Origin@/@Referer@ 検証の正本)。
envPublicOrigin :: String
envPublicOrigin = "TAMATSUZURA_PUBLIC_ORIGIN"

-- | HSTS ヘッダへ @includeSubDomains@ を付与するか (@true@ / @false@、既定 @false@) を指定する環境変数名。
envHstsIncludeSubDomains :: String
envHstsIncludeSubDomains = "TAMATSUZURA_HSTS_INCLUDE_SUBDOMAINS"

-- | デプロイ済みビルドの Git 短縮コミットハッシュを指定する環境変数名。
envBuildCommit :: String
envBuildCommit = "TAMATSUZURA_BUILD_COMMIT"

-- | デプロイ済みビルドの最終コミット日時 (ISO 8601) を指定する環境変数名。
envBuildCommitDate :: String
envBuildCommitDate = "TAMATSUZURA_BUILD_COMMIT_DATE"

-- | デプロイバンドルまたはサーバのビルド日時 (UTC ISO 8601) を指定する環境変数名。
envBuildBuiltAt :: String
envBuildBuiltAt = "TAMATSUZURA_BUILD_BUILT_AT"

-- | 対象ホストへのデプロイ日時 (UTC ISO 8601) を指定する環境変数名。
envDeployedAt :: String
envDeployedAt = "TAMATSUZURA_DEPLOYED_AT"

-- | CGI/1.1 環境で HTTPS 接続を示す標準環境変数名 (@on@ / @1@)。
envHttps :: String
envHttps = "HTTPS"

-- | Apache CGI 等でリクエストスキーム (@https@ / @http@) を示す環境変数名。
envRequestScheme :: String
envRequestScheme = "REQUEST_SCHEME"

-- | @TAMATSUZURA_DB_PATH@ および @--db-path@ がともに未指定のときに使用する既定の相対 DB パス。
defaultDbRelativePath :: String
defaultDbRelativePath = "data/tamatsuzura.sqlite3"

-- | Warp エントリポイントのコマンドライン引数から解釈した生オプション。
data RawWarpOptions = RawWarpOptions
    { rawPort                    :: !(Maybe String)
      -- ^ @--port@ 引数の生文字列
    , rawBindHost                :: !(Maybe String)
      -- ^ @--host@ 引数の生文字列
    , rawDbPath                  :: !(Maybe String)
      -- ^ @--db-path@ 引数の生文字列
    , rawBusyTimeoutMs           :: !(Maybe String)
      -- ^ @--busy-timeout-ms@ 引数の生文字列
    , rawStaticDir               :: !(Maybe String)
      -- ^ @--static-dir@ 引数の生文字列
    , rawDbPoolSize              :: !(Maybe String)
      -- ^ @--db-pool-size@ 引数の生文字列
    , rawGracefulShutdownSeconds :: !(Maybe String)
      -- ^ @--graceful-shutdown-seconds@ 引数の生文字列
    , rawAccessLog               :: !(Maybe Bool)
      -- ^ @--no-access-log@ 引数による明示的アクセスログ抑止指定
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
      -- ^ 待受ポート番号
    , bindHost                :: !Text
      -- ^ 待受バインドホスト (@*@ / @127.0.0.1@ 等)
    , storage                 :: !StorageConfig
      -- ^ SQLite ストレージ設定
    , dbPoolSize              :: !PoolSize
      -- ^ SQLite 接続プール上限 (1〜64、既定 8)
    , dbPoolAcquireTimeoutMs  :: !PoolAcquireTimeoutMs
      -- ^ SQLite 接続プール取得待機タイムアウト (ミリ秒、1〜300000、既定 5000)
    , gracefulShutdownSeconds :: !GracefulShutdownSeconds
      -- ^ グレースフルシャットダウン待機上限秒数 (0〜300、既定 15)
    , accessLogEnabled        :: !Bool
      -- ^ 構造化 JSONL アクセスログを標準エラー出力へ出力するか (既定 'True')
    , staticDir               :: !(Maybe OS.OsPath)
      -- ^ 静的アセット配信ルートディレクトリ (未指定時は API 専用)
    , auth                    :: !AuthConfig
      -- ^ 認証・セッション・登録ポリシー設定
    , versionInfo             :: !SystemVersionInfo
      -- ^ ビルド・デプロイバージョン情報 (環境変数由来、未設定項目は @Nothing@)
    } deriving (Eq, Show)

-- | CGI エントリポイントの検証済み実行設定。
data CgiConfig = CgiConfig
    { scriptName  :: !(Maybe Text)
      -- ^ CGI @SCRIPT_NAME@ の値 (例: @"/api"@ または @"/cgi-bin/tamatsuzura.cgi"@)
    , remoteAddr  :: !(Maybe Text)
      -- ^ CGI @REMOTE_ADDR@ を厳格正規化したピア IP (IPv4 / RFC 5952 IPv6)
    , isHttps     :: !Bool
      -- ^ CGI 環境変数 (@HTTPS=on@ / @HTTPS=1@ / @REQUEST_SCHEME=https@) から判定した HTTPS 状態
    , storage     :: !StorageConfig
      -- ^ SQLite ストレージ設定
    , auth        :: !AuthConfig
      -- ^ 認証・セッション・登録ポリシー設定
    , versionInfo :: !SystemVersionInfo
      -- ^ ビルド・デプロイバージョン情報 (環境変数由来、未設定項目は @Nothing@)
    } deriving (Eq, Show)

-- | コマンドライン引数から待受ポートのみを解釈する簡易パーサ。
-- ポート単体の検証と既存インターフェース互換のために提供する。
parsePortArgs :: [String] -> Either Text ServerPort
parsePortArgs []              = Right defaultServerPort
parsePortArgs ["--port", raw] = parsePortString raw
parsePortArgs _               = Left "Usage: tamatsuzura-server [--port PORT]"

-- | Warp スタンドアロンサーバの利用法メッセージ (@--help@ / @-h@ および引数エラー時に出力)。
warpUsageText :: Text
warpUsageText = "Usage: tamatsuzura-server [--port PORT] [--host HOST] [--db-path PATH] [--busy-timeout-ms MS] [--db-pool-size N] [--graceful-shutdown-seconds SEC] [--no-access-log] [--static-dir DIR]"

-- | Warp サーバの全コマンドライン引数を検証・解釈する。
-- 重複フラグ・値欠落・未知フラグは利用法メッセージ付きのエラーとして拒否する。
parseWarpArgs :: [String] -> Either Text RawWarpOptions
parseWarpArgs = go emptyRawWarpOptions
  where
    usageMsg :: Text
    usageMsg = warpUsageText

    go :: RawWarpOptions -> [String] -> Either Text RawWarpOptions
    go opts [] = Right opts
    go opts ("--port" : val : rest) =
        case opts.rawPort of
            Just _  -> Left "Duplicate option: --port"
            Nothing -> go opts { rawPort = Just val } rest
    go opts ("--host" : val : rest) =
        case opts.rawBindHost of
            Just _  -> Left "Duplicate option: --host"
            Nothing -> go opts { rawBindHost = Just val } rest
    go opts ("--db-path" : val : rest) =
        case opts.rawDbPath of
            Just _  -> Left "Duplicate option: --db-path"
            Nothing -> go opts { rawDbPath = Just val } rest
    go opts ("--busy-timeout-ms" : val : rest) =
        case opts.rawBusyTimeoutMs of
            Just _  -> Left "Duplicate option: --busy-timeout-ms"
            Nothing -> go opts { rawBusyTimeoutMs = Just val } rest
    go opts ("--db-pool-size" : val : rest) =
        case opts.rawDbPoolSize of
            Just _  -> Left "Duplicate option: --db-pool-size"
            Nothing -> go opts { rawDbPoolSize = Just val } rest
    go opts ("--graceful-shutdown-seconds" : val : rest) =
        case opts.rawGracefulShutdownSeconds of
            Just _  -> Left "Duplicate option: --graceful-shutdown-seconds"
            Nothing -> go opts { rawGracefulShutdownSeconds = Just val } rest
    go opts ("--no-access-log" : rest) =
        case opts.rawAccessLog of
            Just _  -> Left "Duplicate option: --no-access-log"
            Nothing -> go opts { rawAccessLog = Just False } rest
    go opts ("--static-dir" : val : rest) =
        case opts.rawStaticDir of
            Just _  -> Left "Duplicate option: --static-dir"
            Nothing -> go opts { rawStaticDir = Just val } rest
    go _ _ = Left usageMsg

-- | 生の DB パス文字列と @busy_timeout@ 文字列から既定ジャーナルモード ('JournalWal') の 'StorageConfig' を構築する。
resolveStorageConfig ::
       Maybe String
    -> Maybe String
    -> IO (Either Text StorageConfig)
resolveStorageConfig mRawDbPath mRawTimeout =
    resolveStorageConfigWithJournal mRawDbPath mRawTimeout Nothing

-- | 生の DB パス文字列・@busy_timeout@ 文字列・ジャーナルモード文字列から 'StorageConfig' を構築する。
-- DB パス未指定時は 'defaultDbRelativePath' を使用し、空文字列の明示指定は設定ミスとして拒否する。
resolveStorageConfigWithJournal ::
       Maybe String
    -> Maybe String
    -> Maybe String
    -> IO (Either Text StorageConfig)
resolveStorageConfigWithJournal mRawDbPath mRawTimeout mRawJournal =
    case (resolveTimeout mRawTimeout, resolveJournal mRawJournal) of
        (Left err, _) -> pure (Left err)
        (_, Left err) -> pure (Left err)
        (Right timeout, Right jMode) ->
            case resolvePathString mRawDbPath of
                Left err -> pure (Left err)
                Right rawPath -> do
                    -- 環境変数・CLI 引数は base が String で返すため、境界で OsPath へエンコードする
                    eOsPath <- try (OS.encodeFS rawPath) :: IO (Either IOException OS.OsPath)
                    pure $ case eOsPath of
                        Left ioErr   -> Left ("Invalid database path: " <> Txt.pack (show ioErr))
                        Right osPath -> Right StorageConfig
                            { target        = StorageFile osPath
                            , busyTimeoutMs = timeout
                            , journalMode   = jMode
                            , quotas        = defaultUserStorageQuotas
                            }
  where
    resolvePathString :: Maybe String -> Either Text String
    resolvePathString Nothing    = Right defaultDbRelativePath
    resolvePathString (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) = Left "Database path must not be empty"
        | otherwise                           = Right raw

    resolveTimeout :: Maybe String -> Either Text BusyTimeoutMs
    resolveTimeout Nothing    = Right defaultBusyTimeoutMs
    resolveTimeout (Just raw) = parseBusyTimeoutString raw

    resolveJournal :: Maybe String -> Either Text JournalMode
    resolveJournal Nothing    = Right defaultJournalMode
    resolveJournal (Just raw) = parseJournalMode (Txt.pack raw)

-- | 環境変数一覧からユーザー別ストレージクォータ ('UserStorageQuotas') を解決する。
resolveStorageQuotas :: [(String, String)] -> Either Text UserStorageQuotas
resolveStorageQuotas envList = do
    maxDocs  <- parseBoundedInt envMaxDocumentsPerUser defaultUserStorageQuotas.maxDocumentsPerUser minDocumentsPerUser maxDocumentsPerUserLimit (lookup envMaxDocumentsPerUser envList)
    maxRevs  <- parseBoundedInt envMaxRevisionsPerDocument defaultUserStorageQuotas.maxRevisionsPerDocument minRevisionsPerDocument maxRevisionsPerDocumentLimit (lookup envMaxRevisionsPerDocument envList)
    maxBytes <- parseBoundedInt64 envMaxUserStorageBytes defaultUserStorageQuotas.maxTotalStorageBytesPerUser minUserStorageBytes maxUserStorageBytesLimit (lookup envMaxUserStorageBytes envList)
    mkUserStorageQuotas maxDocs maxRevs maxBytes
  where
    parseBoundedInt :: String -> Int -> Int -> Int -> Maybe String -> Either Text Int
    parseBoundedInt _       defVal _      _      Nothing    = Right defVal
    parseBoundedInt varName _      minVal maxVal (Just raw) =
        case parseStrictInteger raw of
            Nothing -> Left ("Invalid " <> Txt.pack varName <> " value: " <> Txt.pack raw)
            Just n
                | n < toInteger minVal || n > toInteger maxVal ->
                    Left
                        ( Txt.pack varName
                            <> " must be between "
                            <> Txt.pack (show minVal)
                            <> " and "
                            <> Txt.pack (show maxVal)
                            <> ", got "
                            <> Txt.pack raw
                        )
                | otherwise -> Right (fromInteger n)

    parseBoundedInt64 :: String -> Int64 -> Int64 -> Int64 -> Maybe String -> Either Text Int64
    parseBoundedInt64 _       defVal _      _      Nothing    = Right defVal
    parseBoundedInt64 varName _      minVal maxVal (Just raw) =
        case parseStrictInteger raw of
            Nothing -> Left ("Invalid " <> Txt.pack varName <> " value: " <> Txt.pack raw)
            Just n
                | n < toInteger minVal || n > toInteger maxVal ->
                    Left
                        ( Txt.pack varName
                            <> " must be between "
                            <> Txt.pack (show minVal)
                            <> " and "
                            <> Txt.pack (show maxVal)
                            <> ", got "
                            <> Txt.pack raw
                        )
                | otherwise -> Right (fromInteger n)

-- | 環境変数文字列から IPv6 レート制限プレフィックス長 ('Ipv6RateLimitPrefixBits') を解決する。
-- 未指定時は安全な既定値 ('defaultIpv6RateLimitPrefixBits' = @/64@) を返す。
resolveRateLimitIpv6PrefixBits :: Maybe String -> Either Text Ipv6RateLimitPrefixBits
resolveRateLimitIpv6PrefixBits Nothing = Right defaultIpv6RateLimitPrefixBits
resolveRateLimitIpv6PrefixBits (Just raw) =
    case parseStrictInteger raw of
        Nothing ->
            Left ("Invalid " <> Txt.pack envRateLimitIpv6PrefixBits <> " value: " <> Txt.pack raw)
        Just n
            | n < toInteger minIpv6RateLimitPrefixBits || n > toInteger maxIpv6RateLimitPrefixBits ->
                Left
                    ( Txt.pack envRateLimitIpv6PrefixBits
                        <> " must be between "
                        <> Txt.pack (show minIpv6RateLimitPrefixBits)
                        <> " and "
                        <> Txt.pack (show maxIpv6RateLimitPrefixBits)
                        <> ", got "
                        <> Txt.pack raw
                    )
            | otherwise -> mkIpv6RateLimitPrefixBits (fromInteger n)

-- | 環境変数一覧から認証・セッション・登録ポリシー設定 ('AuthConfig') を解決する。
-- Warp と CGI の双方で完全に同一の環境変数名・検証ルールを共有する。
resolveAuthConfig :: [(String, String)] -> Either Text AuthConfig
resolveAuthConfig envList = do
    regPolicy   <- resolveRegistrationPolicy (lookup envAllowRegistration envList)
    ttl         <- resolveSessionTtl (lookup envSessionTtlSeconds envList)
    maxSess     <- resolveMaxSessions (lookup envMaxSessionsPerUser envList)
    ipv6Bits    <- resolveRateLimitIpv6PrefixBits (lookup envRateLimitIpv6PrefixBits envList)
    secMode     <- resolveCookieSecure (lookup envCookieSecure envList)
    ckName      <- resolveCookieName (lookup envCookieName envList)
    ckPath      <- resolveCookiePath (lookup envCookiePath envList)
    validateCookiePrefixCompatibility secMode ckName ckPath
    trustHdrs   <- resolveTrustProxy (lookup envTrustProxyHeaders envList)
    proxies     <- resolveTrustedProxies (lookup envTrustedProxies envList)
    pubOrigin   <- resolvePublicOrigin (lookup envPublicOrigin envList)
    hstsSub     <- resolveHstsSubDomains (lookup envHstsIncludeSubDomains envList)
    Right AuthConfig
        { registrationPolicy      = regPolicy
        , sessionTtl              = ttl
        , maxSessionsPerUser      = maxSess
        , rateLimitIpv6PrefixBits = ipv6Bits
        , cookieSecureMode        = secMode
        , cookieName              = ckName
        , cookiePath              = ckPath
        , passwordHashParams      = defaultPasswordHashParams
        , trustProxyHeaders       = trustHdrs
        , trustedProxies          = proxies
        , publicOrigin            = pubOrigin
        , hstsIncludeSubDomains   = hstsSub
        }
  where
    validateCookiePrefixCompatibility :: CookieSecureMode -> CookieName -> CookiePath -> Either Text ()
    validateCookiePrefixCompatibility secMode name path
        | secMode == CookieSecureNever && requiresSecurePrefix (cookieNameText name) =
            Left
                ( "Invalid combination: "
                    <> Txt.pack envCookieName
                    <> " with __Host- or __Secure- prefix cannot be used with "
                    <> Txt.pack envCookieSecure
                    <> "=never"
                )
        | isHostPrefix (cookieNameText name) && path /= defaultCookiePath =
            Left
                ( "Invalid combination: "
                    <> Txt.pack envCookieName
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

    resolveCookiePath :: Maybe String -> Either Text CookiePath
    resolveCookiePath Nothing    = Right defaultCookiePath
    resolveCookiePath (Just raw) =
        case mkCookiePath (Txt.pack raw) of
            Right p  -> Right p
            Left err -> Left ("Invalid " <> Txt.pack envCookiePath <> " value: " <> err)
    resolveRegistrationPolicy :: Maybe String -> Either Text RegistrationPolicy
    resolveRegistrationPolicy Nothing    = Right defaultAuthConfig.registrationPolicy
    resolveRegistrationPolicy (Just raw) = do
        allowed <- parseBoolEnv envAllowRegistration raw
        Right (if allowed then RegistrationOpen else RegistrationClosed)

    resolveSessionTtl :: Maybe String -> Either Text SessionTtlSeconds
    resolveSessionTtl Nothing    = Right defaultSessionTtlSeconds
    resolveSessionTtl (Just raw) = parseSessionTtlString raw

    resolveMaxSessions :: Maybe String -> Either Text MaxSessionsPerUser
    resolveMaxSessions Nothing    = Right defaultMaxSessionsPerUser
    resolveMaxSessions (Just raw) =
        case parseStrictInteger raw of
            Nothing -> Left ("Invalid " <> Txt.pack envMaxSessionsPerUser <> " value: " <> Txt.pack raw)
            Just n
                | n < toInteger minSessionsPerUser || n > toInteger maxSessionsPerUser ->
                    Left
                        ( Txt.pack envMaxSessionsPerUser
                            <> " must be between "
                            <> Txt.pack (show minSessionsPerUser)
                            <> " and "
                            <> Txt.pack (show maxSessionsPerUser)
                            <> ", got "
                            <> Txt.pack raw
                        )
                | otherwise -> mkMaxSessionsPerUser (fromInteger n)

    resolveCookieSecure :: Maybe String -> Either Text CookieSecureMode
    resolveCookieSecure Nothing    = Right defaultAuthConfig.cookieSecureMode
    resolveCookieSecure (Just raw) = case Txt.toLower (Txt.strip (Txt.pack raw)) of
        "auto"   -> Right CookieSecureAuto
        "always" -> Right CookieSecureAlways
        "never"  -> Right CookieSecureNever
        _        ->
            Left
                ( "Invalid "
                    <> Txt.pack envCookieSecure
                    <> " value: "
                    <> Txt.pack raw
                    <> " (expected \"auto\", \"always\", or \"never\")"
                )

    resolveCookieName :: Maybe String -> Either Text CookieName
    resolveCookieName Nothing    = Right defaultSessionCookieName
    resolveCookieName (Just raw) =
        case mkCookieName (Txt.pack raw) of
            Right name -> Right name
            Left err ->
                Left
                    ( "Invalid "
                        <> Txt.pack envCookieName
                        <> " value: "
                        <> err
                    )

    resolveTrustProxy :: Maybe String -> Either Text Bool
    resolveTrustProxy Nothing    = Right defaultAuthConfig.trustProxyHeaders
    resolveTrustProxy (Just raw) = parseBoolEnv envTrustProxyHeaders raw

    resolveTrustedProxies :: Maybe String -> Either Text [TrustedProxyRange]
    resolveTrustedProxies Nothing    = Right []
    resolveTrustedProxies (Just raw) =
        case parseTrustedProxiesList (Txt.pack raw) of
            Right ranges -> Right ranges
            Left err     -> Left ("Invalid " <> Txt.pack envTrustedProxies <> " value: " <> err)

    resolvePublicOrigin :: Maybe String -> Either Text (Maybe PublicOrigin)
    resolvePublicOrigin Nothing = Right Nothing
    resolvePublicOrigin (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) = Right Nothing
        | otherwise =
            case mkPublicOrigin (Txt.pack raw) of
                Right origin -> Right (Just origin)
                Left err     -> Left ("Invalid " <> Txt.pack envPublicOrigin <> " value: " <> err)

    resolveHstsSubDomains :: Maybe String -> Either Text Bool
    resolveHstsSubDomains Nothing    = Right defaultAuthConfig.hstsIncludeSubDomains
    resolveHstsSubDomains (Just raw) = parseBoolEnv envHstsIncludeSubDomains raw

-- | 環境変数一覧からサーバのビルド・デプロイバージョン情報 ('SystemVersionInfo') を解決する。
-- 運用診断用の付加メタデータであるため、未設定・空文字・制御文字混入・過大長 (128 文字超) は
-- 起動失敗させず安全に @Nothing@ へ正規化する。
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
-- 同一項目が双方にある場合は CLI 引数を優先し、未指定項目は安全な既定値を用いる。
resolveWarpConfig ::
       [String]
    -> [(String, String)]
    -> IO (Either Text WarpConfig)
resolveWarpConfig args envList =
    case parseWarpArgs args of
        Left err -> pure (Left err)
        Right rawOpts ->
            case resolvePort rawOpts.rawPort (lookup envPort envList) of
                Left err -> pure (Left err)
                Right port ->
                    case resolveAuthConfig envList of
                        Left err -> pure (Left err)
                        Right authCfg -> do
                            let mDbPath :: Maybe String
                                mDbPath = firstJust rawOpts.rawDbPath (lookup envDbPath envList)

                                mTimeout :: Maybe String
                                mTimeout = firstJust rawOpts.rawBusyTimeoutMs (lookup envDbBusyTimeoutMs envList)

                                mStaticDir :: Maybe String
                                mStaticDir = firstJust rawOpts.rawStaticDir (lookup envStaticDir envList)

                                mJournal :: Maybe String
                                mJournal = lookup envSqliteJournalMode envList

                                eRuntimeExtras :: Either Text (Text, UserStorageQuotas, PoolSize, PoolAcquireTimeoutMs, GracefulShutdownSeconds, Bool)
                                eRuntimeExtras = do
                                    bindHostVal    <- resolveBindHost rawOpts.rawBindHost (lookup envBindHost envList)
                                    quotasCfg      <- resolveStorageQuotas envList
                                    poolSz         <- resolvePoolSize rawOpts.rawDbPoolSize (lookup envDbPoolSize envList)
                                    poolAcqTimeout <- resolvePoolAcquireTimeout (lookup envDbPoolAcquireTimeoutMs envList)
                                    shutdownSec    <- resolveShutdownSeconds rawOpts.rawGracefulShutdownSeconds (lookup envGracefulShutdownSeconds envList)
                                    accessLogOn    <- resolveAccessLog rawOpts.rawAccessLog (lookup envAccessLog envList)
                                    Right (bindHostVal, quotasCfg, poolSz, poolAcqTimeout, shutdownSec, accessLogOn)
                            case eRuntimeExtras of
                                Left err -> pure (Left err)
                                Right (bindHostVal, quotasCfg, poolSz, poolAcqTimeout, shutdownSec, accessLogOn) -> do
                                    eStorage <- resolveStorageConfigWithJournal mDbPath mTimeout mJournal
                                    case eStorage of
                                        Left err         -> pure (Left err)
                                        Right storageCfg -> do
                                            eStatic <- resolveStaticDir mStaticDir
                                            pure $ fmap
                                                (\ mDir -> WarpConfig
                                                    { port                    = port
                                                    , bindHost                = bindHostVal
                                                    , storage                 = storageCfg { quotas = quotasCfg }
                                                    , dbPoolSize              = poolSz
                                                    , dbPoolAcquireTimeoutMs  = poolAcqTimeout
                                                    , gracefulShutdownSeconds = shutdownSec
                                                    , accessLogEnabled        = accessLogOn
                                                    , staticDir               = mDir
                                                    , auth                    = authCfg
                                                    , versionInfo             = resolveSystemVersionInfo envList
                                                    }
                                                )
                                                eStatic
  where
    resolvePort :: Maybe String -> Maybe String -> Either Text ServerPort
    resolvePort mCli mEnv = case firstJust mCli mEnv of
        Nothing  -> Right defaultServerPort
        Just raw -> parsePortString raw

    resolvePoolSize :: Maybe String -> Maybe String -> Either Text PoolSize
    resolvePoolSize mCli mEnv = case firstJust mCli mEnv of
        Nothing  -> Right defaultPoolSize
        Just raw ->
            case parseStrictInteger raw of
                Nothing -> Left ("Invalid " <> Txt.pack envDbPoolSize <> " value: " <> Txt.pack raw)
                Just n
                    | n < toInteger minPoolSize || n > toInteger maxPoolSize ->
                        Left
                            ( "Database pool size must be between "
                                <> Txt.pack (show minPoolSize)
                                <> " and "
                                <> Txt.pack (show maxPoolSize)
                                <> ", got "
                                <> Txt.pack raw
                            )
                    | otherwise -> mkPoolSize (fromInteger n)

    resolvePoolAcquireTimeout :: Maybe String -> Either Text PoolAcquireTimeoutMs
    resolvePoolAcquireTimeout Nothing = Right defaultPoolAcquireTimeoutMs
    resolvePoolAcquireTimeout (Just raw) =
        case parseStrictInteger raw of
            Nothing -> Left ("Invalid " <> Txt.pack envDbPoolAcquireTimeoutMs <> " value: " <> Txt.pack raw)
            Just n
                | n < toInteger minPoolAcquireTimeoutMs || n > toInteger maxPoolAcquireTimeoutMs ->
                    Left
                        ( "Database pool acquire timeout must be between "
                            <> Txt.pack (show minPoolAcquireTimeoutMs)
                            <> " and "
                            <> Txt.pack (show maxPoolAcquireTimeoutMs)
                            <> " ms, got "
                            <> Txt.pack raw
                        )
                | otherwise -> mkPoolAcquireTimeoutMs (fromInteger n)

    resolveShutdownSeconds :: Maybe String -> Maybe String -> Either Text GracefulShutdownSeconds
    resolveShutdownSeconds mCli mEnv = case firstJust mCli mEnv of
        Nothing  -> Right defaultGracefulShutdownSeconds
        Just raw ->
            case parseStrictInteger raw of
                Nothing -> Left ("Invalid " <> Txt.pack envGracefulShutdownSeconds <> " value: " <> Txt.pack raw)
                Just n
                    | n < toInteger minGracefulShutdownSeconds || n > toInteger maxGracefulShutdownSeconds ->
                        Left
                            ( "Graceful shutdown timeout must be between "
                                <> Txt.pack (show minGracefulShutdownSeconds)
                                <> " and "
                                <> Txt.pack (show maxGracefulShutdownSeconds)
                                <> " seconds, got "
                                <> Txt.pack raw
                            )
                    | otherwise -> mkGracefulShutdownSeconds (fromInteger n)

    resolveAccessLog :: Maybe Bool -> Maybe String -> Either Text Bool
    resolveAccessLog (Just cliVal) _          = Right cliVal
    resolveAccessLog Nothing       Nothing    = Right True
    resolveAccessLog Nothing       (Just raw) = parseBoolEnv envAccessLog raw

    resolveBindHost :: Maybe String -> Maybe String -> Either Text Text
    resolveBindHost mCli mEnv = case firstJust mCli mEnv of
        Nothing  -> Right defaultBindHost
        Just raw ->
            let trimmed :: Text
                trimmed = Txt.strip (Txt.pack raw)
            in  if Txt.null trimmed || Txt.any Char.isControl trimmed || Txt.any Char.isSpace trimmed
                    then Left ("Invalid bind host: " <> Txt.pack raw)
                    else Right trimmed

    resolveStaticDir :: Maybe String -> IO (Either Text (Maybe OS.OsPath))
    resolveStaticDir Nothing = pure (Right Nothing)
    resolveStaticDir (Just raw)
        | Txt.null (Txt.strip (Txt.pack raw)) = pure (Left "Static directory path must not be empty")
        | otherwise = do
            -- 環境変数・CLI 引数は base が String で返すため、境界で OsPath へエンコードする
            eOsPath <- try (OS.encodeFS raw) :: IO (Either IOException OS.OsPath)
            pure $ case eOsPath of
                Left ioErr   -> Left ("Invalid static directory path: " <> Txt.pack (show ioErr))
                Right osPath -> Right (Just osPath)

-- | CGI 環境変数一覧から CGI 実行設定を解決する。
resolveCgiConfig :: [(String, String)] -> IO (Either Text CgiConfig)
resolveCgiConfig envList =
    case (resolveAuthConfig envList, resolveStorageQuotas envList) of
        (Left err, _) -> pure (Left err)
        (_, Left err) -> pure (Left err)
        (Right authCfg, Right quotasCfg) -> do
            let mDbPath :: Maybe String
                mDbPath = lookup envDbPath envList

                mTimeout :: Maybe String
                mTimeout = lookup envDbBusyTimeoutMs envList

                mJournal :: Maybe String
                mJournal = lookup envSqliteJournalMode envList

                mScriptName :: Maybe Text
                mScriptName = fmap Txt.pack (lookup envScriptName envList)

                mRemoteAddr :: Maybe Text
                mRemoteAddr = lookup envRemoteAddr envList >>= parseCanonicalIp . Txt.pack

                httpsFlag :: Bool
                httpsFlag = detectCgiHttps envList
            eStorage <- resolveStorageConfigWithJournal mDbPath mTimeout mJournal
            pure $ fmap
                (\ storageCfg -> CgiConfig
                    { scriptName  = mScriptName
                    , remoteAddr  = mRemoteAddr
                    , isHttps     = httpsFlag
                    , storage     = storageCfg { quotas = quotasCfg }
                    , auth        = authCfg
                    , versionInfo = resolveSystemVersionInfo envList
                    }
                )
                eStorage

-- | プロセスの CLI 引数および環境変数から Warp サーバ設定を読み込む。
loadWarpConfig :: IO (Either Text WarpConfig)
loadWarpConfig = do
    args <- Env.getArgs
    envList <- Env.getEnvironment
    resolveWarpConfig args envList

-- | プロセスの環境変数から CGI 実行設定を読み込む。
loadCgiConfig :: IO (Either Text CgiConfig)
loadCgiConfig = Env.getEnvironment >>= resolveCgiConfig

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

parseBoolEnv :: String -> String -> Either Text Bool
parseBoolEnv varName raw = case Txt.toLower (Txt.strip (Txt.pack raw)) of
    "true"  -> Right True
    "1"     -> Right True
    "false" -> Right False
    "0"     -> Right False
    _       ->
        Left
            ( "Invalid boolean for "
                <> Txt.pack varName
                <> ": "
                <> Txt.pack raw
                <> " (expected \"true\" or \"false\")"
            )

parsePortString :: String -> Either Text ServerPort
parsePortString raw =
    case parseStrictInteger raw of
        Nothing -> Left ("Invalid port number: " <> Txt.pack raw)
        Just n
            | n < 1 || n > 65535 -> Left ("Invalid port number: " <> Txt.pack raw)
            | otherwise          -> mkServerPort (fromInteger n)

parseBusyTimeoutString :: String -> Either Text BusyTimeoutMs
parseBusyTimeoutString raw =
    case parseStrictInteger raw of
        Nothing -> Left ("Invalid busy timeout value: " <> Txt.pack raw)
        Just n
            | n < 0 || n > toInteger maxBusyTimeoutMs ->
                Left
                    ( "Busy timeout must be between 0 and "
                        <> Txt.pack (show maxBusyTimeoutMs)
                        <> " ms, got "
                        <> Txt.pack raw
                    )
            | otherwise -> mkBusyTimeoutMs (fromInteger n)

parseSessionTtlString :: String -> Either Text SessionTtlSeconds
parseSessionTtlString raw =
    case parseStrictInteger raw of
        Nothing -> Left ("Invalid session TTL value: " <> Txt.pack raw)
        Just n
            | n < toInteger minSessionTtlSeconds || n > toInteger maxSessionTtlSeconds ->
                Left
                    ( "Session TTL must be between "
                        <> Txt.pack (show minSessionTtlSeconds)
                        <> " and "
                        <> Txt.pack (show maxSessionTtlSeconds)
                        <> " seconds, got "
                        <> Txt.pack raw
                    )
            | otherwise -> mkSessionTtlSeconds (fromInteger n)

-- | 空白や @+@ 符号・8進/16進表記を許さず、10進整数リテラル (@-?[0-9]+@) のみを厳格に解釈する。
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
