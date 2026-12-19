{-# LANGUAGE DataKinds           #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings   #-}

module TamaTsuzura.Server.Storage.Migrations
    ( -- * 宣言的マイグレーション基盤 (新世代 v19 以降)
      schemaMigrations
    , checkSchemaCompatibilityReadOnly
    , initializeSchema
    ) where

import           Control.Monad                    (forM_)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Database.SQLite.Simple           (Only(..))
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Server.Storage.Error (StorageError(..))
import           TamaTsuzura.Server.Storage.Schema
    ( SchemaVersion(..)
    , applyInitialSchema
    , currentSchemaVersion
    , minSupportedSchemaVersion
    )
import           TamaTsuzura.Server.Storage.Tx
    ( StorageTx
    , TxMode(..)
    , catchSqliteErrors
    , runImmediateTxOnConn
    , txExecute_
    , txQuery_
    , txThrowError
    )

-- | 新世代スキーマ (v19 以降) の宣言的マイグレーション一覧 (移行後バージョンの厳密昇順)。
-- ファントム型 @StorageTx 'ReadWrite ()@ で書き込みトランザクション内実行をコンパイル時保証する。
-- v19 が新世代ベースラインであるため現時点は空であり、v20 以降の増分移行をここへ順次追加する。
schemaMigrations :: [(SchemaVersion, StorageTx 'ReadWrite ())]
schemaMigrations = []

-- | 書き込みトランザクションや永続 PRAGMA 変更を一切行わず、読み取り専用クエリのみで
-- データベースのスキーマバージョン互換性を検証する (M77 RF-DB-06 非破壊安全ガード)。
--
-- - 最新版 (@currentSchemaVersion@) または新世代移行可能な開始バージョン、あるいは空の未初期化 DB は @Right ()@。
-- - 旧世代 DB (@1 <= user_version < minSupportedSchemaVersion@、または @user_version == 0@ かつ既存テーブルあり) は
--   DB ファイルへ 1 バイトも書き込まず @Left (LegacySchemaVersion ...)@ を返す。
-- - 未来バージョン (@user_version > currentSchemaVersion@) や負値は @Left (UnsupportedSchemaVersion ...)@ を返す。
checkSchemaCompatibilityReadOnly :: SQLite.Connection -> IO (Either StorageError ())
checkSchemaCompatibilityReadOnly conn = catchSqliteErrors $ do
    eVersion <- readUserVersion conn
    case eVersion of
        Left err -> pure (Left err)
        Right version
            | version == currentSchemaVersion ->
                pure (Right ())
            | isLegacySchemaVersion version ->
                pure (Left (LegacySchemaVersion version currentSchemaVersion))
            | version == 0 -> do
                existingTables <- hasAnyUserTableReadOnly conn
                if existingTables
                    then pure (Left (LegacySchemaVersion 0 currentSchemaVersion))
                    else pure (Right ())
            | isSupportedMigrationStart version ->
                pure (Right ())
            | otherwise ->
                pure (Left (UnsupportedSchemaVersion version currentSchemaVersion))

-- | データベーススキーマを冪等に初期化および段階マイグレーションする。
--
-- - 最新版 (@user_version == currentSchemaVersion@) なら書き込みロックを取らず即座に完了する。
-- - 旧世代 DB (@1 <= user_version < minSupportedSchemaVersion@、または @user_version == 0@ かつ既存テーブルあり) は
--   書き込みトランザクションを開かず非破壊で 'LegacySchemaVersion' を返し、バックアップ移行手順を案内する。
-- - 未初期化の空 DB (@user_version == 0@ かつユーザーテーブル 0 件) のみ @BEGIN IMMEDIATE@ で初期スキーマを作成する。
-- - 未来バージョン (@user_version > currentSchemaVersion@) や負値は 'UnsupportedSchemaVersion' で拒否する。
initializeSchema :: SQLite.Connection -> IO (Either StorageError ())
initializeSchema conn = catchSqliteErrors $ do
    eCompat <- checkSchemaCompatibilityReadOnly conn
    case eCompat of
        Left err -> pure (Left err)
        Right () -> do
            eVersion <- readUserVersion conn
            case eVersion of
                Left err -> pure (Left err)
                Right version
                    | version == currentSchemaVersion ->
                        pure (Right ())
                    | isSupportedMigrationStart version ->
                        runImmediateTxOnConn conn $ do
                            rechecked <- readUserVersionInTx
                            if rechecked == currentSchemaVersion
                                then pure ()
                                else if isLegacySchemaVersion rechecked
                                    then txThrowError (LegacySchemaVersion rechecked currentSchemaVersion)
                                    else if rechecked == 0
                                        then do
                                            existingTables <- hasAnyUserTableInTx
                                            if existingTables
                                                then txThrowError (LegacySchemaVersion 0 currentSchemaVersion)
                                                else applyInitialSchema
                                        else if isSupportedMigrationStart rechecked
                                            then applyMigrationsFrom (SchemaVersion rechecked)
                                            else txThrowError (UnsupportedSchemaVersion rechecked currentSchemaVersion)
                    | otherwise ->
                        pure (Left (UnsupportedSchemaVersion version currentSchemaVersion))

isLegacySchemaVersion :: Int -> Bool
isLegacySchemaVersion v = v >= 1 && v < minSupportedSchemaVersion

isSupportedMigrationStart :: Int -> Bool
isSupportedMigrationStart v =
    v == 0 || (v >= minSupportedSchemaVersion && v < currentSchemaVersion)

readUserVersion :: SQLite.Connection -> IO (Either StorageError Int)
readUserVersion c = do
    rows <- SQLite.query_ c "PRAGMA user_version" :: IO [Only Int]
    pure $ case rows of
        [Only val] -> Right val
        _          -> Left (CorruptedData "Unexpected result row count for pragma: PRAGMA user_version")

hasAnyUserTableReadOnly :: SQLite.Connection -> IO Bool
hasAnyUserTableReadOnly c = do
    rows <- SQLite.query_ c
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' LIMIT 1"
        :: IO [Only Text]
    pure (not (null rows))

readUserVersionInTx :: StorageTx 'ReadWrite Int
readUserVersionInTx = do
    rows <- txQuery_ "PRAGMA user_version" :: StorageTx 'ReadWrite [Only Int]
    case rows of
        [Only val] -> pure val
        _          -> txThrowError (CorruptedData "Unexpected result row count for pragma: PRAGMA user_version")

hasAnyUserTableInTx :: StorageTx 'ReadWrite Bool
hasAnyUserTableInTx = do
    rows <- txQuery_
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' LIMIT 1"
        :: StorageTx 'ReadWrite [Only Text]
    pure (not (null rows))

applyMigrationsFrom :: SchemaVersion -> StorageTx 'ReadWrite ()
applyMigrationsFrom startVer =
    forM_ pendingSteps $ \ (targetVer, stepAction) -> do
        stepAction
        txExecute_ (SQLite.Query ("PRAGMA user_version = " <> Txt.pack (show targetVer.unWrap)))
  where
    pendingSteps :: [(SchemaVersion, StorageTx 'ReadWrite ())]
    pendingSteps = filter (\ (targetVer, _) -> targetVer > startVer) schemaMigrations
