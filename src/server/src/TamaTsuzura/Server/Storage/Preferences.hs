{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Preferences
    ( -- * ユーザー設定同期永続化 (所有者分離・楽観ロック)
      getUserPreferences
    , getUserPreferencesInTx
    , upsertUserPreferences
    , upsertUserPreferencesAt
    , upsertUserPreferencesCanonical
    , upsertUserPreferencesCanonicalAt
      -- * 文書別カーソル位置同期永続化 (所有者分離・LWW・LRU 上限)
    , listUserCursorPositions
    , listUserCursorPositionsInTx
    , upsertUserCursorPositions
    , upsertUserCursorPositionsAt
    ) where

import           Control.Monad                    (when)
import           Control.Monad.Error.Class        (catchError)
import qualified Data.Aeson                       as Aeson
import           Data.Int                         (Int64)
import           Data.List                        (partition)
import           Data.Map.Strict                  (Map)
import qualified Data.Map.Strict                  as Map
import           Data.Set                         (Set)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import qualified Data.Text.Foreign                as TxtForeign
import           Data.Time.Clock                  (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document      (DocumentId, mkDocumentId)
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
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Storage.Error (QuotaKind(..), StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time
    ( truncateToMicros
    , unixMicrosToUtcTime
    , utcTimeToUnixMicros
    )
import           TamaTsuzura.Server.Storage.Trash (purgeExpiredTrashIfConfiguredInTx)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle(..)
    , StorageTx
    , TxMode(..)
    , runImmediateTx
    , runReadTx
    , txChanges
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Usage
    ( checkPreferencesQuotaInTx
    , setUserPreferencesBytesInTx
    )

data UserPreferencesDbRow = UserPreferencesDbRow
    { rawJson   :: !Text
    , version   :: !Int
    , updatedAt :: !Int64
    }

instance FromRow UserPreferencesDbRow where
    fromRow = UserPreferencesDbRow <$> field <*> field <*> field

data ExistingPrefsMetaDbRow = ExistingPrefsMetaDbRow
    { version   :: !Int
    , byteCount :: !Int64
    }

instance FromRow ExistingPrefsMetaDbRow where
    fromRow = ExistingPrefsMetaDbRow <$> field <*> field

data CursorPositionDbRow = CursorPositionDbRow
    { docId        :: !Text
    , cursorOffset :: !Int
    , scrollTop    :: !Int
    , updatedAt    :: !Int64
    }

instance FromRow CursorPositionDbRow where
    fromRow = CursorPositionDbRow <$> field <*> field <*> field <*> field

maxCursorFutureSkewSeconds :: NominalDiffTime
maxCursorFutureSkewSeconds = 300

-- | 指定ユーザーの同期設定を SQLite から読み取る (書き込みロック非取得)。
getUserPreferences ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError UserPreferencesResponse)
getUserPreferences handle uid =
    runReadTx handle (getUserPreferencesInTx uid)

-- | 読み取り専用トランザクション内で指定ユーザーの同期設定を取得する。
getUserPreferencesInTx ::
       UserId
    -> StorageTx 'ReadOnly UserPreferencesResponse
getUserPreferencesInTx uid = do
    mRow <- txQueryOptional
        ("user_preferences for user: " <> toText uid)
        "SELECT preferences_json, version, updated_at\
        \ FROM user_preferences\
        \ WHERE user_id = ?"
        (Only (toText uid))
        :: StorageTx 'ReadOnly (Maybe UserPreferencesDbRow)
    case mRow of
        Nothing -> pure UserPreferencesResponse
            { version     = zeroNonNegativeInt
            , updatedAt   = Nothing
            , preferences = emptyUserPreferencesPayload
            }
        Just row -> txLiftEither $ do
            updatedAtVal <- unixMicrosToUtcTime row.updatedAt
            payload <- decodeStoredPreferences row.rawJson
            if row.version < 1
                then Left (CorruptedData ("Invalid user_preferences version: " <> Txt.pack (show row.version)))
                else case mkNonNegativeInt row.version of
                    Left err -> Left (CorruptedData ("Invalid user_preferences version: " <> err))
                    Right verNn -> Right UserPreferencesResponse
                        { version     = verNn
                        , updatedAt   = Just updatedAtVal
                        , preferences = payload
                        }

-- | 現在時刻でユーザー同期設定を保存する。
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
    upsertUserPreferencesCanonicalAt handle uid now req (encodeUserPreferencesCanonicalText req.preferences)

-- | 検証済みの正規化 JSON 文字列を再利用してユーザー同期設定を保存する (二重エンコード回避)。
-- バイト長は内部で O(1) の 'TxtForeign.lengthWord8' により算出するため呼び出し側との不整合を防止する。
upsertUserPreferencesCanonical ::
       StorageHandle
    -> UserId
    -> UpdateUserPreferencesRequest
    -> Text
    -> IO (Either StorageError UserPreferencesResponse)
upsertUserPreferencesCanonical handle uid req canonicalText = do
    now <- getCurrentTime
    upsertUserPreferencesCanonicalAt handle uid now req canonicalText

-- | 明示的な時刻および事前エンコード済み正規化 JSON を用いてユーザー同期設定を保存する。
upsertUserPreferencesCanonicalAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> UpdateUserPreferencesRequest
    -> Text
    -> IO (Either StorageError UserPreferencesResponse)
upsertUserPreferencesCanonicalAt handle uid now req canonicalText
    | newBytes > maxUserPreferencesBytes =
        pure (Left (UserQuotaExceeded (QuotaPreferencesBytes newBytes maxUserPreferencesBytes)))
    | otherwise = runImmediateTx handle $ do
        userRows <- txQuery
            "SELECT 1 FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite [Only Int]
        when (null userRows) $
            txThrowError (UserNotFound uid)
        mExisting <- txQueryOptional
            ("user_preferences for user: " <> toText uid)
            "SELECT version, LENGTH(CAST(preferences_json AS BLOB))\
            \ FROM user_preferences\
            \ WHERE user_id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite (Maybe ExistingPrefsMetaDbRow)
        let (currentVer, oldBytes) = case mExisting of
                Nothing  -> (0, 0)
                Just row -> (row.version, row.byteCount)
        case req.baseVersion of
            Just expected | expected /= currentVer ->
                txThrowError (PreferencesVersionConflict expected currentVer)
            _ -> pure ()
        let deltaBytes :: Int64
            deltaBytes = fromIntegral newBytes - oldBytes
        checkPreferencesQuotaInTx handle.quotas uid deltaBytes
            `catchError` \ err -> case err of
                UserQuotaExceeded QuotaTotalStorageBytes{} | deltaBytes > 0 -> do
                    purgedCnt <- purgeExpiredTrashIfConfiguredInTx uid now
                    if purgedCnt > 0
                        then checkPreferencesQuotaInTx handle.quotas uid deltaBytes
                        else txThrowError err
                _ -> txThrowError err
        let nextVer :: Int
            nextVer = currentVer + 1

            savedAt :: UTCTime
            savedAt = truncateToMicros now

            savedAtUs :: Int64
            savedAtUs = utcTimeToUnixMicros savedAt
        txExecute
            "INSERT INTO user_preferences (user_id, preferences_json, version, updated_at)\
            \ VALUES (?, ?, ?, ?)\
            \ ON CONFLICT(user_id) DO UPDATE SET\
            \   preferences_json = excluded.preferences_json,\
            \   version          = excluded.version,\
            \   updated_at       = excluded.updated_at"
            (toText uid, canonicalText, nextVer, savedAtUs)
        setUserPreferencesBytesInTx uid (fromIntegral newBytes)
        pure UserPreferencesResponse
            { version     = clampNonNegativeInt nextVer
            , updatedAt   = Just savedAt
            , preferences = req.preferences
            }
  where
    newBytes :: Int
    newBytes = TxtForeign.lengthWord8 canonicalText

-- | 指定ユーザーの文書別カーソル位置一覧を最終更新降順で取得する。
listUserCursorPositions ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError CursorPositionsResponse)
listUserCursorPositions handle uid =
    runReadTx handle (listUserCursorPositionsInTx uid)

-- | 読み取り専用トランザクション内で指定ユーザーの文書別カーソル位置一覧を取得する。
listUserCursorPositionsInTx ::
       UserId
    -> StorageTx 'ReadOnly CursorPositionsResponse
listUserCursorPositionsInTx uid = do
    rows <- txQuery
        "SELECT document_id, cursor_offset, scroll_top, updated_at\
        \ FROM user_cursor_positions\
        \ WHERE user_id = ?\
        \ ORDER BY updated_at DESC, document_id ASC\
        \ LIMIT ?"
        (toText uid, maxStoredUserCursors)
        :: StorageTx 'ReadOnly [CursorPositionDbRow]
    positions <- txLiftEither (traverse parseCursorRow rows)
    pure CursorPositionsResponse
        { cursors = positions
        }

-- | 現在時刻基準の時計ずれ保護付きで、文書別カーソル位置バッチを保存する。
upsertUserCursorPositions ::
       StorageHandle
    -> UserId
    -> BatchUpsertCursorsRequest
    -> IO (Either StorageError BatchUpsertCursorsResponse)
upsertUserCursorPositions handle uid req = do
    now <- getCurrentTime
    upsertUserCursorPositionsAt handle uid now req

-- | 明示的な現在時刻 @now@ で文書別カーソル位置バッチを保存する (決定論的テスト対応)。
upsertUserCursorPositionsAt ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> BatchUpsertCursorsRequest
    -> IO (Either StorageError BatchUpsertCursorsResponse)
upsertUserCursorPositionsAt handle uid now req =
    runImmediateTx handle $ do
        userRows <- txQuery
            "SELECT 1 FROM users WHERE id = ?"
            (Only (toText uid))
            :: StorageTx 'ReadWrite [Only Int]
        when (null userRows) $
            txThrowError (UserNotFound uid)
        let maxAllowedTime :: UTCTime
            maxAllowedTime = truncateToMicros (addUTCTime maxCursorFutureSkewSeconds now)

            dedupedList :: [SyncedCursorPosition]
            dedupedList = Map.elems (foldl' insertLatest Map.empty req.cursors)
        if null dedupedList
            then pure BatchUpsertCursorsResponse
                { appliedCount = zeroNonNegativeInt
                , skippedCount = zeroNonNegativeInt
                }
            else do
                ownedDocIds <- fetchOwnedDocIdsInTx uid (map (.documentId) dedupedList)
                let (ownedEntries, unownedEntries) =
                        partition (\ entry -> Set.member (toText entry.documentId) ownedDocIds) dedupedList

                    unownedSkipped :: Int
                    unownedSkipped = length unownedEntries
                (applied, staleSkipped) <- upsertOwnedCursorsSetBasedInTx uid maxAllowedTime ownedEntries
                when (applied > 0) $
                    pruneExcessCursorsInTx uid
                pure BatchUpsertCursorsResponse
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

    fetchOwnedDocIdsInTx :: UserId -> [DocumentId] -> StorageTx 'ReadWrite (Set Text)
    fetchOwnedDocIdsInTx ownerId docIds =
        go Set.empty (chunkCursorItems maxOwnershipInChunk docIds)
      where
        maxOwnershipInChunk :: Int
        maxOwnershipInChunk = 400

        go :: Set Text -> [[DocumentId]] -> StorageTx 'ReadWrite (Set Text)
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
            rows <- txQuery sql params :: StorageTx 'ReadWrite [Only Text]
            let !nextAcc = foldl' (\ s (Only d) -> Set.insert d s) acc rows
            go nextAcc rest

    upsertOwnedCursorsSetBasedInTx ::
           UserId
        -> UTCTime
        -> [SyncedCursorPosition]
        -> StorageTx 'ReadWrite (Int, Int)
    upsertOwnedCursorsSetBasedInTx ownerId maxTime entries =
        go 0 0 (chunkCursorItems maxUpsertRowChunk entries)
      where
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

                effectiveTimeUs :: Int64
                effectiveTimeUs = utcTimeToUnixMicros effectiveTime
            in  [ SQLite.SQLText ownerTxt
                , SQLite.SQLText (toText entry.documentId)
                , SQLite.SQLInteger (fromIntegral safeOffset)
                , SQLite.SQLInteger (fromIntegral safeScroll)
                , SQLite.SQLInteger effectiveTimeUs
                ]

        go :: Int -> Int -> [[SyncedCursorPosition]] -> StorageTx 'ReadWrite (Int, Int)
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
            txExecute upsertSql params
            changed <- txChanges
            let !chunkLen = length chunk
                !appliedNow = max 0 (min chunkLen changed)
                !skippedNow = chunkLen - appliedNow
            go (appliedAcc + appliedNow) (skippedAcc + skippedNow) rest

    chunkCursorItems :: Int -> [a] -> [[a]]
    chunkCursorItems _ [] = []
    chunkCursorItems size xs =
        let (hd, tl) = splitAt size xs
        in  hd : chunkCursorItems size tl

pruneExcessCursorsInTx :: UserId -> StorageTx 'ReadWrite ()
pruneExcessCursorsInTx uid =
    txExecute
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

decodeStoredPreferences :: Text -> Either StorageError UserPreferencesPayload
decodeStoredPreferences rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left err      -> Left (CorruptedData ("Invalid preferences_json in database: " <> Txt.pack err))
        Right payload -> Right payload

parseCursorRow :: CursorPositionDbRow -> Either StorageError SyncedCursorPosition
parseCursorRow row = do
    docId <- mapValidationToCorrupted "document_id" (mkDocumentId row.docId)
    updatedAtVal <- unixMicrosToUtcTime row.updatedAt
    if row.cursorOffset < 0 || row.scrollTop < 0
        then Left (CorruptedData "Negative cursor_offset or scroll_top in user_cursor_positions")
        else Right SyncedCursorPosition
            { documentId   = docId
            , cursorOffset = row.cursorOffset
            , scrollTop    = row.scrollTop
            , updatedAt    = updatedAtVal
            }
