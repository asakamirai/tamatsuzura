{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Templates
    ( -- * 文書テンプレート CRUD 永続化 (所有者分離・上限保護)
      listUserTemplates
    , createUserTemplate
    , createUserTemplateWith
    , updateUserTemplate
    , updateUserTemplateAt
    , deleteUserTemplate
    ) where

import           Control.Monad                    (when)
import qualified Data.Aeson                       as Aeson
import qualified Data.ByteString.Lazy             as LazyBS
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import           Data.Time.Clock                  (UTCTime, getCurrentTime)
import qualified Data.UUID                        as UUID
import qualified Data.UUID.V4                     as UUID4
import           Database.SQLite.Simple           (FromRow(..), Only(..), field)
import qualified Database.SQLite.Simple           as SQLite
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document
    ( TagSet
    , mkFolderPath
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateId
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    , validateUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Common.Validation    (maxTemplatesPerUser)
import           TamaTsuzura.Server.Storage.Error (QuotaKind(..), StorageError(..), mapValidationToCorrupted)
import           TamaTsuzura.Server.Storage.Time  (formatSqliteUtcTime, parseSqliteUtcTime, truncateToMicros)
import           TamaTsuzura.Server.Storage.Tx
    ( StorageHandle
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

data TemplateDbRow = TemplateDbRow
    { tplId         :: !Text
    , name          :: !Text
    , titleTemplate :: !Text
    , bodyTemplate  :: !Text
    , format        :: !Text
    , folder        :: !(Maybe Text)
    , tagsJson      :: !Text
    , createdAt     :: !Text
    , updatedAt     :: !Text
    }

instance FromRow TemplateDbRow where
    fromRow =
        TemplateDbRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

-- | 指定ユーザーが所有する文書テンプレート一覧を更新日時降順で取得する (書き込みロック非取得)。
listUserTemplates ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError TemplateListResponse)
listUserTemplates handle ownerId =
    runReadTx handle $ do
        rows <- txQuery
            "SELECT id, name, title_template, body_template, format, folder, tags_json, created_at, updated_at\
            \ FROM document_templates\
            \ WHERE owner_id = ?\
            \ ORDER BY updated_at DESC, id ASC"
            (Only (toText ownerId))
            :: StorageTx 'ReadOnly [TemplateDbRow]
        items <- txLiftEither (traverse decodeTemplateRow rows)
        pure TemplateListResponse
            { tplItems = items
            }

-- | 新しい UUIDv4 の 'TemplateId' と現在時刻で指定ユーザー所有のテンプレートを作成する。
createUserTemplate ::
       StorageHandle
    -> UserId
    -> UpsertTemplateRequest
    -> IO (Either StorageError DocumentTemplate)
createUserTemplate handle ownerId req = do
    rawUuid <- UUID4.nextRandom
    now <- getCurrentTime
    case mkTemplateId (UUID.toText rawUuid) of
        Left err    -> pure (Left (StorageValidationError err))
        Right tplId -> createUserTemplateWith handle ownerId tplId now req

-- | 明示的な 'TemplateId' と作成日時を用いてテンプレートを作成する (決定論的テスト対応)。
createUserTemplateWith ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> UTCTime
    -> UpsertTemplateRequest
    -> IO (Either StorageError DocumentTemplate)
createUserTemplateWith handle ownerId tplId now rawReq =
    case validateUpsertTemplateRequest rawReq of
        Left err -> pure (Left (StorageValidationError err))
        Right req ->
            runImmediateTx handle $ do
                userRows <- txQuery
                    "SELECT 1 FROM users WHERE id = ? LIMIT 1"
                    (Only (toText ownerId))
                    :: StorageTx 'ReadWrite [Only Int]
                when (null userRows) $
                    txThrowError (UserNotFound ownerId)
                countRows <- txQuery
                    "SELECT COUNT(*) FROM document_templates WHERE owner_id = ?"
                    (Only (toText ownerId))
                    :: StorageTx 'ReadWrite [Only Int]
                let currentCount :: Int
                    currentCount = case countRows of
                        [Only n] -> n
                        _        -> 0
                when (currentCount >= maxTemplatesPerUser) $
                    txThrowError (UserQuotaExceeded (QuotaTemplatesPerUser maxTemplatesPerUser))
                let timestamp :: UTCTime
                    timestamp = truncateToMicros now

                    timestampSql :: Text
                    timestampSql = formatSqliteUtcTime timestamp

                    tagsJsonText :: Text
                    tagsJsonText = encodeTagsJson req.reqTplTags
                txExecute
                    "INSERT INTO document_templates\
                    \ (id, owner_id, name, title_template, body_template, format, folder, tags_json, created_at, updated_at)\
                    \ VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
                    ( ( toText tplId
                      , toText ownerId
                      , toText req.reqTplName
                      , toText req.reqTplTitleTemplate
                      , toText req.reqTplBodyTemplate
                      )
                    SQLite.:.
                      ( toText req.reqTplFormat
                      , fmap toText req.reqTplFolder
                      , tagsJsonText
                      , timestampSql
                      , timestampSql
                      )
                    )
                pure DocumentTemplate
                    { tplId            = tplId
                    , tplName          = req.reqTplName
                    , tplTitleTemplate = req.reqTplTitleTemplate
                    , tplBodyTemplate  = req.reqTplBodyTemplate
                    , tplFormat        = req.reqTplFormat
                    , tplFolder        = req.reqTplFolder
                    , tplTags          = req.reqTplTags
                    , tplCreatedAt     = timestamp
                    , tplUpdatedAt     = timestamp
                    }

-- | 現在時刻で指定ユーザー所有のテンプレートを更新する。
updateUserTemplate ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> UpsertTemplateRequest
    -> IO (Either StorageError DocumentTemplate)
updateUserTemplate handle ownerId tplId req = do
    now <- getCurrentTime
    updateUserTemplateAt handle ownerId tplId now req

-- | 明示的な更新日時を用いて指定ユーザー所有のテンプレートを更新する (決定論的テスト対応)。
updateUserTemplateAt ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> UTCTime
    -> UpsertTemplateRequest
    -> IO (Either StorageError DocumentTemplate)
updateUserTemplateAt handle ownerId tplId now rawReq =
    case validateUpsertTemplateRequest rawReq of
        Left err -> pure (Left (StorageValidationError err))
        Right req ->
            runImmediateTx handle $ do
                mExisting <- txQueryOptional
                    ("document_templates primary key: " <> toText tplId)
                    "SELECT created_at FROM document_templates WHERE id = ? AND owner_id = ?"
                    (toText tplId, toText ownerId)
                    :: StorageTx 'ReadWrite (Maybe (Only Text))
                case mExisting of
                    Nothing -> txThrowError (TemplateNotFound tplId)
                    Just (Only rawCreatedAt) -> do
                        createdAt <- txLiftEither (parseSqliteUtcTime rawCreatedAt)
                        let updatedAt :: UTCTime
                            updatedAt = truncateToMicros now

                            updatedAtSql :: Text
                            updatedAtSql = formatSqliteUtcTime updatedAt

                            tagsJsonText :: Text
                            tagsJsonText = encodeTagsJson req.reqTplTags
                        txExecute
                            "UPDATE document_templates\
                            \ SET name = ?,\
                            \     title_template = ?,\
                            \     body_template = ?,\
                            \     format = ?,\
                            \     folder = ?,\
                            \     tags_json = ?,\
                            \     updated_at = ?\
                            \ WHERE id = ? AND owner_id = ?"
                            ( ( toText req.reqTplName
                              , toText req.reqTplTitleTemplate
                              , toText req.reqTplBodyTemplate
                              , toText req.reqTplFormat
                              )
                            SQLite.:.
                              ( fmap toText req.reqTplFolder
                              , tagsJsonText
                              , updatedAtSql
                              , toText tplId
                              , toText ownerId
                              )
                            )
                        pure DocumentTemplate
                            { tplId            = tplId
                            , tplName          = req.reqTplName
                            , tplTitleTemplate = req.reqTplTitleTemplate
                            , tplBodyTemplate  = req.reqTplBodyTemplate
                            , tplFormat        = req.reqTplFormat
                            , tplFolder        = req.reqTplFolder
                            , tplTags          = req.reqTplTags
                            , tplCreatedAt     = createdAt
                            , tplUpdatedAt     = updatedAt
                            }

-- | 指定ユーザー所有のテンプレートを削除する。
deleteUserTemplate ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> IO (Either StorageError ())
deleteUserTemplate handle ownerId tplId =
    runImmediateTx handle $ do
        txExecute
            "DELETE FROM document_templates WHERE id = ? AND owner_id = ?"
            (toText tplId, toText ownerId)
        deletedCount <- txChanges
        when (deletedCount == 0) $
            txThrowError (TemplateNotFound tplId)

encodeTagsJson :: TagSet -> Text
encodeTagsJson = TxtEnc.decodeUtf8 . LazyBS.toStrict . Aeson.encode

decodeTagsJson :: Text -> Either StorageError TagSet
decodeTagsJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left err   -> Left (CorruptedData ("Invalid tags_json in document_templates: " <> Txt.pack err))
        Right tags -> Right tags

decodeTemplateRow :: TemplateDbRow -> Either StorageError DocumentTemplate
decodeTemplateRow row = do
    tplId        <- mapValidationToCorrupted "id" (mkTemplateId row.tplId)
    tplName      <- mapValidationToCorrupted "name" (mkTemplateName row.name)
    tplTitleTpl  <- mapValidationToCorrupted "title_template" (mkTemplateTitlePattern row.titleTemplate)
    tplBodyTpl   <- mapValidationToCorrupted "body_template" (mkTemplateBody row.bodyTemplate)
    tplFormat    <- mapValidationToCorrupted "format" (parseDocumentFormat row.format)
    tplFolder    <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) row.folder
    tplTags      <- decodeTagsJson row.tagsJson
    tplCreatedAt <- parseSqliteUtcTime row.createdAt
    tplUpdatedAt <- parseSqliteUtcTime row.updatedAt
    Right DocumentTemplate
        { tplId            = tplId
        , tplName          = tplName
        , tplTitleTemplate = tplTitleTpl
        , tplBodyTemplate  = tplBodyTpl
        , tplFormat        = tplFormat
        , tplFolder        = tplFolder
        , tplTags          = tplTags
        , tplCreatedAt     = tplCreatedAt
        , tplUpdatedAt     = tplUpdatedAt
        }
