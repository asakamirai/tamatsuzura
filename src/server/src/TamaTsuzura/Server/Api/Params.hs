{-# LANGUAGE AllowAmbiguousTypes    #-}
{-# LANGUAGE DataKinds              #-}
{-# LANGUAGE DuplicateRecordFields  #-}
{-# LANGUAGE FlexibleContexts       #-}
{-# LANGUAGE FlexibleInstances      #-}
{-# LANGUAGE FunctionalDependencies #-}
{-# LANGUAGE NoFieldSelectors       #-}
{-# LANGUAGE OverloadedRecordDot    #-}
{-# LANGUAGE OverloadedStrings      #-}
{-# LANGUAGE ScopedTypeVariables    #-}
{-# LANGUAGE TypeApplications       #-}
{-# LANGUAGE TypeFamilies           #-}
{-# LANGUAGE TypeOperators          #-}

-- | Servant のドメイン型付き @Capture@ / @QueryParam@ ラッパ、クエリレコードコンビネータ ('QueryRecord')、
-- および構造化 'ApiError' 変換・パラメータ検証を提供するモジュール (M77 RF-API-03)。
module TamaTsuzura.Server.Api.Params
    ( -- * ドメイン型付き Capture / QueryParam ラッパ
      DocumentIdParam(..)
    , TemplateIdParam(..)
    , SessionIdParam(..)
    , ShareTokenParam(..)
    , RevisionNumberParam(..)
    , TagParam(..)
    , DocumentStatusParam(..)
    , DiffContextParam(..)
      -- * クエリレコードコンビネータ
    , QueryRecord
    , ParseQueryRecord(..)
    , DocumentListQueryTag
    , RevisionListQueryTag
    , CompareRevisionsQueryTag
    , WorkspaceBootstrapQueryTag
    , DocumentStorageUsageQueryTag
      -- * リクエストパラメータ検証型・関数
    , RawDocumentListQuery(..)
    , emptyRawDocumentListQuery
    , parseDocumentListQuery
    , RawRevisionListQuery(..)
    , emptyRawRevisionListQuery
    , RevisionListQuery(..)
    , defaultRevisionListQuery
    , parseRevisionListQuery
    , CompareRevisionsQuery(..)
    , parseCompareRevisionsQuery
    , WorkspaceBootstrapQuery(..)
    , defaultWorkspaceBootstrapQuery
    , parseWorkspaceBootstrapQuery
    , DocumentStorageUsageQuery(..)
    , defaultDocumentStorageUsageQuery
    , parseDocumentStorageUsageQuery
    , parseDiffContextParam
    , parseFoldersStatusQuery
    , parseDocumentIdParam
    , parseTemplateIdParam
    , parseSessionIdParam
    , parseShareTokenParam
    , parseRevisionNumberParam
      -- * タグ付きエラーエンコード・デコードおよび HTTP エラー変換
    , lookupAllUtf8QueryParam
    , encodeTaggedFieldError
    , decodeTaggedFieldError
    , extractAesonErrorField
    , jsonContentType
    , apiErrorHttpStatus
    , apiErrorToServerError
    ) where

import           Data.Aeson                       (encode)
import           Data.Bifunctor                   (first)
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.Kind                        (Type)
import           Data.Maybe                       (isJust)
import           Data.Proxy                       (Proxy(..))
import           Data.Set                         (Set)
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import           Servant
    ( FromHttpApiData(..)
    , HasServer(..)
    , ServerError(..)
    , type (:>)
    )
import           Servant.Server.Internal.Delayed  (addParameterCheck)
import           Servant.Server.Internal.DelayedIO (DelayedIO, delayedFailFatal, withRequest)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , BootstrapSection
    , DocumentListQuery(..)
    , DocumentSortOrder
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , ListCursor
    , ListLimit
    , ListOffset
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode(..)
    , allBootstrapSections
    , defaultDocumentSortOrder
    , defaultDocumentStatusFilter
    , defaultListLimitValue
    , defaultListOffsetValue
    , defaultTagFilterMode
    , mkApiError
    , mkListCursor
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , parseBootstrapIncludeParam
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , parseTagFilterMode
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth          (SessionId, mkSessionId)
import           TamaTsuzura.Common.Diff          (defaultContextLines)
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , FolderPath
    , RevisionNumber
    , Tag
    , mkDocumentId
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSet
    , parseDocumentFormat
    )
import           TamaTsuzura.Common.Share         (ShareToken, mkShareToken)
import           TamaTsuzura.Common.Template      (TemplateId, mkTemplateId)
import           TamaTsuzura.Common.Validation
    ( QueryValidationError(..)
    , ValidationError(..)
    , maxDiffContextLines
    , maxListLimit
    , minDiffContextLines
    , minListLimit
    , minRevisionNumber
    )
import           Text.Read                        (readMaybe)

-- | URL パスパラメータ用の検証済み 'DocumentId' ラッパ (@field = "id"@)。
newtype DocumentIdParam = DocumentIdParam
    { unWrap :: DocumentId
    } deriving (Eq, Show)

instance FromHttpApiData DocumentIdParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . DocumentIdParam) (parseDocumentIdParam raw)

-- | URL パスパラメータ用の検証済み 'TemplateId' ラッパ (@field = "id"@)。
newtype TemplateIdParam = TemplateIdParam
    { unWrap :: TemplateId
    } deriving (Eq, Show)

instance FromHttpApiData TemplateIdParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . TemplateIdParam) (parseTemplateIdParam raw)

-- | URL パスパラメータ用の検証済み 'SessionId' ラッパ (@field = "session_id"@)。
newtype SessionIdParam = SessionIdParam
    { unWrap :: SessionId
    } deriving (Eq, Show)

instance FromHttpApiData SessionIdParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . SessionIdParam) (parseSessionIdParam raw)

-- | URL パスパラメータ用の検証済み 'ShareToken' ラッパ (@field = "token"@)。
newtype ShareTokenParam = ShareTokenParam
    { unWrap :: ShareToken
    } deriving (Eq, Show)

instance FromHttpApiData ShareTokenParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . ShareTokenParam) (parseShareTokenParam raw)

-- | URL パスパラメータ用の検証済み 'RevisionNumber' ラッパ (@field = "revision"@)。
newtype RevisionNumberParam = RevisionNumberParam
    { unWrap :: RevisionNumber
    } deriving (Eq, Show)

instance FromHttpApiData RevisionNumberParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . RevisionNumberParam) (parseRevisionNumberParam raw)

-- | パス／クエリパラメータ用の検証済み 'Tag' ラッパ (@field = "tag"@)。
newtype TagParam = TagParam
    { unWrap :: Tag
    } deriving (Eq, Show)

instance FromHttpApiData TagParam where
    parseUrlPiece raw = case mkTag raw of
        Right tg -> Right (TagParam tg)
        Left err ->
            let baseErr :: ApiError
                baseErr = validationErrorToApiError err
            in  Left (encodeApiErrorForUrl (baseErr { field = Just "tag" }))

-- | @status@ クエリパラメータ用の検証済み 'DocumentStatusFilter' ラッパ (@field = "status"@)。
newtype DocumentStatusParam = DocumentStatusParam
    { unWrap :: DocumentStatusFilter
    } deriving (Eq, Show)

instance FromHttpApiData DocumentStatusParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . DocumentStatusParam) (parseFoldersStatusQuery (Just raw))

-- | @context@ クエリパラメータ用の検証済み差分コンテキスト行数ラッパ (@field = "context"@)。
newtype DiffContextParam = DiffContextParam
    { unWrap :: Int
    } deriving (Eq, Show)

instance FromHttpApiData DiffContextParam where
    parseUrlPiece raw =
        either (Left . encodeApiErrorForUrl) (Right . DiffContextParam) (parseDiffContextParam (Just raw))

-- | 複数クエリパラメータを 1 つの検証済みレコード型へ束ねてハンドラへ渡す Servant コンビネータ。
-- 14 連続 @Maybe Text@ のような位置引数肥大化を排除しつつ、全クエリ検証失敗で正確な @ApiError.field@ を返す。
data QueryRecord (tag :: Type) (a :: Type)

-- | 'QueryRecord' が生クエリ列を検証済みレコードへ変換し、OpenAPI 契約検査用にパラメータ名一覧を提供する型クラス。
class ParseQueryRecord tag a | tag -> a where
    parseQueryRecord :: [(ByteString, Maybe ByteString)] -> Either ApiError a
    queryRecordParamNames :: Proxy tag -> [Text]

instance (ParseQueryRecord tag a, HasServer api context)
      => HasServer (QueryRecord tag a :> api) context where
    type ServerT (QueryRecord tag a :> api) m = a -> ServerT api m

    hoistServerWithContext _ pc nt s =
        hoistServerWithContext (Proxy @api) pc nt . s

    route _ context subserver =
        route (Proxy @api) context (addParameterCheck subserver check)
      where
        check :: DelayedIO a
        check = withRequest $ \ req ->
            case parseQueryRecord @tag (Http.parseQuery (Wai.rawQueryString req)) of
                Left apiErr -> delayedFailFatal (apiErrorToServerError apiErr)
                Right val   -> pure val

-- | @GET /api/documents@ 用の 'QueryRecord' タグ。
data DocumentListQueryTag

instance ParseQueryRecord DocumentListQueryTag DocumentListQuery where
    queryRecordParamNames _ =
        [ "status"
        , "tag"
        , "tag_mode"
        , "untagged"
        , "folder"
        , "include_subfolders"
        , "unfoldered"
        , "format"
        , "pinned"
        , "q"
        , "sort"
        , "limit"
        , "offset"
        , "cursor"
        ]

    parseQueryRecord qPairs = do
        mStatus     <- lookupUtf8QueryParam "status" qPairs
        repTags     <- lookupAllUtf8QueryParam "tag" qPairs
        mTags       <- lookupUtf8QueryParam "tags" qPairs
        mTagMode    <- lookupUtf8QueryParam "tag_mode" qPairs
        mUntagged   <- lookupUtf8QueryParam "untagged" qPairs
        mFolder     <- lookupUtf8QueryParam "folder" qPairs
        mIncludeSub <- lookupUtf8QueryParam "include_subfolders" qPairs
        mUnfoldered <- lookupUtf8QueryParam "unfoldered" qPairs
        mFormat     <- lookupUtf8QueryParam "format" qPairs
        mPinned     <- lookupUtf8QueryParam "pinned" qPairs
        mSearch     <- lookupUtf8QueryParam "q" qPairs
        mSort       <- lookupUtf8QueryParam "sort" qPairs
        mLimit      <- lookupUtf8QueryParam "limit" qPairs
        mOffset     <- lookupUtf8QueryParam "offset" qPairs
        mCursor     <- lookupUtf8QueryParam "cursor" qPairs
        parseDocumentListQuery RawDocumentListQuery
            { rawStatus            = mStatus
            , rawTag               = Nothing
            , rawRepeatedTags      = repTags
            , rawTags              = mTags
            , rawTagMode           = mTagMode
            , rawUntagged          = mUntagged
            , rawFolder            = mFolder
            , rawIncludeSubfolders = mIncludeSub
            , rawUnfoldered        = mUnfoldered
            , rawFormat            = mFormat
            , rawPinned            = mPinned
            , rawSearch            = mSearch
            , rawSort              = mSort
            , rawLimit             = mLimit
            , rawOffset            = mOffset
            , rawCursor            = mCursor
            }

-- | @GET /api/documents/{id}/revisions@ 用の 'QueryRecord' タグ。
data RevisionListQueryTag

instance ParseQueryRecord RevisionListQueryTag RevisionListQuery where
    queryRecordParamNames _ = ["named_only", "q", "limit", "offset", "cursor"]

    parseQueryRecord qPairs = do
        mNamedOnly <- lookupUtf8QueryParam "named_only" qPairs
        mSearch    <- lookupUtf8QueryParam "q" qPairs
        mLimit     <- lookupUtf8QueryParam "limit" qPairs
        mOffset    <- lookupUtf8QueryParam "offset" qPairs
        mCursor    <- lookupUtf8QueryParam "cursor" qPairs
        parseRevisionListQuery RawRevisionListQuery
            { rawNamedOnly = mNamedOnly
            , rawSearch    = mSearch
            , rawLimit     = mLimit
            , rawOffset    = mOffset
            , rawCursor    = mCursor
            }

-- | @GET /api/documents/{id}/revisions/compare@ 用の 'QueryRecord' タグ。
data CompareRevisionsQueryTag

instance ParseQueryRecord CompareRevisionsQueryTag CompareRevisionsQuery where
    queryRecordParamNames _ = ["from", "to", "context"]

    parseQueryRecord qPairs = do
        mFrom    <- lookupUtf8QueryParam "from" qPairs
        mTo      <- lookupUtf8QueryParam "to" qPairs
        mContext <- lookupUtf8QueryParam "context" qPairs
        parseCompareRevisionsQuery mFrom mTo mContext

-- | @GET /api/workspace/bootstrap@ の検証済みクエリ条件。
data WorkspaceBootstrapQuery = WorkspaceBootstrapQuery
    { sections :: !(Set BootstrapSection)
      -- ^ 取得対象セクション集合 (省略時は全 7 セクション)
    , status   :: !DocumentStatusFilter
      -- ^ @documents@ / @tags@ / @folders@ へ適用するステータスフィルタ (既定: 'StatusActive')
    , limit    :: !ListLimit
      -- ^ @documents@ の 1 回取得件数上限 (既定: 'defaultListLimitValue')
    } deriving (Eq, Show)

-- | パラメータ未指定時の既定ブートストラップクエリ。
defaultWorkspaceBootstrapQuery :: WorkspaceBootstrapQuery
defaultWorkspaceBootstrapQuery = WorkspaceBootstrapQuery
    { sections = allBootstrapSections
    , status   = defaultDocumentStatusFilter
    , limit    = defaultListLimitValue
    }

-- | @GET /api/workspace/bootstrap@ 用の 'QueryRecord' タグ。
data WorkspaceBootstrapQueryTag

instance ParseQueryRecord WorkspaceBootstrapQueryTag WorkspaceBootstrapQuery where
    queryRecordParamNames _ = ["include", "status", "limit"]

    parseQueryRecord qPairs = do
        mInclude <- lookupUtf8QueryParam "include" qPairs
        mStatus  <- lookupUtf8QueryParam "status" qPairs
        mLimit   <- lookupUtf8QueryParam "limit" qPairs
        parseWorkspaceBootstrapQuery mInclude mStatus mLimit

-- | @GET /api/workspace/bootstrap@ のクエリパラメータ (@include@, @status@, @limit@) を検証する。
parseWorkspaceBootstrapQuery ::
       Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Either ApiError WorkspaceBootstrapQuery
parseWorkspaceBootstrapQuery mInclude mStatus mLimit = do
    secs <- case mInclude of
        Nothing  -> Right allBootstrapSections
        Just raw -> first validationErrorToApiError (parseBootstrapIncludeParam raw)
    st  <- parseFoldersStatusQuery mStatus
    lim <- parseListLimitParam mLimit
    Right WorkspaceBootstrapQuery
        { sections = secs
        , status   = st
        , limit    = lim
        }

-- | @GET /api/me/storage-usage/documents@ の検証済みクエリ条件。
data DocumentStorageUsageQuery = DocumentStorageUsageQuery
    { status :: !DocumentStatusFilter
      -- ^ 集計対象の文書ステータス (既定: 'StatusAll' — 稼働中・ゴミ箱双方の容量要因を横断把握)
    , limit  :: !ListLimit
      -- ^ 1 回の応答で返す文書件数上限 (1..200、既定: 'defaultListLimitValue')
    , offset :: !ListOffset
      -- ^ 先頭からのスキップ件数 (0..、既定: 0)
    } deriving (Eq, Show)

-- | パラメータ未指定時の既定文書別ストレージ使用量クエリ。
defaultDocumentStorageUsageQuery :: DocumentStorageUsageQuery
defaultDocumentStorageUsageQuery = DocumentStorageUsageQuery
    { status = StatusAll
    , limit  = defaultListLimitValue
    , offset = defaultListOffsetValue
    }

-- | @GET /api/me/storage-usage/documents@ 用の 'QueryRecord' タグ。
data DocumentStorageUsageQueryTag

instance ParseQueryRecord DocumentStorageUsageQueryTag DocumentStorageUsageQuery where
    queryRecordParamNames _ = ["status", "limit", "offset"]

    parseQueryRecord qPairs = do
        mStatus <- lookupUtf8QueryParam "status" qPairs
        mLimit  <- lookupUtf8QueryParam "limit" qPairs
        mOffset <- lookupUtf8QueryParam "offset" qPairs
        parseDocumentStorageUsageQuery mStatus mLimit mOffset

-- | @GET /api/me/storage-usage/documents@ のクエリパラメータ (@status@, @limit@, @offset@) を検証する。
parseDocumentStorageUsageQuery ::
       Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Either ApiError DocumentStorageUsageQuery
parseDocumentStorageUsageQuery mStatus mLimit mOffset = do
    st <- case mStatus of
        Nothing  -> Right StatusAll
        Just raw -> first validationErrorToApiError (parseDocumentStatusFilter raw)
    lim <- parseListLimitParam mLimit
    off <- parseListOffsetParam mOffset
    Right DocumentStorageUsageQuery
        { status = st
        , limit  = lim
        , offset = off
        }

-- | @GET /api/documents@ の未検証クエリパラメータ群。
data RawDocumentListQuery = RawDocumentListQuery
    { rawStatus            :: !(Maybe Text)
    , rawTag               :: !(Maybe Text)
    , rawRepeatedTags      :: ![Text]
    , rawTags              :: !(Maybe Text)
    , rawTagMode           :: !(Maybe Text)
    , rawUntagged          :: !(Maybe Text)
    , rawFolder            :: !(Maybe Text)
    , rawIncludeSubfolders :: !(Maybe Text)
    , rawUnfoldered        :: !(Maybe Text)
    , rawFormat            :: !(Maybe Text)
    , rawPinned            :: !(Maybe Text)
    , rawSearch            :: !(Maybe Text)
    , rawSort              :: !(Maybe Text)
    , rawLimit             :: !(Maybe Text)
    , rawOffset            :: !(Maybe Text)
    , rawCursor            :: !(Maybe Text)
    } deriving (Eq, Show)

-- | 全クエリパラメータ未指定を表す 'RawDocumentListQuery'。
emptyRawDocumentListQuery :: RawDocumentListQuery
emptyRawDocumentListQuery = RawDocumentListQuery
    { rawStatus            = Nothing
    , rawTag               = Nothing
    , rawRepeatedTags      = []
    , rawTags              = Nothing
    , rawTagMode           = Nothing
    , rawUntagged          = Nothing
    , rawFolder            = Nothing
    , rawIncludeSubfolders = Nothing
    , rawUnfoldered        = Nothing
    , rawFormat            = Nothing
    , rawPinned            = Nothing
    , rawSearch            = Nothing
    , rawSort              = Nothing
    , rawLimit             = Nothing
    , rawOffset            = Nothing
    , rawCursor            = Nothing
    }

-- | 未検証クエリパラメータ群を検証済み 'DocumentListQuery' へ変換する。
parseDocumentListQuery :: RawDocumentListQuery -> Either ApiError DocumentListQuery
parseDocumentListQuery raw = do
    status            <- parseStatus raw.rawStatus
    mTag              <- parseTag raw.rawTag
    repeatedTags      <- parseRepeatedTags raw.rawRepeatedTags
    legacyTags        <- parseTags raw.rawTags
    tagMode           <- parseTagMode raw.rawTagMode
    isUntagged        <- parseBoolParam "untagged" raw.rawUntagged
    tagFilter         <- resolveTagFilter mTag repeatedTags legacyTags tagMode isUntagged
    mFolder           <- parseFolder raw.rawFolder
    includeSubfolders <- parseBoolParam "include_subfolders" raw.rawIncludeSubfolders
    isUnfoldered      <- parseBoolParam "unfoldered" raw.rawUnfoldered
    folderFilter      <- resolveFolderFilter mFolder includeSubfolders isUnfoldered
    mFormat           <- parseFormat raw.rawFormat
    isPinnedOnly      <- parseBoolParam "pinned" raw.rawPinned
    mSearch           <- parseSearch raw.rawSearch
    sortOrder         <- parseSort raw.rawSort
    limit             <- parseLimit raw.rawLimit
    offset            <- parseOffset raw.rawOffset
    mCursor           <- parseListCursorParam raw.rawCursor raw.rawOffset
    Right DocumentListQuery
        { status       = status
        , tagFilter    = tagFilter
        , folderFilter = folderFilter
        , formatFilter = mFormat
        , pinnedOnly   = isPinnedOnly
        , search       = mSearch
        , sort         = sortOrder
        , limit        = limit
        , offset       = offset
        , cursor       = mCursor
        }
  where
    parseStatus :: Maybe Text -> Either ApiError DocumentStatusFilter
    parseStatus = parseFoldersStatusQuery

    parseTag :: Maybe Text -> Either ApiError (Maybe Tag)
    parseTag Nothing  = Right Nothing
    parseTag (Just s) =
        fmap Just (first (withField "tag" . validationErrorToApiError) (mkTag s))

    parseRepeatedTags :: [Text] -> Either ApiError [Tag]
    parseRepeatedTags =
        traverse (first (withField "tag" . validationErrorToApiError) . mkTag)

    parseTags :: Maybe Text -> Either ApiError [Tag]
    parseTags Nothing  = Right []
    parseTags (Just s) =
        let parts :: [Text]
            parts = Txt.splitOn "," s
        in  traverse (first (withField "tags" . validationErrorToApiError) . mkTag) parts

    parseTagMode :: Maybe Text -> Either ApiError TagFilterMode
    parseTagMode Nothing  = Right defaultTagFilterMode
    parseTagMode (Just s) = first validationErrorToApiError (parseTagFilterMode s)

    resolveTagFilter :: Maybe Tag -> [Tag] -> [Tag] -> TagFilterMode -> Bool -> Either ApiError TagFilter
    resolveTagFilter mSingle repTags legacyTags mode isUntagged =
        let combined :: [Tag]
            combined = maybe [] pure mSingle <> repTags <> legacyTags

            tagSetField :: Text
            tagSetField = if null legacyTags then "tag" else "tags"
        in  case (combined, isUntagged) of
                (_ : _, True) ->
                    Left (mkApiError ErrValidation "Cannot specify both tag/tags and untagged=true" (Just "untagged"))
                ([], True)    -> Right TagFilterUntagged
                ([], False)   -> Right TagFilterAll
                (ts, False)   -> do
                    tagSet <- first (withField tagSetField . validationErrorToApiError) (mkTagSet ts)
                    Right (TagFilterTags tagSet mode)

    parseFormat :: Maybe Text -> Either ApiError (Maybe DocumentFormat)
    parseFormat Nothing  = Right Nothing
    parseFormat (Just s) = fmap Just (first validationErrorToApiError (parseDocumentFormat s))

    parseFolder :: Maybe Text -> Either ApiError (Maybe FolderPath)
    parseFolder Nothing  = Right Nothing
    parseFolder (Just s) = fmap Just (first validationErrorToApiError (mkFolderPath s))

    parseBoolParam :: Text -> Maybe Text -> Either ApiError Bool
    parseBoolParam _         Nothing        = Right False
    parseBoolParam _         (Just "true")  = Right True
    parseBoolParam _         (Just "false") = Right False
    parseBoolParam paramName (Just other)   =
        Left (mkApiError ErrValidation ("Invalid boolean for " <> paramName <> ": " <> other <> " (expected \"true\" or \"false\")") (Just paramName))

    resolveFolderFilter :: Maybe FolderPath -> Bool -> Bool -> Either ApiError FolderFilter
    resolveFolderFilter (Just _)  _   True  =
        Left (mkApiError ErrValidation "Cannot specify both folder and unfoldered=true" (Just "unfoldered"))
    resolveFolderFilter Nothing   _   True  = Right FolderFilterRoot
    resolveFolderFilter (Just fp) inc False = Right (FolderFilterPath fp inc)
    resolveFolderFilter Nothing   _   False = Right FolderFilterAll

    parseSearch :: Maybe Text -> Either ApiError (Maybe SearchQuery)
    parseSearch Nothing  = Right Nothing
    parseSearch (Just s) = first validationErrorToApiError (mkSearchQuery s)

    parseSort :: Maybe Text -> Either ApiError DocumentSortOrder
    parseSort Nothing  = Right defaultDocumentSortOrder
    parseSort (Just s) = first validationErrorToApiError (parseDocumentSortOrder s)

    parseLimit :: Maybe Text -> Either ApiError ListLimit
    parseLimit = parseListLimitParam

    parseOffset :: Maybe Text -> Either ApiError ListOffset
    parseOffset = parseListOffsetParam

    withField :: Text -> ApiError -> ApiError
    withField fieldName err = err { field = Just fieldName }

-- | @GET /api/folders@・@GET /api/tags@・@GET /api/documents@ 共通の @status@ クエリ検証関数。
parseFoldersStatusQuery :: Maybe Text -> Either ApiError DocumentStatusFilter
parseFoldersStatusQuery Nothing  = Right defaultDocumentStatusFilter
parseFoldersStatusQuery (Just s) = first validationErrorToApiError (parseDocumentStatusFilter s)

-- | @GET /api/documents/{id}/revisions@ の未検証クエリパラメータ群。
data RawRevisionListQuery = RawRevisionListQuery
    { rawNamedOnly :: !(Maybe Text)
    , rawSearch    :: !(Maybe Text)
    , rawLimit     :: !(Maybe Text)
    , rawOffset    :: !(Maybe Text)
    , rawCursor    :: !(Maybe Text)
    } deriving (Eq, Show)

-- | 全クエリパラメータ未指定を表す 'RawRevisionListQuery'。
emptyRawRevisionListQuery :: RawRevisionListQuery
emptyRawRevisionListQuery = RawRevisionListQuery
    { rawNamedOnly = Nothing
    , rawSearch    = Nothing
    , rawLimit     = Nothing
    , rawOffset    = Nothing
    , rawCursor    = Nothing
    }

-- | リビジョン履歴一覧取得の検証済みクエリ条件。
data RevisionListQuery = RevisionListQuery
    { namedOnly :: !Bool
    , search    :: !(Maybe SearchQuery)
    , limit     :: !ListLimit
    , offset    :: !ListOffset
    , cursor    :: !(Maybe ListCursor)
    } deriving (Eq, Show)

-- | パラメータ未指定時の既定リビジョン一覧クエリ条件。
defaultRevisionListQuery :: RevisionListQuery
defaultRevisionListQuery = RevisionListQuery
    { namedOnly = False
    , search    = Nothing
    , limit     = defaultListLimitValue
    , offset    = defaultListOffsetValue
    , cursor    = Nothing
    }

-- | 未検証リビジョン一覧クエリを検証済み 'RevisionListQuery' へ変換する。
parseRevisionListQuery :: RawRevisionListQuery -> Either ApiError RevisionListQuery
parseRevisionListQuery raw = do
    namedOnlyFlag <- parseBoolParam "named_only" raw.rawNamedOnly
    mSearch       <- parseSearch raw.rawSearch
    limit         <- parseListLimitParam raw.rawLimit
    offset        <- parseListOffsetParam raw.rawOffset
    mCursor       <- parseListCursorParam raw.rawCursor raw.rawOffset
    Right RevisionListQuery
        { namedOnly = namedOnlyFlag
        , search    = mSearch
        , limit     = limit
        , offset    = offset
        , cursor    = mCursor
        }
  where
    parseBoolParam :: Text -> Maybe Text -> Either ApiError Bool
    parseBoolParam _         Nothing        = Right False
    parseBoolParam _         (Just "true")  = Right True
    parseBoolParam _         (Just "false") = Right False
    parseBoolParam paramName (Just other)   =
        Left (mkApiError ErrValidation ("Invalid boolean for " <> paramName <> ": " <> other <> " (expected \"true\" or \"false\")") (Just paramName))

    parseSearch :: Maybe Text -> Either ApiError (Maybe SearchQuery)
    parseSearch Nothing  = Right Nothing
    parseSearch (Just s) = first validationErrorToApiError (mkSearchQuery s)

-- | URL パスセグメントの文書 ID を検証して 'DocumentId' へ変換する。
parseDocumentIdParam :: Text -> Either ApiError DocumentId
parseDocumentIdParam raw = first validationErrorToApiError (mkDocumentId raw)

-- | URL パスセグメントのテンプレート ID を検証して 'TemplateId' へ変換する。
parseTemplateIdParam :: Text -> Either ApiError TemplateId
parseTemplateIdParam raw = first validationErrorToApiError (mkTemplateId raw)

-- | URL パスセグメントの公開用セッション ID を検証して 'SessionId' へ変換する。
parseSessionIdParam :: Text -> Either ApiError SessionId
parseSessionIdParam raw = first validationErrorToApiError (mkSessionId raw)

-- | URL パスセグメントの公開共有トークンを検証して 'ShareToken' へ変換する。
parseShareTokenParam :: Text -> Either ApiError ShareToken
parseShareTokenParam raw = first validationErrorToApiError (mkShareToken raw)

-- | URL パスセグメントのリビジョン番号 (1 以上の整数) を検証して 'RevisionNumber' へ変換する。
parseRevisionNumberParam :: Text -> Either ApiError RevisionNumber
parseRevisionNumberParam = parseNamedRevisionNumber "revision"

-- | @GET /api/documents/{id}/revisions/compare@ の検証済みクエリパラメータ。
data CompareRevisionsQuery = CompareRevisionsQuery
    { fromRevision :: !RevisionNumber
    , toRevision   :: !RevisionNumber
    , contextLines :: !Int
    } deriving (Eq, Show)

-- | @GET /api/documents/{id}/revisions/compare@ のクエリパラメータ (@from@, @to@, 任意 @context@) を検証する。
parseCompareRevisionsQuery ::
       Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Either ApiError CompareRevisionsQuery
parseCompareRevisionsQuery mFrom mTo mContext = do
    fromRev <- parseRequired "from" mFrom
    toRev   <- parseRequired "to" mTo
    ctx     <- parseDiffContextParam mContext
    Right CompareRevisionsQuery
        { fromRevision = fromRev
        , toRevision   = toRev
        , contextLines = ctx
        }
  where
    parseRequired :: Text -> Maybe Text -> Either ApiError RevisionNumber
    parseRequired paramName Nothing =
        Left (mkApiError ErrValidation ("Missing required query parameter: " <> paramName) (Just paramName))
    parseRequired paramName (Just rawVal) = parseNamedRevisionNumber paramName rawVal

-- | リビジョン差分 API 共通の任意 @context@ クエリパラメータ (@0..50@) を検証する。
parseDiffContextParam :: Maybe Text -> Either ApiError Int
parseDiffContextParam Nothing       = Right defaultContextLines
parseDiffContextParam (Just rawVal) =
    parseBoundedInteger
        "context"
        rawVal
        (toInteger minDiffContextLines)
        (toInteger maxDiffContextLines)
        contextRangeMessage
  where
    contextRangeMessage :: Text -> Text
    contextRangeMessage rawTxt =
        "Diff context lines "
            <> rawTxt
            <> " is out of range ("
            <> Txt.pack (show minDiffContextLines)
            <> ".."
            <> Txt.pack (show maxDiffContextLines)
            <> ")"

-- | Servant の 'urlParseErrorFormatter' へフィールド名とメッセージを無損失で引き渡す内部タグエンコーダ。
encodeTaggedFieldError :: Maybe Text -> Text -> Text
encodeTaggedFieldError Nothing msg = msg
encodeTaggedFieldError (Just fld) msg =
    fieldTagSentinel <> fld <> fieldTagSentinel <> msg

-- | Servant の 'urlParseErrorFormatter' が受け取った文字列からタグ付きフィールド名とクリーンな本文を復元する。
decodeTaggedFieldError :: Text -> (Maybe Text, Text)
decodeTaggedFieldError raw =
    let (_, afterFirst) = Txt.breakOn fieldTagSentinel raw
    in  case Txt.stripPrefix fieldTagSentinel afterFirst of
            Nothing -> (Nothing, raw)
            Just rest ->
                let (fld, afterSecond) = Txt.breakOn fieldTagSentinel rest
                in  case Txt.stripPrefix fieldTagSentinel afterSecond of
                        Nothing  -> (Nothing, raw)
                        Just msg -> (if Txt.null fld then Nothing else Just fld, msg)

-- | Aeson のデコードエラー文言 (例: @"Error in $.title: ..."@ / @"key \"title\" not found"@) から
-- JSON フィールド名を安全に抽出する (構文・型不一致エラーでも @ApiError.field@ を補完するため)。
extractAesonErrorField :: Text -> Maybe Text
extractAesonErrorField raw
    | Just rest <- Txt.stripPrefix "Error in $." raw =
        let rawPath :: Text
            rawPath = Txt.takeWhile (\ c -> c /= ':' && not (Char.isSpace c)) rest
        in  normalizeFieldPath rawPath
    | otherwise = extractMissingKeyField raw
  where
    normalizeFieldPath :: Text -> Maybe Text
    normalizeFieldPath p
        | Txt.null p = Nothing
        | otherwise  = Just p

    extractMissingKeyField :: Text -> Maybe Text
    extractMissingKeyField txt =
        let (_, afterKey) = Txt.breakOn "key \"" txt
        in  case Txt.stripPrefix "key \"" afterKey of
                Nothing -> Nothing
                Just rest ->
                    let (keyName, afterQuote) = Txt.breakOn "\"" rest
                    in  if not (Txt.null keyName) && Txt.isPrefixOf "\" not found" afterQuote
                            then Just keyName
                            else Nothing

-- | REST API の標準 JSON Content-Type ヘッダ値。
jsonContentType :: ByteString
jsonContentType = "application/json; charset=utf-8"

-- | 'ApiErrorCode' を対応する HTTP ステータスコードへ写像する。
apiErrorHttpStatus :: ApiErrorCode -> Http.Status
apiErrorHttpStatus ErrValidation         = Http.status400
apiErrorHttpStatus ErrUnauthorized       = Http.status401
apiErrorHttpStatus ErrForbidden          = Http.status403
apiErrorHttpStatus ErrNotFound           = Http.status404
apiErrorHttpStatus ErrConflict           = Http.status409
apiErrorHttpStatus ErrPayloadTooLarge    = Http.status413
apiErrorHttpStatus ErrRateLimited        = Http.status429
apiErrorHttpStatus ErrMethodNotAllowed   = Http.status405
apiErrorHttpStatus ErrInternalServer     = Http.status500
apiErrorHttpStatus ErrServiceUnavailable = Http.status503

-- | 構造化 'ApiError' を Servant の JSON 'ServerError' へ変換する。
apiErrorToServerError :: ApiError -> ServerError
apiErrorToServerError apiErr =
    let status :: Http.Status
        status = apiErrorHttpStatus apiErr.code
    in  ServerError
            { errHTTPCode     = Http.statusCode status
            , errReasonPhrase = BS8.unpack (Http.statusMessage status)
            , errBody         = encode apiErr
            , errHeaders      = [(Http.hContentType, jsonContentType)]
            }

fieldTagSentinel :: Text
fieldTagSentinel = "\x1f"

encodeApiErrorForUrl :: ApiError -> Text
encodeApiErrorForUrl err = encodeTaggedFieldError err.field err.message

-- | 指定したクエリキーの出現値をすべて出現順に UTF-8 デコードして返す (M80 RF-API-05)。
-- 値のないフラグ形式 (@?tag@ のような 'Nothing') は無視し、不正な UTF-8 バイト列は
-- @field = Just paramName@ の 400 エラーとして拒否する。
lookupAllUtf8QueryParam :: ByteString -> [(ByteString, Maybe ByteString)] -> Either ApiError [Text]
lookupAllUtf8QueryParam keyBytes pairs =
    traverse decodeValue [rawB | (k, Just rawB) <- pairs, k == keyBytes]
  where
    paramName :: Text
    paramName = TxtEnc.decodeUtf8Lenient keyBytes

    decodeValue :: ByteString -> Either ApiError Text
    decodeValue rawB = case TxtEnc.decodeUtf8' rawB of
        Left _    -> Left (mkApiError ErrValidation ("Invalid UTF-8 in query parameter: " <> paramName) (Just paramName))
        Right txt -> Right txt

lookupUtf8QueryParam :: Text -> [(ByteString, Maybe ByteString)] -> Either ApiError (Maybe Text)
lookupUtf8QueryParam paramName pairs =
    let keyBytes :: ByteString
        keyBytes = TxtEnc.encodeUtf8 paramName
    in  case lookup keyBytes pairs of
            Nothing          -> Right Nothing
            Just Nothing     -> Right Nothing
            Just (Just rawB) -> case TxtEnc.decodeUtf8' rawB of
                Left _    -> Left (mkApiError ErrValidation ("Invalid UTF-8 in query parameter: " <> paramName) (Just paramName))
                Right txt -> Right (Just txt)

parseNamedRevisionNumber :: Text -> Text -> Either ApiError RevisionNumber
parseNamedRevisionNumber paramName raw = do
    rawInt <- parseBoundedInteger
        paramName
        raw
        (toInteger minRevisionNumber)
        (toInteger (maxBound :: Int))
        revisionRangeMessage
    first (withParamField . validationErrorToApiError) (mkRevisionNumber rawInt)
  where
    revisionRangeMessage :: Text -> Text
    revisionRangeMessage rawVal =
        "Revision number for "
            <> paramName
            <> " must be an integer >= "
            <> Txt.pack (show minRevisionNumber)
            <> " within supported range, got "
            <> rawVal

    withParamField :: ApiError -> ApiError
    withParamField err = err { field = Just paramName }

parseListLimitParam :: Maybe Text -> Either ApiError ListLimit
parseListLimitParam Nothing  = Right defaultListLimitValue
parseListLimitParam (Just s) = do
    rawInt <- parseBoundedInteger "limit" s (toInteger minListLimit) (toInteger maxListLimit) limitRangeMessage
    first validationErrorToApiError (mkListLimit rawInt)
  where
    limitRangeMessage :: Text -> Text
    limitRangeMessage rawVal =
        "List limit "
            <> rawVal
            <> " is out of range ("
            <> Txt.pack (show minListLimit)
            <> ".."
            <> Txt.pack (show maxListLimit)
            <> ")"

parseListOffsetParam :: Maybe Text -> Either ApiError ListOffset
parseListOffsetParam Nothing  = Right defaultListOffsetValue
parseListOffsetParam (Just s) = do
    rawInt <- parseBoundedInteger "offset" s 0 (toInteger (maxBound :: Int)) offsetRangeMessage
    first validationErrorToApiError (mkListOffset rawInt)
  where
    offsetRangeMessage :: Text -> Text
    offsetRangeMessage rawVal =
        "List offset must be a non-negative integer within supported range, got " <> rawVal

parseListCursorParam :: Maybe Text -> Maybe Text -> Either ApiError (Maybe ListCursor)
parseListCursorParam mRawCursor mRawOffset
    | isJust mRawCursor && isJust mRawOffset =
        Left (validationErrorToApiError (QueryValError CursorAndOffsetConflict))
    | otherwise =
        traverse (first validationErrorToApiError . mkListCursor) mRawCursor

parseBoundedInteger ::
       Text
    -> Text
    -> Integer
    -> Integer
    -> (Text -> Text)
    -> Either ApiError Int
parseBoundedInteger paramName raw minVal maxVal mkOutOfRangeMsg =
    case parseStrictIntegerText raw of
        Nothing ->
            Left (mkApiError ErrValidation ("Invalid integer for " <> paramName <> ": " <> raw) (Just paramName))
        Just val
            | val < minVal || val > maxVal ->
                Left (mkApiError ErrValidation (mkOutOfRangeMsg raw) (Just paramName))
            | otherwise -> Right (fromInteger val)

parseStrictIntegerText :: Text -> Maybe Integer
parseStrictIntegerText raw
    | Txt.length raw > maxStrictIntChars = Nothing
    | otherwise = case Txt.unpack raw of
        "" -> Nothing
        '-' : digits
            | not (null digits) && all Char.isDigit digits -> readMaybe ('-' : digits)
            | otherwise                                    -> Nothing
        digits
            | all Char.isDigit digits -> readMaybe digits
            | otherwise               -> Nothing
  where
    maxStrictIntChars :: Int
    maxStrictIntChars = 20
