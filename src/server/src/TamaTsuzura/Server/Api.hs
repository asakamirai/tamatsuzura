{-# LANGUAGE AllowAmbiguousTypes   #-}
{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE FlexibleContexts      #-}
{-# LANGUAGE FlexibleInstances     #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE PolyKinds             #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE TypeApplications      #-}
{-# LANGUAGE TypeFamilies          #-}
{-# LANGUAGE TypeOperators         #-}

module TamaTsuzura.Server.Api
    ( -- * 認証コンテキスト・ヘッダ型
      AuthScheme(..)
    , SessionAuth
    , SessionCsrfAuth
    , SessionAuthContext(..)
    , CsrfVerifiedSession(..)
    , RawCookieHeader(..)
    , RawUserAgentHeader(..)
      -- * Servant API 型定義
    , TamaTsuzuraApi
    , FullServerApi
    , TransitionalLegacyApi
    , LegacyAuthApi
    , LegacyDocumentShareApi
    , LegacyTagsApi
    , AuthApi
    , MeApi
    , AuthPreferencesApi
    , WorkspaceApi
    , DocumentsApi
    , DocumentByIdApi
    , DocumentShareApi
    , DocumentRevisionsApi
    , DocumentRevisionByNumberApi
    , PublicApi
    , TagsApi
    , FoldersApi
    , TemplatesApi
    , TemplateByIdApi
    , tamaTsuzuraApiProxy
    , transitionalLegacyApiProxy
    , fullServerApiProxy
      -- * Servant 型レベルルートイントロスペクション (OpenAPI 契約検証用、M77 RF-API-03)
    , ApiRouteSpec(..)
    , HasStatusCodes(..)
    , HasApiRoutes(..)
    , collectApiRoutes
      -- * ルート属性表 (単一真実源)
    , RouteAuthMode(..)
    , RouteBodyLimitClass(..)
    , ApiRoutePolicy(..)
    , isApiPathSegments
    , normalizedRequestPathSegments
    , resolveApiRoutePolicy
      -- * ドメイン型付きパラメータ・クエリ検証 (re-export)
    , DocumentIdParam(..)
    , TemplateIdParam(..)
    , SessionIdParam(..)
    , ShareTokenParam(..)
    , RevisionNumberParam(..)
    , TagParam(..)
    , DocumentStatusParam(..)
    , DiffContextParam(..)
    , QueryRecord
    , ParseQueryRecord(..)
    , DocumentListQueryTag
    , RevisionListQueryTag
    , CompareRevisionsQueryTag
    , WorkspaceBootstrapQueryTag
    , DocumentStorageUsageQueryTag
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
      -- * エラーレスポンス変換・フォーマッタ
    , jsonContentType
    , apiErrorHttpStatus
    , apiErrorToServerError
    , apiErrorFormatters
    ) where

import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import           Data.Kind                        (Type)
import           Data.Proxy                       (Proxy(..))
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
import           GHC.TypeLits                     (KnownNat, KnownSymbol, Symbol, natVal, symbolVal)
import qualified Network.HTTP.Types               as Http
import qualified Network.Wai                      as Wai
import           Servant
    ( AuthProtect
    , Capture
    , Delete
    , ErrorFormatters(..)
    , FromHttpApiData(..)
    , Get
    , Header
    , Headers
    , IsSecure
    , JSON
    , NoContent
    , Post
    , PostCreated
    , Put
    , QueryParam
    , ReflectMethod(..)
    , ReqBody
    , ServerError(..)
    , StdMethod(DELETE, POST)
    , UVerb
    , Vault
    , Verb
    , WithStatus
    , defaultErrorFormatters
    , type (:<|>)
    , type (:>)
    )
import           Servant.Server.Experimental.Auth (AuthServerData)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , BatchFetchDocumentsResponse
    , DocumentBatchResponse
    , DocumentListQuery
    , DocumentListResponse
    , FolderListResponse
    , FolderMutationResponse
    , HealthStatus
    , SystemVersionInfo
    , TagListResponse
    , TagMutationResponse
    , UpdateDocumentPinRequest
    , WorkspaceBootstrapResponse
    , mkApiError
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawBatchFetchDocumentsRequest
    , RawBatchUpsertCursorsRequest
    , RawChangePasswordRequest
    , RawCreateDocumentRequest
    , RawDeleteAccountRequest
    , RawDeleteFolderRequest
    , RawDeleteTagRequest
    , RawDocumentBatchRequest
    , RawLoginRequest
    , RawPruneRevisionsRequest
    , RawRegisterRequest
    , RawRenameFolderRequest
    , RawRenameTagRequest
    , RawRestoreRevisionRequest
    , RawUnlockSharedDocumentRequest
    , RawUpdateDocumentRequest
    , RawUpdateProfileRequest
    , RawUpdateRevisionMetadataRequest
    , RawUpdateUserPreferencesRequest
    , RawUpsertDocumentShareRequest
    , RawUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse
    , AuthSessionResponse
    , DocumentStorageUsageListResponse
    , RevokeSessionsResponse
    , StorageUsageResponse
    , TrashRetentionResponse
    , UpdateTrashRetentionRequest
    , UserProfile
    )
import           TamaTsuzura.Common.DocLink       (BacklinksResponse)
import           TamaTsuzura.Common.Document      (Document, DocumentSummary)
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UserPreferencesResponse
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsResponse
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    , RevisionSummary
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse
    , PublicSharedDocumentResponse
    )
import           TamaTsuzura.Common.Template      (DocumentTemplate, TemplateListResponse)
import           TamaTsuzura.Server.Api.Params
    ( CompareRevisionsQuery(..)
    , CompareRevisionsQueryTag
    , DiffContextParam(..)
    , DocumentIdParam(..)
    , DocumentListQueryTag
    , DocumentStatusParam(..)
    , DocumentStorageUsageQuery(..)
    , DocumentStorageUsageQueryTag
    , ParseQueryRecord(..)
    , QueryRecord
    , RawDocumentListQuery(..)
    , RawRevisionListQuery(..)
    , RevisionListQuery(..)
    , RevisionListQueryTag
    , RevisionNumberParam(..)
    , SessionIdParam(..)
    , ShareTokenParam(..)
    , TagParam(..)
    , TemplateIdParam(..)
    , WorkspaceBootstrapQuery(..)
    , WorkspaceBootstrapQueryTag
    , apiErrorHttpStatus
    , apiErrorToServerError
    , decodeTaggedFieldError
    , defaultDocumentStorageUsageQuery
    , defaultRevisionListQuery
    , defaultWorkspaceBootstrapQuery
    , emptyRawDocumentListQuery
    , emptyRawRevisionListQuery
    , extractAesonErrorField
    , jsonContentType
    , parseCompareRevisionsQuery
    , parseDiffContextParam
    , parseDocumentIdParam
    , parseDocumentListQuery
    , parseDocumentStorageUsageQuery
    , parseFoldersStatusQuery
    , parseRevisionListQuery
    , parseRevisionNumberParam
    , parseSessionIdParam
    , parseShareTokenParam
    , parseTemplateIdParam
    , parseWorkspaceBootstrapQuery
    )
import           TamaTsuzura.Server.Storage.Auth  (AuthenticatedSession)

-- | Servant 'AuthProtect' 用の独自認証方式タグ。
data AuthScheme
    = CookieSession
      -- ^ 読み取り専用エンドポイント向け Cookie セッション認証
    | CookieSessionCsrf
      -- ^ 状態変更エンドポイント向け Cookie セッション＋CSRF トークン認証

-- | 読み取り専用エンドポイント向け Cookie セッション認証タグ。
type SessionAuth = AuthProtect 'CookieSession

-- | 状態変更エンドポイント向け Cookie セッション＋CSRF トークン認証タグ。
type SessionCsrfAuth = AuthProtect 'CookieSessionCsrf

-- | 読み取り専用認証 ('SessionAuth') を通過したセッションコンテキスト。
newtype SessionAuthContext = SessionAuthContext
    { authenticated :: AuthenticatedSession
      -- ^ SQLite で検証済みのセッションおよび所有ユーザープロフィール
    } deriving (Eq, Show)

-- | Cookie セッション認証および @X-CSRF-Token@ 照合 ('SessionCsrfAuth') を通過したセッションコンテキスト。
newtype CsrfVerifiedSession = CsrfVerifiedSession
    { authenticated :: AuthenticatedSession
      -- ^ SQLite で検証済みかつ CSRF 照合済みのセッションおよび所有ユーザープロフィール
    } deriving (Eq, Show)

type instance AuthServerData SessionAuth     = SessionAuthContext
type instance AuthServerData SessionCsrfAuth = CsrfVerifiedSession

-- | @Cookie@ ヘッダを UTF-8 検証で 400 にせず生のバイト列のまま受け取るための薄いラッパ。
newtype RawCookieHeader = RawCookieHeader
    { unWrap :: ByteString
    } deriving (Eq, Show)

instance FromHttpApiData RawCookieHeader where
    parseUrlPiece = Right . RawCookieHeader . TxtEnc.encodeUtf8
    parseHeader   = Right . RawCookieHeader

-- | @User-Agent@ ヘッダを UTF-8 検証で 400 にせず生のバイト列のまま受け取るための薄いラッパ。
newtype RawUserAgentHeader = RawUserAgentHeader
    { unWrap :: ByteString
    } deriving (Eq, Show)

instance FromHttpApiData RawUserAgentHeader where
    parseUrlPiece = Right . RawUserAgentHeader . TxtEnc.encodeUtf8
    parseHeader   = Right . RawUserAgentHeader

-- | TamaTsuzura REST API 全体の正規 Servant 型定義。
-- @docs/api/openapi.yaml@ の全エンドポイント・HTTP メソッド・ステータスコード・認証要件と 1 対 1 に対応する。
type TamaTsuzuraApi
    = "api"
        :> (    "health"
                  :> Get '[JSON] HealthStatus
           :<|> "system"
                  :> "version"
                  :> SessionAuth
                  :> Get '[JSON] SystemVersionInfo
           :<|> "workspace"
                  :> WorkspaceApi
           :<|> "auth"
                  :> AuthApi
           :<|> "me"
                  :> MeApi
           :<|> "documents"
                  :> DocumentsApi
           :<|> "tags"
                  :> TagsApi
           :<|> "folders"
                  :> FoldersApi
           :<|> "templates"
                  :> TemplatesApi
           :<|> "public"
                  :> PublicApi
           )

-- | 1 リリース過渡期用の後方互換ルートエイリアス (M80 RF-API-05)。
-- 旧キャッシュ済み PWA / Service Worker からの切替過渡期リクエストを透過的に受理するため、
-- 正規 API ('TamaTsuzuraApi') とは分離して定義し、OpenAPI 正規仕様には含めない。
type TransitionalLegacyApi
    = "api"
        :> (    "auth"
                  :> LegacyAuthApi
           :<|> "documents"
                  :> Capture "id" DocumentIdParam
                  :> "share"
                  :> LegacyDocumentShareApi
           :<|> "tags"
                  :> LegacyTagsApi
           )

-- | サーバ実行時にマウントする全 API 型 (正規 'TamaTsuzuraApi' ＋ 過渡期 'TransitionalLegacyApi')。
type FullServerApi = TamaTsuzuraApi :<|> TransitionalLegacyApi

-- | ワークスペース統合取得 (@/api/workspace/...@) の Servant 型定義 (M77 RF-API-04)。
type WorkspaceApi
    = "bootstrap"
        :> SessionAuth
        :> QueryRecord WorkspaceBootstrapQueryTag WorkspaceBootstrapQuery
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] WorkspaceBootstrapResponse)

-- | 認証・セッション管理 (@/api/auth/...@) の正規 Servant 型定義 (M80 RF-API-05)。
-- 認証ライフサイクルとアクティブセッション管理のみを所管し、ユーザー属性・設定系は @/api/me/*@ へ分離した。
type AuthApi
    =      "register"
        :> IsSecure
        :> Header "Cookie" RawCookieHeader
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] RawRegisterRequest
        :> PostCreated '[JSON] (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
      :<|> "login"
        :> IsSecure
        :> Header "Cookie" RawCookieHeader
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] RawLoginRequest
        :> Post '[JSON] (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
      :<|> "logout"
        :> SessionCsrfAuth
        :> IsSecure
        :> Verb 'POST 204 '[JSON] (Headers '[Header "Set-Cookie" Text] NoContent)
      :<|> "sessions"
        :> SessionAuth
        :> Get '[JSON] ActiveSessionListResponse
      :<|> "sessions"
        :> "revoke-others"
        :> SessionCsrfAuth
        :> Post '[JSON] RevokeSessionsResponse
      :<|> "sessions"
        :> "revoke-all"
        :> SessionCsrfAuth
        :> IsSecure
        :> Post '[JSON] (Headers '[Header "Set-Cookie" Text] RevokeSessionsResponse)
      :<|> "sessions"
        :> Capture "session_id" SessionIdParam
        :> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent

-- | 認証済みユーザー自身のリソース (@/api/me/...@) の正規 Servant 型定義 (M80 RF-API-05)。
type MeApi
    =      SessionAuth
        :> Get '[JSON] AuthSessionResponse
      :<|> "profile"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateProfileRequest
        :> Put '[JSON] UserProfile
      :<|> "password"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] RawChangePasswordRequest
        :> Put '[JSON] (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
      :<|> "delete"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> ReqBody '[JSON] RawDeleteAccountRequest
        :> Verb 'POST 204 '[JSON] (Headers '[Header "Set-Cookie" Text] NoContent)
      :<|> "storage-usage"
        :> SessionAuth
        :> Get '[JSON] StorageUsageResponse
      :<|> "storage-usage"
        :> "documents"
        :> SessionAuth
        :> QueryRecord DocumentStorageUsageQueryTag DocumentStorageUsageQuery
        :> Get '[JSON] DocumentStorageUsageListResponse
      :<|> "trash-retention"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateTrashRetentionRequest
        :> Put '[JSON] TrashRetentionResponse
      :<|> "preferences"
        :> SessionAuth
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] UserPreferencesResponse)
      :<|> "preferences"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateUserPreferencesRequest
        :> Put '[JSON] UserPreferencesResponse
      :<|> "cursors"
        :> SessionAuth
        :> Get '[JSON] CursorPositionsResponse
      :<|> "cursors"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawBatchUpsertCursorsRequest
        :> Put '[JSON] BatchUpsertCursorsResponse

-- | 旧 @/api/auth/*@ ユーザー属性・設定系エンドポイントの過渡期エイリアス (M80 RF-API-05)。
type LegacyAuthApi
    =      "me"
        :> SessionAuth
        :> Get '[JSON] AuthSessionResponse
      :<|> "profile"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateProfileRequest
        :> Put '[JSON] UserProfile
      :<|> "password"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] RawChangePasswordRequest
        :> Put '[JSON] (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
      :<|> "account"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> ReqBody '[JSON] RawDeleteAccountRequest
        :> Verb 'DELETE 204 '[JSON] (Headers '[Header "Set-Cookie" Text] NoContent)
      :<|> "storage-usage"
        :> SessionAuth
        :> Get '[JSON] StorageUsageResponse
      :<|> "trash-retention"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateTrashRetentionRequest
        :> Put '[JSON] StorageUsageResponse
      :<|> "preferences"
        :> AuthPreferencesApi

-- | 旧ユーザー設定・カーソル同期 (@/api/auth/preferences...@) の過渡期エイリアス型定義。
type AuthPreferencesApi
    =      SessionAuth
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] UserPreferencesResponse)
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateUserPreferencesRequest
        :> Put '[JSON] UserPreferencesResponse
      :<|> "cursors"
        :> SessionAuth
        :> Get '[JSON] CursorPositionsResponse
      :<|> "cursors"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawBatchUpsertCursorsRequest
        :> Put '[JSON] BatchUpsertCursorsResponse

-- | 旧共有リンク Upsert (@POST /api/documents/{id}/share@) の過渡期エイリアス型定義。
type LegacyDocumentShareApi
    = SessionCsrfAuth
        :> Vault
        :> ReqBody '[JSON] RawUpsertDocumentShareRequest
        :> Post '[JSON] DocumentShareStatusResponse

-- | 旧タグ削除 (@DELETE /api/tags?tag=...@ / @DELETE /api/tags/{tag}@) の過渡期エイリアス型定義。
type LegacyTagsApi
    =      SessionCsrfAuth
        :> QueryParam "tag" TagParam
        :> Delete '[JSON] TagMutationResponse
      :<|> Capture "tag" TagParam
        :> SessionCsrfAuth
        :> Delete '[JSON] TagMutationResponse

-- | 文書コレクション配下 (@/api/documents...@) の Servant 型定義。
type DocumentsApi
    =      SessionAuth
        :> QueryRecord DocumentListQueryTag DocumentListQuery
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] DocumentListResponse)
      :<|> SessionCsrfAuth
        :> Header "Idempotency-Key" Text
        :> ReqBody '[JSON] RawCreateDocumentRequest
        :> UVerb 'POST '[JSON] '[WithStatus 201 Document, WithStatus 200 Document]
      :<|> "batch"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawDocumentBatchRequest
        :> Post '[JSON] DocumentBatchResponse
      :<|> "batch-fetch"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawBatchFetchDocumentsRequest
        :> Post '[JSON] BatchFetchDocumentsResponse
      :<|> Capture "id" DocumentIdParam
        :> DocumentByIdApi

-- | 単一文書リソース (@/api/documents/{id}...@) の Servant 型定義。
type DocumentByIdApi
    =      SessionAuth
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] Document)
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateDocumentRequest
        :> Put '[JSON] Document
      :<|> "pin"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateDocumentPinRequest
        :> Put '[JSON] DocumentSummary
      :<|> SessionCsrfAuth
        :> Delete '[JSON] Document
      :<|> "restore"
        :> SessionCsrfAuth
        :> Post '[JSON] Document
      :<|> "permanent"
        :> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent
      :<|> "backlinks"
        :> SessionAuth
        :> Get '[JSON] BacklinksResponse
      :<|> "share"
        :> DocumentShareApi
      :<|> "revisions"
        :> DocumentRevisionsApi

-- | 単一文書の公開共有設定リソース (@/api/documents/{id}/share@) の Servant 型定義。
type DocumentShareApi
    =      SessionAuth
        :> Get '[JSON] DocumentShareStatusResponse
      :<|> SessionCsrfAuth
        :> Vault
        :> ReqBody '[JSON] RawUpsertDocumentShareRequest
        :> Put '[JSON] DocumentShareStatusResponse
      :<|> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent

-- | 未認証公開共有閲覧リソース (@/api/public/shared/{token}...@) の Servant 型定義。
type PublicApi
    = "shared"
        :> Capture "token" ShareTokenParam
        :> (    Get '[JSON] PublicSharedDocumentResponse
           :<|> "unlock"
                  :> Vault
                  :> ReqBody '[JSON] RawUnlockSharedDocumentRequest
                  :> Post '[JSON] PublicSharedDocumentResponse
           )

-- | 単一文書のリビジョン履歴リソース (@/api/documents/{id}/revisions...@) の Servant 型定義。
type DocumentRevisionsApi
    =      SessionAuth
        :> QueryRecord RevisionListQueryTag RevisionListQuery
        :> Get '[JSON] RevisionListResponse
      :<|> "compare"
        :> SessionAuth
        :> QueryRecord CompareRevisionsQueryTag CompareRevisionsQuery
        :> Get '[JSON] RevisionCompareResponse
      :<|> "prune"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawPruneRevisionsRequest
        :> Post '[JSON] PruneRevisionsResponse
      :<|> Capture "revision" RevisionNumberParam
        :> DocumentRevisionByNumberApi

-- | 特定リビジョンリソース (@/api/documents/{id}/revisions/{revision}...@) の Servant 型定義。
type DocumentRevisionByNumberApi
    =      SessionAuth
        :> QueryParam "context" DiffContextParam
        :> Get '[JSON] RevisionDetail
      :<|> "metadata"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpdateRevisionMetadataRequest
        :> Put '[JSON] RevisionSummary
      :<|> "restore"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawRestoreRevisionRequest
        :> Post '[JSON] Document

-- | タグ管理 (@/api/tags...@) の正規 Servant 型定義 (M80 RF-API-05)。
-- @POST /api/folders/delete@ と対称な @POST /api/tags/delete@ を正規エンドポイントとする。
type TagsApi
    =      SessionAuth
        :> QueryParam "status" DocumentStatusParam
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] TagListResponse)
      :<|> "rename"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawRenameTagRequest
        :> Post '[JSON] TagMutationResponse
      :<|> "delete"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawDeleteTagRequest
        :> Post '[JSON] TagMutationResponse

-- | フォルダ管理 (@/api/folders...@) の Servant 型定義。
type FoldersApi
    =      SessionAuth
        :> QueryParam "status" DocumentStatusParam
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] FolderListResponse)
      :<|> "rename"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawRenameFolderRequest
        :> Post '[JSON] FolderMutationResponse
      :<|> "delete"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RawDeleteFolderRequest
        :> Post '[JSON] FolderMutationResponse

-- | 文書テンプレート管理 (@/api/templates...@) の Servant 型定義。
type TemplatesApi
    =      SessionAuth
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] TemplateListResponse)
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpsertTemplateRequest
        :> PostCreated '[JSON] DocumentTemplate
      :<|> Capture "id" TemplateIdParam
        :> TemplateByIdApi

-- | 単一文書テンプレートリソース (@/api/templates/{id}@) の Servant 型定義。
type TemplateByIdApi
    =      SessionAuth
        :> Header "If-None-Match" Text
        :> Get '[JSON] (Headers '[Header "ETag" Text] DocumentTemplate)
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] RawUpsertTemplateRequest
        :> Put '[JSON] DocumentTemplate
      :<|> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent

-- | OpenAPI 契約検証および正規ルーティング用の API プロキシ。
tamaTsuzuraApiProxy :: Proxy TamaTsuzuraApi
tamaTsuzuraApiProxy = Proxy

-- | 1 リリース過渡期用エイリアスルートのプロキシ (契約テストのポリシー網羅検査用)。
transitionalLegacyApiProxy :: Proxy TransitionalLegacyApi
transitionalLegacyApiProxy = Proxy

-- | サーバ実行時に Servant へマウントする全 API (正規＋過渡期エイリアス) のプロキシ。
fullServerApiProxy :: Proxy FullServerApi
fullServerApiProxy = Proxy

-- | WAI ミドルウェア層でルート単位に適用する認証ゲート種別。
data RouteAuthMode
    = RouteAuthNone
      -- ^ 未認証エンドポイントまたは未一致ルート (DB セッション照合を行わない)
    | RouteAuthSession
      -- ^ Cookie セッション認証のみ (読み取り系)
    | RouteAuthSessionCsrf
      -- ^ Cookie セッション認証＋@X-CSRF-Token@ 照合 (状態変更系)
    deriving (Eq, Show)

-- | ルート単位のリクエストボディ上限区分。
data RouteBodyLimitClass
    = BodyLimitDefault
      -- ^ 既定の安全上限 (16 KiB)
    | BodyLimitDocument
      -- ^ 文書作成・更新用の最大本文上限 (16 MiB)
    | BodyLimitPreferences
      -- ^ ユーザー設定同期用の上限 (512 KiB)
    | BodyLimitCursor
      -- ^ カーソル位置バッチ同期用の上限 (64 KiB)
    | BodyLimitBatch
      -- ^ 文書一括操作・一括取得用の上限 (64 KiB)
    | BodyLimitTemplate
      -- ^ 文書テンプレート作成・更新用の上限 (256 KiB)
    deriving (Eq, Show)

-- | ミドルウェア横断で共有する API ルート属性 (単一真実源)。
data ApiRoutePolicy = ApiRoutePolicy
    { authMode             :: !RouteAuthMode
    , bodyLimitClass       :: !RouteBodyLimitClass
    , slidingExtension     :: !Bool
    , emitAuthUserIdHeader :: !Bool
    , publicRobotsNoIndex  :: !Bool
    } deriving (Eq, Show)

-- | Servant API 型定義から自動抽出される 1 エンドポイントの契約仕様 (M77 RF-API-03 / M80 RF-API-05)。
data ApiRouteSpec = ApiRouteSpec
    { routeMethod       :: !Text
      -- ^ 大文字 HTTP メソッド (@"GET"@, @"POST"@, @"PUT"@, @"DELETE"@)
    , routePathSegments :: ![Text]
      -- ^ パスセグメント列 (キャプチャは @"{id}"@ 形式)
    , routeQueryParams  :: ![Text]
      -- ^ 宣言済みクエリパラメータ名一覧
    , routeAuthMode     :: !RouteAuthMode
      -- ^ Servant 型上の認証要件
    , routeSuccessCodes :: ![Int]
      -- ^ 正常応答 HTTP ステータスコード一覧 (@[200]@ / @[201]@ / @[201, 200]@ / @[204]@)
    , routeHasETag      :: !Bool
      -- ^ @If-None-Match@ / @ETag@ 条件付き GET に対応するか
    } deriving (Eq, Show)

-- | 'UVerb' の応答型リストから宣言済み正常ステータスコード一覧を型レベルで抽出する補助クラス。
class HasStatusCodes (as :: [Type]) where
    statusCodesOf :: Proxy as -> [Int]

instance HasStatusCodes '[] where
    statusCodesOf _ = []

instance (KnownNat status, HasStatusCodes rest) => HasStatusCodes (WithStatus status a ': rest) where
    statusCodesOf _ =
        fromInteger (natVal (Proxy @status)) : statusCodesOf (Proxy @rest)

-- | Servant API 型から全エンドポイントの契約仕様を型レベルで走査・収集するクラス。
class HasApiRoutes (api :: Type) where
    apiRoutesOf :: Proxy api -> [ApiRouteSpec]

instance (HasApiRoutes a, HasApiRoutes b) => HasApiRoutes (a :<|> b) where
    apiRoutesOf _ = apiRoutesOf (Proxy @a) <> apiRoutesOf (Proxy @b)

instance (KnownSymbol seg, HasApiRoutes rest) => HasApiRoutes ((seg :: Symbol) :> rest) where
    apiRoutesOf _ =
        let segTxt :: Text
            segTxt = Txt.pack (symbolVal (Proxy @seg))
        in  map (\ r -> r { routePathSegments = segTxt : r.routePathSegments }) (apiRoutesOf (Proxy @rest))

instance (KnownSymbol name, HasApiRoutes rest) => HasApiRoutes (Capture name a :> rest) where
    apiRoutesOf _ =
        let capTxt :: Text
            capTxt = "{" <> Txt.pack (symbolVal (Proxy @name)) <> "}"
        in  map (\ r -> r { routePathSegments = capTxt : r.routePathSegments }) (apiRoutesOf (Proxy @rest))

instance (KnownSymbol name, HasApiRoutes rest) => HasApiRoutes (QueryParam name a :> rest) where
    apiRoutesOf _ =
        let qp :: Text
            qp = Txt.pack (symbolVal (Proxy @name))
        in  map (\ r -> r { routeQueryParams = qp : r.routeQueryParams }) (apiRoutesOf (Proxy @rest))

instance (ParseQueryRecord tag a, HasApiRoutes rest) => HasApiRoutes (QueryRecord tag a :> rest) where
    apiRoutesOf _ =
        let qps :: [Text]
            qps = queryRecordParamNames (Proxy @tag)
        in  map (\ r -> r { routeQueryParams = qps <> r.routeQueryParams }) (apiRoutesOf (Proxy @rest))

instance (KnownSymbol name, HasApiRoutes rest) => HasApiRoutes (Header name a :> rest) where
    apiRoutesOf _ =
        let hdrName :: Text
            hdrName = Txt.pack (symbolVal (Proxy @name))
            isIfNoneMatch :: Bool
            isIfNoneMatch = hdrName == "If-None-Match"
        in  map (\ r -> r { routeHasETag = r.routeHasETag || isIfNoneMatch }) (apiRoutesOf (Proxy @rest))

instance HasApiRoutes rest => HasApiRoutes (ReqBody cts a :> rest) where
    apiRoutesOf _ = apiRoutesOf (Proxy @rest)

instance HasApiRoutes rest => HasApiRoutes (IsSecure :> rest) where
    apiRoutesOf _ = apiRoutesOf (Proxy @rest)

instance HasApiRoutes rest => HasApiRoutes (Vault :> rest) where
    apiRoutesOf _ = apiRoutesOf (Proxy @rest)

instance HasApiRoutes rest => HasApiRoutes (SessionAuth :> rest) where
    apiRoutesOf _ =
        map (\ r -> r { routeAuthMode = RouteAuthSession }) (apiRoutesOf (Proxy @rest))

instance HasApiRoutes rest => HasApiRoutes (SessionCsrfAuth :> rest) where
    apiRoutesOf _ =
        map (\ r -> r { routeAuthMode = RouteAuthSessionCsrf }) (apiRoutesOf (Proxy @rest))

instance (ReflectMethod method, KnownNat status) => HasApiRoutes (Verb method status cts a) where
    apiRoutesOf _ =
        [ ApiRouteSpec
            { routeMethod       = TxtEnc.decodeLatin1 (reflectMethod (Proxy @method))
            , routePathSegments = []
            , routeQueryParams  = []
            , routeAuthMode     = RouteAuthNone
            , routeSuccessCodes = [fromInteger (natVal (Proxy @status))]
            , routeHasETag      = False
            }
        ]

instance (ReflectMethod method, HasStatusCodes as) => HasApiRoutes (UVerb method cts as) where
    apiRoutesOf _ =
        [ ApiRouteSpec
            { routeMethod       = TxtEnc.decodeLatin1 (reflectMethod (Proxy @method))
            , routePathSegments = []
            , routeQueryParams  = []
            , routeAuthMode     = RouteAuthNone
            , routeSuccessCodes = statusCodesOf (Proxy @as)
            , routeHasETag      = False
            }
        ]

-- | 指定した Servant API 型の全ルート仕様を収集する。
collectApiRoutes :: HasApiRoutes api => Proxy api -> [ApiRouteSpec]
collectApiRoutes = apiRoutesOf

-- | パスセグメント列が API 名前空間 (@/api/...@) に属するか判定する。
isApiPathSegments :: [Text] -> Bool
isApiPathSegments ("api" : _) = True
isApiPathSegments _           = False

-- | Servant の内部ルータが 'Wai.pathInfo' を消費した場合でも元のパスを正確に判定できるよう、
-- 'Wai.rawPathInfo' (空なら 'Wai.pathInfo') から空セグメントを除いたパスセグメント列を返す。
normalizedRequestPathSegments :: Wai.Request -> [Text]
normalizedRequestPathSegments req =
    let rawSegs :: [Text]
        rawSegs =
            if BS.null (Wai.rawPathInfo req)
                then Wai.pathInfo req
                else Http.decodePathSegments (Wai.rawPathInfo req)
    in  filter (not . Txt.null) rawSegs

-- | (HTTP メソッド, 正規化パスセグメント列) から当該ルートのミドルウェア属性を解決する。
resolveApiRoutePolicy :: Http.Method -> [Text] -> ApiRoutePolicy
resolveApiRoutePolicy method segs = case (method, segs) of
    -- 未認証公開 API (/api/public/*): 全メソッド・全配下に X-Robots-Tag を付与
    (_, "api" : "public" : _) ->
        unauthedPolicy { publicRobotsNoIndex = True }

    -- システム・ワークスペース統合
    (m, ["api", "system", "version"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "workspace", "bootstrap"]) | m == Http.methodGet ->
        readAuthPolicy

    -- 認証・セッション管理 (/api/auth/*)
    (m, ["api", "auth", "logout"]) | m == Http.methodPost ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "auth", "sessions"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "sessions", "revoke-others"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "auth", "sessions", "revoke-all"]) | m == Http.methodPost ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "auth", "sessions", _]) | m == Http.methodDelete ->
        writeAuthPolicy

    -- 認証済みユーザー自身のリソース (/api/me/* 正規ルート、M80 RF-API-05)
    (m, ["api", "me"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "me", "profile"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "me", "password"]) | m == Http.methodPut ->
        writeAuthPolicy { slidingExtension = False }
    (m, ["api", "me", "delete"]) | m == Http.methodPost ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "me", "storage-usage"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "me", "storage-usage", "documents"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "me", "trash-retention"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "me", "preferences"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "me", "preferences"]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitPreferences }
    (m, ["api", "me", "cursors"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "me", "cursors"]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitCursor }

    -- 過渡期エイリアス: 旧 /api/auth/* ユーザー属性・設定系 (M80 RF-API-05)
    (m, ["api", "auth", "me"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "profile"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "auth", "password"]) | m == Http.methodPut ->
        writeAuthPolicy { slidingExtension = False }
    (m, ["api", "auth", "account"]) | m == Http.methodDelete ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "auth", "storage-usage"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "trash-retention"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "auth", "preferences"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "preferences"]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitPreferences }
    (m, ["api", "auth", "preferences", "cursors"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "preferences", "cursors"]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitCursor }

    -- 文書 CRUD・バッチ・共有・リビジョン
    (m, ["api", "documents"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents"]) | m == Http.methodPost ->
        writeAuthPolicy { bodyLimitClass = BodyLimitDocument }
    (m, ["api", "documents", "batch"]) | m == Http.methodPost ->
        writeAuthPolicy { bodyLimitClass = BodyLimitBatch }
    (m, ["api", "documents", "batch-fetch"]) | m == Http.methodPost ->
        writeAuthPolicy { bodyLimitClass = BodyLimitBatch }
    (m, ["api", "documents", _]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitDocument }
    (m, ["api", "documents", _]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "documents", _, "pin"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "documents", _, "restore"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "documents", _, "permanent"]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "documents", _, "backlinks"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "share"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "share"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "documents", _, "share"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "documents", _, "share"]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "documents", _, "revisions"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "revisions", "prune"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "documents", _, "revisions", _]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "revisions", _, "metadata"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "documents", _, "revisions", _, "restore"]) | m == Http.methodPost ->
        writeAuthPolicy

    -- タグ・フォルダ・テンプレート (過渡期旧タグ削除エイリアス含む)
    (m, ["api", "tags"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "tags", "rename"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "tags", "delete"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "tags"]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "tags", _]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "folders"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "folders", "rename"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "folders", "delete"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "templates"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "templates"]) | m == Http.methodPost ->
        writeAuthPolicy { bodyLimitClass = BodyLimitTemplate }
    (m, ["api", "templates", _]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "templates", _]) | m == Http.methodPut ->
        writeAuthPolicy { bodyLimitClass = BodyLimitTemplate }
    (m, ["api", "templates", _]) | m == Http.methodDelete ->
        writeAuthPolicy

    -- その他 (health, register, login, 404/405 対象)
    _ ->
        unauthedPolicy
  where
    unauthedPolicy :: ApiRoutePolicy
    unauthedPolicy = ApiRoutePolicy
        { authMode             = RouteAuthNone
        , bodyLimitClass       = BodyLimitDefault
        , slidingExtension     = False
        , emitAuthUserIdHeader = False
        , publicRobotsNoIndex  = False
        }

    readAuthPolicy :: ApiRoutePolicy
    readAuthPolicy = ApiRoutePolicy
        { authMode             = RouteAuthSession
        , bodyLimitClass       = BodyLimitDefault
        , slidingExtension     = True
        , emitAuthUserIdHeader = True
        , publicRobotsNoIndex  = False
        }

    writeAuthPolicy :: ApiRoutePolicy
    writeAuthPolicy = ApiRoutePolicy
        { authMode             = RouteAuthSessionCsrf
        , bodyLimitClass       = BodyLimitDefault
        , slidingExtension     = True
        , emitAuthUserIdHeader = True
        , publicRobotsNoIndex  = False
        }

-- | Servant のフレームワーク起因エラー (JSON デコード失敗・URL/クエリパース失敗・404 等) を
-- OpenAPI 準拠の JSON 'ApiError' 形式で返却するための 'ErrorFormatters'。
-- 'urlParseErrorFormatter' はドメイン型ラッパの内部フィールドタグを復元して正確な @field@ を返し、
-- 'bodyParserErrorFormatter' も Aeson のパス情報から可能な限り @field@ を補完する。
apiErrorFormatters :: ErrorFormatters
apiErrorFormatters = defaultErrorFormatters
    { bodyParserErrorFormatter  = formatBodyParseError
    , urlParseErrorFormatter    = formatUrlParseError
    , headerParseErrorFormatter = formatHeaderParseError
    , notFoundErrorFormatter    = formatNotFound
    }
  where
    formatBodyParseError :: a -> b -> String -> ServerError
    formatBodyParseError _ _ msg =
        let msgTxt :: Text
            msgTxt = Txt.pack msg
        in  apiErrorToServerError (mkApiError ErrValidation msgTxt (extractAesonErrorField msgTxt))

    formatUrlParseError :: a -> b -> String -> ServerError
    formatUrlParseError _ _ msg =
        let (mFld, cleanMsg) = decodeTaggedFieldError (Txt.pack msg)
        in  apiErrorToServerError (mkApiError ErrValidation cleanMsg mFld)

    formatHeaderParseError :: a -> b -> String -> ServerError
    formatHeaderParseError _ _ msg =
        apiErrorToServerError (mkApiError ErrValidation (Txt.pack msg) Nothing)

    formatNotFound :: a -> ServerError
    formatNotFound _ =
        apiErrorToServerError (mkApiError ErrNotFound "Endpoint not found" Nothing)
