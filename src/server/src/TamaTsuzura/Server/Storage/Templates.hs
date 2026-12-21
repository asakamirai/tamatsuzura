{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Templates
    ( -- * 文書テンプレート CRUD 永続化 (所有者分離・上限保護・使用量計上)
      listUserTemplates
    , listUserTemplatesInTx
    , getUserTemplate
    , createUserTemplate
    , createUserTemplateWith
    , updateUserTemplate
    , updateUserTemplateAt
    , deleteUserTemplate
      -- * フォルダ／タグ一括整理時のテンプレート連動更新 (内部共有・M77 RF-DB-07)
    , cascadeRenameFolderInTemplatesInTx
    , cascadeClearFolderInTemplatesInTx
    , cascadeRenameTagInTemplatesInTx
    , cascadeDeleteTagInTemplatesInTx
    ) where

import           Control.Monad                    (foldM, when)
import           Control.Monad.Error.Class        (catchError)
import qualified Data.Aeson                       as Aeson
import qualified Data.ByteString.Lazy             as LazyBS
import           Data.Int                         (Int64)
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
    ( Tag
    , TagSet
    , mkFolderPath
    , mkTagSet
    , parseDocumentFormat
    , tagSetToList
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
    , txExecute
    , txLiftEither
    , txQuery
    , txQueryOptional
    , txThrowError
    )
import           TamaTsuzura.Server.Storage.Usage
    ( applyTemplateBytesDeltaInTx
    , checkStorageDeltaQuotaInTx
    , templateContentBytes
    , utf8ByteLen
    )

data TemplateDbRow = TemplateDbRow
    { tplId         :: !Text
    , name          :: !Text
    , titleTemplate :: !Text
    , bodyTemplate  :: !Text
    , format        :: !Text
    , folder        :: !(Maybe Text)
    , tagsJson      :: !Text
    , createdAt     :: !Int64
    , updatedAt     :: !Int64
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

data ExistingTemplateUsageRow = ExistingTemplateUsageRow
    { name          :: !Text
    , titleTemplate :: !Text
    , bodyTemplate  :: !Text
    , folder        :: !(Maybe Text)
    , tagsJson      :: !Text
    , createdAt     :: !Int64
    }

instance FromRow ExistingTemplateUsageRow where
    fromRow =
        ExistingTemplateUsageRow
            <$> field
            <*> field
            <*> field
            <*> field
            <*> field
            <*> field

data TemplateFolderRow = TemplateFolderRow
    { tplId  :: !Text
    , folder :: !Text
    }

instance FromRow TemplateFolderRow where
    fromRow = TemplateFolderRow <$> field <*> field

data TemplateTagsRow = TemplateTagsRow
    { tplId    :: !Text
    , tagsJson :: !Text
    }

instance FromRow TemplateTagsRow where
    fromRow = TemplateTagsRow <$> field <*> field

-- | 指定ユーザーが所有する文書テンプレート一覧を更新日時降順で取得する (書き込みロック非取得)。
listUserTemplates ::
       StorageHandle
    -> UserId
    -> IO (Either StorageError TemplateListResponse)
listUserTemplates handle ownerId =
    runReadTx handle (listUserTemplatesInTx ownerId)

-- | 読み取り専用トランザクション内で指定ユーザー所有の文書テンプレート一覧を取得する。
listUserTemplatesInTx ::
       UserId
    -> StorageTx 'ReadOnly TemplateListResponse
listUserTemplatesInTx ownerId = do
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

-- | 指定ユーザーが所有する単一の文書テンプレートを ID で取得する (厳格な所有者分離・書き込みロック非取得)。
-- 未存在または他ユーザー所有の場合は 'TemplateNotFound' を返す。
getUserTemplate ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> IO (Either StorageError DocumentTemplate)
getUserTemplate handle ownerId tplId =
    runReadTx handle $ do
        mRow <- txQueryOptional
            ("document_templates primary key: " <> toText tplId)
            "SELECT id, name, title_template, body_template, format, folder, tags_json, created_at, updated_at\
            \ FROM document_templates\
            \ WHERE id = ? AND owner_id = ?\
            \ LIMIT 1"
            (toText tplId, toText ownerId)
            :: StorageTx 'ReadOnly (Maybe TemplateDbRow)
        case mRow of
            Nothing  -> txThrowError (TemplateNotFound tplId)
            Just row -> txLiftEither (decodeTemplateRow row)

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

                    timestampUs :: Int64
                    timestampUs = utcTimeToUnixMicros timestamp

                    tagsJsonText :: Text
                    tagsJsonText = encodeTagsJson req.reqTplTags

                    mFolderTxt :: Maybe Text
                    mFolderTxt = fmap toText req.reqTplFolder

                    addedBytes :: Int64
                    addedBytes = templateContentBytes
                        (toText req.reqTplName)
                        (toText req.reqTplTitleTemplate)
                        (toText req.reqTplBodyTemplate)
                        mFolderTxt
                        tagsJsonText
                checkTemplateQuotaWithTrashPurge handle ownerId now addedBytes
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
                      , mFolderTxt
                      , tagsJsonText
                      , timestampUs
                      , timestampUs
                      )
                    )
                applyTemplateBytesDeltaInTx ownerId addedBytes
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
                    "SELECT name, title_template, body_template, folder, tags_json, created_at\
                    \ FROM document_templates WHERE id = ? AND owner_id = ?"
                    (toText tplId, toText ownerId)
                    :: StorageTx 'ReadWrite (Maybe ExistingTemplateUsageRow)
                case mExisting of
                    Nothing -> txThrowError (TemplateNotFound tplId)
                    Just existing -> do
                        createdAt <- txLiftEither (unixMicrosToUtcTime existing.createdAt)
                        let updatedAt :: UTCTime
                            updatedAt = truncateToMicros now

                            updatedAtUs :: Int64
                            updatedAtUs = utcTimeToUnixMicros updatedAt

                            tagsJsonText :: Text
                            tagsJsonText = encodeTagsJson req.reqTplTags

                            mFolderTxt :: Maybe Text
                            mFolderTxt = fmap toText req.reqTplFolder

                            oldBytes :: Int64
                            oldBytes = templateContentBytes
                                existing.name
                                existing.titleTemplate
                                existing.bodyTemplate
                                existing.folder
                                existing.tagsJson

                            newBytes :: Int64
                            newBytes = templateContentBytes
                                (toText req.reqTplName)
                                (toText req.reqTplTitleTemplate)
                                (toText req.reqTplBodyTemplate)
                                mFolderTxt
                                tagsJsonText

                            deltaBytes :: Int64
                            deltaBytes = newBytes - oldBytes
                        checkTemplateQuotaWithTrashPurge handle ownerId now deltaBytes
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
                              ( mFolderTxt
                              , tagsJsonText
                              , updatedAtUs
                              , toText tplId
                              , toText ownerId
                              )
                            )
                        applyTemplateBytesDeltaInTx ownerId deltaBytes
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

-- | 指定ユーザー所有のテンプレートを削除し、@user_storage_usage.templates_bytes@ を減算する。
deleteUserTemplate ::
       StorageHandle
    -> UserId
    -> TemplateId
    -> IO (Either StorageError ())
deleteUserTemplate handle ownerId tplId =
    runImmediateTx handle $ do
        mExisting <- txQueryOptional
            ("document_templates primary key: " <> toText tplId)
            "SELECT name, title_template, body_template, folder, tags_json, created_at\
            \ FROM document_templates WHERE id = ? AND owner_id = ?"
            (toText tplId, toText ownerId)
            :: StorageTx 'ReadWrite (Maybe ExistingTemplateUsageRow)
        case mExisting of
            Nothing -> txThrowError (TemplateNotFound tplId)
            Just existing -> do
                let oldBytes :: Int64
                    oldBytes = templateContentBytes
                        existing.name
                        existing.titleTemplate
                        existing.bodyTemplate
                        existing.folder
                        existing.tagsJson
                txExecute
                    "DELETE FROM document_templates WHERE id = ? AND owner_id = ?"
                    (toText tplId, toText ownerId)
                applyTemplateBytesDeltaInTx ownerId (negate oldBytes)

-- | フォルダ一括リネーム時に、同一ユーザー所有テンプレートの @folder@ 参照と @templates_bytes@ を連動更新する。
cascadeRenameFolderInTemplatesInTx ::
       UserId
    -> Text
    -> Text
    -> StorageTx 'ReadWrite ()
cascadeRenameFolderInTemplatesInTx ownerId fromTxt toTxt = do
    let lowerBound :: Text
        lowerBound = fromTxt <> "/"

        upperBound :: Text
        upperBound = fromTxt <> "0"
    rows <- txQuery
        "SELECT id, folder\
        \ FROM document_templates\
        \ WHERE owner_id = ?\
        \   AND (folder = ? OR (folder >= ? AND folder < ?))"
        (toText ownerId, fromTxt, lowerBound, upperBound)
        :: StorageTx 'ReadWrite [TemplateFolderRow]
    validatedUpdates <- txLiftEither (traverse buildValidatedUpdate rows)
    deltaBytes <- foldM applyUpdate 0 validatedUpdates
    applyTemplateBytesDeltaInTx ownerId deltaBytes
  where
    buildValidatedUpdate :: TemplateFolderRow -> Either StorageError (Text, Text, Text)
    buildValidatedUpdate row =
        let nextPath :: Text
            nextPath
                | row.folder == fromTxt = toTxt
                | otherwise             = toTxt <> Txt.drop (Txt.length fromTxt) row.folder
        in  case mkFolderPath nextPath of
                Left vErr -> Left (StorageValidationError vErr)
                Right _   -> Right (row.tplId, row.folder, nextPath)

    applyUpdate :: Int64 -> (Text, Text, Text) -> StorageTx 'ReadWrite Int64
    applyUpdate !accDelta (tid, oldFolder, newFolder) = do
        txExecute
            "UPDATE document_templates SET folder = ? WHERE id = ? AND owner_id = ?"
            (newFolder, tid, toText ownerId)
        pure (accDelta + utf8ByteLen newFolder - utf8ByteLen oldFolder)

-- | フォルダ削除時に、同一ユーザー所有テンプレートの該当フォルダ／配下参照を @NULL@ へクリアし @templates_bytes@ を減算する。
cascadeClearFolderInTemplatesInTx ::
       UserId
    -> Text
    -> StorageTx 'ReadWrite ()
cascadeClearFolderInTemplatesInTx ownerId folderTxt = do
    let lowerBound :: Text
        lowerBound = folderTxt <> "/"

        upperBound :: Text
        upperBound = folderTxt <> "0"
    sumRows <- txQuery
        "SELECT COALESCE(SUM(LENGTH(CAST(folder AS BLOB))), 0)\
        \ FROM document_templates\
        \ WHERE owner_id = ?\
        \   AND (folder = ? OR (folder >= ? AND folder < ?))"
        (toText ownerId, folderTxt, lowerBound, upperBound)
        :: StorageTx 'ReadWrite [Only Int64]
    let freedBytes :: Int64
        freedBytes = case sumRows of
            [Only b] -> b
            _        -> 0
    when (freedBytes > 0) $ do
        txExecute
            "UPDATE document_templates\
            \ SET folder = NULL\
            \ WHERE owner_id = ?\
            \   AND (folder = ? OR (folder >= ? AND folder < ?))"
            (toText ownerId, folderTxt, lowerBound, upperBound)
        applyTemplateBytesDeltaInTx ownerId (negate freedBytes)

-- | タグ一括リネーム時に、同一ユーザー所有テンプレートの @tags_json@ と @templates_bytes@ を連動更新する。
cascadeRenameTagInTemplatesInTx ::
       UserId
    -> Tag
    -> Tag
    -> StorageTx 'ReadWrite ()
cascadeRenameTagInTemplatesInTx ownerId fromTag toTag =
    cascadeTransformTemplateTagsInTx ownerId rewriteTag
  where
    rewriteTag :: [Tag] -> Maybe [Tag]
    rewriteTag tags
        | fromTag `elem` tags = Just (map (\ t -> if t == fromTag then toTag else t) tags)
        | otherwise           = Nothing

-- | タグ一括削除時に、同一ユーザー所有テンプレートの @tags_json@ と @templates_bytes@ を連動更新する。
cascadeDeleteTagInTemplatesInTx ::
       UserId
    -> Tag
    -> StorageTx 'ReadWrite ()
cascadeDeleteTagInTemplatesInTx ownerId targetTag =
    cascadeTransformTemplateTagsInTx ownerId removeTag
  where
    removeTag :: [Tag] -> Maybe [Tag]
    removeTag tags
        | targetTag `elem` tags = Just (filter (/= targetTag) tags)
        | otherwise             = Nothing

cascadeTransformTemplateTagsInTx ::
       UserId
    -> ([Tag] -> Maybe [Tag])
    -> StorageTx 'ReadWrite ()
cascadeTransformTemplateTagsInTx ownerId transformTags = do
    rows <- txQuery
        "SELECT id, tags_json FROM document_templates WHERE owner_id = ?"
        (Only (toText ownerId))
        :: StorageTx 'ReadWrite [TemplateTagsRow]
    deltaBytes <- foldM stepRow 0 rows
    applyTemplateBytesDeltaInTx ownerId deltaBytes
  where
    stepRow :: Int64 -> TemplateTagsRow -> StorageTx 'ReadWrite Int64
    stepRow !accDelta row = do
        tagSet <- txLiftEither (decodeTagsJson row.tagsJson)
        case transformTags (tagSetToList tagSet) of
            Nothing -> pure accDelta
            Just nextTags -> do
                nextTagSet <- txLiftEither (mapValidationToCorrupted "tags_json" (mkTagSet nextTags))
                let nextJson :: Text
                    nextJson = encodeTagsJson nextTagSet
                txExecute
                    "UPDATE document_templates SET tags_json = ? WHERE id = ? AND owner_id = ?"
                    (nextJson, row.tplId, toText ownerId)
                pure (accDelta + utf8ByteLen nextJson - utf8ByteLen row.tagsJson)

checkTemplateQuotaWithTrashPurge ::
       StorageHandle
    -> UserId
    -> UTCTime
    -> Int64
    -> StorageTx 'ReadWrite ()
checkTemplateQuotaWithTrashPurge handle ownerId now deltaBytes =
    checkStorageDeltaQuotaInTx handle.quotas ownerId deltaBytes
        `catchError` \ err -> case err of
            UserQuotaExceeded QuotaTotalStorageBytes{} | deltaBytes > 0 -> do
                purgedCnt <- purgeExpiredTrashIfConfiguredInTx ownerId now
                if purgedCnt > 0
                    then checkStorageDeltaQuotaInTx handle.quotas ownerId deltaBytes
                    else txThrowError err
            _ -> txThrowError err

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
    tplCreatedAt <- unixMicrosToUtcTime row.createdAt
    tplUpdatedAt <- unixMicrosToUtcTime row.updatedAt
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
