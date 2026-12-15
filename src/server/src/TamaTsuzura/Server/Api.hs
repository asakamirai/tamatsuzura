{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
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
    , AuthApi
    , AuthPreferencesApi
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
      -- * ルート属性表 (単一真実源)
    , RouteAuthMode(..)
    , RouteBodyLimitClass(..)
    , ApiRoutePolicy(..)
    , isApiPathSegments
    , normalizedRequestPathSegments
    , resolveApiRoutePolicy
      -- * リクエストパラメータ検証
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

import           Data.Aeson                       (encode)
import           Data.Bifunctor                   (first)
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString                  as BS
import qualified Data.ByteString.Char8            as BS8
import qualified Data.Char                        as Char
import           Data.Proxy                       (Proxy(..))
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import qualified Data.Text.Encoding               as TxtEnc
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
    , ReqBody
    , ServerError(..)
    , StdMethod(DELETE, POST)
    , Vault
    , Verb
    , defaultErrorFormatters
    , type (:<|>)
    , type (:>)
    )
import           Servant.Server.Experimental.Auth (AuthServerData)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest
    , DeleteFolderRequest
    , DocumentBatchRequest
    , DocumentBatchResponse
    , DocumentListQuery(..)
    , DocumentListResponse
    , DocumentSortOrder
    , DocumentStatusFilter
    , FolderFilter(..)
    , FolderListResponse
    , FolderMutationResponse
    , HealthStatus
    , ListLimit
    , ListOffset
    , RenameFolderRequest
    , RenameTagRequest
    , SearchQuery
    , SystemVersionInfo
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse
    , TagMutationResponse
    , UpdateDocumentPinRequest
    , UpdateDocumentRequest
    , defaultDocumentSortOrder
    , defaultDocumentStatusFilter
    , defaultListLimitValue
    , defaultListOffsetValue
    , defaultTagFilterMode
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , parseTagFilterMode
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse
    , AuthSessionResponse
    , ChangePasswordRequest
    , DeleteAccountRequest
    , LoginRequest
    , RegisterRequest
    , RevokeSessionsResponse
    , SessionId
    , StorageUsageResponse
    , UpdateProfileRequest
    , UpdateTrashRetentionRequest
    , UserProfile
    , mkSessionId
    )
import           TamaTsuzura.Common.Diff          (defaultContextLines)
import           TamaTsuzura.Common.DocLink       (BacklinksResponse)
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentFormat
    , DocumentId
    , DocumentSummary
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
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest
    , BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UpdateUserPreferencesRequest
    , UserPreferencesResponse
    )
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    , RevisionSummary
    , UpdateRevisionMetadataRequest
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse
    , PublicSharedDocumentResponse
    , ShareToken
    , UnlockSharedDocumentRequest
    , UpsertDocumentShareRequest
    , mkShareToken
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , TemplateId
    , TemplateListResponse
    , UpsertTemplateRequest
    , mkTemplateId
    )
import           TamaTsuzura.Common.Validation
    ( maxDiffContextLines
    , maxListLimit
    , minDiffContextLines
    , minListLimit
    , minRevisionNumber
    )
import           TamaTsuzura.Server.Storage.Auth  (AuthenticatedSession)
import           Text.Read                        (readMaybe)

-- | Servant 'AuthProtect' 用の独自認証方式タグ。
-- 型レベル文字列 (@Symbol@) を直接タグに用いると 'AuthServerData' が孤立型族インスタンス
-- (@-Worphans@) となるため、本モジュール固有の昇格データ型を用いる。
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
-- 'CsrfVerifiedSession' と別型に分離することで、Servant の 'Context' 解決を一意にしつつ
-- 状態変更ハンドラでの CSRF 検証漏れをコンパイル時に防止する。
newtype SessionAuthContext = SessionAuthContext
    { authenticated :: AuthenticatedSession
      -- ^ SQLite で検証済みのセッションおよび所有ユーザープロフィール
    } deriving (Eq, Show)

-- | Cookie セッション認証および @X-CSRF-Token@ 照合 ('SessionCsrfAuth') を通過したセッションコンテキスト。
-- すべての状態変更エンドポイントハンドラは本型を引数に要求することで CSRF 検証を型レベルで強制する。
newtype CsrfVerifiedSession = CsrfVerifiedSession
    { authenticated :: AuthenticatedSession
      -- ^ SQLite で検証済みかつ CSRF 照合済みのセッションおよび所有ユーザープロフィール
    } deriving (Eq, Show)

type instance AuthServerData SessionAuth     = SessionAuthContext
type instance AuthServerData SessionCsrfAuth = CsrfVerifiedSession

-- | @Cookie@ ヘッダを UTF-8 検証で 400 にせず生のバイト列のまま受け取るための薄いラッパ。
-- 同一オリジン上の無関係な第三者 Cookie に非 UTF-8 値が含まれていても、ログイン・新規登録が
-- 誤って 400 Bad Request にならないようにするために用いる。
newtype RawCookieHeader = RawCookieHeader
    { unWrap :: ByteString
      -- ^ 生の @Cookie@ ヘッダ値バイト列
    } deriving (Eq, Show)

instance FromHttpApiData RawCookieHeader where
    parseUrlPiece = Right . RawCookieHeader . TxtEnc.encodeUtf8
    parseHeader   = Right . RawCookieHeader

-- | @User-Agent@ ヘッダを UTF-8 検証で 400 にせず生のバイト列のまま受け取るための薄いラッパ。
-- 非標準バイト列を含むクライアント UA であってもログイン・新規登録・パスワード変更を阻害せず、
-- ハンドラ側で安全にデコード・サニタイズ要約する。
newtype RawUserAgentHeader = RawUserAgentHeader
    { unWrap :: ByteString
      -- ^ 生の @User-Agent@ ヘッダ値バイト列
    } deriving (Eq, Show)

instance FromHttpApiData RawUserAgentHeader where
    parseUrlPiece = Right . RawUserAgentHeader . TxtEnc.encodeUtf8
    parseHeader   = Right . RawUserAgentHeader

-- | TamaTsuzura REST API 全体の Servant 型定義。
-- @docs/api/openapi.yaml@ の全エンドポイント・HTTP メソッド・ステータスコード・認証要件と 1 対 1 に対応する。
type TamaTsuzuraApi
    = "api"
        :> (    "health"
                  :> Get '[JSON] HealthStatus
           :<|> "system"
                  :> "version"
                  :> SessionAuth
                  :> Get '[JSON] SystemVersionInfo
           :<|> "auth"
                  :> AuthApi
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

-- | 認証・セッション管理 (@/api/auth/...@) の Servant 型定義。
type AuthApi
    =      "register"
        :> IsSecure
        :> Header "Cookie" RawCookieHeader
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] RegisterRequest
        :> PostCreated '[JSON] (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
      :<|> "login"
        :> IsSecure
        :> Header "Cookie" RawCookieHeader
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] LoginRequest
        :> Post '[JSON] (Headers '[Header "Set-Cookie" Text, Header "X-TamaTsuzura-User-Id" Text] AuthSessionResponse)
      :<|> "logout"
        :> SessionCsrfAuth
        :> IsSecure
        :> Verb 'POST 204 '[JSON] (Headers '[Header "Set-Cookie" Text] NoContent)
      :<|> "me"
        :> SessionAuth
        :> Get '[JSON] AuthSessionResponse
      :<|> "profile"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateProfileRequest
        :> Put '[JSON] UserProfile
      :<|> "password"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> Header "User-Agent" RawUserAgentHeader
        :> ReqBody '[JSON] ChangePasswordRequest
        :> Put '[JSON] (Headers '[Header "Set-Cookie" Text] AuthSessionResponse)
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
        :> Capture "sessionId" Text
        :> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent
      :<|> "account"
        :> SessionCsrfAuth
        :> IsSecure
        :> Vault
        :> ReqBody '[JSON] DeleteAccountRequest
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

-- | ユーザー設定・文書別カーソル位置同期 (@/api/auth/preferences...@) の Servant 型定義。
type AuthPreferencesApi
    =      SessionAuth
        :> Get '[JSON] UserPreferencesResponse
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateUserPreferencesRequest
        :> Put '[JSON] UserPreferencesResponse
      :<|> "cursors"
        :> SessionAuth
        :> Get '[JSON] CursorPositionsResponse
      :<|> "cursors"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] BatchUpsertCursorsRequest
        :> Put '[JSON] BatchUpsertCursorsResponse

-- | 文書コレクション配下 (@/api/documents...@) の Servant 型定義。
type DocumentsApi
    =      SessionAuth
        :> QueryParam "status" Text
        :> QueryParam "tag" Text
        :> QueryParam "tags" Text
        :> QueryParam "tag_mode" Text
        :> QueryParam "untagged" Text
        :> QueryParam "folder" Text
        :> QueryParam "include_subfolders" Text
        :> QueryParam "unfoldered" Text
        :> QueryParam "format" Text
        :> QueryParam "pinned" Text
        :> QueryParam "q" Text
        :> QueryParam "sort" Text
        :> QueryParam "limit" Text
        :> QueryParam "offset" Text
        :> Get '[JSON] DocumentListResponse
      :<|> SessionCsrfAuth
        :> Header "Idempotency-Key" Text
        :> ReqBody '[JSON] CreateDocumentRequest
        :> PostCreated '[JSON] Document
      :<|> "batch"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] DocumentBatchRequest
        :> Post '[JSON] DocumentBatchResponse
      :<|> Capture "id" Text
        :> DocumentByIdApi

-- | 単一文書リソース (@/api/documents/{id}...@) の Servant 型定義。
type DocumentByIdApi
    =      SessionAuth
        :> Get '[JSON] Document
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateDocumentRequest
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

-- | 単一文書の公開共有設定リソース (@/api/documents/{id}/share@) の Servant 型定義 (M71 Phase 3)。
type DocumentShareApi
    =      SessionAuth
        :> Get '[JSON] DocumentShareStatusResponse
      :<|> SessionCsrfAuth
        :> Vault
        :> ReqBody '[JSON] UpsertDocumentShareRequest
        :> Post '[JSON] DocumentShareStatusResponse
      :<|> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent

-- | 未認証公開共有閲覧リソース (@/api/public/shared/{token}...@) の Servant 型定義 (M71 Phase 3)。
type PublicApi
    = "shared"
        :> Capture "token" Text
        :> (    Get '[JSON] PublicSharedDocumentResponse
           :<|> "unlock"
                  :> Vault
                  :> ReqBody '[JSON] UnlockSharedDocumentRequest
                  :> Post '[JSON] PublicSharedDocumentResponse
           )

-- | 単一文書のリビジョン履歴リソース (@/api/documents/{id}/revisions...@) の Servant 型定義。
type DocumentRevisionsApi
    =      SessionAuth
        :> QueryParam "named_only" Text
        :> QueryParam "q" Text
        :> QueryParam "limit" Text
        :> QueryParam "offset" Text
        :> Get '[JSON] RevisionListResponse
      :<|> "compare"
        :> SessionAuth
        :> QueryParam "from" Text
        :> QueryParam "to" Text
        :> QueryParam "context" Text
        :> Get '[JSON] RevisionCompareResponse
      :<|> Capture "revision" Text
        :> DocumentRevisionByNumberApi

-- | 特定リビジョンリソース (@/api/documents/{id}/revisions/{revision}...@) の Servant 型定義。
type DocumentRevisionByNumberApi
    =      SessionAuth
        :> QueryParam "context" Text
        :> Get '[JSON] RevisionDetail
      :<|> "metadata"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] UpdateRevisionMetadataRequest
        :> Put '[JSON] RevisionSummary
      :<|> "restore"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RestoreRevisionRequest
        :> Post '[JSON] Document

-- | タグ管理 (@/api/tags...@) の Servant 型定義 (M66)。
type TagsApi
    =      SessionAuth
        :> QueryParam "status" Text
        :> Get '[JSON] TagListResponse
      :<|> "rename"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RenameTagRequest
        :> Post '[JSON] TagMutationResponse
      :<|> SessionCsrfAuth
        :> QueryParam "tag" Text
        :> Delete '[JSON] TagMutationResponse
      :<|> Capture "tag" Text
        :> SessionCsrfAuth
        :> Delete '[JSON] TagMutationResponse

-- | フォルダ管理 (@/api/folders...@) の Servant 型定義 (M66)。
type FoldersApi
    =      SessionAuth
        :> QueryParam "status" Text
        :> Get '[JSON] FolderListResponse
      :<|> "rename"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] RenameFolderRequest
        :> Post '[JSON] FolderMutationResponse
      :<|> "delete"
        :> SessionCsrfAuth
        :> ReqBody '[JSON] DeleteFolderRequest
        :> Post '[JSON] FolderMutationResponse

-- | 文書テンプレート管理 (@/api/templates...@) の Servant 型定義 (M66 Phase 3)。
type TemplatesApi
    =      SessionAuth
        :> Get '[JSON] TemplateListResponse
      :<|> SessionCsrfAuth
        :> ReqBody '[JSON] UpsertTemplateRequest
        :> PostCreated '[JSON] DocumentTemplate
      :<|> Capture "id" Text
        :> TemplateByIdApi

-- | 単一文書テンプレートリソース (@/api/templates/{id}@) の Servant 型定義 (M66 Phase 3)。
type TemplateByIdApi
    =      SessionCsrfAuth
        :> ReqBody '[JSON] UpsertTemplateRequest
        :> Put '[JSON] DocumentTemplate
      :<|> SessionCsrfAuth
        :> Verb 'DELETE 204 '[JSON] NoContent

-- | Servant のルーティング解決に用いる API プロキシ。
tamaTsuzuraApiProxy :: Proxy TamaTsuzuraApi
tamaTsuzuraApiProxy = Proxy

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
      -- ^ 文書一括操作用の上限 (64 KiB)
    | BodyLimitTemplate
      -- ^ 文書テンプレート作成・更新用の上限 (256 KiB)
    deriving (Eq, Show)

-- | ミドルウェア横断で共有する API ルート属性 (単一真実源、M75 RF-SRV-03)。
-- ボディ上限・認証要否・スライディング延長・@X-TamaTsuzura-User-Id@ 付与・公開 @X-Robots-Tag@ を
-- 'TamaTsuzuraApi' の定義直下で一元管理し、複数ミドルウェア間のパス判定乖離を防ぐ。
data ApiRoutePolicy = ApiRoutePolicy
    { authMode             :: !RouteAuthMode
      -- ^ 当該 (HTTP メソッド, パス) に対する認証ゲート種別
    , bodyLimitClass       :: !RouteBodyLimitClass
      -- ^ リクエストボディ上限区分
    , slidingExtension     :: !Bool
      -- ^ 認証通過時にスライディングセッション延長を行うか (セッション破棄・ローテーション系は 'False')
    , emitAuthUserIdHeader :: !Bool
      -- ^ 認証済み 2xx 応答へ @X-TamaTsuzura-User-Id@ を付与するか (ログアウト・全失効・退会は 'False')
    , publicRobotsNoIndex  :: !Bool
      -- ^ 未認証公開 API として @X-Robots-Tag: noindex, nofollow@ を付与するか
    } deriving (Eq, Show)

-- | パスセグメント列が API 名前空間 (@/api/...@) に属するか判定する。
-- 'TamaTsuzura.Server.Static' と 'TamaTsuzura.Server.App' の双方で同一境界を共有する。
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
-- 未一致ルートや許可外メソッドには 'RouteAuthNone' を返し、Servant 本来の 404/405 応答を妨げない。
resolveApiRoutePolicy :: Http.Method -> [Text] -> ApiRoutePolicy
resolveApiRoutePolicy method segs = case (method, segs) of
    -- 未認証公開 API (/api/public/*): 全メソッド・全配下に X-Robots-Tag を付与
    (_, "api" : "public" : _) ->
        unauthedPolicy { publicRobotsNoIndex = True }

    -- システム
    (m, ["api", "system", "version"]) | m == Http.methodGet ->
        readAuthPolicy

    -- 認証・セッション管理
    (m, ["api", "auth", "logout"]) | m == Http.methodPost ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "auth", "me"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "profile"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "auth", "password"]) | m == Http.methodPut ->
        writeAuthPolicy { slidingExtension = False }
    (m, ["api", "auth", "sessions"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "auth", "sessions", "revoke-others"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "auth", "sessions", "revoke-all"]) | m == Http.methodPost ->
        writeAuthPolicy { slidingExtension = False, emitAuthUserIdHeader = False }
    (m, ["api", "auth", "sessions", _]) | m == Http.methodDelete ->
        writeAuthPolicy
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
    (m, ["api", "documents", _, "share"]) | m == Http.methodPost ->
        writeAuthPolicy
    (m, ["api", "documents", _, "share"]) | m == Http.methodDelete ->
        writeAuthPolicy
    (m, ["api", "documents", _, "revisions"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "revisions", _]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "documents", _, "revisions", _, "metadata"]) | m == Http.methodPut ->
        writeAuthPolicy
    (m, ["api", "documents", _, "revisions", _, "restore"]) | m == Http.methodPost ->
        writeAuthPolicy

    -- タグ・フォルダ・テンプレート
    (m, ["api", "tags"]) | m == Http.methodGet ->
        readAuthPolicy
    (m, ["api", "tags", "rename"]) | m == Http.methodPost ->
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

-- | @GET /api/documents@ の未検証クエリパラメータ群。
-- 各パラメータを 'Text' として受け取り、'parseDocumentListQuery' でドメイン型へ検証変換することで
-- どのクエリパラメータが不正であったか (@field@) を厳密な 'ApiError' JSON として返却できる。
data RawDocumentListQuery = RawDocumentListQuery
    { rawStatus            :: !(Maybe Text)
      -- ^ @status@ クエリ文字列
    , rawTag               :: !(Maybe Text)
      -- ^ @tag@ クエリ文字列 (単一タグ指定・後方互換)
    , rawTags              :: !(Maybe Text)
      -- ^ @tags@ クエリ文字列 (カンマ区切り複数タグ指定)
    , rawTagMode           :: !(Maybe Text)
      -- ^ @tag_mode@ クエリ文字列 (@"and"@ または @"or"@、既定 @"and"@)
    , rawUntagged          :: !(Maybe Text)
      -- ^ @untagged@ クエリ文字列 (@"true"@ でタグなし文書のみへ絞り込む)
    , rawFolder            :: !(Maybe Text)
      -- ^ @folder@ クエリ文字列
    , rawIncludeSubfolders :: !(Maybe Text)
      -- ^ @include_subfolders@ クエリ文字列
    , rawUnfoldered        :: !(Maybe Text)
      -- ^ @unfoldered@ クエリ文字列 (@"true"@ でルート直下のみへ絞り込む)
    , rawFormat            :: !(Maybe Text)
      -- ^ @format@ クエリ文字列 (@"markdown"@ または @"plain_text"@)
    , rawPinned            :: !(Maybe Text)
      -- ^ @pinned@ クエリ文字列 (@"true"@ でピン留め文書のみへ絞り込む)
    , rawSearch            :: !(Maybe Text)
      -- ^ @q@ クエリ文字列
    , rawSort              :: !(Maybe Text)
      -- ^ @sort@ クエリ文字列
    , rawLimit             :: !(Maybe Text)
      -- ^ @limit@ クエリ文字列
    , rawOffset            :: !(Maybe Text)
      -- ^ @offset@ クエリ文字列
    } deriving (Eq, Show)

-- | 全クエリパラメータ未指定を表す 'RawDocumentListQuery'。
emptyRawDocumentListQuery :: RawDocumentListQuery
emptyRawDocumentListQuery = RawDocumentListQuery
    { rawStatus            = Nothing
    , rawTag               = Nothing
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
    }

-- | 未検証クエリパラメータ群を検証済み 'DocumentListQuery' へ変換する。
parseDocumentListQuery :: RawDocumentListQuery -> Either ApiError DocumentListQuery
parseDocumentListQuery raw = do
    status            <- parseStatus raw.rawStatus
    mTag              <- parseTag raw.rawTag
    multiTags         <- parseTags raw.rawTags
    tagMode           <- parseTagMode raw.rawTagMode
    isUntagged        <- parseBoolParam "untagged" raw.rawUntagged
    tagFilter         <- resolveTagFilter mTag multiTags tagMode isUntagged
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
        }
  where
    parseStatus :: Maybe Text -> Either ApiError DocumentStatusFilter
    parseStatus = parseFoldersStatusQuery

    parseTag :: Maybe Text -> Either ApiError (Maybe Tag)
    parseTag Nothing  = Right Nothing
    parseTag (Just s) =
        fmap Just (first (withField "tag" . validationErrorToApiError) (mkTag s))

    parseTags :: Maybe Text -> Either ApiError [Tag]
    parseTags Nothing  = Right []
    parseTags (Just s) =
        let parts :: [Text]
            parts = Txt.splitOn "," s
        in  traverse (first (withField "tags" . validationErrorToApiError) . mkTag) parts

    parseTagMode :: Maybe Text -> Either ApiError TagFilterMode
    parseTagMode Nothing  = Right defaultTagFilterMode
    parseTagMode (Just s) = first validationErrorToApiError (parseTagFilterMode s)

    resolveTagFilter :: Maybe Tag -> [Tag] -> TagFilterMode -> Bool -> Either ApiError TagFilter
    resolveTagFilter mSingle extraTags mode isUntagged =
        let combined :: [Tag]
            combined = maybe extraTags (: extraTags) mSingle
        in  case (combined, isUntagged) of
                (_ : _, True) -> Left ApiError
                    { code    = ErrValidation
                    , message = "Cannot specify both tag/tags and untagged=true"
                    , field   = Just "untagged"
                    }
                ([], True)    -> Right TagFilterUntagged
                ([], False)   -> Right TagFilterAll
                (ts, False)   -> do
                    tagSet <- first (withField "tags" . validationErrorToApiError) (mkTagSet ts)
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
    parseBoolParam paramName (Just other)   = Left ApiError
        { code    = ErrValidation
        , message = "Invalid boolean for " <> paramName <> ": " <> other <> " (expected \"true\" or \"false\")"
        , field   = Just paramName
        }

    resolveFolderFilter :: Maybe FolderPath -> Bool -> Bool -> Either ApiError FolderFilter
    resolveFolderFilter (Just _)  _   True  = Left ApiError
        { code    = ErrValidation
        , message = "Cannot specify both folder and unfoldered=true"
        , field   = Just "unfoldered"
        }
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
    withField fieldName err = ApiError
        { code    = err.code
        , message = err.message
        , field   = Just fieldName
        }

-- | @GET /api/folders@ および @GET /api/documents@ 共通の @status@ クエリ検証関数。
parseFoldersStatusQuery :: Maybe Text -> Either ApiError DocumentStatusFilter
parseFoldersStatusQuery Nothing  = Right defaultDocumentStatusFilter
parseFoldersStatusQuery (Just s) = first validationErrorToApiError (parseDocumentStatusFilter s)

-- | @GET /api/documents/{id}/revisions@ の未検証クエリパラメータ群。
data RawRevisionListQuery = RawRevisionListQuery
    { rawNamedOnly :: !(Maybe Text)
      -- ^ @named_only@ クエリ文字列 (@"true"@ で名前付きスナップショットのみ)
    , rawSearch    :: !(Maybe Text)
      -- ^ @q@ クエリ文字列 (タイトル・メモ・ラベル・リビジョン番号横断検索)
    , rawLimit     :: !(Maybe Text)
      -- ^ @limit@ クエリ文字列
    , rawOffset    :: !(Maybe Text)
      -- ^ @offset@ クエリ文字列
    } deriving (Eq, Show)

-- | 全クエリパラメータ未指定を表す 'RawRevisionListQuery'。
emptyRawRevisionListQuery :: RawRevisionListQuery
emptyRawRevisionListQuery = RawRevisionListQuery
    { rawNamedOnly = Nothing
    , rawSearch    = Nothing
    , rawLimit     = Nothing
    , rawOffset    = Nothing
    }

-- | リビジョン履歴一覧取得の検証済みクエリ条件。
data RevisionListQuery = RevisionListQuery
    { namedOnly :: !Bool
      -- ^ 名前付きスナップショットのみへ絞り込むか (既定 'False')
    , search    :: !(Maybe SearchQuery)
      -- ^ 履歴検索クエリ (既定 'Nothing')
    , limit     :: !ListLimit
      -- ^ 1 回の取得件数上限
    , offset    :: !ListOffset
      -- ^ 取得開始位置のオフセット
    } deriving (Eq, Show)

-- | パラメータ未指定時の既定リビジョン一覧クエリ条件。
defaultRevisionListQuery :: RevisionListQuery
defaultRevisionListQuery = RevisionListQuery
    { namedOnly = False
    , search    = Nothing
    , limit     = defaultListLimitValue
    , offset    = defaultListOffsetValue
    }

-- | 未検証リビジョン一覧クエリを検証済み 'RevisionListQuery' へ変換する。
parseRevisionListQuery :: RawRevisionListQuery -> Either ApiError RevisionListQuery
parseRevisionListQuery raw = do
    namedOnlyFlag <- parseBoolParam "named_only" raw.rawNamedOnly
    mSearch       <- parseSearch raw.rawSearch
    limit         <- parseListLimitParam raw.rawLimit
    offset        <- parseListOffsetParam raw.rawOffset
    Right RevisionListQuery
        { namedOnly = namedOnlyFlag
        , search    = mSearch
        , limit     = limit
        , offset    = offset
        }
  where
    parseBoolParam :: Text -> Maybe Text -> Either ApiError Bool
    parseBoolParam _         Nothing        = Right False
    parseBoolParam _         (Just "true")  = Right True
    parseBoolParam _         (Just "false") = Right False
    parseBoolParam paramName (Just other)   = Left ApiError
        { code    = ErrValidation
        , message = "Invalid boolean for " <> paramName <> ": " <> other <> " (expected \"true\" or \"false\")"
        , field   = Just paramName
        }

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
      -- ^ 比較元リビジョン番号 (1 始まり)
    , toRevision   :: !RevisionNumber
      -- ^ 比較先リビジョン番号 (1 始まり)
    , contextLines :: !Int
      -- ^ unified diff のコンテキスト行数 (@minDiffContextLines .. maxDiffContextLines@、既定 @defaultContextLines@)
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
    parseRequired paramName Nothing       = Left ApiError
        { code    = ErrValidation
        , message = "Missing required query parameter: " <> paramName
        , field   = Just paramName
        }
    parseRequired paramName (Just rawVal) = parseNamedRevisionNumber paramName rawVal

-- | リビジョン差分 API (@GET .../revisions/{revision}@ / @GET .../revisions/compare@) 共通の
-- 任意 @context@ クエリパラメータ (@0..50@、未指定時は既定 'defaultContextLines') を検証する。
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
    withParamField err = ApiError
        { code    = err.code
        , message = err.message
        , field   = Just paramName
        }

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

-- | Servant のフレームワーク起因エラー (JSON デコード失敗・404 等) を
-- OpenAPI 準拠の JSON 'ApiError' 形式で返却するための 'ErrorFormatters'。
apiErrorFormatters :: ErrorFormatters
apiErrorFormatters = defaultErrorFormatters
    { bodyParserErrorFormatter  = formatBadRequest
    , urlParseErrorFormatter    = formatBadRequest
    , headerParseErrorFormatter = formatBadRequest
    , notFoundErrorFormatter    = formatNotFound
    }
  where
    formatBadRequest :: a -> b -> String -> ServerError
    formatBadRequest _ _ msg =
        apiErrorToServerError ApiError
            { code    = ErrValidation
            , message = Txt.pack msg
            , field   = Nothing
            }

    formatNotFound :: a -> ServerError
    formatNotFound _ =
        apiErrorToServerError ApiError
            { code    = ErrNotFound
            , message = "Endpoint not found"
            , field   = Nothing
            }

parseBoundedInteger ::
       Text
    -> Text
    -> Integer
    -> Integer
    -> (Text -> Text)
    -> Either ApiError Int
parseBoundedInteger paramName raw minVal maxVal mkOutOfRangeMsg =
    case parseStrictIntegerText raw of
        Nothing -> Left ApiError
            { code    = ErrValidation
            , message = "Invalid integer for " <> paramName <> ": " <> raw
            , field   = Just paramName
            }
        Just val
            | val < minVal || val > maxVal -> Left ApiError
                { code    = ErrValidation
                , message = mkOutOfRangeMsg raw
                , field   = Just paramName
                }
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
    -- 64-bit Int (19 桁 + 符号 1 文字) を大きく超える極長数字列での多倍長整数変換を事前に拒否する
    maxStrictIntChars :: Int
    maxStrictIntChars = 20
