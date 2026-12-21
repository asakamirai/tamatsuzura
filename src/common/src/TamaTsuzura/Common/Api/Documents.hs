{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書 CRUD およびタグ／フォルダ一覧 API のリクエスト・レスポンス DTO。
module TamaTsuzura.Common.Api.Documents
    ( CreateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , validateCreateDocumentRequest
    , UpdateDocumentRequest(..)
    , validateUpdateDocumentRequest
    , UpdateDocumentPinRequest(..)
    , DocumentListResponse(..)
    , mkDocumentListResponse
    , TagCountEntry(..)
    , TagListResponse(..)
    , tagListTags
    , emptyTagListResponse
    , mkSimpleTagListResponse
    , FolderCountEntry(..)
    , FolderListResponse(..)
    , folderListFolders
    , emptyFolderListResponse
    , mkSimpleFolderListResponse
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import           Data.Map.Strict               (Map)
import qualified Data.Map.Strict               as Map
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           GHC.Records                   (HasField(..))
import           TamaTsuzura.Common.Api.Query  (ListCursor)
import           TamaTsuzura.Common.Document
    ( DocumentBody
    , DocumentFormat
    , DocumentId
    , DocumentSummary
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , defaultDocumentFormat
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Quantity
    ( NonNegativeInt
    , clampNonNegativeInt
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( RevisionNote
    , SnapshotLabel
    )
import           TamaTsuzura.Common.Search     (SearchMatchInfo)
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Util       (showInt)
import           TamaTsuzura.Common.Validation (ValidationError)

-- | 文書新規作成 API (@POST /api/documents@) のリクエスト DTO。
-- モバイルからの即時メモ作成を容易にするため、JSON 受信時は全フィールド省略可能とし安全な既定値を補う。
data CreateDocumentRequest = CreateDocumentRequest
    { title         :: !DocumentTitle
      -- ^ 文書タイトル (省略時は空タイトル)
    , body          :: !DocumentBody
      -- ^ 文書本文 (省略時は空本文)
    , format        :: !DocumentFormat
      -- ^ 文書フォーマット (省略時は 'FormatMarkdown')
    , folder        :: !(Maybe FolderPath)
      -- ^ 所属フォルダパス (省略時または @null@ はルート)
    , tags          :: !TagSet
      -- ^ 付与タグ集合 (省略時は空集合)
    , isPinned      :: !Bool
      -- ^ 作成時のピン留め状態 (省略時は 'False')
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 初版 (r1) へ付与する任意メモ (省略時または @null@ は未設定)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 初版 (r1) へ付与する名前付きスナップショットラベル (省略時または @null@ は未設定)
    } deriving (Eq, Show)

instance ToText CreateDocumentRequest where
    toText req = "CreateDocument(" <> toText req.title <> ", " <> toText req.format <> ")"

-- | 空の Markdown 文書をルートに作成するための既定リクエスト。
defaultCreateDocumentRequest :: CreateDocumentRequest
defaultCreateDocumentRequest = CreateDocumentRequest
    { title         = emptyDocumentTitle
    , body          = emptyDocumentBody
    , format        = defaultDocumentFormat
    , folder        = Nothing
    , tags          = emptyTagSet
    , isPinned      = False
    , revisionNote  = Nothing
    , snapshotLabel = Nothing
    }

instance ToJSON CreateDocumentRequest where
    toJSON req = Aeson.object $
        [ "title"     Aeson..= req.title
        , "body"      Aeson..= req.body
        , "format"    Aeson..= req.format
        , "folder"    Aeson..= req.folder
        , "tags"      Aeson..= req.tags
        , "is_pinned" Aeson..= req.isPinned
        ] <> revisionNotePair <> snapshotLabelPair
      where
        revisionNotePair :: [Pair]
        revisionNotePair = case req.revisionNote of
            Nothing -> []
            Just n  -> ["revision_note" Aeson..= n]

        snapshotLabelPair :: [Pair]
        snapshotLabelPair = case req.snapshotLabel of
            Nothing -> []
            Just l  -> ["snapshot_label" Aeson..= l]

    toEncoding req = Aeson.pairs
        (  "title"     Aeson..= req.title
        <> "body"      Aeson..= req.body
        <> "format"    Aeson..= req.format
        <> "folder"    Aeson..= req.folder
        <> "tags"      Aeson..= req.tags
        <> "is_pinned" Aeson..= req.isPinned
        <> maybe mempty ("revision_note" Aeson..=) req.revisionNote
        <> maybe mempty ("snapshot_label" Aeson..=) req.snapshotLabel
        )

instance FromJSON CreateDocumentRequest where
    parseJSON = Aeson.withObject "CreateDocumentRequest" $ \ obj ->
        CreateDocumentRequest
            <$> obj Aeson..:! "title"     Aeson..!= emptyDocumentTitle
            <*> obj Aeson..:! "body"      Aeson..!= emptyDocumentBody
            <*> obj Aeson..:! "format"    Aeson..!= defaultDocumentFormat
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"      Aeson..!= emptyTagSet
            <*> obj Aeson..:! "is_pinned" Aeson..!= False
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 新規作成リクエストの追加ドメイン制約 (本文バイト長上限) を検証する。
validateCreateDocumentRequest :: CreateDocumentRequest -> Either ValidationError CreateDocumentRequest
validateCreateDocumentRequest req = do
    _ <- validateDocumentBody req.body
    Right req

-- | 文書更新 API (@PUT /api/documents/{id}@) のリクエスト DTO。
-- PUT による全体置換の意図せぬフィールド消失を防ぐため、@title@・@body@・@format@・@tags@ を必須とする。
-- @isPinned@ は後方互換性とサイドバー独立ピン操作との競合防止のため任意 (@Nothing@ で既存値を維持) とする。
-- @baseRevision@ を指定した場合はサーバ側の最新リビジョン番号と照合し、不一致時は 409 Conflict を返却する
-- (省略または @null@ の場合は楽観的排他チェックを行わず上書きする)。
-- @baseUpdatedAt@ を指定した場合はサーバ側の最新更新日時 (@updated_at@) とも照合し、
-- リビジョン番号が変わらないフォルダ・タグのみ更新による他端末変更のサイレント巻き戻りを防止する。
data UpdateDocumentRequest = UpdateDocumentRequest
    { title         :: !DocumentTitle
      -- ^ 更新後タイトル (空文字可)
    , body          :: !DocumentBody
      -- ^ 更新後本文 (UTF-8)
    , format        :: !DocumentFormat
      -- ^ 更新後フォーマット種別
    , folder        :: !(Maybe FolderPath)
      -- ^ 更新後フォルダパス (@null@ または省略時はルートへ移動)
    , tags          :: !TagSet
      -- ^ 更新後タグ集合
    , isPinned      :: !(Maybe Bool)
      -- ^ 更新後ピン留め状態 (省略または @null@ の場合は既存のピン留め状態を維持)
    , baseRevision  :: !(Maybe RevisionNumber)
      -- ^ 楽観的排他制御用の期待リビジョン番号 (任意)
    , baseUpdatedAt :: !(Maybe UTCTime)
      -- ^ 楽観的排他制御用の期待更新日時 (任意、メタデータのみ更新の競合検出用)
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 新規リビジョン作成時に付与する任意メモ (内容変化がない場合は無視される)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 新規リビジョン作成時に付与する名前付きスナップショットラベル (内容変化がない場合は無視される)
    } deriving (Eq, Show)

instance ToText UpdateDocumentRequest where
    toText req = "UpdateDocument(" <> toText req.title <> ", " <> toText req.format <> ")"

instance ToJSON UpdateDocumentRequest where
    toJSON req = Aeson.object $
        [ "title"  Aeson..= req.title
        , "body"   Aeson..= req.body
        , "format" Aeson..= req.format
        , "folder" Aeson..= req.folder
        , "tags"   Aeson..= req.tags
        ] <> isPinnedPair <> baseRevisionPair <> baseUpdatedAtPair <> revisionNotePair <> snapshotLabelPair
      where
        isPinnedPair :: [Pair]
        isPinnedPair = case req.isPinned of
            Nothing -> []
            Just b  -> ["is_pinned" Aeson..= b]

        baseRevisionPair :: [Pair]
        baseRevisionPair = case req.baseRevision of
            Nothing  -> []
            Just rev -> ["base_revision" Aeson..= rev]

        baseUpdatedAtPair :: [Pair]
        baseUpdatedAtPair = case req.baseUpdatedAt of
            Nothing -> []
            Just ts -> ["base_updated_at" Aeson..= ts]

        revisionNotePair :: [Pair]
        revisionNotePair = case req.revisionNote of
            Nothing -> []
            Just n  -> ["revision_note" Aeson..= n]

        snapshotLabelPair :: [Pair]
        snapshotLabelPair = case req.snapshotLabel of
            Nothing -> []
            Just l  -> ["snapshot_label" Aeson..= l]

    toEncoding req = Aeson.pairs
        (  "title"  Aeson..= req.title
        <> "body"   Aeson..= req.body
        <> "format" Aeson..= req.format
        <> "folder" Aeson..= req.folder
        <> "tags"   Aeson..= req.tags
        <> maybe mempty ("is_pinned" Aeson..=) req.isPinned
        <> maybe mempty ("base_revision" Aeson..=) req.baseRevision
        <> maybe mempty ("base_updated_at" Aeson..=) req.baseUpdatedAt
        <> maybe mempty ("revision_note" Aeson..=) req.revisionNote
        <> maybe mempty ("snapshot_label" Aeson..=) req.snapshotLabel
        )

instance FromJSON UpdateDocumentRequest where
    parseJSON = Aeson.withObject "UpdateDocumentRequest" $ \ obj ->
        UpdateDocumentRequest
            <$> obj Aeson..:  "title"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "is_pinned"
            <*> obj Aeson..:? "base_revision"
            <*> obj Aeson..:? "base_updated_at"
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 更新リクエストの追加ドメイン制約 (本文バイト長上限) を検証する。
validateUpdateDocumentRequest :: UpdateDocumentRequest -> Either ValidationError UpdateDocumentRequest
validateUpdateDocumentRequest req = do
    _ <- validateDocumentBody req.body
    Right req

-- | 軽量ピン留め切替 API (@PUT /api/documents/{id}/pin@) のリクエスト DTO。
-- 本文全再送やリビジョン・@updated_at@ 変更を行わずにピン留め状態のみを切り替える。
newtype UpdateDocumentPinRequest = UpdateDocumentPinRequest
    { isPinned :: Bool
      -- ^ 設定するピン留め状態 (@True@: ピン留め、@False@: 解除)
    } deriving (Eq, Show)

instance ToJSON UpdateDocumentPinRequest where
    toJSON req = Aeson.object
        [ "is_pinned" Aeson..= req.isPinned
        ]

    toEncoding req = Aeson.pairs
        ("is_pinned" Aeson..= req.isPinned)

instance FromJSON UpdateDocumentPinRequest where
    parseJSON = Aeson.withObject "UpdateDocumentPinRequest" $ \ obj ->
        UpdateDocumentPinRequest <$> obj Aeson..: "is_pinned"

-- | 文書一覧 API (@GET /api/documents@) のレスポンス DTO。
-- 将来のページネーション拡張に備え、裸の配列ではなくメタデータを含むオブジェクト形式で返す。
data DocumentListResponse = DocumentListResponse
    { documents     :: ![DocumentSummary]
      -- ^ 条件に一致した文書サマリ一覧 (指定ソート順・ピン留め先頭優先)
    , total         :: !NonNegativeInt
      -- ^ @limit@ / @offset@ / @cursor@ 適用前の総一致件数 (0 以上)
    , searchMatches :: !(Map DocumentId SearchMatchInfo)
      -- ^ 検索クエリ (@q@) 指定時の文書別本文一致スニペット・一致件数・先頭ヒット行 (非検索時は空マップ)
    , nextCursor    :: !(Maybe ListCursor)
      -- ^ 次ページが存在する場合の不透明キーセットカーソル (最終ページでは 'Nothing')
    } deriving (Eq, Show)

-- | スニペット情報・次ページカーソルなしの標準 'DocumentListResponse' を構築するヘルパ。
mkDocumentListResponse :: [DocumentSummary] -> Int -> DocumentListResponse
mkDocumentListResponse docs tot = DocumentListResponse
    { documents     = docs
    , total         = clampNonNegativeInt tot
    , searchMatches = Map.empty
    , nextCursor    = Nothing
    }

instance ToText DocumentListResponse where
    toText res =
        "DocumentListResponse(count="
            <> showInt (length res.documents)
            <> ", total="
            <> toText res.total
            <> ")"

instance ToJSON DocumentListResponse where
    toJSON res = Aeson.object $
        [ "documents" Aeson..= res.documents
        , "total"     Aeson..= res.total
        ]
            <> [ "search_matches" Aeson..= res.searchMatches | not (Map.null res.searchMatches) ]
            <> [ "next_cursor"    Aeson..= cur               | Just cur <- [res.nextCursor] ]

    toEncoding res = Aeson.pairs
        (  "documents" Aeson..= res.documents
        <> "total"     Aeson..= res.total
        <> (if Map.null res.searchMatches
                then mempty
                else "search_matches" Aeson..= res.searchMatches)
        <> maybe mempty ("next_cursor" Aeson..=) res.nextCursor
        )

instance FromJSON DocumentListResponse where
    parseJSON = Aeson.withObject "DocumentListResponse" $ \ obj ->
        DocumentListResponse
            <$> obj Aeson..:  "documents"
            <*> obj Aeson..:  "total"
            <*> obj Aeson..:! "search_matches" Aeson..!= Map.empty
            <*> obj Aeson..:? "next_cursor"

-- | タグごとの所属文書件数エントリ (M66)。
data TagCountEntry = TagCountEntry
    { tag   :: !Tag
      -- ^ 正規化済みタグ名
    , count :: !NonNegativeInt
      -- ^ 対象ステータスで当該タグが付与されている文書件数 (0 以上、サーバ応答では 1 以上)
    } deriving (Eq, Show)

instance ToJSON TagCountEntry where
    toJSON entry = Aeson.object
        [ "tag"   Aeson..= entry.tag
        , "count" Aeson..= entry.count
        ]

    toEncoding entry = Aeson.pairs
        (  "tag"   Aeson..= entry.tag
        <> "count" Aeson..= entry.count
        )

instance FromJSON TagCountEntry where
    parseJSON = Aeson.withObject "TagCountEntry" $ \ obj ->
        TagCountEntry
            <$> obj Aeson..: "tag"
            <*> obj Aeson..: "count"

-- | タグ一覧 API (@GET /api/tags@) のレスポンス DTO (M80 RF-API-05)。
-- 冗長な @tags@ 配列を廃止し、各タグと所属文書件数の単一配列 @tag_counts@ へ統一する。
-- 'FromJSON' では過渡期互換のため旧形式 (@tags@ のみの JSON) もフォールバック受理する。
newtype TagListResponse = TagListResponse
    { tagCounts :: [TagCountEntry]
      -- ^ 各タグの所属文書件数一覧 (重複なし・昇順)
    } deriving (Eq)

-- | 'TagListResponse' から重複なし・昇順のタグ名一覧を導出する。
tagListTags :: TagListResponse -> [Tag]
tagListTags res = map (.tag) res.tagCounts

instance HasField "tags" TagListResponse [Tag] where
    getField = tagListTags

-- | タグおよび件数がすべて空の 'TagListResponse'。
emptyTagListResponse :: TagListResponse
emptyTagListResponse = TagListResponse
    { tagCounts = []
    }

-- | タグ一覧のみから件数 0 の 'TagListResponse' を構築する (主にテスト・互換用途)。
mkSimpleTagListResponse :: [Tag] -> TagListResponse
mkSimpleTagListResponse ts = TagListResponse
    { tagCounts = map (\ t -> TagCountEntry { tag = t, count = zeroNonNegativeInt }) ts
    }

instance ToText TagListResponse where
    toText res = Txt.intercalate ", " (map toText res.tags)

instance Show TagListResponse where
    show = Txt.unpack . toText

instance ToJSON TagListResponse where
    toJSON res = Aeson.object
        [ "tag_counts" Aeson..= res.tagCounts
        ]

    toEncoding res = Aeson.pairs
        ("tag_counts" Aeson..= res.tagCounts)

instance FromJSON TagListResponse where
    parseJSON = Aeson.withObject "TagListResponse" $ \ obj -> do
        mCounts <- obj Aeson..:! "tag_counts"
        case mCounts of
            Just entries -> pure TagListResponse { tagCounts = entries }
            Nothing      -> mkSimpleTagListResponse <$> obj Aeson..: "tags"

-- | フォルダごとの直接所属文書件数エントリ。
-- 親フォルダ配下の合算件数はクライアント側のフォルダ階層ツリー構築時に集計する。
data FolderCountEntry = FolderCountEntry
    { folder :: !FolderPath
      -- ^ 正規化済みフォルダパス
    , count  :: !NonNegativeInt
      -- ^ 当該フォルダ直下に属する文書件数 (0 以上、サーバ応答では 1 以上)
    } deriving (Eq, Show)

instance ToJSON FolderCountEntry where
    toJSON entry = Aeson.object
        [ "folder" Aeson..= entry.folder
        , "count"  Aeson..= entry.count
        ]

    toEncoding entry = Aeson.pairs
        (  "folder" Aeson..= entry.folder
        <> "count"  Aeson..= entry.count
        )

instance FromJSON FolderCountEntry where
    parseJSON = Aeson.withObject "FolderCountEntry" $ \ obj ->
        FolderCountEntry
            <$> obj Aeson..: "folder"
            <*> obj Aeson..: "count"

-- | フォルダ一覧 API (@GET /api/folders@) のレスポンス DTO (M80 RF-API-05)。
-- 冗長な @folders@ 配列を廃止し、件数付き配列 (@folder_counts@)・ルート未分類件数 (@root_count@)・
-- 総文書件数 (@total_count@) の単一表現へ統一する。
-- 'FromJSON' では過渡期互換のため旧形式 (@folders@ のみの JSON) もフォールバック受理する。
data FolderListResponse = FolderListResponse
    { folderCounts :: ![FolderCountEntry]
      -- ^ 各フォルダ直下に属する文書件数一覧 (重複なし・昇順)
    , rootCount    :: !NonNegativeInt
      -- ^ ルート直下 (未分類: @folder IS NULL@) の文書件数 (0 以上)
    , totalCount   :: !NonNegativeInt
      -- ^ 対象ステータス全体の総文書件数 (0 以上)
    } deriving (Eq)

-- | 'FolderListResponse' から重複なし・昇順のフォルダパス一覧を導出する。
folderListFolders :: FolderListResponse -> [FolderPath]
folderListFolders res = map (.folder) res.folderCounts

instance HasField "folders" FolderListResponse [FolderPath] where
    getField = folderListFolders

-- | フォルダおよび文書件数がすべて空の 'FolderListResponse'。
emptyFolderListResponse :: FolderListResponse
emptyFolderListResponse = FolderListResponse
    { folderCounts = []
    , rootCount    = zeroNonNegativeInt
    , totalCount   = zeroNonNegativeInt
    }

-- | フォルダパス一覧のみから件数 0 の 'FolderListResponse' を構築する (主にテスト・互換用途)。
mkSimpleFolderListResponse :: [FolderPath] -> FolderListResponse
mkSimpleFolderListResponse fps = FolderListResponse
    { folderCounts = map (\ fp -> FolderCountEntry { folder = fp, count = zeroNonNegativeInt }) fps
    , rootCount    = zeroNonNegativeInt
    , totalCount   = zeroNonNegativeInt
    }

instance ToText FolderListResponse where
    toText res = Txt.intercalate ", " (map toText res.folders)

instance Show FolderListResponse where
    show = Txt.unpack . toText

instance ToJSON FolderListResponse where
    toJSON res = Aeson.object
        [ "folder_counts" Aeson..= res.folderCounts
        , "root_count"    Aeson..= res.rootCount
        , "total_count"   Aeson..= res.totalCount
        ]

    toEncoding res = Aeson.pairs
        (  "folder_counts" Aeson..= res.folderCounts
        <> "root_count"    Aeson..= res.rootCount
        <> "total_count"   Aeson..= res.totalCount
        )

instance FromJSON FolderListResponse where
    parseJSON = Aeson.withObject "FolderListResponse" $ \ obj -> do
        mCounts <- obj Aeson..:! "folder_counts"
        entries <- case mCounts of
            Just es -> pure es
            Nothing -> do
                fps <- obj Aeson..: "folders"
                pure (map (\ fp -> FolderCountEntry { folder = fp, count = zeroNonNegativeInt }) fps)
        rCnt <- obj Aeson..:! "root_count"  Aeson..!= zeroNonNegativeInt
        tCnt <- obj Aeson..:! "total_count" Aeson..!= zeroNonNegativeInt
        pure FolderListResponse
            { folderCounts = entries
            , rootCount    = rCnt
            , totalCount   = tCnt
            }
