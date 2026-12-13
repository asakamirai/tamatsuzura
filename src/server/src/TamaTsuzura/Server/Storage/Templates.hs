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

import qualified Data.Aeson                        as Aeson
import qualified Data.ByteString.Lazy              as LazyBS
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import qualified Data.Text.Encoding                as TxtEnc
import           Data.Time.Clock                   (UTCTime, getCurrentTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import           TamaTsuzura.Common.Auth           (UserId)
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
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Common.Validation     (maxTemplatesPerUser)
import           TamaTsuzura.Server.Storage.Schema
    ( StorageHandle(..)
    , formatSqliteUtcTime
    , mapValidationToCorrupted
    , parseSqliteUtcTime
    , runImmediateTx
    , runReadTx
    , truncateToMicros
    )
import           TamaTsuzura.Server.Storage.Types  (StorageError(..))

type TemplateRow = (Text, Text, Text, Text, Text, Maybe Text, Text, Text, Text)

-- | 指定ユーザーが所有する文書テンプレート一覧を更新日時降順で取得する (書き込みロック非取得)。
listUserTemplates ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError TemplateListResponse)
listUserTemplates handle ownerId =
    runReadTx handle $ do
        rows <- SQLite.query
            handle.connection
            "SELECT id, name, title_template, body_template, format, folder, tags_json, created_at, updated_at\
            \ FROM document_templates\
            \ WHERE owner_id = ?\
            \ ORDER BY updated_at DESC, id ASC"
            (Only (toText ownerId))
            :: IO [TemplateRow]
        pure $ do
            items <- traverse decodeTemplateRow rows
            Right TemplateListResponse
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
-- 1 ユーザーあたり 'maxTemplatesPerUser' 件を超える登録は 'TemplateQuotaExceeded' で拒否する。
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
                userRows <- SQLite.query
                    handle.connection
                    "SELECT 1 FROM users WHERE id = ? LIMIT 1"
                    (Only (toText ownerId))
                    :: IO [Only Int]
                case userRows of
                    [] -> pure (Left (UserNotFound ownerId))
                    _ -> do
                        countRows <- SQLite.query
                            handle.connection
                            "SELECT COUNT(*) FROM document_templates WHERE owner_id = ?"
                            (Only (toText ownerId))
                            :: IO [Only Int]
                        let currentCount :: Int
                            currentCount = case countRows of
                                [Only n] -> n
                                _        -> 0
                        if currentCount >= maxTemplatesPerUser
                            then pure (Left (TemplateQuotaExceeded maxTemplatesPerUser))
                            else do
                                let timestamp :: UTCTime
                                    timestamp = truncateToMicros now

                                    timestampSql :: Text
                                    timestampSql = formatSqliteUtcTime timestamp

                                    tagsJsonText :: Text
                                    tagsJsonText = encodeTagsJson req.reqTplTags
                                SQLite.execute
                                    handle.connection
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
                                pure $ Right DocumentTemplate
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
-- 他ユーザーのテンプレート ID 指定時は存在有無を秘匿するため 'TemplateNotFound' を返す。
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
                existingRows <- SQLite.query
                    handle.connection
                    "SELECT created_at FROM document_templates WHERE id = ? AND owner_id = ?"
                    (toText tplId, toText ownerId)
                    :: IO [Only Text]
                case existingRows of
                    [] -> pure (Left (TemplateNotFound tplId))
                    [Only rawCreatedAt] ->
                        case parseSqliteUtcTime rawCreatedAt of
                            Left err -> pure (Left err)
                            Right createdAt -> do
                                let updatedAt :: UTCTime
                                    updatedAt = truncateToMicros now

                                    updatedAtSql :: Text
                                    updatedAtSql = formatSqliteUtcTime updatedAt

                                    tagsJsonText :: Text
                                    tagsJsonText = encodeTagsJson req.reqTplTags
                                SQLite.execute
                                    handle.connection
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
                                pure $ Right DocumentTemplate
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
                    _ -> pure (Left (CorruptedData ("Duplicate primary key for document_templates: " <> toText tplId)))

-- | 指定ユーザー所有のテンプレートを削除する。
-- 未存在または他ユーザー所有の場合は 'TemplateNotFound' を返す。
deleteUserTemplate ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> IO (Either StorageError ())
deleteUserTemplate handle ownerId tplId =
    runImmediateTx handle $ do
        SQLite.execute
            handle.connection
            "DELETE FROM document_templates WHERE id = ? AND owner_id = ?"
            (toText tplId, toText ownerId)
        deletedCount <- SQLite.changes handle.connection
        if deletedCount == 0
            then pure (Left (TemplateNotFound tplId))
            else pure (Right ())

encodeTagsJson :: TagSet -> Text
encodeTagsJson = TxtEnc.decodeUtf8 . LazyBS.toStrict . Aeson.encode

decodeTagsJson :: Text -> Either StorageError TagSet
decodeTagsJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left err   -> Left (CorruptedData ("Invalid tags_json in document_templates: " <> Txt.pack err))
        Right tags -> Right tags

decodeTemplateRow :: TemplateRow -> Either StorageError DocumentTemplate
decodeTemplateRow (rawId, rawName, rawTitleTpl, rawBodyTpl, rawFmt, mRawFolder, rawTagsJson, rawCreatedAt, rawUpdatedAt) = do
    tplId        <- mapValidationToCorrupted "id" (mkTemplateId rawId)
    tplName      <- mapValidationToCorrupted "name" (mkTemplateName rawName)
    tplTitleTpl  <- mapValidationToCorrupted "title_template" (mkTemplateTitlePattern rawTitleTpl)
    tplBodyTpl   <- mapValidationToCorrupted "body_template" (mkTemplateBody rawBodyTpl)
    tplFormat    <- mapValidationToCorrupted "format" (parseDocumentFormat rawFmt)
    tplFolder    <- traverse (mapValidationToCorrupted "folder" . mkFolderPath) mRawFolder
    tplTags      <- decodeTagsJson rawTagsJson
    tplCreatedAt <- parseSqliteUtcTime rawCreatedAt
    tplUpdatedAt <- parseSqliteUtcTime rawUpdatedAt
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
