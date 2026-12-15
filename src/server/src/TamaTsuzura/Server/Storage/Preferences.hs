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
import           Data.List                         (partition)
import           Data.Map.Strict                   (Map)
import qualified Data.Map.Strict                   as Map
import           Data.Set                          (Set)
import qualified Data.Set                          as Set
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
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , mkNonNegativeInt
    , zeroNonNegativeInt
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
            { version     = zeroNonNegativeInt
            , updatedAt   = Nothing
            , preferences = emptyUserPreferencesPayload
            }
        ((rawJson, ver, rawUpdatedAt) : _) -> do
            updatedAtVal <- parseSqliteUtcTime rawUpdatedAt
            payload <- decodeStoredPreferences rawJson
            if ver < 1
                then Left (CorruptedData ("Invalid user_preferences version: " <> Txt.pack (show ver)))
                else case mkNonNegativeInt ver of
                    Left err -> Left (CorruptedData ("Invalid user_preferences version: " <> err))
                    Right verNn -> Right UserPreferencesResponse
                        { version     = verNn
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
                                                { version     = clampNonNegativeInt nextVer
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
                    if null dedupedList
                        then pure $ Right BatchUpsertCursorsResponse
                            { appliedCount = zeroNonNegativeInt
                            , skippedCount = zeroNonNegativeInt
                            }
                        else do
                            ownedDocIds <- fetchOwnedDocIdsInTx handle.connection uid (map (.documentId) dedupedList)
                            let (ownedEntries, unownedEntries) =
                                    partition (\ entry -> Set.member (toText entry.documentId) ownedDocIds) dedupedList

                                unownedSkipped :: Int
                                unownedSkipped = length unownedEntries
                            (applied, staleSkipped) <- upsertOwnedCursorsSetBasedInTx handle.connection uid maxAllowedTime ownedEntries
                            when (applied > 0) $
                                pruneExcessCursorsInTx handle.connection uid
                            pure $ Right BatchUpsertCursorsResponse
                                { appliedCount = clampNonNegativeInt applied
                                , skippedCount = clampNonNegativeInt (unownedSkipped + staleSkipped)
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

    -- 所有者確認をチャンク単位の単一 IN クエリで一括実行する (M75 RF-DB-03)。
    fetchOwnedDocIdsInTx :: SQLite.Connection -> UserId -> [DocumentId] -> IO (Set Text)
    fetchOwnedDocIdsInTx conn ownerId docIds =
        go Set.empty (chunkCursorItems maxOwnershipInChunk docIds)
      where
        maxOwnershipInChunk :: Int
        maxOwnershipInChunk = 400

        go :: Set Text -> [[DocumentId]] -> IO (Set Text)
        go !acc [] = pure acc
        go !acc (chunk : rest) = do
            let placeholders :: Text
                placeholders = Txt.intercalate ", " (replicate (length chunk) "?")

                sql :: SQLite.Query
                sql = SQLite.Query
                    ( "SELECT id FROM documents WHERE owner_id = ? AND id IN ("
                        <> placeholders
                        <> ")"
                    )

                params :: [SQLite.SQLData]
                params = SQLite.SQLText (toText ownerId) : map (SQLite.SQLText . toText) chunk
            rows <- SQLite.query conn sql params :: IO [Only Text]
            let !nextAcc = foldl' (\ s (Only d) -> Set.insert d s) acc rows
            go nextAcc rest

    -- LWW 条件付き ON CONFLICT DO UPDATE WHERE を複数行 VALUES で集合指向実行する (M75 RF-DB-03)。
    -- SQLite.changes により実際に挿入または LWW 条件を満たして更新された件数だけを正確に集計する。
    upsertOwnedCursorsSetBasedInTx ::
           SQLite.Connection
        -> UserId
        -> UTCTime
        -> [SyncedCursorPosition]
        -> IO (Int, Int)
    upsertOwnedCursorsSetBasedInTx conn ownerId maxTime entries =
        go 0 0 (chunkCursorItems maxUpsertRowChunk entries)
      where
        -- 1 行あたり 5 パラメータのため 100 行 = 500 パラメータで SQLITE_MAX_VARIABLE_NUMBER (999) 未満に抑える
        maxUpsertRowChunk :: Int
        maxUpsertRowChunk = 100

        ownerTxt :: Text
        ownerTxt = toText ownerId

        entryRowParams :: SyncedCursorPosition -> [SQLite.SQLData]
        entryRowParams entry =
            let safeOffset :: Int
                safeOffset = min maxCursorOffsetValue (max 0 entry.cursorOffset)

                safeScroll :: Int
                safeScroll = min maxScrollTopValue (max 0 entry.scrollTop)

                effectiveTime :: UTCTime
                effectiveTime = min maxTime (truncateToMicros entry.updatedAt)

                effectiveTimeSql :: Text
                effectiveTimeSql = formatSqliteUtcTime effectiveTime
            in  [ SQLite.SQLText ownerTxt
                , SQLite.SQLText (toText entry.documentId)
                , SQLite.SQLInteger (fromIntegral safeOffset)
                , SQLite.SQLInteger (fromIntegral safeScroll)
                , SQLite.SQLText effectiveTimeSql
                ]

        go :: Int -> Int -> [[SyncedCursorPosition]] -> IO (Int, Int)
        go !appliedAcc !skippedAcc [] = pure (appliedAcc, skippedAcc)
        go !appliedAcc !skippedAcc (chunk : rest) = do
            let valuesSql :: Text
                valuesSql = Txt.intercalate ", " (replicate (length chunk) "(?, ?, ?, ?, ?)")

                upsertSql :: SQLite.Query
                upsertSql = SQLite.Query
                    ( "INSERT INTO user_cursor_positions (user_id, document_id, cursor_offset, scroll_top, updated_at)\
                      \ VALUES "
                        <> valuesSql
                        <> " ON CONFLICT(user_id, document_id) DO UPDATE SET\
                      \   cursor_offset = excluded.cursor_offset,\
                      \   scroll_top    = excluded.scroll_top,\
                      \   updated_at    = excluded.updated_at\
                      \ WHERE excluded.updated_at >= user_cursor_positions.updated_at"
                    )

                params :: [SQLite.SQLData]
                params = concatMap entryRowParams chunk
            SQLite.execute conn upsertSql params
            changed <- SQLite.changes conn
            let !chunkLen = length chunk
                !appliedNow = max 0 (min chunkLen changed)
                !skippedNow = chunkLen - appliedNow
            go (appliedAcc + appliedNow) (skippedAcc + skippedNow) rest

    chunkCursorItems :: Int -> [a] -> [[a]]
    chunkCursorItems _ [] = []
    chunkCursorItems size xs =
        let (hd, tl) = splitAt size xs
        in  hd : chunkCursorItems size tl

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
