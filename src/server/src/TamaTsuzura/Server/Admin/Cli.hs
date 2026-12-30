{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Admin.Cli
    ( -- * 管理 CLI コマンド型
      PasswordInputSource(..)
    , AdminCommand(..)
    , AdminOptions(..)
      -- * CLI 引数パース・利用法
    , adminUsageText
    , parseAdminArgs
    ) where

import qualified Data.Char                        as Char
import           Data.List                        (isPrefixOf)
import           Data.Maybe                       (fromMaybe)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           TamaTsuzura.Common.Api
    ( DocumentStatusFilter(..)
    , ListLimit
    , defaultListLimitValue
    , mkListLimit
    , parseDocumentStatusFilter
    )
import           TamaTsuzura.Common.Quantity      (PositiveInt, mkPositiveInt)
import           TamaTsuzura.Common.Revision      (mkPruneKeepLatest)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Common.Validation
    ( maxListLimit
    , maxPruneKeepLatest
    , minListLimit
    , minPruneKeepLatest
    )
import           TamaTsuzura.Server.Storage
    ( AdminPruneRevisionsPolicy(..)
    , WalCheckpointMode(..)
    , defaultWalCheckpointMode
    , parseWalCheckpointMode
    )
import           TamaTsuzura.Server.Storage.Auth  (normalizeIpAddress)
import           Text.Read                        (readMaybe)

-- | 管理 CLI でのパスワード受け取り方式。
-- プロセス一覧 (ps) やシェル履歴への平文露出を防ぐため標準入力 (@--password-stdin@) のみを受け付ける。
data PasswordInputSource
    = PasswordFromStdin
      -- ^ @--password-stdin@ による標準入力からの読み込み (パイプおよび非エコー TTY 入力対応)
    deriving (Eq, Show)

-- | 管理 CLI のサブコマンド。
data AdminCommand
    = AdminCreateUser !Text !(Maybe Text) !PasswordInputSource
      -- ^ 新規ユーザー作成 (username, displayName, passwordSource)
    | AdminResetPassword !Text !PasswordInputSource
      -- ^ 既存ユーザーのパスワード強制リセット・全セッション失効・レート制限解除 (username, passwordSource)
    | AdminDeleteUser !Text
      -- ^ ユーザーアカウント・全所有データ・レート制限の削除 (username)
    | AdminListUsers
      -- ^ 登録済みユーザー一覧の表示
    | AdminUnlockUser !Text
      -- ^ 指定ユーザーのレート制限ロックを強制解除 (username)
    | AdminUnlockIp !Text
      -- ^ 指定 IP アドレスに紐づくレート制限ロックを強制解除 (ip)
    | AdminPurgeSessions
      -- ^ 期限切れセッションの一括掃除
    | AdminPurgeRateLimits
      -- ^ 期限切れレート制限レコードの一括掃除
    | AdminPurgeTrash !Int
      -- ^ 指定日数以上ゴミ箱にある文書の完全削除 (0 で全ゴミ箱文書削除)
    | AdminPurgeTrashByUserRetention
      -- ^ 各ユーザーの @trash_retention_days@ 設定に基づく期限切れゴミ箱文書の完全削除
    | AdminRecalculateStorage
      -- ^ 全文書および全ユーザーのストレージ使用バイトカウンタを再集計して整合性を修復する
    | AdminBackup !String
      -- ^ SQLite @VACUUM INTO@ によるオンラインバックアップ出力先ファイルパス (0600 権限強制)
    | AdminWalCheckpoint !WalCheckpointMode
      -- ^ @PRAGMA wal_checkpoint(...)@ による WAL フレームの本体 DB への書き戻し
    | AdminVacuum
      -- ^ SQLite @VACUUM@ による削除済み領域の回収と断片化解消
    | AdminIntegrityCheck
      -- ^ @PRAGMA integrity_check@ による物理・索引整合性の検証
    | AdminDbInfo
      -- ^ DB/WAL サイズ・PRAGMA・ユーザー別使用量・期限切れセッション数等の運用診断表示
    | AdminStorageUsage !(Maybe Text) !DocumentStatusFilter !ListLimit
      -- ^ 文書別ストレージ使用量 (過去リビジョン含む) の容量降順ランキング表示 (username, status, limit)
    | AdminPruneRevisions !AdminPruneRevisionsPolicy !(Maybe Text) !(Maybe Text) !DocumentStatusFilter !Bool !Bool
      -- ^ 過去リビジョンの一括削除 (policy, username, docId, status, dryRun, runVacuum)
    | AdminRevokeSessions !Text
      -- ^ 指定ユーザーの全アクティブセッションを強制失効する (username)
    deriving (Eq, Show)

-- | パース済みの管理 CLI オプション。
data AdminOptions = AdminOptions
    { dbPathOverride :: !(Maybe String)
      -- ^ @--db-path <path>@ による SQLite ファイルパス上書き
    , command        :: !AdminCommand
      -- ^ 実行対象サブコマンド
    } deriving (Eq, Show)

-- | 管理 CLI の使い方ガイドテキスト。
adminUsageText :: Text
adminUsageText = Txt.unlines
    [ "Usage: tamatsuzura-admin [--db-path <path>] <command> [options]"
    , ""
    , "Commands:"
    , "  list-users"
    , "  create-user         --username <name> [--display-name <name>] --password-stdin"
    , "  reset-password      --username <name> --password-stdin"
    , "  delete-user         --username <name>"
    , "  revoke-sessions     --username <name>"
    , "  unlock-user         --username <name>"
    , "  unlock-ip           --ip <addr|cidr>"
    , "  purge-sessions"
    , "  purge-rate-limits"
    , "  purge-trash         [--older-than-days <0..3650> | --user-retention] (default: --older-than-days 30)"
    , "  recalculate-storage"
    , "  wal-checkpoint      [--mode passive|full|restart|truncate] (default: passive)"
    , "  vacuum"
    , "  integrity-check"
    , "  db-info"
    , "  storage-usage       [--username <name>] [--status all|active|trashed] [--limit <1..200>] (default: all, 50)"
    , "  prune-revisions     (--keep-latest <1..1000000> | --older-than-days <1..3650>) [--username <name>] [--document-id <id>] [--status all|active|trashed] [--dry-run] [--vacuum]"
    , "  backup              --output <path> (writes file with 0600 permissions)"
    , ""
    , "Security note: Passwords must be provided via --password-stdin (pipe or hidden TTY prompt) to avoid exposing secrets in argv or shell history."
    ]

-- | フラグ仕様を表す軽量パーサコンビネータ (M77 RF-SRV-06)。
data FlagSpec s
    = FlagSwitch !(s -> Either Text s)
    | FlagValue !(String -> s -> Either Text s)

data CreateUserAcc = CreateUserAcc
    { createUsername    :: !(Maybe Text)
    , createDisplayName :: !(Maybe Text)
    , createPwSource    :: !(Maybe PasswordInputSource)
    }

data ResetPasswordAcc = ResetPasswordAcc
    { resetUsername :: !(Maybe Text)
    , resetPwSource :: !(Maybe PasswordInputSource)
    }

data PurgeTrashAcc = PurgeTrashAcc
    { olderThanDays    :: !(Maybe Int)
    , useUserRetention :: !Bool
    }

data StorageUsageAcc = StorageUsageAcc
    { usageUsername :: !(Maybe Text)
    , usageStatus   :: !(Maybe DocumentStatusFilter)
    , usageLimit    :: !(Maybe ListLimit)
    }

data PruneRevisionsAcc = PruneRevisionsAcc
    { pruneKeepLatest    :: !(Maybe PositiveInt)
    , pruneOlderThanDays :: !(Maybe PositiveInt)
    , pruneUsername      :: !(Maybe Text)
    , pruneDocumentId    :: !(Maybe Text)
    , pruneStatus        :: !(Maybe DocumentStatusFilter)
    , pruneDryRun        :: !Bool
    , pruneVacuum        :: !Bool
    }

-- | コマンドライン引数を純粋かつ構造的にパースする。
parseAdminArgs :: [String] -> Either Text AdminOptions
parseAdminArgs rawArgs = do
    (mDbPath, rest) <- extractGlobalDbPath Nothing rawArgs
    case rest of
        [] ->
            Left ("Missing command.\n" <> adminUsageText)
        (cmdName : subArgs) ->
            case lookup cmdName commandParsers of
                Nothing ->
                    Left ("Unknown command: " <> Txt.pack cmdName <> "\n" <> adminUsageText)
                Just parser -> do
                    cmd <- parser subArgs
                    Right AdminOptions
                        { dbPathOverride = mDbPath
                        , command        = cmd
                        }
  where
    commandParsers :: [(String, [String] -> Either Text AdminCommand)]
    commandParsers =
        [ ("list-users",          parseNoArgCmd "list-users" AdminListUsers)
        , ("create-user",         parseCreateUser)
        , ("reset-password",      parseResetPassword)
        , ("delete-user",         parseRequiredUsernameCmd "delete-user" AdminDeleteUser)
        , ("revoke-sessions",     parseRequiredUsernameCmd "revoke-sessions" AdminRevokeSessions)
        , ("unlock-user",         parseRequiredUsernameCmd "unlock-user" AdminUnlockUser)
        , ("unlock-ip",           parseUnlockIp)
        , ("purge-sessions",      parseNoArgCmd "purge-sessions" AdminPurgeSessions)
        , ("purge-rate-limits",   parseNoArgCmd "purge-rate-limits" AdminPurgeRateLimits)
        , ("purge-trash",         parsePurgeTrash)
        , ("recalculate-storage", parseNoArgCmd "recalculate-storage" AdminRecalculateStorage)
        , ("backup",              parseBackup)
        , ("wal-checkpoint",      parseWalCheckpoint)
        , ("vacuum",              parseNoArgCmd "vacuum" AdminVacuum)
        , ("integrity-check",     parseNoArgCmd "integrity-check" AdminIntegrityCheck)
        , ("db-info",             parseNoArgCmd "db-info" AdminDbInfo)
        , ("storage-usage",       parseStorageUsage)
        , ("prune-revisions",     parsePruneRevisions)
        ]

    extractGlobalDbPath :: Maybe String -> [String] -> Either Text (Maybe String, [String])
    extractGlobalDbPath (Just _) ("--db-path" : _) =
        Left "Duplicate option: --db-path"
    extractGlobalDbPath Nothing ("--db-path" : p : xs)
        | Txt.null (Txt.strip (Txt.pack p)) = Left "--db-path must not be empty"
        | otherwise                         = extractGlobalDbPath (Just p) xs
    extractGlobalDbPath Nothing ["--db-path"] =
        Left "--db-path requires a file path argument"
    extractGlobalDbPath mDb xs = Right (mDb, xs)

    parseNoArgCmd :: Text -> AdminCommand -> [String] -> Either Text AdminCommand
    parseNoArgCmd _       cmd []          = Right cmd
    parseNoArgCmd cmdName _   (extra : _) = Left ("Unexpected argument for " <> cmdName <> ": " <> Txt.pack extra)

    parseFlags ::
           forall s.
           Text
        -> (String -> Maybe Text)
        -> [(String, FlagSpec s)]
        -> s
        -> [String]
        -> Either Text s
    parseFlags cmdName customErr specs = go
      where
        go :: s -> [String] -> Either Text s
        go st [] = Right st
        go st (flag : rest) =
            case customErr flag of
                Just err -> Left err
                Nothing ->
                    case lookup flag specs of
                        Just (FlagSwitch update) ->
                            update st >>= \ next -> go next rest
                        Just (FlagValue update) ->
                            case rest of
                                (val : more) -> update val st >>= \ next -> go next more
                                []           -> Left ("Unknown or incomplete option for " <> cmdName <> ": " <> Txt.pack flag)
                        Nothing ->
                            Left ("Unknown or incomplete option for " <> cmdName <> ": " <> Txt.pack flag)

    noCustomErr :: String -> Maybe Text
    noCustomErr _ = Nothing

    removedPasswordErr :: String -> Maybe Text
    removedPasswordErr flag
        | flag == "--password" || "--password=" `isPrefixOf` flag =
            Just "--password has been removed for security reasons; use --password-stdin instead"
        | otherwise = Nothing

    setOnce :: Text -> Maybe a -> (a -> s) -> a -> Either Text s
    setOnce flagName (Just _) _      _   = Left ("Duplicate option: " <> flagName)
    setOnce _        Nothing  update val = Right (update val)

    requireField :: Text -> Maybe a -> Either Text a
    requireField _      (Just v) = Right v
    requireField errMsg Nothing  = Left errMsg

    parseRequiredUsernameCmd :: Text -> (Text -> AdminCommand) -> [String] -> Either Text AdminCommand
    parseRequiredUsernameCmd cmdName ctor subArgs = do
        mUser <- parseFlags
            cmdName
            noCustomErr
            [("--username", FlagValue (\ u cur -> setOnce "--username" cur Just (Txt.pack u)))]
            Nothing
            subArgs
        ctor <$> requireField (cmdName <> " requires --username <name>") mUser

    parseCreateUser :: [String] -> Either Text AdminCommand
    parseCreateUser subArgs = do
        acc <- parseFlags
            "create-user"
            removedPasswordErr
            [ ("--username",       FlagValue (\ u st -> setOnce "--username" st.createUsername (\ v -> st { createUsername = Just v }) (Txt.pack u)))
            , ("--display-name",   FlagValue (\ d st -> setOnce "--display-name" st.createDisplayName (\ v -> st { createDisplayName = Just v }) (Txt.pack d)))
            , ("--password-stdin", FlagSwitch (\ st -> setOnce "--password-stdin" st.createPwSource (\ v -> st { createPwSource = Just v }) PasswordFromStdin))
            ]
            CreateUserAcc { createUsername = Nothing, createDisplayName = Nothing, createPwSource = Nothing }
            subArgs
        uname <- requireField "create-user requires --username <name>" acc.createUsername
        pwSrc <- requireField "create-user requires --password-stdin" acc.createPwSource
        Right (AdminCreateUser uname acc.createDisplayName pwSrc)

    parseResetPassword :: [String] -> Either Text AdminCommand
    parseResetPassword subArgs = do
        acc <- parseFlags
            "reset-password"
            removedPasswordErr
            [ ("--username",       FlagValue (\ u st -> setOnce "--username" st.resetUsername (\ v -> st { resetUsername = Just v }) (Txt.pack u)))
            , ("--password-stdin", FlagSwitch (\ st -> setOnce "--password-stdin" st.resetPwSource (\ v -> st { resetPwSource = Just v }) PasswordFromStdin))
            ]
            ResetPasswordAcc { resetUsername = Nothing, resetPwSource = Nothing }
            subArgs
        uname <- requireField "reset-password requires --username <name>" acc.resetUsername
        pwSrc <- requireField "reset-password requires --password-stdin" acc.resetPwSource
        Right (AdminResetPassword uname pwSrc)

    parseUnlockIp :: [String] -> Either Text AdminCommand
    parseUnlockIp subArgs = do
        mIp <- parseFlags
            "unlock-ip"
            noCustomErr
            [("--ip", FlagValue parseIpVal)]
            Nothing
            subArgs
        AdminUnlockIp <$> requireField "unlock-ip requires --ip <addr>" mIp
      where
        parseIpVal :: String -> Maybe Text -> Either Text (Maybe Text)
        parseIpVal _ (Just _) = Left "Duplicate option: --ip"
        parseIpVal rawIp Nothing =
            let normalized :: Text
                normalized = normalizeIpAddress (Txt.pack rawIp)
            in  if Txt.null normalized || Txt.any (\ c -> Char.isSpace c || Char.isControl c) normalized
                    then Left "--ip must be a non-empty address without whitespace or control characters"
                    else Right (Just normalized)

    parsePurgeTrash :: [String] -> Either Text AdminCommand
    parsePurgeTrash subArgs = do
        acc <- parseFlags
            "purge-trash"
            noCustomErr
            [ ("--user-retention",  FlagSwitch applyUserRetention)
            , ("--older-than-days", FlagValue applyOlderThanDays)
            ]
            PurgeTrashAcc { olderThanDays = Nothing, useUserRetention = False }
            subArgs
        case (acc.olderThanDays, acc.useUserRetention) of
            (Nothing,   False) -> Right (AdminPurgeTrash 30)
            (Just days, False) -> Right (AdminPurgeTrash days)
            (Nothing,   True)  -> Right AdminPurgeTrashByUserRetention
            (Just _,    True)  -> Left "Cannot specify both --older-than-days and --user-retention"
      where
        applyUserRetention :: PurgeTrashAcc -> Either Text PurgeTrashAcc
        applyUserRetention st
            | Just _ <- st.olderThanDays = Left "Cannot specify both --older-than-days and --user-retention"
            | st.useUserRetention        = Left "Duplicate option: --user-retention"
            | otherwise                  = Right st { useUserRetention = True }

        applyOlderThanDays :: String -> PurgeTrashAcc -> Either Text PurgeTrashAcc
        applyOlderThanDays rawDays st
            | st.useUserRetention        = Left "Cannot specify both --older-than-days and --user-retention"
            | Just _ <- st.olderThanDays = Left "Duplicate option: --older-than-days"
            | otherwise = case readMaybe rawDays :: Maybe Int of
                Just d | d >= 0 && d <= 3650 -> Right st { olderThanDays = Just d }
                _                            -> Left "--older-than-days must be an integer between 0 and 3650"

    parseBackup :: [String] -> Either Text AdminCommand
    parseBackup subArgs = do
        mOut <- parseFlags
            "backup"
            noCustomErr
            [("--output", FlagValue parseOutPath)]
            Nothing
            subArgs
        AdminBackup <$> requireField "backup requires --output <path>" mOut
      where
        parseOutPath :: String -> Maybe String -> Either Text (Maybe String)
        parseOutPath _ (Just _) = Left "Duplicate option: --output"
        parseOutPath p Nothing
            | Txt.null (Txt.strip (Txt.pack p)) = Left "--output must not be empty"
            | otherwise                         = Right (Just p)

    parseWalCheckpoint :: [String] -> Either Text AdminCommand
    parseWalCheckpoint subArgs = do
        mMode <- parseFlags
            "wal-checkpoint"
            noCustomErr
            [("--mode", FlagValue parseModeVal)]
            Nothing
            subArgs
        Right (AdminWalCheckpoint (fromMaybe defaultWalCheckpointMode mMode))
      where
        parseModeVal :: String -> Maybe WalCheckpointMode -> Either Text (Maybe WalCheckpointMode)
        parseModeVal _ (Just _) = Left "Duplicate option: --mode"
        parseModeVal rawMode Nothing = Just <$> parseWalCheckpointMode (Txt.pack rawMode)

    parseStorageUsage :: [String] -> Either Text AdminCommand
    parseStorageUsage subArgs = do
        acc <- parseFlags
            "storage-usage"
            noCustomErr
            [ ("--username", FlagValue (\ u st -> setOnce "--username" st.usageUsername (\ v -> st { usageUsername = Just v }) (Txt.pack u)))
            , ("--status",   FlagValue parseStatusVal)
            , ("--limit",    FlagValue parseLimitVal)
            ]
            StorageUsageAcc { usageUsername = Nothing, usageStatus = Nothing, usageLimit = Nothing }
            subArgs
        Right (AdminStorageUsage acc.usageUsername (fromMaybe StatusAll acc.usageStatus) (fromMaybe defaultListLimitValue acc.usageLimit))
      where
        parseStatusVal :: String -> StorageUsageAcc -> Either Text StorageUsageAcc
        parseStatusVal rawStatus st = case st.usageStatus of
            Just _  -> Left "Duplicate option: --status"
            Nothing -> case parseDocumentStatusFilter (Txt.pack rawStatus) of
                Left err -> Left (toText err)
                Right s  -> Right st { usageStatus = Just s }

        parseLimitVal :: String -> StorageUsageAcc -> Either Text StorageUsageAcc
        parseLimitVal rawLim st = case st.usageLimit of
            Just _  -> Left "Duplicate option: --limit"
            Nothing -> case readMaybe rawLim :: Maybe Integer of
                Just n
                    | n >= toInteger minListLimit && n <= toInteger maxListLimit ->
                        case mkListLimit (fromInteger n) of
                            Left err -> Left (toText err)
                            Right l  -> Right st { usageLimit = Just l }
                _ -> Left "--limit must be an integer between 1 and 200"

    parsePruneRevisions :: [String] -> Either Text AdminCommand
    parsePruneRevisions subArgs = do
        acc <- parseFlags
            "prune-revisions"
            noCustomErr
            [ ("--keep-latest",     FlagValue parseKeepLatestVal)
            , ("--older-than-days", FlagValue parseOlderThanDaysVal)
            , ("--username",        FlagValue (\ u st -> setOnce "--username" st.pruneUsername (\ v -> st { pruneUsername = Just v }) (Txt.pack u)))
            , ("--document-id",     FlagValue (\ d st -> setOnce "--document-id" st.pruneDocumentId (\ v -> st { pruneDocumentId = Just v }) (Txt.pack d)))
            , ("--status",          FlagValue parsePruneStatusVal)
            , ("--dry-run",         FlagSwitch applyDryRun)
            , ("--vacuum",          FlagSwitch applyVacuum)
            ]
            PruneRevisionsAcc
                { pruneKeepLatest    = Nothing
                , pruneOlderThanDays = Nothing
                , pruneUsername      = Nothing
                , pruneDocumentId    = Nothing
                , pruneStatus        = Nothing
                , pruneDryRun        = False
                , pruneVacuum        = False
                }
            subArgs
        policy <- case (acc.pruneKeepLatest, acc.pruneOlderThanDays) of
            (Just _, Just _)    -> Left "Cannot specify both --keep-latest and --older-than-days"
            (Nothing, Nothing)  -> Left "prune-revisions requires either --keep-latest <1..1000000> or --older-than-days <1..3650>"
            (Just k, Nothing)   -> Right (AdminPruneKeepLatest k)
            (Nothing, Just d)   -> Right (AdminPruneOlderThanDays d)
        if acc.pruneDryRun && acc.pruneVacuum
            then Left "Cannot specify both --dry-run and --vacuum"
            else Right
                ( AdminPruneRevisions
                    policy
                    acc.pruneUsername
                    acc.pruneDocumentId
                    (fromMaybe StatusAll acc.pruneStatus)
                    acc.pruneDryRun
                    acc.pruneVacuum
                )
      where
        parseKeepLatestVal :: String -> PruneRevisionsAcc -> Either Text PruneRevisionsAcc
        parseKeepLatestVal rawKeep st
            | Just _ <- st.pruneOlderThanDays = Left "Cannot specify both --keep-latest and --older-than-days"
            | Just _ <- st.pruneKeepLatest    = Left "Duplicate option: --keep-latest"
            | otherwise = case readMaybe rawKeep :: Maybe Integer of
                Just n
                    | n >= toInteger minPruneKeepLatest && n <= toInteger maxPruneKeepLatest ->
                        case mkPruneKeepLatest (fromInteger n) of
                            Left err -> Left (toText err)
                            Right k  -> Right st { pruneKeepLatest = Just k }
                _ -> Left "--keep-latest must be an integer between 1 and 1000000"

        parseOlderThanDaysVal :: String -> PruneRevisionsAcc -> Either Text PruneRevisionsAcc
        parseOlderThanDaysVal rawDays st
            | Just _ <- st.pruneKeepLatest    = Left "Cannot specify both --keep-latest and --older-than-days"
            | Just _ <- st.pruneOlderThanDays = Left "Duplicate option: --older-than-days"
            | otherwise = case readMaybe rawDays :: Maybe Integer of
                Just d | d >= 1 && d <= 3650 ->
                    case mkPositiveInt (fromInteger d) of
                        Left err -> Left err
                        Right p  -> Right st { pruneOlderThanDays = Just p }
                _ -> Left "--older-than-days must be an integer between 1 and 3650"

        parsePruneStatusVal :: String -> PruneRevisionsAcc -> Either Text PruneRevisionsAcc
        parsePruneStatusVal rawStatus st = case st.pruneStatus of
            Just _  -> Left "Duplicate option: --status"
            Nothing -> case parseDocumentStatusFilter (Txt.pack rawStatus) of
                Left err -> Left (toText err)
                Right s  -> Right st { pruneStatus = Just s }

        applyDryRun :: PruneRevisionsAcc -> Either Text PruneRevisionsAcc
        applyDryRun st
            | st.pruneDryRun = Left "Duplicate option: --dry-run"
            | otherwise      = Right st { pruneDryRun = True }

        applyVacuum :: PruneRevisionsAcc -> Either Text PruneRevisionsAcc
        applyVacuum st
            | st.pruneVacuum = Left "Duplicate option: --vacuum"
            | otherwise      = Right st { pruneVacuum = True }
