{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Preferences
    ( -- * ユーザー設定同期永続化 (所有者分離・楽観ロック)
      getUserPreferences
    , upsertUserPreferences
    , upsertUserPreferencesAt
      -- * 文書別カーソル位置同期永続化 (所有者分離・LWW・LRU 上限)
    , maxCursorFutureSkewSeconds
    , listUserCursorPositions
    , upsertUserCursorPositions
    , upsertUserCursorPositionsAt
    ) where

import           Control.Monad                     (when)
import qualified Data.Aeson                        as Aeson
import           Data.Int                          (Int64)
import           Data.Map.Strict                   (Map)
import qualified Data.Map.Strict                   as Map
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Encoding                as TxtEnc
import qualified Data.Text.Foreign                 as TxtForeign
import           Data.Time.Clock                   (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import           TamaTsuzura.Common.Auth           (UserId)
import           TamaTsuzura.Common.Document       (DocumentId, mkDocumentId)
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , SyncedCursorPosition(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload
    , UserPreferencesResponse(..)
    , emptyUserPreferencesPayload
    , encodeUserPreferencesCanonicalText
    , maxCursorOffsetValue
    , maxScrollTopValue
    , maxStoredUserCursors
    , maxUserPreferencesBytes
    )
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , catchSqliteErrors
    , formatSqliteUtcTime
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , purgeExpiredTrashIfConfiguredInTx
    , setUserPreferencesBytesInTx
    , truncateToMicros
    , userStorageBytesInTx
    , withImmediateTransaction
    )
import           TamaTsuzura.Server.Storage.Types
    ( StorageError(..)
    , UserStorageQuotas(..)
    )

-- | クライアント端末の時計ずれによる未来タイムスタンプ固定化を防ぐ最大許容進み幅 (5 分 = 300 秒)。
-- これより未来の @updated_at@ はサーバ時刻＋5 分へクランプして LWW 比較する。
maxCursorFutureSkewSeconds :: NominalDiffTime
maxCursorFutureSkewSeconds = 300

-- | 指定ユーザーの同期設定を SQLite から読み取る (書き込みロック非取得)。
-- 未保存ユーザーには @version = 0@, @updatedAt = Nothing@, 'emptyUserPreferencesPayload' を返す。
getUserPreferences ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError UserPreferencesResponse)
getUserPreferences handle uid = catchSqliteErrors $ do
    rows <- SQLite.query
        handle.connection
        "SELECT preferences_json, version, updated_at\
        \ FROM user_preferences\
        \ WHERE user_id = ?"
        (Only (toText uid))
        :: IO [(Text, Int, Text)]
    pure $ case rows of
        [] -> Right UserPreferencesResponse
            { version     = 0
            , updatedAt   = Nothing
            , preferences = emptyUserPreferencesPayload
            }
        ((rawJson, ver, rawUpdatedAt) : _) -> do
            updatedAtVal <- parseSqliteUtcTime rawUpdatedAt
            payload <- decodeStoredPreferences rawJson
            if ver < 1
                then Left (CorruptedData ("Invalid user_preferences version: " <> Txt.pack (show ver)))
                else Right UserPreferencesResponse
                    { version     = ver
                    , updatedAt   = Just updatedAtVal
                    , preferences = payload
                    }

-- | 現在時刻でユーザー同期設定を楽観ロック・容量上限・ユーザークォータ付きで保存する。
upsertUserPreferences ::
       StorageHandle
    -> UserId
    -> UpdateUserPreferencesRequest
    -> IO (Either StorageError UserPreferencesResponse)
upsertUserPreferences handle uid req = do
    now <- getCurrentTime
    upsertUserPreferencesAt handle uid now req

-- | 明示的なタイムスタンプ @now@ でユーザー同期設定を保存する (決定論的テスト対応)。
upsertUserPreferencesAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> UpdateUserPreferencesRequest
    -> IO (Either StorageError UserPreferencesResponse)
upsertUserPreferencesAt handle uid now req =
    let canonicalText :: Text
        canonicalText = encodeUserPreferencesCanonicalText req.preferences

        newBytes :: Int
        newBytes = TxtForeign.lengthWord8 canonicalText
    in  if newBytes > maxUserPreferencesBytes
            then pure $ Left $ UserQuotaExceeded
                ( "User preferences payload size "
                    <> Txt.pack (show newBytes)
                    <> " bytes exceeds maximum "
                    <> Txt.pack (show maxUserPreferencesBytes)
                    <> " bytes"
                )
            else catchSqliteErrors $
                withImmediateTransaction handle.connection $ do
                    userRows <- SQLite.query
                        handle.connection
                        "SELECT 1 FROM users WHERE id = ?"
                        (Only (toText uid))
                        :: IO [Only Int]
                    case userRows of
                        [] -> pure (Left (UserNotFound uid))
                        _ -> do
                            existingRows <- SQLite.query
                                handle.connection
                                "SELECT version, LENGTH(CAST(preferences_json AS BLOB))\
                                \ FROM user_preferences\
                                \ WHERE user_id = ?"
                                (Only (toText uid))
                                :: IO [(Int, Int64)]
                            let (currentVer, oldBytes) = case existingRows of
                                    []            -> (0, 0)
                                    ((v, b) : _)  -> (v, b)
                            case req.baseVersion of
                                Just expected | expected /= currentVer ->
                                    pure (Left (PreferencesVersionConflict expected currentVer))
                                _ -> do
                                    let deltaBytes :: Int64
                                        deltaBytes = fromIntegral newBytes - oldBytes
                                    eQuotaInitial <- checkPreferencesQuotaInTx handle.connection handle.quotas uid deltaBytes
                                    eQuota <- case eQuotaInitial of
                                        Left UserQuotaExceeded{} | deltaBytes > 0 -> do
                                            purgedCnt <- purgeExpiredTrashIfConfiguredInTx handle.connection uid now
                                            if purgedCnt > 0
                                                then checkPreferencesQuotaInTx handle.connection handle.quotas uid deltaBytes
                                                else pure eQuotaInitial
                                        other -> pure other
                                    case eQuota of
                                        Left quotaErr -> pure (Left quotaErr)
                                        Right () -> do
                                            let nextVer :: Int
                                                nextVer = currentVer + 1

                                                savedAt :: UTCTime
                                                savedAt = truncateToMicros now

                                                savedAtSql :: Text
                                                savedAtSql = formatSqliteUtcTime savedAt
                                            SQLite.execute
                                                handle.connection
                                                "INSERT INTO user_preferences (user_id, preferences_json, version, updated_at)\
                                                \ VALUES (?, ?, ?, ?)\
                                                \ ON CONFLICT(user_id) DO UPDATE SET\
                                                \   preferences_json = excluded.preferences_json,\
                                                \   version          = excluded.version,\
                                                \   updated_at       = excluded.updated_at"
                                                (toText uid, canonicalText, nextVer, savedAtSql)
                                            setUserPreferencesBytesInTx handle.connection uid (fromIntegral newBytes)
                                            pure $ Right UserPreferencesResponse
                                                { version     = nextVer
                                                , updatedAt   = Just savedAt
                                                , preferences = req.preferences
                                                }

-- | 指定ユーザーの文書別カーソル位置一覧を最終更新降順 (最大 'maxStoredUserCursors' 件) で取得する。
listUserCursorPositions ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError CursorPositionsResponse)
listUserCursorPositions handle uid = catchSqliteErrors $ do
    rows <- SQLite.query
        handle.connection
        "SELECT document_id, cursor_offset, scroll_top, updated_at\
        \ FROM user_cursor_positions\
        \ WHERE user_id = ?\
        \ ORDER BY updated_at DESC, document_id ASC\
        \ LIMIT ?"
        (toText uid, maxStoredUserCursors)
        :: IO [(Text, Int, Int, Text)]
    pure $ do
        positions <- traverse parseCursorRow rows
        Right CursorPositionsResponse
            { cursors = positions
            }

-- | 現在時刻基準の時計ずれ保護付きで、文書別カーソル位置バッチを LWW + LRU 上限付きで保存する。
upsertUserCursorPositions ::
       StorageHandle
    -> UserId
    -> BatchUpsertCursorsRequest
    -> IO (Either StorageError BatchUpsertCursorsResponse)
upsertUserCursorPositions handle uid req = do
    now <- getCurrentTime
    upsertUserCursorPositionsAt handle uid now req

-- | 明示的な現在時刻 @now@ で文書別カーソル位置バッチを保存する (決定論的テスト対応)。
-- 所有権のない文書・完全削除済み文書は存在有無を漏洩せず静かにスキップし、
-- 既存行より古いタイムスタンプも LWW 方針でスキップする。
upsertUserCursorPositionsAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> BatchUpsertCursorsRequest
    -> IO (Either StorageError BatchUpsertCursorsResponse)
upsertUserCursorPositionsAt handle uid now req =
    catchSqliteErrors $
        withImmediateTransaction handle.connection $ do
            userRows <- SQLite.query
                handle.connection
                "SELECT 1 FROM users WHERE id = ?"
                (Only (toText uid))
                :: IO [Only Int]
            case userRows of
                [] -> pure (Left (UserNotFound uid))
                _ -> do
                    let maxAllowedTime :: UTCTime
                        maxAllowedTime = truncateToMicros (addUTCTime maxCursorFutureSkewSeconds now)

                        dedupedList :: [SyncedCursorPosition]
                        dedupedList = Map.elems (foldl' insertLatest Map.empty req.cursors)
                    (applied, skipped) <- applyEntries handle.connection uid maxAllowedTime dedupedList 0 0
                    when (applied > 0) $
                        pruneExcessCursorsInTx handle.connection uid
                    pure $ Right BatchUpsertCursorsResponse
                        { appliedCount = applied
                        , skippedCount = skipped
                        }
  where
    insertLatest ::
           Map DocumentId SyncedCursorPosition
        -> SyncedCursorPosition
        -> Map DocumentId SyncedCursorPosition
    insertLatest acc pos =
        Map.insertWith pickNewer pos.documentId pos acc

    pickNewer :: SyncedCursorPosition -> SyncedCursorPosition -> SyncedCursorPosition
    pickNewer incoming existing
        | incoming.updatedAt >= existing.updatedAt = incoming
        | otherwise                                = existing

    applyEntries ::
           SQLite.Connection
        -> UserId
        -> UTCTime
        -> [SyncedCursorPosition]
        -> Int
        -> Int
        -> IO (Int, Int)
    applyEntries _ _ _ [] !applied !skipped = pure (applied, skipped)
    applyEntries conn ownerId maxTime (entry : rest) !applied !skipped = do
        let safeOffset :: Int
            safeOffset = min maxCursorOffsetValue (max 0 entry.cursorOffset)

            safeScroll :: Int
            safeScroll = min maxScrollTopValue (max 0 entry.scrollTop)

            effectiveTime :: UTCTime
            effectiveTime = min maxTime (truncateToMicros entry.updatedAt)

            effectiveTimeSql :: Text
            effectiveTimeSql = formatSqliteUtcTime effectiveTime

        ownedRows <- SQLite.query
            conn
            "SELECT 1 FROM documents WHERE id = ? AND owner_id = ?"
            (toText entry.documentId, toText ownerId)
            :: IO [Only Int]
        case ownedRows of
            [] ->
                -- 他ユーザー所有または完全削除済み文書はエラーで存在を漏洩せず静かにスキップ
                applyEntries conn ownerId maxTime rest applied (skipped + 1)
            _ -> do
                existingRows <- SQLite.query
                    conn
                    "SELECT updated_at FROM user_cursor_positions WHERE user_id = ? AND document_id = ?"
                    (toText ownerId, toText entry.documentId)
                    :: IO [Only Text]
                let shouldWrite :: Bool
                    shouldWrite = case existingRows of
                        []                     -> True
                        (Only existingSql : _) -> effectiveTimeSql >= existingSql
                if shouldWrite
                    then do
                        SQLite.execute
                            conn
                            "INSERT INTO user_cursor_positions (user_id, document_id, cursor_offset, scroll_top, updated_at)\
                            \ VALUES (?, ?, ?, ?, ?)\
                            \ ON CONFLICT(user_id, document_id) DO UPDATE SET\
                            \   cursor_offset = excluded.cursor_offset,\
                            \   scroll_top    = excluded.scroll_top,\
                            \   updated_at    = excluded.updated_at"
                            (toText ownerId, toText entry.documentId, safeOffset, safeScroll, effectiveTimeSql)
                        applyEntries conn ownerId maxTime rest (applied + 1) skipped
                    else
                        applyEntries conn ownerId maxTime rest applied (skipped + 1)

pruneExcessCursorsInTx :: SQLite.Connection -> UserId -> IO ()
pruneExcessCursorsInTx conn uid =
    SQLite.execute
        conn
        "DELETE FROM user_cursor_positions\
        \ WHERE user_id = ?\
        \   AND document_id NOT IN (\
        \     SELECT document_id\
        \     FROM user_cursor_positions\
        \     WHERE user_id = ?\
        \     ORDER BY updated_at DESC, document_id ASC\
        \     LIMIT ?\
        \   )"
        (toText uid, toText uid, maxStoredUserCursors)

checkPreferencesQuotaInTx ::
       SQLite.Connection
    -> UserStorageQuotas
    -> UserId
    -> Int64
    -> IO (Either StorageError ())
checkPreferencesQuotaInTx conn quotas uid deltaBytes
    | deltaBytes <= 0 = pure (Right ())
    | otherwise = do
        currentBytes <- userStorageBytesInTx conn uid
        if currentBytes + deltaBytes > quotas.maxTotalStorageBytesPerUser
            then pure $ Left $ UserQuotaExceeded
                ("Maximum user storage quota exceeded (" <> Txt.pack (show quotas.maxTotalStorageBytesPerUser) <> " bytes)")
            else pure (Right ())

decodeStoredPreferences :: Text -> Either StorageError UserPreferencesPayload
decodeStoredPreferences rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left err      -> Left (CorruptedData ("Invalid preferences_json in database: " <> Txt.pack err))
        Right payload -> Right payload

parseCursorRow :: (Text, Int, Int, Text) -> Either StorageError SyncedCursorPosition
parseCursorRow (rawDocId, offsetVal, scrollVal, rawUpdatedAt) = do
    docId <- mapValidationToCorrupted "document_id" (mkDocumentId rawDocId)
    updatedAtVal <- parseSqliteUtcTime rawUpdatedAt
    if offsetVal < 0 || scrollVal < 0
        then Left (CorruptedData "Negative cursor_offset or scroll_top in user_cursor_positions")
        else Right SyncedCursorPosition
            { documentId   = docId
            , cursorOffset = offsetVal
            , scrollTop    = scrollVal
            , updatedAt    = updatedAtVal
            }
