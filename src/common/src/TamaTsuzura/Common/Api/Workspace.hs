{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | CGI ラウンドトリップ最適化 API (@GET /api/workspace/bootstrap@, @POST /api/documents/batch-fetch@)
-- のリクエスト・レスポンス DTO (M77 RF-API-04)。
module TamaTsuzura.Common.Api.Workspace
    ( -- * ワークスペース統合ブートストラップ DTO
      BootstrapSection(..)
    , allBootstrapSections
    , parseBootstrapSection
    , parseBootstrapIncludeParam
    , WorkspaceBootstrapResponse(..)
    , emptyWorkspaceBootstrapResponse
      -- * 文書一括取得 DTO
    , BatchFetchDocumentsRequest(..)
    , validateBatchFetchDocumentsRequest
    , BatchFetchDocumentsResponse(..)
    ) where

import           Data.Aeson                      (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                      as Aeson
import           Data.Aeson.Types                (Pair)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Common.Api.Documents
    ( DocumentListResponse
    , FolderListResponse
    , TagListResponse
    )
import           TamaTsuzura.Common.Auth         (StorageUsageResponse)
import           TamaTsuzura.Common.Document     (Document, DocumentId)
import           TamaTsuzura.Common.Preferences
    ( CursorPositionsResponse
    , UserPreferencesResponse
    )
import           TamaTsuzura.Common.Template     (TemplateListResponse)
import           TamaTsuzura.Common.ToText       (ToText(..))
import           TamaTsuzura.Common.Util         (dedupPreserveOrder)
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    , maxBatchFetchDocumentIds
    )

-- | @GET /api/workspace/bootstrap?include=...@ で指定可能な取得セクション種別。
data BootstrapSection
    = BootstrapDocuments
      -- ^ 文書サマリ一覧 (@documents@)
    | BootstrapTags
      -- ^ タグ一覧 (@tags@)
    | BootstrapFolders
      -- ^ フォルダ一覧 (@folders@)
    | BootstrapTemplates
      -- ^ 文書テンプレート一覧 (@templates@)
    | BootstrapPreferences
      -- ^ ユーザー同期設定 (@preferences@)
    | BootstrapCursors
      -- ^ 文書別カーソル位置一覧 (@cursors@)
    | BootstrapStorageUsage
      -- ^ ストレージ使用量・クォータ・ゴミ箱保持設定 (@storage_usage@)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText BootstrapSection where
    toText BootstrapDocuments    = "documents"
    toText BootstrapTags         = "tags"
    toText BootstrapFolders      = "folders"
    toText BootstrapTemplates    = "templates"
    toText BootstrapPreferences  = "preferences"
    toText BootstrapCursors      = "cursors"
    toText BootstrapStorageUsage = "storage_usage"

instance Show BootstrapSection where
    show = Txt.unpack . toText

instance ToJSON BootstrapSection where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON BootstrapSection where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack . toText) pure (parseBootstrapSection raw)

-- | @include@ 省略時の既定セクション集合 (全 7 セクション)。
allBootstrapSections :: Set BootstrapSection
allBootstrapSections = Set.fromList [minBound .. maxBound]

-- | 単一セクション識別子文字列から 'BootstrapSection' を解釈する。
parseBootstrapSection :: Text -> Either ValidationError BootstrapSection
parseBootstrapSection "documents"     = Right BootstrapDocuments
parseBootstrapSection "tags"          = Right BootstrapTags
parseBootstrapSection "folders"       = Right BootstrapFolders
parseBootstrapSection "templates"     = Right BootstrapTemplates
parseBootstrapSection "preferences"   = Right BootstrapPreferences
parseBootstrapSection "cursors"       = Right BootstrapCursors
parseBootstrapSection "storage_usage" = Right BootstrapStorageUsage
parseBootstrapSection raw             = Left (QueryValError (InvalidBootstrapInclude raw))

-- | カンマ区切りの @include@ クエリパラメータ文字列を検証し、重複除去済みの 'Set BootstrapSection' を返す。
-- 空文字列や空トークン、未知のセクション名が含まれる場合は 'QueryValError' を返す。
parseBootstrapIncludeParam :: Text -> Either ValidationError (Set BootstrapSection)
parseBootstrapIncludeParam raw
    | Txt.null (Txt.strip raw) = Left (QueryValError EmptyBootstrapInclude)
    | otherwise = do
        sections <- traverse (parseBootstrapSection . Txt.strip) (Txt.splitOn "," raw)
        Right (Set.fromList sections)

-- | @GET /api/workspace/bootstrap@ の統合レスポンス DTO。
-- @include@ に含まれないセクションは 'Nothing' とし、JSON キー自体を省略して転送量を最小化する。
data WorkspaceBootstrapResponse = WorkspaceBootstrapResponse
    { documents    :: !(Maybe DocumentListResponse)
      -- ^ 文書サマリ一覧 (@include@ に @documents@ 指定時)
    , tags         :: !(Maybe TagListResponse)
      -- ^ タグ一覧 (@include@ に @tags@ 指定時)
    , folders      :: !(Maybe FolderListResponse)
      -- ^ フォルダ一覧 (@include@ に @folders@ 指定時)
    , templates    :: !(Maybe TemplateListResponse)
      -- ^ 文書テンプレート一覧 (@include@ に @templates@ 指定時)
    , preferences  :: !(Maybe UserPreferencesResponse)
      -- ^ ユーザー同期設定 (@include@ に @preferences@ 指定時)
    , cursors      :: !(Maybe CursorPositionsResponse)
      -- ^ 文書別カーソル位置一覧 (@include@ に @cursors@ 指定時)
    , storageUsage :: !(Maybe StorageUsageResponse)
      -- ^ ストレージ使用量サマリ (@include@ に @storage_usage@ 指定時)
    } deriving (Eq, Show)

-- | 全セクション未設定の空 'WorkspaceBootstrapResponse'。
emptyWorkspaceBootstrapResponse :: WorkspaceBootstrapResponse
emptyWorkspaceBootstrapResponse = WorkspaceBootstrapResponse
    { documents    = Nothing
    , tags         = Nothing
    , folders      = Nothing
    , templates    = Nothing
    , preferences  = Nothing
    , cursors      = Nothing
    , storageUsage = Nothing
    }

instance ToJSON WorkspaceBootstrapResponse where
    toJSON res = Aeson.object $
        concat
            [ optPair "documents"     res.documents
            , optPair "tags"          res.tags
            , optPair "folders"       res.folders
            , optPair "templates"     res.templates
            , optPair "preferences"   res.preferences
            , optPair "cursors"       res.cursors
            , optPair "storage_usage" res.storageUsage
            ]
      where
        optPair :: ToJSON a => Aeson.Key -> Maybe a -> [Pair]
        optPair _ Nothing  = []
        optPair k (Just v) = [k Aeson..= v]

    toEncoding res = Aeson.pairs
        (  maybe mempty ("documents"     Aeson..=) res.documents
        <> maybe mempty ("tags"          Aeson..=) res.tags
        <> maybe mempty ("folders"       Aeson..=) res.folders
        <> maybe mempty ("templates"     Aeson..=) res.templates
        <> maybe mempty ("preferences"   Aeson..=) res.preferences
        <> maybe mempty ("cursors"       Aeson..=) res.cursors
        <> maybe mempty ("storage_usage" Aeson..=) res.storageUsage
        )

instance FromJSON WorkspaceBootstrapResponse where
    parseJSON = Aeson.withObject "WorkspaceBootstrapResponse" $ \ obj ->
        WorkspaceBootstrapResponse
            <$> obj Aeson..:? "documents"
            <*> obj Aeson..:? "tags"
            <*> obj Aeson..:? "folders"
            <*> obj Aeson..:? "templates"
            <*> obj Aeson..:? "preferences"
            <*> obj Aeson..:? "cursors"
            <*> obj Aeson..:? "storage_usage"

-- | 文書一括取得 API (@POST /api/documents/batch-fetch@) のリクエスト DTO (M77 RF-API-04)。
newtype BatchFetchDocumentsRequest = BatchFetchDocumentsRequest
    { documentIds :: [DocumentId]
      -- ^ 一括取得対象の文書 ID 一覧 (1〜'maxBatchFetchDocumentIds' 件、検証時に順序維持で重複除去)
    } deriving (Eq, Show)

instance ToJSON BatchFetchDocumentsRequest where
    toJSON req = Aeson.object
        [ "document_ids" Aeson..= req.documentIds
        ]

    toEncoding req = Aeson.pairs
        ("document_ids" Aeson..= req.documentIds)

instance FromJSON BatchFetchDocumentsRequest where
    parseJSON = Aeson.withObject "BatchFetchDocumentsRequest" $ \ obj ->
        BatchFetchDocumentsRequest <$> obj Aeson..: "document_ids"

-- | 'BatchFetchDocumentsRequest' の件数下限・上限 ('maxBatchFetchDocumentIds') を検証し、
-- 順序を維持して重複を除去する。
validateBatchFetchDocumentsRequest ::
       BatchFetchDocumentsRequest
    -> Either ValidationError BatchFetchDocumentsRequest
validateBatchFetchDocumentsRequest req
    | rawCount == 0 =
        Left (QueryValError EmptyBatchDocuments)
    | rawCount > maxBatchFetchDocumentIds =
        Left (QueryValError (TooManyBatchDocuments rawCount maxBatchFetchDocumentIds))
    | otherwise =
        Right BatchFetchDocumentsRequest
            { documentIds = dedupPreserveOrder req.documentIds
            }
  where
    rawCount :: Int
    rawCount = length req.documentIds

-- | 文書一括取得 API (@POST /api/documents/batch-fetch@) のレスポンス DTO (M77 RF-API-04)。
-- 1 レスポンスあたりの累積本文バイト上限 ('maxBatchFetchResponseBytes') に達した場合は
-- 残余 ID を @truncated_ids@ に返し、クライアントが次バッチで継続取得できるようにする。
data BatchFetchDocumentsResponse = BatchFetchDocumentsResponse
    { documents    :: ![Document]
      -- ^ 取得に成功した文書詳細一覧 (要求順序を維持)
    , missingIds   :: ![DocumentId]
      -- ^ 未存在または他ユーザー所有のため取得できなかった文書 ID 一覧
    , truncatedIds :: ![DocumentId]
      -- ^ 累積レスポンスバイト上限に達したため今回見送られた残余文書 ID 一覧
    } deriving (Eq, Show)

instance ToJSON BatchFetchDocumentsResponse where
    toJSON res = Aeson.object
        [ "documents"     Aeson..= res.documents
        , "missing_ids"   Aeson..= res.missingIds
        , "truncated_ids" Aeson..= res.truncatedIds
        ]

    toEncoding res = Aeson.pairs
        (  "documents"     Aeson..= res.documents
        <> "missing_ids"   Aeson..= res.missingIds
        <> "truncated_ids" Aeson..= res.truncatedIds
        )

instance FromJSON BatchFetchDocumentsResponse where
    parseJSON = Aeson.withObject "BatchFetchDocumentsResponse" $ \ obj ->
        BatchFetchDocumentsResponse
            <$> obj Aeson..:  "documents"
            <*> obj Aeson..:! "missing_ids"   Aeson..!= []
            <*> obj Aeson..:! "truncated_ids" Aeson..!= []
