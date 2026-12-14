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
    , upsertDocumentShare
    , upsertDocumentShareAt
    , deleteDocumentShare
      -- * 未認証公開閲覧照会
    , lookupPublicShareByToken
    , lookupPublicShareByTokenAt
    ) where

import           Data.Maybe                       (isJust)
import           Data.Text                        (Text)
import           Data.Time.Clock                  (UTCTime, getCurrentTime)
import           Database.SQLite.Simple           (Only(..))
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
    , ShareToken
    , mkShareToken
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Auth.Crypto
    ( PasswordHash
    , parsePasswordHash
    , passwordHashToText
    )
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , formatSqliteUtcTime
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , runImmediateTx
    , runReadTx
    , truncateToMicros
    )
import           TamaTsuzura.Server.Storage.Types (StorageError(..))

-- | 共有設定更新時のパスコード変更指示。
-- 平文パスコードの Argon2id ハッシュ化は必ずトランザクション外で済ませてから渡す。
data SharePasscodeUpdate
    = KeepPasscode
      -- ^ 既存のパスコード保護状態をそのまま維持する (新規作成時はパスコードなし)
    | SetPasscode !PasswordHash
      -- ^ 指定した Argon2id ハッシュでパスコード保護を設定または置換する
    | ClearPasscode
      -- ^ 既存のパスコード保護を解除する
    deriving (Eq, Show)

-- | 未認証公開閲覧エンドポイント向けに DB から解決した共有文書スナップショット。
-- 機密情報である 'passcodeHash' はサーバ内部の照合のみに使用し、クライアントへは絶対に返却しない。
data PublicShareLookup = PublicShareLookup
    { document     :: !PublicSharedDocument
      -- ^ 読み取り専用公開文書本体 (非公開メタデータ非含有)
    , passcodeHash :: !(Maybe PasswordHash)
      -- ^ 設定済みパスコードの Argon2id ハッシュ (未設定時は 'Nothing')
    } deriving (Eq, Show)

-- | 指定ユーザーが所有する文書の公開共有ステータスを読み取り専用トランザクションで取得する。
-- 他ユーザーの文書は存在を秘匿するため 'DocumentNotFound' を返す。
getDocumentShareStatus ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError DocumentShareStatusResponse)
getDocumentShareStatus handle ownerId docId = do
    now <- getCurrentTime
    getDocumentShareStatusAt handle ownerId docId now

-- | 明示的な現在時刻基準で指定文書の公開共有ステータスを取得する (決定論テスト向け)。
-- ゴミ箱内の文書は公開不可として @shared = False, share = Nothing@ を返す。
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
            docRows <- SQLite.query
                handle.connection
                "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: IO [Only (Maybe Text)]
            case docRows of
                [] ->
                    pure (Left (DocumentNotFound docId))
                [Only (Just _)] ->
                    pure $ Right DocumentShareStatusResponse
                        { shared = False
                        , share  = Nothing
                        }
                [Only Nothing] -> do
                    shareRows <- SQLite.query
                        handle.connection
                        "SELECT token, expires_at, passcode_hash, created_at, updated_at\
                        \ FROM document_shares\
                        \ WHERE document_id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                        :: IO [(Text, Maybe Text, Maybe Text, Text, Text)]
                    pure $ case shareRows of
                        [] -> Right DocumentShareStatusResponse
                            { shared = False
                            , share  = Nothing
                            }
                        [row] -> do
                            info <- decodeShareInfo nowTrunc row
                            Right DocumentShareStatusResponse
                                { shared = not info.isExpired
                                , share  = Just info
                                }
                        _ -> Left (CorruptedData ("Duplicate document_shares primary key for document: " <> toText docId))
                _ ->
                    pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

-- | 指定ユーザーが所有する稼働中文書に対して公開共有リンクを作成または更新する。
-- ゴミ箱内文書の場合は 'DocumentInTrash' (HTTP 409)、他ユーザー文書は 'DocumentNotFound' (HTTP 404) を返す。
upsertDocumentShare ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> ShareToken
    -> Maybe UTCTime
    -> SharePasscodeUpdate
    -> Bool
    -> IO (Either StorageError DocumentShareStatusResponse)
upsertDocumentShare handle ownerId docId freshToken mExpiresAt passcodeUpdate rotateToken = do
    now <- getCurrentTime
    upsertDocumentShareAt handle ownerId docId freshToken mExpiresAt passcodeUpdate rotateToken now

-- | 明示的な現在時刻基準で公開共有リンクを作成または更新する (決定論テスト向け)。
-- @rotateToken == True@ の場合は既存共有のトークンを @freshToken@ へ即時差し替え旧リンクを失効させる。
upsertDocumentShareAt ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> ShareToken
    -> Maybe UTCTime
    -> SharePasscodeUpdate
    -> Bool
    -> UTCTime
    -> IO (Either StorageError DocumentShareStatusResponse)
upsertDocumentShareAt handle ownerId docId freshToken mExpiresAt passcodeUpdate rotateToken now =
    let nowTrunc :: UTCTime
        nowTrunc = truncateToMicros now

        mExpiresTrunc :: Maybe UTCTime
        mExpiresTrunc = fmap truncateToMicros mExpiresAt
    in  runImmediateTx handle $ do
            docRows <- SQLite.query
                handle.connection
                "SELECT deleted_at FROM documents WHERE id = ? AND owner_id = ?"
                (toText docId, toText ownerId)
                :: IO [Only (Maybe Text)]
            case docRows of
                [] ->
                    pure (Left (DocumentNotFound docId))
                [Only (Just _)] ->
                    pure (Left (DocumentInTrash docId))
                [Only Nothing] -> do
                    existingRows <- SQLite.query
                        handle.connection
                        "SELECT token, passcode_hash, created_at\
                        \ FROM document_shares\
                        \ WHERE document_id = ? AND owner_id = ?"
                        (toText docId, toText ownerId)
                        :: IO [(Text, Maybe Text, Text)]
                    case existingRows of
                        [] -> do
                            let mPassHashText :: Maybe Text
                                mPassHashText = case passcodeUpdate of
                                    SetPasscode ph -> Just (passwordHashToText ph)
                                    KeepPasscode   -> Nothing
                                    ClearPasscode  -> Nothing

                                nowSql :: Text
                                nowSql = formatSqliteUtcTime nowTrunc

                                mExpiresSql :: Maybe Text
                                mExpiresSql = fmap formatSqliteUtcTime mExpiresTrunc
                            SQLite.execute
                                handle.connection
                                "INSERT INTO document_shares\
                                \ (document_id, owner_id, token, expires_at, passcode_hash, created_at, updated_at)\
                                \ VALUES (?, ?, ?, ?, ?, ?, ?)"
                                ( (toText docId, toText ownerId, toText freshToken, mExpiresSql)
                                SQLite.:.
                                  (mPassHashText, nowSql, nowSql)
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
                            pure $ Right DocumentShareStatusResponse
                                { shared = not isExp
                                , share  = Just info
                                }
                        [(rawOldToken, mOldPassHash, rawCreatedAt)] ->
                            case (mapValidationToCorrupted "document_shares.token" (mkShareToken rawOldToken), parseSqliteUtcTime rawCreatedAt) of
                                (Left err, _) -> pure (Left err)
                                (_, Left err) -> pure (Left err)
                                (Right oldToken, Right createdAtVal) -> do
                                    let nextToken :: ShareToken
                                        nextToken = if rotateToken then freshToken else oldToken

                                        nextPassHash :: Maybe Text
                                        nextPassHash = case passcodeUpdate of
                                            KeepPasscode   -> mOldPassHash
                                            SetPasscode ph -> Just (passwordHashToText ph)
                                            ClearPasscode  -> Nothing

                                        nowSql :: Text
                                        nowSql = formatSqliteUtcTime nowTrunc

                                        mExpiresSql :: Maybe Text
                                        mExpiresSql = fmap formatSqliteUtcTime mExpiresTrunc
                                    SQLite.execute
                                        handle.connection
                                        "UPDATE document_shares\
                                        \ SET token = ?, expires_at = ?, passcode_hash = ?, updated_at = ?\
                                        \ WHERE document_id = ? AND owner_id = ?"
                                        ( (toText nextToken, mExpiresSql, nextPassHash)
                                        SQLite.:.
                                          (nowSql, toText docId, toText ownerId)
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
                                    pure $ Right DocumentShareStatusResponse
                                        { shared = not isExp
                                        , share  = Just info
                                        }
                        _ ->
                            pure (Left (CorruptedData ("Duplicate document_shares primary key for document: " <> toText docId)))
                _ ->
                    pure (Left (CorruptedData ("Duplicate primary key for document: " <> toText docId)))

-- | 指定ユーザーが所有する文書の公開共有を即座に停止 (削除) する。
-- 文書自体が存在しないか他ユーザー所有の場合は 'DocumentNotFound' を返し、未共有状態での実行は冪等に成功する。
deleteDocumentShare ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> IO (Either StorageError ())
deleteDocumentShare handle ownerId docId =
    runImmediateTx handle $ do
        docRows <- SQLite.query
            handle.connection
            "SELECT 1 FROM documents WHERE id = ? AND owner_id = ?"
            (toText docId, toText ownerId)
            :: IO [Only Int]
        case docRows of
            [] -> pure (Left (DocumentNotFound docId))
            _  -> do
                SQLite.execute
                    handle.connection
                    "DELETE FROM document_shares WHERE document_id = ? AND owner_id = ?"
                    (toText docId, toText ownerId)
                pure (Right ())

-- | 公開共有トークンから有効な共有文書を読み取り専用トランザクションで検索する。
-- トークン未存在・有効期限切れ・対象文書がゴミ箱内の場合はすべて 'Nothing' を返す。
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
            rows <- SQLite.query
                handle.connection
                "SELECT d.title, d.body, d.format, d.updated_at, s.expires_at, s.passcode_hash\
                \ FROM document_shares s\
                \ INNER JOIN documents d ON d.id = s.document_id\
                \ WHERE s.token = ? AND d.deleted_at IS NULL"
                (Only (toText token))
                :: IO [(Text, Text, Text, Text, Maybe Text, Maybe Text)]
            pure $ case rows of
                [] -> Right Nothing
                [(rawTitle, rawBody, rawFmt, rawUpdatedAt, mRawExpiresAt, mRawPassHash)] -> do
                    mExp <- traverse parseSqliteUtcTime mRawExpiresAt
                    case mExp of
                        Just expTs | expTs <= nowTrunc ->
                            Right Nothing
                        _ -> do
                            titleVal <- mapValidationToCorrupted "documents.title" (mkDocumentTitle rawTitle)
                            bodyVal  <- mapValidationToCorrupted "documents.body" (mkDocumentBody rawBody)
                            fmtVal   <- mapValidationToCorrupted "documents.format" (parseDocumentFormat rawFmt)
                            updAt    <- parseSqliteUtcTime rawUpdatedAt
                            mPass    <- traverse decodePasscodeHash mRawPassHash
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
                _ -> Left (CorruptedData "Duplicate document_shares token row")
  where
    decodePasscodeHash :: Text -> Either StorageError PasswordHash
    decodePasscodeHash raw = case parsePasswordHash raw of
        Left err -> Left (CorruptedData ("document_shares.passcode_hash: " <> toText err))
        Right ph -> Right ph

decodeShareInfo ::
       UTCTime
    -> (Text, Maybe Text, Maybe Text, Text, Text)
    -> Either StorageError DocumentShareInfo
decodeShareInfo nowTrunc (rawToken, mRawExpires, mRawPassHash, rawCreated, rawUpdated) = do
    tokVal    <- mapValidationToCorrupted "document_shares.token" (mkShareToken rawToken)
    mExp      <- traverse parseSqliteUtcTime mRawExpires
    createdAt <- parseSqliteUtcTime rawCreated
    updatedAt <- parseSqliteUtcTime rawUpdated
    let isExp :: Bool
        isExp = maybe False (<= nowTrunc) mExp
    Right DocumentShareInfo
        { token       = tokVal
        , expiresAt   = mExp
        , hasPasscode = isJust mRawPassHash
        , isExpired   = isExp
        , createdAt   = createdAt
        , updatedAt   = updatedAt
        }
