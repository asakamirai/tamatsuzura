{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書一括操作およびフォルダ／タグ管理 API (M66) のリクエスト・レスポンス DTO。
module TamaTsuzura.Common.Api.Organize
    ( DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , validateDocumentBatchRequest
    , DocumentBatchResponse(..)
    , batchAffectedCount
    , RenameFolderRequest(..)
    , validateRenameFolderRequest
    , FolderDeleteMode(..)
    , parseFolderDeleteMode
    , DeleteFolderRequest(..)
    , FolderMutationResponse(..)
    , RenameTagRequest(..)
    , validateRenameTagRequest
    , DeleteTagRequest(..)
    , TagMutationResponse(..)
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import qualified Data.Aeson.Types              as AesonTypes
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           GHC.Records                   (HasField(..))
import           TamaTsuzura.Common.Document
    ( DocumentId
    , FolderPath
    , Tag
    , TagSet
    , isDescendantFolderPath
    , tagSetSize
    )
import           TamaTsuzura.Common.Quantity   (NonNegativeInt)
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (dedupPreserveOrder)
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    , maxBatchDocumentIds
    )

-- | 文書一括操作 API (@POST /api/documents/batch@) で実行するアクション種別 (M66)。
data DocumentBatchAction
    = BatchSetFolder !(Maybe FolderPath)
      -- ^ 稼働中文書を指定フォルダへ移動 (@Nothing@ でルート未分類へ移動)
    | BatchAddTags !TagSet
      -- ^ 稼働中文書へ指定タグ群を追加 (既存タグと和集合、上限 'maxTagsPerDocument' 超過時は原子的拒否)
    | BatchRemoveTags !TagSet
      -- ^ 稼働中文書から指定タグ群を削除
    | BatchSetPinned !Bool
      -- ^ 稼働中文書のピン留め状態を一括設定
    | BatchSoftDelete
      -- ^ 稼働中文書を一括でゴミ箱へ移動 (ピン留めも自動解除)
    | BatchRestore
      -- ^ ゴミ箱内文書を一括で稼働状態へ復元
    | BatchPermanentDelete
      -- ^ ゴミ箱内文書を一括で完全削除 (稼働中文書は誤削除防止のためスキップ)
    deriving (Eq, Show)

-- | 文書一括操作 API (@POST /api/documents/batch@) のリクエスト DTO (M66)。
data DocumentBatchRequest = DocumentBatchRequest
    { documentIds :: ![DocumentId]
      -- ^ 操作対象の文書 ID 一覧 (1〜'maxBatchDocumentIds' 件、検証時に順序維持で重複除去)
    , action      :: !DocumentBatchAction
      -- ^ 実行する一括操作
    } deriving (Eq, Show)

instance ToJSON DocumentBatchRequest where
    toJSON req = Aeson.object $
        ("document_ids" Aeson..= req.documentIds) : actionPairs
      where
        actionPairs :: [Pair]
        actionPairs = case req.action of
            BatchSetFolder mFolder ->
                [ "action" Aeson..= ("set_folder" :: Text)
                , "folder" Aeson..= mFolder
                ]
            BatchAddTags ts ->
                [ "action" Aeson..= ("add_tags" :: Text)
                , "tags"   Aeson..= ts
                ]
            BatchRemoveTags ts ->
                [ "action" Aeson..= ("remove_tags" :: Text)
                , "tags"   Aeson..= ts
                ]
            BatchSetPinned pinned ->
                [ "action"    Aeson..= ("set_pinned" :: Text)
                , "is_pinned" Aeson..= pinned
                ]
            BatchSoftDelete ->
                [ "action" Aeson..= ("soft_delete" :: Text) ]
            BatchRestore ->
                [ "action" Aeson..= ("restore" :: Text) ]
            BatchPermanentDelete ->
                [ "action" Aeson..= ("permanent_delete" :: Text) ]

    toEncoding req = Aeson.pairs
        (  "document_ids" Aeson..= req.documentIds
        <> case req.action of
            BatchSetFolder mFolder ->
                "action" Aeson..= ("set_folder" :: Text)
                    <> "folder" Aeson..= mFolder
            BatchAddTags ts ->
                "action" Aeson..= ("add_tags" :: Text)
                    <> "tags" Aeson..= ts
            BatchRemoveTags ts ->
                "action" Aeson..= ("remove_tags" :: Text)
                    <> "tags" Aeson..= ts
            BatchSetPinned pinned ->
                "action" Aeson..= ("set_pinned" :: Text)
                    <> "is_pinned" Aeson..= pinned
            BatchSoftDelete ->
                "action" Aeson..= ("soft_delete" :: Text)
            BatchRestore ->
                "action" Aeson..= ("restore" :: Text)
            BatchPermanentDelete ->
                "action" Aeson..= ("permanent_delete" :: Text)
        )

instance FromJSON DocumentBatchRequest where
    parseJSON = Aeson.withObject "DocumentBatchRequest" $ \ obj -> do
        ids <- obj Aeson..: "document_ids"
        actName <- obj Aeson..: "action" :: AesonTypes.Parser Text
        act <- case actName of
            "set_folder" ->
                BatchSetFolder <$> obj Aeson..:? "folder"
            "add_tags" ->
                BatchAddTags <$> obj Aeson..: "tags"
            "remove_tags" ->
                BatchRemoveTags <$> obj Aeson..: "tags"
            "set_pinned" ->
                BatchSetPinned <$> obj Aeson..: "is_pinned"
            "soft_delete" ->
                pure BatchSoftDelete
            "restore" ->
                pure BatchRestore
            "permanent_delete" ->
                pure BatchPermanentDelete
            other ->
                fail ("Invalid batch action: " <> Txt.unpack other)
        pure DocumentBatchRequest
            { documentIds = ids
            , action      = act
            }

-- | 'DocumentBatchRequest' の件数上限・重複除去・タグ非空制約を検証・正規化する。
validateDocumentBatchRequest :: DocumentBatchRequest -> Either ValidationError DocumentBatchRequest
validateDocumentBatchRequest req
    | rawCount == 0 =
        Left (QueryValError EmptyBatchDocuments)
    | rawCount > maxBatchDocumentIds =
        Left (QueryValError (TooManyBatchDocuments rawCount maxBatchDocumentIds))
    | otherwise = do
        case req.action of
            BatchAddTags ts    | tagSetSize ts == 0 -> Left (QueryValError EmptyBatchTags)
            BatchRemoveTags ts | tagSetSize ts == 0 -> Left (QueryValError EmptyBatchTags)
            _                                       -> Right ()
        Right DocumentBatchRequest
            { documentIds = dedupPreserveOrder req.documentIds
            , action      = req.action
            }
  where
    rawCount :: Int
    rawCount = length req.documentIds

-- | 文書一括操作 API (@POST /api/documents/batch@) のレスポンス DTO (M66)。
-- @affected_count@ は 'affectedIds' の件数から一意に導出され、配列長との不整合を型で排除する。
data DocumentBatchResponse = DocumentBatchResponse
    { affectedIds :: ![DocumentId]
      -- ^ 実際に更新・削除された文書 ID 一覧
    , skippedIds  :: ![DocumentId]
      -- ^ 未存在・他ユーザー所有・対象外ステータスによりスキップされた文書 ID 一覧
    } deriving (Eq, Show)

-- | 一括操作で実際に更新・削除された文書件数 (@length affectedIds@) を導出する。
batchAffectedCount :: DocumentBatchResponse -> Int
batchAffectedCount res = length res.affectedIds

instance HasField "affectedCount" DocumentBatchResponse Int where
    getField = batchAffectedCount

instance ToJSON DocumentBatchResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        , "affected_ids"   Aeson..= res.affectedIds
        , "skipped_ids"    Aeson..= res.skippedIds
        ]

    toEncoding res = Aeson.pairs
        (  "affected_count" Aeson..= res.affectedCount
        <> "affected_ids"   Aeson..= res.affectedIds
        <> "skipped_ids"    Aeson..= res.skippedIds
        )

instance FromJSON DocumentBatchResponse where
    parseJSON = Aeson.withObject "DocumentBatchResponse" $ \ obj -> do
        mCnt <- obj Aeson..:! "affected_count"
        aff  <- obj Aeson..:  "affected_ids"
        skp  <- obj Aeson..:  "skipped_ids"
        case mCnt of
            Just cnt | cnt /= length aff ->
                fail "affected_count must equal length of affected_ids"
            _ -> pure DocumentBatchResponse
                { affectedIds = aff
                , skippedIds  = skp
                }

-- | フォルダ一括リネーム API (@POST /api/folders/rename@) のリクエスト DTO (M66)。
data RenameFolderRequest = RenameFolderRequest
    { fromFolder :: !FolderPath
      -- ^ リネーム元のフォルダパス (配下の子孫フォルダも一括で付け替える)
    , toFolder   :: !FolderPath
      -- ^ リネーム先のフォルダパス (既存フォルダ指定時は統合)
    } deriving (Eq, Show)

instance ToJSON RenameFolderRequest where
    toJSON req = Aeson.object
        [ "from_folder" Aeson..= req.fromFolder
        , "to_folder"   Aeson..= req.toFolder
        ]

    toEncoding req = Aeson.pairs
        (  "from_folder" Aeson..= req.fromFolder
        <> "to_folder"   Aeson..= req.toFolder
        )

instance FromJSON RenameFolderRequest where
    parseJSON = Aeson.withObject "RenameFolderRequest" $ \ obj ->
        RenameFolderRequest
            <$> obj Aeson..: "from_folder"
            <*> obj Aeson..: "to_folder"

-- | 'RenameFolderRequest' が同一パスや自身の配下への移動でないことを検証する。
validateRenameFolderRequest :: RenameFolderRequest -> Either ValidationError RenameFolderRequest
validateRenameFolderRequest req
    | req.fromFolder == req.toFolder =
        Left (QueryValError (FolderRenameSamePath (toText req.fromFolder)))
    | isDescendantFolderPath req.fromFolder req.toFolder =
        Left (QueryValError (FolderRenameIntoDescendant (toText req.fromFolder) (toText req.toFolder)))
    | otherwise =
        Right req

-- | フォルダ削除 API (@POST /api/folders/delete@) の配下文書処理方式 (M66)。
data FolderDeleteMode
    = FolderDeleteMoveToRoot
      -- ^ 配下文書のフォルダ設定を解除 (@folder = NULL@) してルート未分類へ退避
    | FolderDeleteTrashDocuments
      -- ^ 配下の稼働中文書をすべてゴミ箱へ移動 (ピン留めも自動解除)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText FolderDeleteMode where
    toText FolderDeleteMoveToRoot     = "move_to_root"
    toText FolderDeleteTrashDocuments = "trash_documents"

instance Show FolderDeleteMode where
    show = Txt.unpack . toText

instance ToJSON FolderDeleteMode where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON FolderDeleteMode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (parseFolderDeleteMode raw)

-- | 文字列から 'FolderDeleteMode' を解釈する。
parseFolderDeleteMode :: Text -> Either Text FolderDeleteMode
parseFolderDeleteMode "move_to_root"    = Right FolderDeleteMoveToRoot
parseFolderDeleteMode "trash_documents" = Right FolderDeleteTrashDocuments
parseFolderDeleteMode raw               =
    Left ("Invalid folder delete mode: " <> raw <> " (expected \"move_to_root\" or \"trash_documents\")")

-- | フォルダ削除 API (@POST /api/folders/delete@) のリクエスト DTO (M66)。
data DeleteFolderRequest = DeleteFolderRequest
    { folder :: !FolderPath
      -- ^ 削除対象のフォルダパス (配下の子孫フォルダを含む)
    , mode   :: !FolderDeleteMode
      -- ^ 配下文書の処理方式 (@move_to_root@ または @trash_documents@)
    } deriving (Eq, Show)

instance ToJSON DeleteFolderRequest where
    toJSON req = Aeson.object
        [ "folder" Aeson..= req.folder
        , "mode"   Aeson..= req.mode
        ]

    toEncoding req = Aeson.pairs
        (  "folder" Aeson..= req.folder
        <> "mode"   Aeson..= req.mode
        )

instance FromJSON DeleteFolderRequest where
    parseJSON = Aeson.withObject "DeleteFolderRequest" $ \ obj ->
        DeleteFolderRequest
            <$> obj Aeson..: "folder"
            <*> obj Aeson..: "mode"

-- | フォルダ管理更新 API (@POST /api/folders/rename@, @POST /api/folders/delete@) のレスポンス DTO (M66)。
newtype FolderMutationResponse = FolderMutationResponse
    { affectedCount :: NonNegativeInt
      -- ^ 変更された文書件数
    } deriving (Eq, Show)

instance ToJSON FolderMutationResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        ]

    toEncoding res = Aeson.pairs
        ("affected_count" Aeson..= res.affectedCount)

instance FromJSON FolderMutationResponse where
    parseJSON = Aeson.withObject "FolderMutationResponse" $ \ obj ->
        FolderMutationResponse <$> obj Aeson..: "affected_count"

-- | タグ一括リネーム／統合 API (@POST /api/tags/rename@) のリクエスト DTO (M66)。
data RenameTagRequest = RenameTagRequest
    { fromTag :: !Tag
      -- ^ リネーム元のタグ名
    , toTag   :: !Tag
      -- ^ リネーム先のタグ名 (既に付与済みの文書では重複せず統合される)
    } deriving (Eq, Show)

instance ToJSON RenameTagRequest where
    toJSON req = Aeson.object
        [ "from_tag" Aeson..= req.fromTag
        , "to_tag"   Aeson..= req.toTag
        ]

    toEncoding req = Aeson.pairs
        (  "from_tag" Aeson..= req.fromTag
        <> "to_tag"   Aeson..= req.toTag
        )

instance FromJSON RenameTagRequest where
    parseJSON = Aeson.withObject "RenameTagRequest" $ \ obj ->
        RenameTagRequest
            <$> obj Aeson..: "from_tag"
            <*> obj Aeson..: "to_tag"

-- | 'RenameTagRequest' が同一タグ名でないことを検証する。
validateRenameTagRequest :: RenameTagRequest -> Either ValidationError RenameTagRequest
validateRenameTagRequest req
    | req.fromTag == req.toTag = Left (QueryValError (TagRenameSameName (toText req.fromTag)))
    | otherwise                = Right req

-- | タグ一括削除 API (@POST /api/tags/delete@) のリクエスト DTO (M80 RF-API-05)。
-- @POST /api/folders/delete@ と対称なボディ指定とすることで、スラッシュや特殊文字を含むタグも
-- Apache CGI 環境で安全に削除できる。
newtype DeleteTagRequest = DeleteTagRequest
    { tag :: Tag
      -- ^ 削除対象のタグ名
    } deriving (Eq, Show)

instance ToJSON DeleteTagRequest where
    toJSON req = Aeson.object
        [ "tag" Aeson..= req.tag
        ]

    toEncoding req = Aeson.pairs
        ("tag" Aeson..= req.tag)

instance FromJSON DeleteTagRequest where
    parseJSON = Aeson.withObject "DeleteTagRequest" $ \ obj ->
        DeleteTagRequest <$> obj Aeson..: "tag"

-- | タグ管理更新 API (@POST /api/tags/rename@, @POST /api/tags/delete@) のレスポンス DTO (M66 / M80)。
newtype TagMutationResponse = TagMutationResponse
    { affectedCount :: NonNegativeInt
      -- ^ 変更された文書件数
    } deriving (Eq, Show)

instance ToJSON TagMutationResponse where
    toJSON res = Aeson.object
        [ "affected_count" Aeson..= res.affectedCount
        ]

    toEncoding res = Aeson.pairs
        ("affected_count" Aeson..= res.affectedCount)

instance FromJSON TagMutationResponse where
    parseJSON = Aeson.withObject "TagMutationResponse" $ \ obj ->
        TagMutationResponse <$> obj Aeson..: "affected_count"
