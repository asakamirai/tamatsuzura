{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Share
    ( -- * 共有更新・公開照会用データ型
      SharePasscodeUpdate(..)
    , PublicShareLookup(..)
      -- * オーナー向け共有管理操作
    , getDocumentShareStatus
    , getDocumentShareStatusAt
    , upsertDocumentShareAt
    , deleteDocumentShare
      -- * 未認証公開閲覧照会
    , lookupPublicShareByToken
    , lookupPublicShareByTokenAt
    ) where

import           Data.Int                         (Int64)
import           Data.Maybe                       (isJust)
import           Data.Text                        (Text)
import           Data.Time.Clock                  (UTCTime, getCurrentTime)
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document
    ( DocumentId
    , mkDocumentBody
    , mkDocumentTitle
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , SharePasscodeUpdate(..)
    , ShareToken
    , mkShareToken
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto
    ( PasswordHash
    , parsePasswordHash
    , passwordHashToText
    )
import           TamaTsuzura.Server.Storage.Error (StorageError(..), mapValidationToCorrupted)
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
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txThrowError
    )

data ShareInfoDbRow = ShareInfoDbRow
    { token        :: !Text
    , expiresAt    :: !(Maybe Int64)
    , passcodeHash :: !(Maybe Text)
    , createdAt    :: !Int64
    , updatedAt    :: !Int64
    }

instance FromRow ShareInfoDbRow where
    fromRow = ShareInfoDbRow <$> field <*> field <*> field <*> field <*> field

data ExistingShareDbRow = ExistingShareDbRow
    { token        :: !Text
    , passcodeHash :: !(Maybe Text)
    , createdAt    :: !Int64
    }

instance FromRow ExistingShareDbRow where
    fromRow = ExistingShareDbRow <$> field <*> field <*> field

data PublicShareDbRow = PublicShareDbRow
    { title        :: !Text
    , body         :: !Text
    , format       :: !Text
    , updatedAt    :: !Int64
    , expiresAt    :: !(Maybe Int64)
    , passcodeHash :: !(Maybe Text)
    }

instance FromRow PublicShareDbRow where
    fromRow = PublicShareDbRow <$> field <*> field <*> field <*> field <*> field <*> field

-- | 未認証公開閲覧エンドポイント向けに DB から解決した共有文書スナップショット。
data PublicShareLookup = PublicShareLookup
    { document     :: !PublicSharedDocument
      -- ^ 読み取り専用公開文書本体 (非公開メタデータ非含有)
    , passcodeHash :: !(Maybe PasswordHash)
      -- ^ 設定済みパスコードの Argon2id ハッシュ (未設定時は 'Nothing')
    } deriving (Eq, Show)

-- | 指定ユーザーが所有する文書の公開共有ステータスを読み取り専用トランザクションで取得する。
getDocumentShareStatus ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError DocumentShareStatusResponse)
getDocumentShareStatus handle ownerId docId = do
    now <- getCurrentTime
    getDocumentShareStatusAt handle ownerId docId now

-- | 明示的な現在時刻基準で指定文書の公開共有ステータスを取得する (決定論テスト向け)。
getDocumentShareStatusAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> UTCTime
    -> IO (Either StorageError DocumentShareStatusResponse)
getDocumentShareStatusAt handle ownerId docId now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runReadTx handle $ do
            mDoc <- txQueryOptional
                ("document primary key: " <> toText docId)
                "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: StorageTx 'ReadOnly (Maybe (Only (Maybe Int64)))
            case mDoc of
                Nothing -> txThrowError (DocumentNotFound docId)
                Just (Only (Just _)) -> pure ShareNotShared
                Just (Only Nothing) -> do
                    mShare <- txQueryOptional
                        ("document_shares primary key: " <> toText docId)
                        "SELECT token, expires_at, passcode_hash, created_at, updated_at\
                        \ FROM document_shares\
                        \ WHERE document_id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                        :: StorageTx 'ReadOnly (Maybe ShareInfoDbRow)
                    case mShare of
                        Nothing -> pure ShareNotShared
                        Just row -> do
                            info <- txLiftEither (decodeShareInfo nowTrunc row)
                            pure (shareStatusFromInfo info)

-- | 明示的な現在時刻基準で公開共有リンクを作成または更新する。
upsertDocumentShareAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> ShareToken
    -> Maybe UTCTime
    -> SharePasscodeUpdate PasswordHash
    -> Bool
    -> UTCTime
    -> IO (Either StorageError DocumentShareStatusResponse)
upsertDocumentShareAt handle ownerId docId freshToken mExpiresAt passcodeUpdate rotateToken now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now

        mExpiresTrunc :: Maybe UTCTime
        mExpiresTrunc = fmap truncateToMicros mExpiresAt
    in  runImmediateTx handle $ do
            mDoc <- txQueryOptional
                ("document primary key: " <> toText docId)
                "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: StorageTx 'ReadWrite (Maybe (Only (Maybe Int64)))
            case mDoc of
                Nothing -> txThrowError (DocumentNotFound docId)
                Just (Only (Just _)) -> txThrowError (DocumentInTrash docId)
                Just (Only Nothing) -> do
                    mExisting <- txQueryOptional
                        ("document_shares primary key: " <> toText docId)
                        "SELECT token, passcode_hash, created_at\
                        \ FROM document_shares\
                        \ WHERE document_id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                        :: StorageTx 'ReadWrite (Maybe ExistingShareDbRow)
                    case mExisting of
                        Nothing -> do
                            let mPassHashText :: Maybe Text
                                mPassHashText = case passcodeUpdate of
                                    SetPasscode ph -> Just (passwordHashToText ph)
                                    KeepPasscode   -> Nothing
                                    ClearPasscode  -> Nothing

                                nowUs :: Int64
                                nowUs = utcTimeToUnixMicros nowTrunc

                                mExpiresUs :: Maybe Int64
                                mExpiresUs = fmap utcTimeToUnixMicros mExpiresTrunc
                            txExecute
                                "INSERT INTO document_shares\
                                \ (document_id, owner_id, token, expires_at, passcode_hash, created_at, updated_at)\
                                \ VALUES (?, ?, ?, ?, ?, ?, ?)"
                                ( (toText docId, toText ownerId, toText freshToken, mExpiresUs)
                                SQLite.:.
                                  (mPassHashText, nowUs, nowUs)
                                )
                            let isExp :: Bool
                                isExp = maybe False (<= nowTrunc) mExpiresTrunc

                                info :: DocumentShareInfo
                                info = DocumentShareInfo
                                    { token       = freshToken
                                    , expiresAt   = mExpiresTrunc
                                    , hasPasscode = isJust mPassHashText
                                    , isExpired   = isExp
                                    , createdAt   = nowTrunc
                                    , updatedAt   = nowTrunc
                                    }
                            pure (shareStatusFromInfo info)
                        Just existing -> do
                            oldToken <- txLiftEither (mapValidationToCorrupted "document_shares.token" (mkShareToken existing.token))
                            createdAtVal <- txLiftEither (unixMicrosToUtcTime existing.createdAt)
                            let nextToken :: ShareToken
                                nextToken = if rotateToken then freshToken else oldToken

                                nextPassHash :: Maybe Text
                                nextPassHash = case passcodeUpdate of
                                    KeepPasscode   -> existing.passcodeHash
                                    SetPasscode ph -> Just (passwordHashToText ph)
                                    ClearPasscode  -> Nothing

                                nowUs :: Int64
                                nowUs = utcTimeToUnixMicros nowTrunc

                                mExpiresUs :: Maybe Int64
                                mExpiresUs = fmap utcTimeToUnixMicros mExpiresTrunc
                            txExecute
                                "UPDATE document_shares\
                                \ SET token = ?, expires_at = ?, passcode_hash = ?, updated_at = ?\
                                \ WHERE document_id = ? AND owner_id = ?"
                                ( (toText nextToken, mExpiresUs, nextPassHash)
                                SQLite.:.
                                  (nowUs, toText docId, toText ownerId)
                                )
                            let isExp :: Bool
                                isExp = maybe False (<= nowTrunc) mExpiresTrunc

                                info :: DocumentShareInfo
                                info = DocumentShareInfo
                                    { token       = nextToken
                                    , expiresAt   = mExpiresTrunc
                                    , hasPasscode = isJust nextPassHash
                                    , isExpired   = isExp
                                    , createdAt   = createdAtVal
                                    , updatedAt   = nowTrunc
                                    }
                            pure (shareStatusFromInfo info)

-- | 指定ユーザーが所有する文書の公開共有を即座に停止 (削除) する。
deleteDocumentShare ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError ())
deleteDocumentShare handle ownerId docId =
    runImmediateTx handle $ do
        docRows <- txQuery
            "SELECT 1 FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: StorageTx 'ReadWrite [Only Int]
        case docRows of
            [] -> txThrowError (DocumentNotFound docId)
            _  -> txExecute
                "DELETE FROM document_shares WHERE document_id = ? AND owner_id = ?"
                (toText docId, toText ownerId)

-- | 公開共有トークンから有効な共有文書を読み取り専用トランザクションで検索する。
lookupPublicShareByToken ::
       StorageHandle
    -> ShareToken
    -> IO (Either StorageError (Maybe PublicShareLookup))
lookupPublicShareByToken handle token = do
    now <- getCurrentTime
    lookupPublicShareByTokenAt handle token now

-- | 明示的な現在時刻基準で公開共有トークンを検索する (決定論テスト向け)。
lookupPublicShareByTokenAt ::
       StorageHandle
    -> ShareToken
    -> UTCTime
    -> IO (Either StorageError (Maybe PublicShareLookup))
lookupPublicShareByTokenAt handle token now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now
    in  runReadTx handle $ do
            mRow <- txQueryOptional
                "document_shares token"
                "SELECT d.title, d.body, d.format, d.updated_at, s.expires_at, s.passcode_hash\
                \ FROM document_shares s\
                \ INNER JOIN documents d ON d.id = s.document_id\
                \ WHERE s.token = ? AND d.deleted_at IS NULL"
                (Only (toText token))
                :: StorageTx 'ReadOnly (Maybe PublicShareDbRow)
            case mRow of
                Nothing -> pure Nothing
                Just row -> txLiftEither $ do
                    mExp <- traverse unixMicrosToUtcTime row.expiresAt
                    case mExp of
                        Just expTs | expTs <= nowTrunc ->
                            Right Nothing
                        _ -> do
                            titleVal <- mapValidationToCorrupted "documents.title" (mkDocumentTitle row.title)
                            bodyVal  <- mapValidationToCorrupted "documents.body" (mkDocumentBody row.body)
                            fmtVal   <- mapValidationToCorrupted "documents.format" (parseDocumentFormat row.format)
                            updAt    <- unixMicrosToUtcTime row.updatedAt
                            mPass    <- traverse decodePasscodeHash row.passcodeHash
                            Right $ Just PublicShareLookup
                                { document = PublicSharedDocument
                                    { title     = titleVal
                                    , body      = bodyVal
                                    , format    = fmtVal
                                    , updatedAt = updAt
                                    , expiresAt = mExp
                                    }
                                , passcodeHash = mPass
                                }
  where
    decodePasscodeHash :: Text -> Either StorageError PasswordHash
    decodePasscodeHash raw = case parsePasswordHash raw of
        Left err -> Left (CorruptedData ("document_shares.passcode_hash: " <> toText err))
        Right ph -> Right ph

decodeShareInfo ::
       UTCTime
    -> ShareInfoDbRow
    -> Either StorageError DocumentShareInfo
decodeShareInfo nowTrunc row = do
    tokVal    <- mapValidationToCorrupted "document_shares.token" (mkShareToken row.token)
    mExp      <- traverse unixMicrosToUtcTime row.expiresAt
    createdAt <- unixMicrosToUtcTime row.createdAt
    updatedAt <- unixMicrosToUtcTime row.updatedAt
    let isExp :: Bool
        isExp = maybe False (<= nowTrunc) mExp
    Right DocumentShareInfo
        { token       = tokVal
        , expiresAt   = mExp
        , hasPasscode = isJust row.passcodeHash
        , isExpired   = isExp
        , createdAt   = createdAt
        , updatedAt   = updatedAt
        }

shareStatusFromInfo :: DocumentShareInfo -> DocumentShareStatusResponse
shareStatusFromInfo info
    | info.isExpired = ShareExpired info
    | otherwise      = ShareActive info
