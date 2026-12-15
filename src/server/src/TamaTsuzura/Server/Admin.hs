{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Admin
    ( -- * 管理 CLI コマンド型
      PasswordInputSource(..)
    , AdminCommand(..)
    , AdminOptions(..)
      -- * CLI 引数パース・実行
    , parseAdminArgs
    , adminUsageText
    , runAdminCommand
    , runAdminCommandWithPrefix
    ) where

import           Control.Exception                (IOException, try)
import qualified Data.Char                        as Char
import           Data.List                        (isPrefixOf)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Data.Time.Format                 (defaultTimeLocale, formatTime)
import qualified System.Directory.OsPath          as DirOS
import qualified System.OsPath                    as OS
import           TamaTsuzura.Common.Auth
    ( DisplayName
    , UserProfile(..)
    , Username
    , ValidatedNewPassword
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateNewPassword
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto   (PasswordHashParams, hashPassword)
import           TamaTsuzura.Server.Storage
    ( DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , UserDbInfoRow(..)
    , UserStorageUsage(..)
    , WalCheckpointMode(..)
    , WalCheckpointReport(..)
    , backupDatabase
    , checkDatabaseIntegrity
    , defaultWalCheckpointMode
    , inspectDatabaseInfo
    , parseWalCheckpointMode
    , purgeTrashedDocuments
    , purgeTrashedDocumentsByUserRetention
    , recalculateStorageUsage
    , totalStorageBytes
    , vacuumDatabase
    , walCheckpointDatabase
    , walCheckpointModeToSql
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth
    ( Ipv6RateLimitPrefixBits
    , StoredUser(..)
    , createUser
    , defaultIpv6RateLimitPrefixBits
    , deleteUserById
    , deleteUserSessions
    , getUserByUsername
    , listUsers
    , normalizeIpAddress
    , purgeExpiredRateLimits
    , purgeExpiredSessions
    , unlockIpRateLimitsWithPrefix
    , unlockUserRateLimits
    , updateUserPassword
    )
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
    , "  backup              --output <path> (writes file with 0600 permissions)"
    , ""
    , "Security note: Passwords must be provided via --password-stdin (pipe or hidden TTY prompt) to avoid exposing secrets in argv or shell history."
    ]

-- | コマンドライン引数を純粋にパースする。
parseAdminArgs :: [String] -> Either Text AdminOptions
parseAdminArgs rawArgs = do
    (mDbPath, rest) <- extractGlobalDbPath Nothing rawArgs
    case rest of
        ["list-users"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminListUsers }
        ("list-users" : extra : _) ->
            Left ("Unexpected argument for list-users: " <> Txt.pack extra)
        ("create-user" : subArgs) -> do
            cmd <- parseCreateUser subArgs Nothing Nothing Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ("reset-password" : subArgs) -> do
            cmd <- parseResetPassword subArgs Nothing Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ("delete-user" : subArgs) -> do
            cmd <- parseDeleteUser subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ("unlock-user" : subArgs) -> do
            cmd <- parseUnlockUser subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ("unlock-ip" : subArgs) -> do
            cmd <- parseUnlockIp subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ["purge-sessions"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminPurgeSessions }
        ("purge-sessions" : extra : _) ->
            Left ("Unexpected argument for purge-sessions: " <> Txt.pack extra)
        ["purge-rate-limits"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminPurgeRateLimits }
        ("purge-rate-limits" : extra : _) ->
            Left ("Unexpected argument for purge-rate-limits: " <> Txt.pack extra)
        ("purge-trash" : subArgs) -> do
            cmd <- parsePurgeTrash subArgs Nothing False
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ["recalculate-storage"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminRecalculateStorage }
        ("recalculate-storage" : extra : _) ->
            Left ("Unexpected argument for recalculate-storage: " <> Txt.pack extra)
        ("backup" : subArgs) -> do
            cmd <- parseBackup subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ("wal-checkpoint" : subArgs) -> do
            cmd <- parseWalCheckpoint subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        ["vacuum"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminVacuum }
        ("vacuum" : extra : _) ->
            Left ("Unexpected argument for vacuum: " <> Txt.pack extra)
        ["integrity-check"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminIntegrityCheck }
        ("integrity-check" : extra : _) ->
            Left ("Unexpected argument for integrity-check: " <> Txt.pack extra)
        ["db-info"] ->
            Right AdminOptions { dbPathOverride = mDbPath, command = AdminDbInfo }
        ("db-info" : extra : _) ->
            Left ("Unexpected argument for db-info: " <> Txt.pack extra)
        ("revoke-sessions" : subArgs) -> do
            cmd <- parseRevokeSessions subArgs Nothing
            Right AdminOptions { dbPathOverride = mDbPath, command = cmd }
        [] ->
            Left ("Missing command.\n" <> adminUsageText)
        (unknown : _) ->
            Left ("Unknown command: " <> Txt.pack unknown <> "\n" <> adminUsageText)
  where
    extractGlobalDbPath :: Maybe String -> [String] -> Either Text (Maybe String, [String])
    extractGlobalDbPath (Just _) ("--db-path" : _) =
        Left "Duplicate option: --db-path"
    extractGlobalDbPath Nothing ("--db-path" : p : xs)
        | Txt.null (Txt.strip (Txt.pack p)) = Left "--db-path must not be empty"
        | otherwise                         = extractGlobalDbPath (Just p) xs
    extractGlobalDbPath Nothing ["--db-path"] =
        Left "--db-path requires a file path argument"
    extractGlobalDbPath mDb xs = Right (mDb, xs)

    parseCreateUser ::
           [String]
        -> Maybe Text
        -> Maybe Text
        -> Maybe PasswordInputSource
        -> Either Text AdminCommand
    parseCreateUser [] (Just uname) mDisp (Just pwSrc) =
        Right (AdminCreateUser uname mDisp pwSrc)
    parseCreateUser [] Nothing _ _ =
        Left "create-user requires --username <name>"
    parseCreateUser [] _ _ Nothing =
        Left "create-user requires --password-stdin"
    parseCreateUser ("--username" : _ : _) (Just _) _ _ =
        Left "Duplicate option: --username"
    parseCreateUser ("--username" : u : xs) Nothing mDisp mPw =
        parseCreateUser xs (Just (Txt.pack u)) mDisp mPw
    parseCreateUser ("--display-name" : _ : _) _ (Just _) _ =
        Left "Duplicate option: --display-name"
    parseCreateUser ("--display-name" : d : xs) mU Nothing mPw =
        parseCreateUser xs mU (Just (Txt.pack d)) mPw
    parseCreateUser ("--password-stdin" : _) _ _ (Just _) =
        Left "Duplicate option: --password-stdin"
    parseCreateUser ("--password-stdin" : xs) mU mDisp Nothing =
        parseCreateUser xs mU mDisp (Just PasswordFromStdin)
    parseCreateUser (flag : _) _ _ _
        | isRemovedPasswordFlag flag = Left removedPasswordFlagError
        | otherwise                  = Left ("Unknown or incomplete option for create-user: " <> Txt.pack flag)

    parseResetPassword ::
           [String]
        -> Maybe Text
        -> Maybe PasswordInputSource
        -> Either Text AdminCommand
    parseResetPassword [] (Just uname) (Just pwSrc) =
        Right (AdminResetPassword uname pwSrc)
    parseResetPassword [] Nothing _ =
        Left "reset-password requires --username <name>"
    parseResetPassword [] _ Nothing =
        Left "reset-password requires --password-stdin"
    parseResetPassword ("--username" : _ : _) (Just _) _ =
        Left "Duplicate option: --username"
    parseResetPassword ("--username" : u : xs) Nothing mPw =
        parseResetPassword xs (Just (Txt.pack u)) mPw
    parseResetPassword ("--password-stdin" : _) _ (Just _) =
        Left "Duplicate option: --password-stdin"
    parseResetPassword ("--password-stdin" : xs) mU Nothing =
        parseResetPassword xs mU (Just PasswordFromStdin)
    parseResetPassword (flag : _) _ _
        | isRemovedPasswordFlag flag = Left removedPasswordFlagError
        | otherwise                  = Left ("Unknown or incomplete option for reset-password: " <> Txt.pack flag)

    isRemovedPasswordFlag :: String -> Bool
    isRemovedPasswordFlag flag = flag == "--password" || "--password=" `isPrefixOf` flag

    removedPasswordFlagError :: Text
    removedPasswordFlagError = "--password has been removed for security reasons; use --password-stdin instead"

    parseDeleteUser :: [String] -> Maybe Text -> Either Text AdminCommand
    parseDeleteUser [] (Just uname) = Right (AdminDeleteUser uname)
    parseDeleteUser [] Nothing      = Left "delete-user requires --username <name>"
    parseDeleteUser ("--username" : _ : _) (Just _) =
        Left "Duplicate option: --username"
    parseDeleteUser ("--username" : u : xs) Nothing =
        parseDeleteUser xs (Just (Txt.pack u))
    parseDeleteUser (flag : _) _ =
        Left ("Unknown or incomplete option for delete-user: " <> Txt.pack flag)

    parseUnlockUser :: [String] -> Maybe Text -> Either Text AdminCommand
    parseUnlockUser [] (Just uname) = Right (AdminUnlockUser uname)
    parseUnlockUser [] Nothing      = Left "unlock-user requires --username <name>"
    parseUnlockUser ("--username" : _ : _) (Just _) =
        Left "Duplicate option: --username"
    parseUnlockUser ("--username" : u : xs) Nothing =
        parseUnlockUser xs (Just (Txt.pack u))
    parseUnlockUser (flag : _) _ =
        Left ("Unknown or incomplete option for unlock-user: " <> Txt.pack flag)

    parseUnlockIp :: [String] -> Maybe Text -> Either Text AdminCommand
    parseUnlockIp [] (Just ip) = Right (AdminUnlockIp ip)
    parseUnlockIp [] Nothing   = Left "unlock-ip requires --ip <addr>"
    parseUnlockIp ("--ip" : _ : _) (Just _) =
        Left "Duplicate option: --ip"
    parseUnlockIp ("--ip" : rawIp : xs) Nothing =
        let normalized :: Text
            normalized = normalizeIpAddress (Txt.pack rawIp)
        in  if Txt.null normalized || Txt.any (\ c -> Char.isSpace c || Char.isControl c) normalized
                then Left "--ip must be a non-empty address without whitespace or control characters"
                else parseUnlockIp xs (Just normalized)
    parseUnlockIp (flag : _) _ =
        Left ("Unknown or incomplete option for unlock-ip: " <> Txt.pack flag)

    parsePurgeTrash :: [String] -> Maybe Int -> Bool -> Either Text AdminCommand
    parsePurgeTrash [] Nothing False     = Right (AdminPurgeTrash 30)
    parsePurgeTrash [] (Just days) False = Right (AdminPurgeTrash days)
    parsePurgeTrash [] Nothing True      = Right AdminPurgeTrashByUserRetention
    parsePurgeTrash [] (Just _) True     = Left "Cannot specify both --older-than-days and --user-retention"
    parsePurgeTrash ("--user-retention" : _) (Just _) _ =
        Left "Cannot specify both --older-than-days and --user-retention"
    parsePurgeTrash ("--user-retention" : _) Nothing True =
        Left "Duplicate option: --user-retention"
    parsePurgeTrash ("--user-retention" : xs) Nothing False =
        parsePurgeTrash xs Nothing True
    parsePurgeTrash ("--older-than-days" : _ : _) _ True =
        Left "Cannot specify both --older-than-days and --user-retention"
    parsePurgeTrash ("--older-than-days" : _ : _) (Just _) False =
        Left "Duplicate option: --older-than-days"
    parsePurgeTrash ("--older-than-days" : rawDays : xs) Nothing False =
        case readMaybe rawDays :: Maybe Int of
            Just d | d >= 0 && d <= 3650 -> parsePurgeTrash xs (Just d) False
            _                            -> Left "--older-than-days must be an integer between 0 and 3650"
    parsePurgeTrash (flag : _) _ _ =
        Left ("Unknown or incomplete option for purge-trash: " <> Txt.pack flag)

    parseBackup :: [String] -> Maybe String -> Either Text AdminCommand
    parseBackup [] (Just outPath) = Right (AdminBackup outPath)
    parseBackup [] Nothing        = Left "backup requires --output <path>"
    parseBackup ("--output" : _ : _) (Just _) =
        Left "Duplicate option: --output"
    parseBackup ("--output" : p : xs) Nothing
        | Txt.null (Txt.strip (Txt.pack p)) = Left "--output must not be empty"
        | otherwise                         = parseBackup xs (Just p)
    parseBackup (flag : _) _ =
        Left ("Unknown or incomplete option for backup: " <> Txt.pack flag)

    parseWalCheckpoint :: [String] -> Maybe WalCheckpointMode -> Either Text AdminCommand
    parseWalCheckpoint [] Nothing     = Right (AdminWalCheckpoint defaultWalCheckpointMode)
    parseWalCheckpoint [] (Just mode) = Right (AdminWalCheckpoint mode)
    parseWalCheckpoint ("--mode" : _ : _) (Just _) =
        Left "Duplicate option: --mode"
    parseWalCheckpoint ("--mode" : rawMode : xs) Nothing =
        case parseWalCheckpointMode (Txt.pack rawMode) of
            Left err   -> Left err
            Right mode -> parseWalCheckpoint xs (Just mode)
    parseWalCheckpoint (flag : _) _ =
        Left ("Unknown or incomplete option for wal-checkpoint: " <> Txt.pack flag)

    parseRevokeSessions :: [String] -> Maybe Text -> Either Text AdminCommand
    parseRevokeSessions [] (Just uname) = Right (AdminRevokeSessions uname)
    parseRevokeSessions [] Nothing      = Left "revoke-sessions requires --username <name>"
    parseRevokeSessions ("--username" : _ : _) (Just _) =
        Left "Duplicate option: --username"
    parseRevokeSessions ("--username" : u : xs) Nothing =
        parseRevokeSessions xs (Just (Txt.pack u))
    parseRevokeSessions (flag : _) _ =
        Left ("Unknown or incomplete option for revoke-sessions: " <> Txt.pack flag)

-- | 既定の IPv6 レート制限プレフィックス長 (@/64@) で管理 CLI コマンドを実行し、
-- 成功メッセージまたはエラーメッセージを返す。
-- パスワード標準入力取得関数 (@readPasswordFromStdin@) を外部注入可能とすることで単体テストを容易にする。
-- @create-user@ 以外のサブコマンドでは未存在の @--db-path@ に対するサイレント新規 DB 作成を防止する。
runAdminCommand ::
       StorageConfig
    -> PasswordHashParams
    -> IO Text
    -> AdminCommand
    -> IO (Either Text Text)
runAdminCommand storageCfg hashParams =
    runAdminCommandWithPrefix storageCfg hashParams defaultIpv6RateLimitPrefixBits

-- | 指定した IPv6 レート制限プレフィックス長で管理 CLI コマンドを実行する。
runAdminCommandWithPrefix ::
       StorageConfig
    -> PasswordHashParams
    -> Ipv6RateLimitPrefixBits
    -> IO Text
    -> AdminCommand
    -> IO (Either Text Text)
runAdminCommandWithPrefix storageCfg hashParams ipv6PrefixBits readStdinPw cmd = case cmd of
    AdminCreateUser rawUname mRawDisp pwSrc -> do
        eRawPw <- resolvePassword readStdinPw pwSrc
        case eRawPw >>= validateCreateInputs rawUname mRawDisp of
            Left err -> pure (Left err)
            Right (uname, mDisp, pw) -> do
                eHash <- hashPassword hashParams pw
                case eHash of
                    Left hashErr -> pure (Left ("Failed to hash password: " <> Txt.pack (show hashErr)))
                    Right pwHash -> do
                        eCreated <- withStorage storageCfg (\ h -> createUser h uname mDisp pwHash)
                        pure $ case eCreated of
                            Left storageErr -> Left (formatStorageErr storageErr)
                            Right stored ->
                                Right
                                    ( "Created user @"
                                        <> toText stored.profile.username
                                        <> " (id="
                                        <> toText stored.profile.id
                                        <> ")"
                                    )
    _ -> do
        eDbOk <- ensureExistingDatabase storageCfg.target
        case eDbOk of
            Left err -> pure (Left err)
            Right () -> runExistingDbCommand
  where
    ensureExistingDatabase :: StorageTarget -> IO (Either Text ())
    ensureExistingDatabase StorageMemory = pure (Right ())
    ensureExistingDatabase (StorageFile dbPath) = do
        exists <- DirOS.doesFileExist dbPath
        if exists
            then pure (Right ())
            else do
                -- エラー表示向けに OsPath を境界で String へデコードする
                eDecoded <- try (OS.decodeFS dbPath) :: IO (Either IOException FilePath)
                let pathLabel :: Text
                    pathLabel = either (const "<invalid-path>") Txt.pack eDecoded
                pure (Left ("Database file does not exist: " <> pathLabel))

    runExistingDbCommand :: IO (Either Text Text)
    runExistingDbCommand = case cmd of
        AdminCreateUser{} -> pure (Left "Unexpected create-user command")
        AdminResetPassword rawUname pwSrc -> do
            eRawPw <- resolvePassword readStdinPw pwSrc
            case eRawPw >>= validateResetInputs rawUname of
                Left err -> pure (Left err)
                Right (uname, pw) -> do
                    eHash <- hashPassword hashParams pw
                    case eHash of
                        Left hashErr -> pure (Left ("Failed to hash password: " <> Txt.pack (show hashErr)))
                        Right pwHash -> do
                            eRes <- withStorage storageCfg $ \ h -> do
                                eUser <- getUserByUsername h uname
                                case eUser of
                                    Left err            -> pure (Left err)
                                    Right Nothing       -> pure (Right (Left ("User not found: @" <> toText uname)))
                                    Right (Just stored) -> fmap Right <$> updateUserPassword h stored.profile.id pwHash
                            pure $ case eRes of
                                Left storageErr    -> Left (formatStorageErr storageErr)
                                Right (Left err)   -> Left err
                                Right (Right ())   ->
                                    Right ("Password reset and all sessions revoked for @" <> toText uname)
        AdminDeleteUser rawUname ->
            case mkUsername rawUname of
                Left vErr -> pure (Left (toText vErr))
                Right uname -> do
                    eRes <- withStorage storageCfg $ \ h -> do
                        eUser <- getUserByUsername h uname
                        case eUser of
                            Left err            -> pure (Left err)
                            Right Nothing       -> pure (Right (Left ("User not found: @" <> toText uname)))
                            Right (Just stored) -> fmap Right <$> deleteUserById h stored.profile.id
                    pure $ case eRes of
                        Left storageErr    -> Left (formatStorageErr storageErr)
                        Right (Left err)   -> Left err
                        Right (Right ())   ->
                            Right ("Deleted user @" <> toText uname <> " and all owned data")
        AdminListUsers -> do
            eRes <- withStorage storageCfg listUsers
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right []        -> Right "No users found."
                Right users     -> Right (Txt.intercalate "\n" (map formatUserLine users))
        AdminUnlockUser rawUname ->
            case mkUsername rawUname of
                Left vErr -> pure (Left (toText vErr))
                Right uname -> do
                    eRes <- withStorage storageCfg (`unlockUserRateLimits` uname)
                    pure $ case eRes of
                        Left storageErr -> Left (formatStorageErr storageErr)
                        Right count ->
                            Right ("Unlocked @" <> toText uname <> " (cleared " <> Txt.pack (show count) <> " rate-limit record(s))")
        AdminUnlockIp rawIp ->
            let ip :: Text
                ip = normalizeIpAddress rawIp
            in  if Txt.null ip || Txt.any (\ c -> Char.isSpace c || Char.isControl c) ip
                    then pure (Left "--ip must be a non-empty address without whitespace or control characters")
                    else do
                        eRes <- withStorage storageCfg (\ h -> unlockIpRateLimitsWithPrefix ipv6PrefixBits h ip)
                        pure $ case eRes of
                            Left storageErr -> Left (formatStorageErr storageErr)
                            Right count ->
                                Right ("Unlocked IP " <> ip <> " (cleared " <> Txt.pack (show count) <> " rate-limit record(s))")
        AdminPurgeSessions -> do
            eRes <- withStorage storageCfg purgeExpiredSessions
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right count ->
                    Right ("Purged " <> Txt.pack (show count) <> " expired session(s)")
        AdminPurgeRateLimits -> do
            eRes <- withStorage storageCfg purgeExpiredRateLimits
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right count ->
                    Right ("Purged " <> Txt.pack (show count) <> " expired rate-limit record(s)")
        AdminPurgeTrash olderThanDays -> do
            eRes <- withStorage storageCfg (`purgeTrashedDocuments` olderThanDays)
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right count ->
                    Right
                        ( "Purged "
                            <> Txt.pack (show count)
                            <> " trashed document(s) (older-than-days="
                            <> Txt.pack (show olderThanDays)
                            <> ")"
                        )
        AdminPurgeTrashByUserRetention -> do
            eRes <- withStorage storageCfg purgeTrashedDocumentsByUserRetention
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right count ->
                    Right
                        ( "Purged "
                            <> Txt.pack (show count)
                            <> " trashed document(s) (mode=user-retention)"
                        )
        AdminRecalculateStorage -> do
            eRes <- withStorage storageCfg recalculateStorageUsage
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right report ->
                    Right
                        ( "Recalculated storage usage for "
                            <> Txt.pack (show report.userCount)
                            <> " user(s) / "
                            <> Txt.pack (show report.documentCount)
                            <> " document(s) (repaired "
                            <> Txt.pack (show report.driftedUserCount)
                            <> " drifted user(s), "
                            <> Txt.pack (show report.driftedDocumentCount)
                            <> " drifted document(s))"
                        )
        AdminBackup rawOutPath -> do
            -- CLI 引数は base が String で返すため、境界で OsPath へエンコードする
            eOutPath <- try (OS.encodeFS rawOutPath) :: IO (Either IOException OS.OsPath)
            case eOutPath of
                Left ioErr -> pure (Left ("Invalid backup output path: " <> Txt.pack (show ioErr)))
                Right outOsPath -> do
                    eRes <- withStorage storageCfg (`backupDatabase` outOsPath)
                    pure $ case eRes of
                        Left storageErr -> Left (formatStorageErr storageErr)
                        Right ()        -> Right ("Backed up database to " <> Txt.pack rawOutPath)
        AdminWalCheckpoint cpMode -> do
            eRes <- withStorage storageCfg (`walCheckpointDatabase` cpMode)
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right report ->
                    Right
                        ( "WAL checkpoint completed (mode="
                            <> walCheckpointModeToSql report.mode
                            <> ", busy="
                            <> Txt.pack (show report.busy)
                            <> ", log_frames="
                            <> Txt.pack (show report.logFrames)
                            <> ", checkpointed_frames="
                            <> Txt.pack (show report.checkpointedFrames)
                            <> ")"
                        )
        AdminVacuum -> do
            eRes <- withStorage storageCfg vacuumDatabase
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right ()        -> Right "Database VACUUM completed"
        AdminIntegrityCheck -> do
            eRes <- withStorage storageCfg checkDatabaseIntegrity
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right report
                    | report.isOk -> Right "Database integrity check passed (ok)"
                    | otherwise   -> Left ("Database integrity check failed:\n" <> Txt.intercalate "\n" report.messages)
        AdminDbInfo -> do
            eRes <- withStorage storageCfg (`inspectDatabaseInfo` storageCfg.target)
            pure $ case eRes of
                Left storageErr -> Left (formatStorageErr storageErr)
                Right report    -> Right (formatDbInfoReport report)
        AdminRevokeSessions rawUname ->
            case mkUsername rawUname of
                Left vErr -> pure (Left (toText vErr))
                Right uname -> do
                    eRes <- withStorage storageCfg $ \ h -> do
                        eUser <- getUserByUsername h uname
                        case eUser of
                            Left err            -> pure (Left err)
                            Right Nothing       -> pure (Right (Left ("User not found: @" <> toText uname)))
                            Right (Just stored) -> fmap Right <$> deleteUserSessions h stored.profile.id
                    pure $ case eRes of
                        Left storageErr  -> Left (formatStorageErr storageErr)
                        Right (Left err) -> Left err
                        Right (Right count) ->
                            Right ("Revoked " <> Txt.pack (show count) <> " session(s) for @" <> toText uname)

    resolvePassword :: IO Text -> PasswordInputSource -> IO (Either Text Text)
    resolvePassword readStdin PasswordFromStdin = do
        stripped <- stripTrailingLineBreaks <$> readStdin
        if Txt.any (\ ch -> ch == '\n' || ch == '\r') stripped
            then pure (Left "Password read from stdin must be a single line without embedded line breaks")
            else pure (Right stripped)

    stripTrailingLineBreaks :: Text -> Text
    stripTrailingLineBreaks = Txt.dropWhileEnd (\ ch -> ch == '\n' || ch == '\r')

    validateCreateInputs :: Text -> Maybe Text -> Text -> Either Text (Username, Maybe DisplayName, ValidatedNewPassword)
    validateCreateInputs rawU mRawD rawP = do
        u <- mapVal (mkUsername rawU)
        d <- case mRawD of
            Nothing -> Right Nothing
            Just rawD
                | Txt.null (Txt.strip rawD) -> Right Nothing
                | otherwise                 -> Just <$> mapVal (mkDisplayName (Txt.strip rawD))
        p <- mapVal (mkPassword rawP >>= validateNewPassword)
        Right (u, d, p)

    validateResetInputs :: Text -> Text -> Either Text (Username, ValidatedNewPassword)
    validateResetInputs rawU rawP = do
        u <- mapVal (mkUsername rawU)
        p <- mapVal (mkPassword rawP >>= validateNewPassword)
        Right (u, p)

    mapVal :: ToText e => Either e a -> Either Text a
    mapVal (Left err)  = Left (toText err)
    mapVal (Right val) = Right val

    formatUserLine :: UserProfile -> Text
    formatUserLine prof =
        "@"
            <> toText prof.username
            <> "\tid="
            <> toText prof.id
            <> "\tdisplay_name="
            <> maybe "-" toText prof.displayName
            <> "\tcreated_at="
            <> Txt.pack (formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" prof.createdAt)

    formatDbInfoReport :: DatabaseInfoReport -> Text
    formatDbInfoReport report =
        let summaryLines :: [Text]
            summaryLines =
                [ "schema_version="
                    <> Txt.pack (show report.pragmas.userVersion)
                    <> " journal_mode="
                    <> report.pragmas.journalMode
                    <> " busy_timeout_ms="
                    <> Txt.pack (show report.pragmas.busyTimeoutMs)
                    <> " foreign_keys="
                    <> (if report.pragmas.foreignKeys then "on" else "off")
                , "db_file_bytes="
                    <> formatMaybeInt64 report.dbFileBytes
                    <> " wal_file_bytes="
                    <> formatMaybeInt64 report.walFileBytes
                    <> " shm_file_bytes="
                    <> formatMaybeInt64 report.shmFileBytes
                , "pages="
                    <> Txt.pack (show report.pageCount)
                    <> " page_size="
                    <> Txt.pack (show report.pageSize)
                    <> " freelist_pages="
                    <> Txt.pack (show report.freelistCount)
                , "users="
                    <> Txt.pack (show report.userCount)
                    <> " documents="
                    <> Txt.pack (show report.documentCount)
                    <> " trashed_documents="
                    <> Txt.pack (show report.trashedDocumentCount)
                    <> " active_sessions="
                    <> Txt.pack (show report.activeSessionCount)
                    <> " expired_sessions="
                    <> Txt.pack (show report.expiredSessionCount)
                    <> " active_shares="
                    <> Txt.pack (show report.activeShareCount)
                ]

            userLines :: [Text]
            userLines = case report.users of
                []   -> ["users_detail=none"]
                rows -> map formatUserDbRow rows
        in  Txt.intercalate "\n" (summaryLines <> userLines)

    formatMaybeInt64 :: Show a => Maybe a -> Text
    formatMaybeInt64 Nothing  = "n/a"
    formatMaybeInt64 (Just n) = Txt.pack (show n)

    formatUserDbRow :: UserDbInfoRow -> Text
    formatUserDbRow row =
        "@"
            <> row.username
            <> "\tactive_docs="
            <> Txt.pack (show row.activeDocuments)
            <> "\ttrashed_docs="
            <> Txt.pack (show row.trashedDocuments)
            <> "\tactive_bytes="
            <> Txt.pack (show row.usage.activeBytes)
            <> "\ttrashed_bytes="
            <> Txt.pack (show row.usage.trashedBytes)
            <> "\tpreferences_bytes="
            <> Txt.pack (show row.usage.preferencesBytes)
            <> "\ttotal_bytes="
            <> Txt.pack (show (totalStorageBytes row.usage))

    formatStorageErr :: StorageError -> Text
    formatStorageErr (UsernameAlreadyExists u)  = "Username already exists: @" <> toText u
    formatStorageErr (SqliteOperationError msg) = msg
    formatStorageErr other                      = Txt.pack (show other)
