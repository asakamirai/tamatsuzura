{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Api
    ( -- * ベース URL・アプリベースパス・HTTP トランスポート抽象
      ApiBaseUrl
    , defaultApiBaseUrl
    , mkApiBaseUrl
    , deriveApiBaseFromPathname
    , resolveApiBaseUrl
    , resolveApiBaseUrlWithAppBase
    , AppBasePath
    , defaultAppBasePath
    , parseAppBasePath
    , deriveAppBaseFromPathname
    , resolveAppBasePath
    , csrfHeaderName
    , authUserIdHeaderName
    , ifNoneMatchHeaderName
    , HttpMethod(..)
    , HttpRequest(..)
    , withKeepalive
    , HttpResponse(..)
    , mkHttpResponse
    , HttpTransport(..)
    , browserFetchTransport
    , EtagCache
    , EtagCacheLimits(..)
    , desktopEtagCacheLimits
    , mobileEtagCacheLimits
    , maxEtagCacheEntries
    , maxKnownEtagEntries
    , maxEtagCacheEntryBytes
    , maxEtagCacheTotalBytes
    , newEtagCache
    , clearEtagCache
    , releaseEtagCacheBodies
    , setEtagCacheLimits
    , ApiClient(..)
    , defaultApiClient
    , defaultApiClientWithEtagCache
    , withExpectedUserId
    , withEtagCache
    , clearApiClientEtagCache
    , releaseApiClientEtagCacheBodies
    , setApiClientEtagCacheLimits
    , withIfNoneMatchHeader
    , ConditionalResponse(..)
    , parseConditionalJsonResponse
      -- * クライアントエラー型
    , ApiClientError(..)
    , isUnauthorizedError
    , isAuthMismatchError
      -- * 純粋な URL 構築・リクエスト生成・レスポンス解析
    , percentEncodeQueryComponent
    , buildDocumentListQueryString
    , buildHealthRequest
    , buildGetSystemVersionRequest
    , buildRegisterRequest
    , buildLoginRequest
    , buildLogoutRequest
    , buildGetCurrentUserRequest
    , buildUpdateProfileRequest
    , buildChangePasswordRequest
    , buildListActiveSessionsRequest
    , buildRevokeSessionByIdRequest
    , buildRevokeOtherSessionsRequest
    , buildRevokeAllSessionsRequest
    , buildDeleteAccountRequest
    , buildGetStorageUsageRequest
    , buildGetDocumentStorageUsageRequest
    , buildUpdateTrashRetentionRequest
    , buildGetUserPreferencesRequest
    , buildUpdateUserPreferencesRequest
    , buildListUserCursorPositionsRequest
    , buildUpsertUserCursorPositionsRequest
    , buildWorkspaceBootstrapRequest
    , buildBatchFetchDocumentsRequest
    , buildListDocumentsRequest
    , buildCreateDocumentRequest
    , buildCreateDocumentRequestWithKey
    , buildGetDocumentRequest
    , buildUpdateDocumentRequest
    , buildSetDocumentPinnedRequest
    , buildSoftDeleteDocumentRequest
    , buildRestoreDocumentRequest
    , buildPermanentDeleteDocumentRequest
    , buildGetDocumentBacklinksRequest
    , buildGetDocumentShareRequest
    , buildUpsertDocumentShareRequest
    , buildDeleteDocumentShareRequest
    , buildGetPublicSharedDocumentRequest
    , buildUnlockPublicSharedDocumentRequest
    , buildBatchMutateDocumentsRequest
    , buildListTagsRequest
    , buildListTagsRequestWithStatus
    , buildRenameTagRequest
    , buildDeleteTagRequest
    , buildListFoldersRequest
    , buildListFoldersRequestWithStatus
    , buildRenameFolderRequest
    , buildDeleteFolderRequest
    , buildListTemplatesRequest
    , buildGetTemplateRequest
    , buildCreateTemplateRequest
    , buildUpdateTemplateRequest
    , buildDeleteTemplateRequest
    , buildRevisionListQueryString
    , buildRevisionListQueryStringWithFilter
    , buildListRevisionsRequest
    , buildListRevisionsRequestWithFilter
    , buildGetRevisionRequest
    , buildGetRevisionRequestWithContext
    , buildUpdateRevisionMetadataRequest
    , buildCompareRevisionsRequest
    , buildCompareRevisionsRequestWithContext
    , buildRestoreRevisionRequest
    , buildPruneDocumentRevisionsRequest
    , parseJsonResponse
    , parseNoContentResponse
      -- * 認証 REST API クライアント操作
    , registerUser
    , loginUser
    , logoutUser
    , getCurrentUser
    , updateUserProfile
    , changeUserPassword
    , fetchActiveSessions
    , revokeSessionById
    , revokeOtherSessions
    , revokeAllSessions
    , deleteAccount
    , fetchStorageUsage
    , fetchDocumentStorageUsage
    , updateTrashRetention
    , fetchUserPreferences
    , updateUserPreferences
    , updateUserPreferencesWithKeepalive
    , fetchUserCursorPositions
    , upsertUserCursorPositions
    , upsertUserCursorPositionsWithKeepalive
    , fetchWorkspaceBootstrap
    , batchFetchDocuments
      -- * 文書 REST API クライアント操作
    , fetchHealth
    , fetchSystemVersion
    , listDocuments
    , createDocument
    , createDocumentWithIdempotencyKey
    , getDocument
    , getDocumentConditional
    , updateDocument
    , setDocumentPinned
    , softDeleteDocument
    , restoreDocument
    , permanentDeleteDocument
    , getDocumentBacklinks
    , getDocumentShare
    , upsertDocumentShare
    , deleteDocumentShare
    , fetchPublicSharedDocument
    , unlockPublicSharedDocument
    , batchMutateDocuments
    , listTags
    , listTagsWithStatus
    , renameTag
    , deleteTag
    , listFolders
    , listFoldersWithStatus
    , renameFolder
    , deleteFolder
      -- * 文書テンプレート REST API クライアント操作 (M66 Phase 3 / M80 RF-API-05)
    , listTemplates
    , getTemplate
    , createTemplate
    , updateTemplate
    , deleteTemplate
      -- * リビジョン履歴 REST API クライアント操作
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , updateRevisionMetadata
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , restoreDocumentRevision
    , pruneDocumentRevisions
    ) where

import           Control.Applicative           ((<|>))
import           Control.Monad                 (when)
import           Data.Aeson                    (FromJSON, ToJSON)
import qualified Data.Aeson                    as Aeson
import           Data.Bits                     (shiftR, (.&.))
import           Data.ByteString               (ByteString)
import qualified Data.ByteString               as BS
import qualified Data.ByteString.Lazy          as LazyBS
import qualified Data.Char                     as Char
import           Data.Either                   (isRight)
import           Data.IORef                    (IORef, atomicModifyIORef', newIORef, readIORef)
import           Data.Map.Strict               (Map)
import qualified Data.Map.Strict               as Map
import           Data.Maybe                    (fromMaybe)
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Encoding            as TxtEnc
import           Data.Word                     (Word8)
import           TamaTsuzura.Client.Ffi        (RawFetchResult(..), fetchRawWithOptions)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , BatchFetchDocumentsRequest(..)
    , BatchFetchDocumentsResponse
    , BootstrapSection
    , CreateDocumentRequest
    , DeleteFolderRequest
    , DeleteTagRequest(..)
    , DocumentBatchRequest
    , DocumentBatchResponse
    , DocumentListQuery(..)
    , DocumentListResponse
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , FolderListResponse
    , FolderMutationResponse
    , HealthStatus
    , ListCursor
    , ListLimit
    , ListOffset
    , RenameFolderRequest
    , RenameTagRequest
    , SystemVersionInfo
    , TagFilter(..)
    , TagListResponse
    , TagMutationResponse
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest
    , WorkspaceBootstrapResponse
    , allBootstrapSections
    , defaultDocumentSortOrder
    , defaultListLimitValue
    , defaultListOffsetValue
    , defaultTagFilterMode
    , validateBatchFetchDocumentsRequest
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validateUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse
    , AuthSessionResponse
    , ChangePasswordRequest
    , CsrfToken
    , DeleteAccountRequest
    , DocumentStorageUsageListResponse
    , LoginRequest
    , RegisterRequest
    , RevokeSessionsResponse
    , SessionId
    , StorageUsageResponse
    , TrashRetentionResponse
    , UpdateProfileRequest
    , UpdateTrashRetentionRequest
    , UserId
    , UserProfile
    , validateChangePasswordRequest
    , validateRegisterRequest
    , validateUpdateTrashRetentionRequest
    )
import           TamaTsuzura.Common.DocLink    (BacklinksResponse)
import           TamaTsuzura.Common.Document   (Document(..), DocumentId, DocumentSummary(..), RevisionNumber, Tag, mkDocumentId, tagSetToList)
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest
    , BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UpdateUserPreferencesRequest
    , UserPreferencesResponse
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest
    , PruneRevisionsResponse
    , RestoreRevisionRequest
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
    , validateUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation (ValidationError)

-- | REST API 接続先のベース URL (末尾スラッシュを正規化除去済み)。
-- 既定値は空文字 (同一オリジンの相対パス @/api/...@) とし、CGI サブディレクトリ配置やテスト接続時は
-- 任意のプレフィックス (例: @"/notes"@ や @"http://127.0.0.1:8080"@) を指定できる。
newtype ApiBaseUrl = ApiBaseUrl
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText ApiBaseUrl where
    toText base = base.unWrap

instance Show ApiBaseUrl where
    show = Txt.unpack . toText

-- | 同一オリジン相対パス (@/api/...@) を指す既定の 'ApiBaseUrl'。
defaultApiBaseUrl :: ApiBaseUrl
defaultApiBaseUrl = ApiBaseUrl ""

-- | 文字列の前後の空白と末尾のスラッシュを正規化して 'ApiBaseUrl' を構築する。
mkApiBaseUrl :: Text -> ApiBaseUrl
mkApiBaseUrl raw = ApiBaseUrl (Txt.dropWhileEnd (== '/') (Txt.strip raw))

-- | 同一オリジン上のアプリルートパスプレフィックス (例: @""@, @"/editor"@)。
-- 'ApiBaseUrl' はクロスオリジン URL (例: @"http://127.0.0.1:8080"@) を許容するのに対し、
-- History API (@pushState@ / @replaceState@) は同一オリジンパスのみ受理するため型で厳密に分離する。
-- 空文字 (オリジンルート) または先頭 @/@・末尾 @/@ なしの正規化済みパスのみを保持する。
newtype AppBasePath = AppBasePath
    { unWrap :: Text
    } deriving (Eq, Ord)

instance ToText AppBasePath where
    toText base = base.unWrap

instance Show AppBasePath where
    show = Txt.unpack . toText

-- | オリジンルート (@/@) を表す既定の 'AppBasePath' (内部表現は空文字 @""@)。
defaultAppBasePath :: AppBasePath
defaultAppBasePath = AppBasePath ""

-- | 明示設定値 (@\<meta name="tamatsuzura-app-base"\>@ や ES モジュール解決パス) を
-- 同一オリジンパスとして検証・正規化する。
-- 空文字・スキーム付きクロスオリジン URL・プロトコル相対 URL (@//...@)・制御文字を含む入力は
-- 'Nothing' を返し、History API での @SecurityError@ やオープンリダイレクト相当の不正遷移を防ぐ。
parseAppBasePath :: Text -> Maybe AppBasePath
parseAppBasePath raw =
    let trimmed :: Text
        trimmed = Txt.takeWhile (\ ch -> ch /= '?' && ch /= '#') (Txt.strip raw)
    in  case Txt.uncons trimmed of
            Just ('/', _)
                | not (Txt.isPrefixOf "//" trimmed)
                    && not (Txt.any isDisallowedAppBaseChar trimmed) ->
                    Just (AppBasePath (Txt.dropWhileEnd (== '/') trimmed))
            _ -> Nothing

-- | ブラウザの現在パス (@window.location.pathname@) から同一オリジンの 'AppBasePath' を導出する。
-- サブディレクトリ配置 (@"/editor/"@, @"/editor/index.html"@) に加え、文書ディープリンクパス
-- (@"/documents/<docId>"@, @"/editor/documents/<docId>"@, 末尾スラッシュ付き含む) からも
-- 文書ルート接尾辞を除去して正しいアプリルートを算出する。
-- 先頭の連続スラッシュ (@"//editor/"@ 等) は単一スラッシュへ正規化し、禁止文字 (@\\@・制御文字・空白) を
-- 含む入力は安全のため 'defaultAppBasePath' へフォールバックする。
deriveAppBaseFromPathname :: Text -> AppBasePath
deriveAppBaseFromPathname rawPathname =
    let pathOnly :: Text
        pathOnly = Txt.takeWhile (\ ch -> ch /= '?' && ch /= '#') (Txt.strip rawPathname)
    in  case Txt.uncons pathOnly of
            Just ('/', _)
                | not (Txt.any isDisallowedAppBaseChar pathOnly) ->
                    let normalizedPath :: Text
                        normalizedPath = "/" <> Txt.dropWhile (== '/') pathOnly
                    in  case stripAppDeepLinkSuffix normalizedPath of
                            Just strippedBase -> AppBasePath strippedBase
                            Nothing ->
                                let (dirWithSlash, _) = Txt.breakOnEnd "/" normalizedPath
                                in  AppBasePath (Txt.dropWhileEnd (== '/') dirWithSlash)
            _ -> defaultAppBasePath
  where
    stripAppDeepLinkSuffix :: Text -> Maybe Text
    stripAppDeepLinkSuffix normalizedPath =
        let withoutTrailingSlash :: Text
            withoutTrailingSlash = fromMaybe normalizedPath (Txt.stripSuffix "/" normalizedPath)

            (beforeLastSlash, lastSegment) = Txt.breakOnEnd "/" withoutTrailingSlash
        in  case Txt.stripSuffix "/documents/" beforeLastSlash of
                Just prefix | isRight (mkDocumentId lastSegment) ->
                    Just (Txt.dropWhileEnd (== '/') prefix)
                _ -> case Txt.stripSuffix "/shared/" beforeLastSlash of
                    Just prefix | isRight (mkShareToken lastSegment) ->
                        Just (Txt.dropWhileEnd (== '/') prefix)
                    _ -> Nothing

isDisallowedAppBaseChar :: Char -> Bool
isDisallowedAppBaseChar ch = Char.isControl ch || Char.isSpace ch || ch == '\\'

-- | 明示設定 (@\<meta name="tamatsuzura-app-base"\>@)、ES モジュール基準パス (@import.meta.url@ 由来)、
-- および現在ブラウザパスから最終的な同一オリジン 'AppBasePath' を優先順位付きで解決する。
-- クロスオリジン URL 等が誤設定されても 'parseAppBasePath' で無視し安全にフォールバックする。
resolveAppBasePath :: Text -> Text -> Text -> AppBasePath
resolveAppBasePath configuredAppBase derivedModuleBase locationPathname =
    case parseAppBasePath configuredAppBase of
        Just base -> base
        Nothing   -> case parseAppBasePath derivedModuleBase of
            Just base -> base
            Nothing   -> deriveAppBaseFromPathname locationPathname

-- | ブラウザの現在パス (@window.location.pathname@) から API ベース URL を導出する。
-- サブディレクトリ配置や文書ディープリンクパス (@"/editor/documents/<docId>"@ 等) でも
-- 正しく @/editor/api/...@ へ自動接続できるよう 'deriveAppBaseFromPathname' に委譲する。
deriveApiBaseFromPathname :: Text -> ApiBaseUrl
deriveApiBaseFromPathname = ApiBaseUrl . toText . deriveAppBaseFromPathname

-- | 明示設定 (@\<meta name="tamatsuzura-api-base"\>@ 等) と現在のブラウザパスから
-- 最終的な 'ApiBaseUrl' を解決する。明示設定が空でない場合は明示設定を優先し、
-- 空の場合は 'deriveApiBaseFromPathname' へフォールバックする。
resolveApiBaseUrl :: Text -> Text -> ApiBaseUrl
resolveApiBaseUrl configuredBase locationPathname =
    resolveApiBaseUrlWithAppBase configuredBase (deriveAppBaseFromPathname locationPathname)

-- | 明示設定 (@\<meta name="tamatsuzura-api-base"\>@ 等) と解決済み 'AppBasePath' から
-- 最終的な 'ApiBaseUrl' を解決する。明示設定が空の場合は 'AppBasePath' を同一オリジン API ベースとして採用する。
resolveApiBaseUrlWithAppBase :: Text -> AppBasePath -> ApiBaseUrl
resolveApiBaseUrlWithAppBase configuredBase appBase
    | Txt.null trimmed = ApiBaseUrl (toText appBase)
    | otherwise        = mkApiBaseUrl trimmed
  where
    trimmed :: Text
    trimmed = Txt.strip configuredBase

-- | 状態変更 API リクエストへ添付する CSRF トークン HTTP ヘッダ名 (@X-CSRF-Token@)。
csrfHeaderName :: Text
csrfHeaderName = "X-CSRF-Token"

-- | 認証済み API レスポンスへ付与される認証ユーザー ID ヘッダ名 (@X-TamaTsuzura-User-Id@)。
authUserIdHeaderName :: Text
authUserIdHeaderName = "X-TamaTsuzura-User-Id"

-- | REST API 呼び出しで使用する HTTP メソッド。
data HttpMethod
    = MethodGet
      -- ^ HTTP GET
    | MethodPost
      -- ^ HTTP POST
    | MethodPut
      -- ^ HTTP PUT
    | MethodDelete
      -- ^ HTTP DELETE
    deriving (Eq, Ord, Enum, Bounded)

instance ToText HttpMethod where
    toText MethodGet    = "GET"
    toText MethodPost   = "POST"
    toText MethodPut    = "PUT"
    toText MethodDelete = "DELETE"

instance Show HttpMethod where
    show = Txt.unpack . toText

-- | トランスポート層へ渡す純粋な HTTP リクエスト表現。
data HttpRequest = HttpRequest
    { method    :: !HttpMethod
      -- ^ HTTP メソッド
    , url       :: !Text
      -- ^ ベース URL およびクエリ文字列を含むリクエスト先 URL
    , headers   :: ![(Text, Text)]
      -- ^ HTTP リクエストヘッダ一覧
    , body      :: !(Maybe ByteString)
      -- ^ UTF-8 エンコード済みリクエストボディ (GET / DELETE 等では 'Nothing')
    , keepalive :: !Bool
      -- ^ 離脱時 (@hidden@ / @pagehide@) の短命リクエスト向けに Fetch @keepalive@ 枠を要求するか (既定 'False', M85 P-SYNC-02)
    } deriving (Eq)

mkStandardHttpRequest :: HttpMethod -> Text -> [(Text, Text)] -> Maybe ByteString -> HttpRequest
mkStandardHttpRequest m u h b = HttpRequest
    { method    = m
    , url       = u
    , headers   = h
    , body      = b
    , keepalive = False
    }

-- | 既存の 'HttpRequest' に離脱時用の @keepalive = True@ 指定を付与する (M85 P-SYNC-02)。
-- 実際のブラウザ送信時には合算 64 KiB 枠を超過した場合に通常 @fetch@ へ安全フォールバックする。
withKeepalive :: HttpRequest -> HttpRequest
withKeepalive req = req { keepalive = True }

-- | トランスポート層から返却される生 HTTP レスポンス。
data HttpResponse = HttpResponse
    { statusCode :: !Int
      -- ^ HTTP ステータスコード
    , body       :: !ByteString
      -- ^ 生レスポンスボディ (UTF-8)
    , authUserId :: !(Maybe Text)
      -- ^ サーバが返却した @X-TamaTsuzura-User-Id@ ヘッダ値 (未付与時は 'Nothing')
    , etag       :: !(Maybe Text)
      -- ^ サーバが返却した @ETag@ ヘッダ値 (未付与時は 'Nothing')
    } deriving (Eq)

-- | @X-TamaTsuzura-User-Id@ / @ETag@ ヘッダなしの標準 'HttpResponse' を構築する。
mkHttpResponse :: Int -> ByteString -> HttpResponse
mkHttpResponse code rawBody = HttpResponse
    { statusCode = code
    , body       = rawBody
    , authUserId = Nothing
    , etag       = Nothing
    }

-- | 条件付き GET で送信する @If-None-Match@ ヘッダ名。
ifNoneMatchHeaderName :: Text
ifNoneMatchHeaderName = "If-None-Match"

-- | 既存 'HttpRequest' に @If-None-Match@ ヘッダを付与する。
withIfNoneMatchHeader :: Text -> HttpRequest -> HttpRequest
withIfNoneMatchHeader etagVal req =
    let withoutOld :: [(Text, Text)]
        withoutOld = filter (\ (k, _) -> Txt.toLower k /= "if-none-match") req.headers
    in  req { headers = withoutOld <> [(ifNoneMatchHeaderName, etagVal)] }

-- | 条件付き GET (@If-None-Match@) の結果を表す抽象型。
data ConditionalResponse a
    = ConditionalModified !a !(Maybe Text)
      -- ^ @200 OK@ 等で最新データを受信した (解析済み DTO, サーバ返却 @ETag@)
    | ConditionalNotModified
      -- ^ @304 Not Modified@ でクライアント側保持データの最新性が確認された
    deriving (Eq)

-- | HTTP 通信を実行する差し替え可能なトランスポート抽象。
-- 本番 (Wasm) では 'browserFetchTransport' を使用し、自動テストではモックや WAI 接続を注入する。
newtype HttpTransport = HttpTransport
    { sendRequest :: HttpRequest -> IO (Either Text HttpResponse)
      -- ^ 単一 HTTP リクエストを送信し、ネットワークエラーまたは生レスポンスを返す
    }

-- | ブラウザの Fetch API ('TamaTsuzura.Client.Ffi.fetchRawWithOptions') を用いる標準トランスポート。
browserFetchTransport :: HttpTransport
browserFetchTransport = HttpTransport $ \ req -> do
    rawRes <- fetchRawWithOptions req.url (toText req.method) req.headers req.body req.keepalive
    pure $ case rawRes of
        RawFetchOk code mAuthUid mEtag bytes -> Right HttpResponse
            { statusCode = code
            , body       = bytes
            , authUserId = mAuthUid
            , etag       = mEtag
            }
        RawFetchFailed msg -> Left msg

-- | インメモリ有界 'EtagCache' の上限設定 (M84 P-MEM-03: デスクトップ／モバイル動的切替)。
data EtagCacheLimits = EtagCacheLimits
    { maxEntries    :: !Int
      -- ^ 最大保持エントリ件数
    , maxEntryBytes :: !Int
      -- ^ 単一レスポンス本文の最大格納バイト数
    , maxTotalBytes :: !Int
      -- ^ キャッシュ全体の総保持バイト数上限
    } deriving (Eq, Show)

-- | デスクトップ広幅環境向けの既定 'EtagCacheLimits' (32 件 / 単体 512 KiB / 総量 4 MiB)。
desktopEtagCacheLimits :: EtagCacheLimits
desktopEtagCacheLimits = EtagCacheLimits
    { maxEntries    = maxEtagCacheEntries
    , maxEntryBytes = maxEtagCacheEntryBytes
    , maxTotalBytes = maxEtagCacheTotalBytes
    }

-- | モバイル狭幅／粗ポインタ環境向けの省メモリ 'EtagCacheLimits' (8 件 / 単体 256 KiB / 総量 1 MiB)。
mobileEtagCacheLimits :: EtagCacheLimits
mobileEtagCacheLimits = EtagCacheLimits
    { maxEntries    = 8
    , maxEntryBytes = 256 * 1024
    , maxTotalBytes = 1024 * 1024
    }

-- | ユーザー分離・有界インメモリ ETag キャッシュの最大エントリ件数 (32-bit Wasm メモリ保護)。
maxEtagCacheEntries :: Int
maxEtagCacheEntries = 32

-- | バックグラウンド退避で生ボディを解放した後も @If-None-Match@ → @304 Not Modified@ 検証に利用できる
-- 軽量 ETag 文字列辞書の上限件数 (64 件 × 数十バイト < 4 KiB, M85 P-SYNC-03)。
maxKnownEtagEntries :: Int
maxKnownEtagEntries = 64

-- | 単一レスポンス本文を ETag キャッシュに格納する上限バイト数 (512 KiB)。
-- 巨大文書 (数 MiB) はキャッシュせず、通常の一覧・bootstrap・中規模文書のみ条件付き GET 化する。
maxEtagCacheEntryBytes :: Int
maxEtagCacheEntryBytes = 512 * 1024

-- | ETag キャッシュ全体の総保持バイト数上限 (4 MiB)。
maxEtagCacheTotalBytes :: Int
maxEtagCacheTotalBytes = 4 * 1024 * 1024

data EtagCacheEntry = EtagCacheEntry
    { etagValue   :: !Text
    , bodyBytes   :: !ByteString
    , authUserId  :: !(Maybe Text)
    , lastUsedSeq :: !Int
    }

data KnownDocEtagEntry = KnownDocEtagEntry
    { knownEtagValue   :: !Text
    , knownDocSummary  :: !DocumentSummary
    , knownLastUsedSeq :: !Int
    }

data EtagCacheState = EtagCacheState
    { entries    :: !(Map (UserId, Text) EtagCacheEntry)
    , knownEtags :: !(Map (UserId, Text) KnownDocEtagEntry)
    , totalBytes :: !Int
    , accessSeq  :: !Int
    , limits     :: !EtagCacheLimits
    }

emptyEtagCacheState :: EtagCacheLimits -> EtagCacheState
emptyEtagCacheState lim = EtagCacheState
    { entries    = Map.empty
    , knownEtags = Map.empty
    , totalBytes = 0
    , accessSeq  = 0
    , limits     = lim
    }

-- | ユーザー分離・LRU 有界のインメモリ ETag レスポンスキャッシュ (M77 RF-API-04)。
-- @Cache-Control: no-store@ によりブラウザ HTTP キャッシュが保持しない認証済み GET 応答の
-- @ETag@ と生ボディをメモリ内に安全保持し、@If-None-Match@ → @304 Not Modified@ による転送量削減を実現する。
newtype EtagCache = EtagCache (IORef EtagCacheState)

-- | 空の有界インメモリ 'EtagCache' を生成する。
newEtagCache :: IO EtagCache
newEtagCache = EtagCache <$> newIORef (emptyEtagCacheState desktopEtagCacheLimits)

-- | 'EtagCache' の全エントリおよび既知 ETag 辞書を即時破棄する (ログアウト・セッション失効・アカウント切替・状態更新時、上限設定は維持)。
clearEtagCache :: EtagCache -> IO ()
clearEtagCache (EtagCache ref) =
    atomicModifyIORef' ref (\ st -> (emptyEtagCacheState st.limits, ()))

-- | バックグラウンド退避 (@hidden@ / @freeze@) 時にキャッシュ済みレスポンス本文 ('bodyBytes') のみを 100% 解放しつつ、
-- 復帰後のクリーン文書 @If-None-Match@ (@304 Not Modified@) 検証用に軽量 ETag 文字列辞書を保持する (M84 P-MEM-05 / M85 P-SYNC-03)。
releaseEtagCacheBodies :: EtagCache -> IO ()
releaseEtagCacheBodies (EtagCache ref) =
    atomicModifyIORef' ref $ \ st ->
        ( st
            { entries    = Map.empty
            , totalBytes = 0
            }
        , ()
        )

-- | 'EtagCache' の上限設定を更新し、超過している既存エントリを古い順に即座に追い出す (M84 P-MEM-03)。
setEtagCacheLimits :: EtagCache -> EtagCacheLimits -> IO ()
setEtagCacheLimits (EtagCache ref) nextLim =
    atomicModifyIORef' ref $ \ st ->
        let filtered :: Map (UserId, Text) EtagCacheEntry
            filtered = Map.filter (\ e -> BS.length e.bodyBytes <= nextLim.maxEntryBytes) st.entries

            nextBytes :: Int
            nextBytes = Map.foldl' (\ acc e -> acc + BS.length e.bodyBytes) 0 filtered

            updated :: EtagCacheState
            updated = st
                { entries    = filtered
                , totalBytes = nextBytes
                , limits     = nextLim
                }
        in  (evictEtagCache updated, ())

-- | ベース URL・トランスポート・期待ユーザー ID・任意 ETag キャッシュを束ねた API クライアントハンドル。
data ApiClient = ApiClient
    { baseUrl        :: !ApiBaseUrl
      -- ^ API 接続先ベース URL
    , transport      :: !HttpTransport
      -- ^ HTTP 送信トランスポート
    , expectedUserId :: !(Maybe UserId)
      -- ^ 認証済み API 応答の @X-TamaTsuzura-User-Id@ 照合対象ユーザー ID ('Nothing' の場合は照合しない)
    , etagCache      :: !(Maybe EtagCache)
      -- ^ 認証済み GET 用の任意インメモリ有界 ETag キャッシュ ('Nothing' の場合は条件付き GET 自動付与を行わない)
    }

-- | ブラウザ Fetch トランスポートを用いる標準の 'ApiClient' を構築する (純粋生成・ETag キャッシュなし)。
defaultApiClient :: ApiBaseUrl -> ApiClient
defaultApiClient base = ApiClient
    { baseUrl        = base
    , transport      = browserFetchTransport
    , expectedUserId = Nothing
    , etagCache      = Nothing
    }

-- | ブラウザ Fetch トランスポートと有界インメモリ 'EtagCache' を備えた本番用 'ApiClient' を構築する。
defaultApiClientWithEtagCache :: ApiBaseUrl -> IO ApiClient
defaultApiClientWithEtagCache base = do
    cache <- newEtagCache
    pure (withEtagCache cache (defaultApiClient base))

-- | 既存の 'ApiClient' へ認証済み応答の期待ユーザー ID 照合を設定したハンドルを返す。
withExpectedUserId :: Maybe UserId -> ApiClient -> ApiClient
withExpectedUserId mUid client = client { expectedUserId = mUid }

-- | 既存の 'ApiClient' へ有界インメモリ 'EtagCache' を装着したハンドルを返す。
withEtagCache :: EtagCache -> ApiClient -> ApiClient
withEtagCache cache client = client { etagCache = Just cache }

-- | 'ApiClient' に装着された 'EtagCache' を全消去する (未装着時は無操作)。
clearApiClientEtagCache :: ApiClient -> IO ()
clearApiClientEtagCache client = maybe (pure ()) clearEtagCache client.etagCache

-- | 'ApiClient' に装着された 'EtagCache' のレスポンス本文のみを解放し、軽量 ETag 辞書を維持する (未装着時は無操作, M85 P-SYNC-03)。
releaseApiClientEtagCacheBodies :: ApiClient -> IO ()
releaseApiClientEtagCacheBodies client = maybe (pure ()) releaseEtagCacheBodies client.etagCache

-- | 'ApiClient' に装着された 'EtagCache' の上限設定を更新する (未装着時は無操作)。
setApiClientEtagCacheLimits :: ApiClient -> EtagCacheLimits -> IO ()
setApiClientEtagCacheLimits client lim = maybe (pure ()) (`setEtagCacheLimits` lim) client.etagCache

-- | API クライアント呼び出しで発生しうる失敗理由。
data ApiClientError
    = ClientValidationError !ValidationError
      -- ^ 送信前のドメイン検証に失敗した (例: 本文 5 MiB 超過)
    | ClientNetworkError !Text
      -- ^ ネットワーク切断・到達不能等のトランスポート層エラー
    | ClientApiError !Int !ApiError
      -- ^ サーバから OpenAPI 準拠の構造化 JSON エラーを受信した (HTTP ステータス, ApiError)
    | ClientHttpError !Int !Text
      -- ^ 予期しない HTTP ステータス、または非 JSON のエラー応答 (プロキシ/Webサーバ起因等)
    | ClientDecodeError !Text
      -- ^ 成功レスポンスの JSON デコードに失敗した
    | ClientAuthMismatch !Text
      -- ^ 応答の @X-TamaTsuzura-User-Id@ が期待するログインユーザーと不一致 (他タブでのアカウント切替検知)
    deriving (Eq)

instance ToText ApiClientError where
    toText (ClientValidationError err) =
        "validation error: " <> toText err
    toText (ClientNetworkError msg) =
        "network error: " <> msg
    toText (ClientApiError status apiErr) =
        "HTTP " <> Txt.pack (show status) <> " (" <> toText apiErr <> ")"
    toText (ClientHttpError status detail)
        | Txt.null detail = "HTTP " <> Txt.pack (show status)
        | otherwise       = "HTTP " <> Txt.pack (show status) <> ": " <> detail
    toText (ClientDecodeError msg) =
        "response decode error: " <> msg
    toText (ClientAuthMismatch actualUid) =
        "authenticated user mismatch: " <> actualUid

instance Show ApiClientError where
    show = Txt.unpack . toText

-- | エラーが HTTP 401 未認証 (セッション未開始・期限切れ・失効) に該当するか判定する。
isUnauthorizedError :: ApiClientError -> Bool
isUnauthorizedError (ClientApiError status apiErr) =
    status == 401 || apiErr.code == ErrUnauthorized
isUnauthorizedError (ClientHttpError status _) =
    status == 401
isUnauthorizedError _ = False

-- | エラーが @X-TamaTsuzura-User-Id@ 応答ヘッダの所有者不一致に該当するか判定する。
isAuthMismatchError :: ApiClientError -> Bool
isAuthMismatchError ClientAuthMismatch{} = True
isAuthMismatchError _                    = False

-- | クエリパラメータのキー・値を RFC 3986 非予約文字以外 UTF-8 パーセントエンコードする。
-- 日本語のタグ・フォルダ名・検索語や @&@ / @=@ / @+@ / @%@ / 空白を安全に転送するために使用する。
percentEncodeQueryComponent :: Text -> Text
percentEncodeQueryComponent =
    Txt.concat . map encodeWord8 . BS.unpack . TxtEnc.encodeUtf8
  where
    encodeWord8 :: Word8 -> Text
    encodeWord8 byte
        | isUnreservedByte byte = Txt.singleton (Char.chr (fromIntegral byte))
        | otherwise             = percentHex byte

    isUnreservedByte :: Word8 -> Bool
    isUnreservedByte b =
        (b >= 0x41 && b <= 0x5A)        -- A-Z
            || (b >= 0x61 && b <= 0x7A) -- a-z
            || (b >= 0x30 && b <= 0x39) -- 0-9
            || b == 0x2D                -- '-'
            || b == 0x2E                -- '.'
            || b == 0x5F                -- '_'
            || b == 0x7E                -- '~'

    percentHex :: Word8 -> Text
    percentHex b =
        let hi :: Word8
            hi = (b `shiftR` 4) .&. 0x0F

            lo :: Word8
            lo = b .&. 0x0F
        in  Txt.pack ['%', hexDigit hi, hexDigit lo]

    hexDigit :: Word8 -> Char
    hexDigit n
        | n < 10    = Char.chr (Char.ord '0' + fromIntegral n)
        | otherwise = Char.chr (Char.ord 'A' + fromIntegral (n - 10))

-- | 'DocumentListQuery' から先頭 @?@ を含むクエリ文字列を構築する (すべて既定値なら空文字)。
buildDocumentListQueryString :: DocumentListQuery -> Text
buildDocumentListQueryString query =
    case queryPairs of
        []    -> ""
        pairs -> "?" <> Txt.intercalate "&" (map formatPair pairs)
  where
    queryPairs :: [(Text, Text)]
    queryPairs = concat
        [ [ ("status", toText query.status) | query.status /= StatusActive ]
        , tagPairs
        , folderPairs
        , [ ("format", toText fmt) | Just fmt <- [query.formatFilter] ]
        , [ ("pinned", "true") | query.pinnedOnly ]
        , [ ("q", toText s) | Just s <- [query.search] ]
        , [ ("sort", toText query.sort) | query.sort /= defaultDocumentSortOrder ]
        , [ ("limit", toText query.limit) | query.limit /= defaultListLimitValue ]
        , paginationPairs
        ]

    paginationPairs :: [(Text, Text)]
    paginationPairs = case query.cursor of
        Just cur -> [("cursor", toText cur)]
        Nothing  -> [ ("offset", toText query.offset) | query.offset /= defaultListOffsetValue ]

    tagPairs :: [(Text, Text)]
    tagPairs = case query.tagFilter of
        TagFilterAll      -> []
        TagFilterUntagged -> [("untagged", "true")]
        TagFilterTags tagSet mode ->
            case tagSetToList tagSet of
                []          -> []
                [singleTag] -> [("tag", toText singleTag)]
                tags ->
                    map (\ tg -> ("tag", toText tg)) tags
                        <> [ ("tag_mode", toText mode) | mode /= defaultTagFilterMode ]

    folderPairs :: [(Text, Text)]
    folderPairs = case query.folderFilter of
        FolderFilterAll               -> []
        FolderFilterRoot              -> [("unfoldered", "true")]
        FolderFilterPath f includeSub ->
            ("folder", toText f)
                : [("include_subfolders", "true") | includeSub]

    formatPair :: (Text, Text) -> Text
    formatPair (k, v) =
        percentEncodeQueryComponent k <> "=" <> percentEncodeQueryComponent v

-- | @GET /api/health@ のリクエストを構築する。
buildHealthRequest :: ApiBaseUrl -> HttpRequest
buildHealthRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/health") acceptJsonHeaders Nothing

-- | サーバのビルド・デプロイバージョン情報取得 (@GET /api/system/version@) リクエストを構築する。
buildGetSystemVersionRequest :: ApiBaseUrl -> HttpRequest
buildGetSystemVersionRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/system/version") acceptJsonHeaders Nothing

-- | @POST /api/auth/register@ のリクエストをドメイン検証付きで構築する。
buildRegisterRequest ::
       ApiBaseUrl
    -> RegisterRequest
    -> Either ValidationError HttpRequest
buildRegisterRequest base req = do
    _ <- validateRegisterRequest req
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/auth/register") jsonBodyHeaders (Just (encodeJsonBody req)))

-- | @POST /api/auth/login@ のリクエストを構築する。
buildLoginRequest :: ApiBaseUrl -> LoginRequest -> HttpRequest
buildLoginRequest base req =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/auth/login") jsonBodyHeaders (Just (encodeJsonBody req))

-- | @POST /api/auth/logout@ のリクエストを CSRF ヘッダ付きで構築する。
buildLogoutRequest :: ApiBaseUrl -> CsrfToken -> HttpRequest
buildLogoutRequest base csrf =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/auth/logout") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @GET /api/me@ のリクエストを構築する。
buildGetCurrentUserRequest :: ApiBaseUrl -> HttpRequest
buildGetCurrentUserRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/me") acceptJsonHeaders Nothing

-- | @PUT /api/me/profile@ のリクエストを CSRF ヘッダ付きで構築する。
buildUpdateProfileRequest :: ApiBaseUrl -> CsrfToken -> UpdateProfileRequest -> HttpRequest
buildUpdateProfileRequest base csrf req =
    mkStandardHttpRequest MethodPut (endpointUrl base "/api/me/profile") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @PUT /api/me/password@ のリクエストをドメイン検証・CSRF ヘッダ付きで構築する。
buildChangePasswordRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> ChangePasswordRequest
    -> Either ValidationError HttpRequest
buildChangePasswordRequest base csrf req = do
    _ <- validateChangePasswordRequest req
    Right (mkStandardHttpRequest MethodPut (endpointUrl base "/api/me/password") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req)))

-- | @GET /api/auth/sessions@ のリクエストを構築する。
buildListActiveSessionsRequest :: ApiBaseUrl -> HttpRequest
buildListActiveSessionsRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/auth/sessions") acceptJsonHeaders Nothing

-- | @DELETE /api/auth/sessions/{sessionId}@ のリクエストを CSRF ヘッダ付きで構築する。
buildRevokeSessionByIdRequest :: ApiBaseUrl -> CsrfToken -> SessionId -> HttpRequest
buildRevokeSessionByIdRequest base csrf sid =
    mkStandardHttpRequest MethodDelete (endpointUrl base ("/api/auth/sessions/" <> toText sid)) (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @POST /api/auth/sessions/revoke-others@ のリクエストを CSRF ヘッダ付きで構築する。
buildRevokeOtherSessionsRequest :: ApiBaseUrl -> CsrfToken -> HttpRequest
buildRevokeOtherSessionsRequest base csrf =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/auth/sessions/revoke-others") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @POST /api/auth/sessions/revoke-all@ のリクエストを CSRF ヘッダ付きで構築する。
buildRevokeAllSessionsRequest :: ApiBaseUrl -> CsrfToken -> HttpRequest
buildRevokeAllSessionsRequest base csrf =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/auth/sessions/revoke-all") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @POST /api/me/delete@ のリクエストを CSRF ヘッダ付きで構築する。
buildDeleteAccountRequest :: ApiBaseUrl -> CsrfToken -> DeleteAccountRequest -> HttpRequest
buildDeleteAccountRequest base csrf req =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/me/delete") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @GET /api/me/storage-usage@ のリクエストを構築する。
buildGetStorageUsageRequest :: ApiBaseUrl -> HttpRequest
buildGetStorageUsageRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/me/storage-usage") acceptJsonHeaders Nothing

-- | @GET /api/me/storage-usage/documents@ のオンデマンド文書別ストレージ使用量リクエストを構築する。
buildGetDocumentStorageUsageRequest ::
       ApiBaseUrl
    -> DocumentStatusFilter
    -> ListLimit
    -> ListOffset
    -> HttpRequest
buildGetDocumentStorageUsageRequest base statusFilter limit offset =
    let pairs :: [(Text, Text)]
        pairs =
            [ ("status", toText statusFilter)
            , ("limit",  toText limit)
            , ("offset", toText offset)
            ]

        qs :: Text
        qs = "?" <> Txt.intercalate "&"
            (map (\ (k, v) -> percentEncodeQueryComponent k <> "=" <> percentEncodeQueryComponent v) pairs)
    in  mkStandardHttpRequest MethodGet (endpointUrl base ("/api/me/storage-usage/documents" <> qs)) acceptJsonHeaders Nothing

-- | @PUT /api/me/trash-retention@ のリクエストをドメイン検証・CSRF ヘッダ付きで構築する。
buildUpdateTrashRetentionRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> UpdateTrashRetentionRequest
    -> Either ValidationError HttpRequest
buildUpdateTrashRetentionRequest base csrf req = do
    _ <- validateUpdateTrashRetentionRequest req
    Right (mkStandardHttpRequest MethodPut (endpointUrl base "/api/me/trash-retention") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req)))

-- | @GET /api/me/preferences@ のリクエストを構築する。
buildGetUserPreferencesRequest :: ApiBaseUrl -> HttpRequest
buildGetUserPreferencesRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/me/preferences") acceptJsonHeaders Nothing

-- | @PUT /api/me/preferences@ のリクエストを CSRF ヘッダ付きで構築する。
buildUpdateUserPreferencesRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> UpdateUserPreferencesRequest
    -> HttpRequest
buildUpdateUserPreferencesRequest base csrf req =
    mkStandardHttpRequest MethodPut (endpointUrl base "/api/me/preferences") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @GET /api/me/cursors@ のリクエストを構築する。
buildListUserCursorPositionsRequest :: ApiBaseUrl -> HttpRequest
buildListUserCursorPositionsRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/me/cursors") acceptJsonHeaders Nothing

-- | @PUT /api/me/cursors@ のリクエストを CSRF ヘッダ付きで構築する。
buildUpsertUserCursorPositionsRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> BatchUpsertCursorsRequest
    -> HttpRequest
buildUpsertUserCursorPositionsRequest base csrf req =
    mkStandardHttpRequest MethodPut (endpointUrl base "/api/me/cursors") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @GET /api/workspace/bootstrap@ の統合ブートストラップリクエストを構築する (M77 RF-API-04)。
buildWorkspaceBootstrapRequest ::
       ApiBaseUrl
    -> Set BootstrapSection
    -> Maybe DocumentStatusFilter
    -> Maybe ListLimit
    -> HttpRequest
buildWorkspaceBootstrapRequest base sections mStatus mLimit =
    let includePair :: [(Text, Text)]
        includePair
            | sections == allBootstrapSections || Set.null sections = []
            | otherwise =
                [("include", Txt.intercalate "," (map toText (Set.toAscList sections)))]

        statusPair :: [(Text, Text)]
        statusPair = case mStatus of
            Just st | st /= StatusActive -> [("status", toText st)]
            _                            -> []

        limitPair :: [(Text, Text)]
        limitPair = case mLimit of
            Just lim | lim /= defaultListLimitValue -> [("limit", toText lim)]
            _                                       -> []

        pairs :: [(Text, Text)]
        pairs = includePair <> statusPair <> limitPair

        qs :: Text
        qs = case pairs of
            [] -> ""
            ps -> "?" <> Txt.intercalate "&"
                (map (\ (k, v) -> percentEncodeQueryComponent k <> "=" <> percentEncodeQueryComponent v) ps)
    in  mkStandardHttpRequest MethodGet (endpointUrl base ("/api/workspace/bootstrap" <> qs)) acceptJsonHeaders Nothing

-- | @POST /api/documents/batch-fetch@ の一括文書取得リクエストを CSRF ヘッダ付きで構築する (M77 RF-API-04)。
buildBatchFetchDocumentsRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> BatchFetchDocumentsRequest
    -> HttpRequest
buildBatchFetchDocumentsRequest base csrf req =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/documents/batch-fetch") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @GET /api/documents@ のリクエストを構築する。
buildListDocumentsRequest :: ApiBaseUrl -> DocumentListQuery -> HttpRequest
buildListDocumentsRequest base query =
    mkStandardHttpRequest MethodGet (endpointUrl base ("/api/documents" <> buildDocumentListQueryString query)) acceptJsonHeaders Nothing

-- | @POST /api/documents@ のリクエストをドメイン検証・CSRF ヘッダ付きで構築する。
buildCreateDocumentRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> CreateDocumentRequest
    -> Either ValidationError HttpRequest
buildCreateDocumentRequest base csrf = buildCreateDocumentRequestWithKey base csrf Nothing

-- | 任意の冪等キー (@Idempotency-Key@) を付与して @POST /api/documents@ のリクエストを構築する。
buildCreateDocumentRequestWithKey ::
       ApiBaseUrl
    -> CsrfToken
    -> Maybe Text
    -> CreateDocumentRequest
    -> Either ValidationError HttpRequest
buildCreateDocumentRequestWithKey base csrf mIdempotencyKey req = do
    validated <- validateCreateDocumentRequest req
    let extraHeaders :: [(Text, Text)]
        extraHeaders = case mIdempotencyKey of
            Just key | not (Txt.null (Txt.strip key)) -> [("Idempotency-Key", Txt.strip key)]
            _                                         -> []
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/documents") (withCsrfHeader csrf (jsonBodyHeaders <> extraHeaders)) (Just (encodeJsonBody validated)))

-- | @GET /api/documents/{id}@ のリクエストを構築する。
buildGetDocumentRequest :: ApiBaseUrl -> DocumentId -> HttpRequest
buildGetDocumentRequest base docId =
    mkStandardHttpRequest MethodGet (documentEndpointUrl base docId "") acceptJsonHeaders Nothing

-- | @PUT /api/documents/{id}@ のリクエストをドメイン検証・CSRF ヘッダ付きで構築する。
buildUpdateDocumentRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentId
    -> UpdateDocumentRequest
    -> Either ValidationError HttpRequest
buildUpdateDocumentRequest base csrf docId req = do
    validated <- validateUpdateDocumentRequest req
    Right (mkStandardHttpRequest MethodPut (documentEndpointUrl base docId "") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @PUT /api/documents/{id}/pin@ (軽量ピン留め切替) のリクエストを CSRF ヘッダ付きで構築する。
buildSetDocumentPinnedRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentId
    -> Bool
    -> HttpRequest
buildSetDocumentPinnedRequest base csrf docId nextPinned =
    mkStandardHttpRequest MethodPut (documentEndpointUrl base docId "/pin") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody UpdateDocumentPinRequest { isPinned = nextPinned }))

-- | @DELETE /api/documents/{id}@ (論理削除・ゴミ箱移動) のリクエストを CSRF ヘッダ付きで構築する。
buildSoftDeleteDocumentRequest :: ApiBaseUrl -> CsrfToken -> DocumentId -> HttpRequest
buildSoftDeleteDocumentRequest base csrf docId =
    mkStandardHttpRequest MethodDelete (documentEndpointUrl base docId "") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @POST /api/documents/{id}/restore@ (ゴミ箱からの復元) のリクエストを CSRF ヘッダ付きで構築する。
buildRestoreDocumentRequest :: ApiBaseUrl -> CsrfToken -> DocumentId -> HttpRequest
buildRestoreDocumentRequest base csrf docId =
    mkStandardHttpRequest MethodPost (documentEndpointUrl base docId "/restore") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @DELETE /api/documents/{id}/permanent@ (完全削除) のリクエストを CSRF ヘッダ付きで構築する。
buildPermanentDeleteDocumentRequest :: ApiBaseUrl -> CsrfToken -> DocumentId -> HttpRequest
buildPermanentDeleteDocumentRequest base csrf docId =
    mkStandardHttpRequest MethodDelete (documentEndpointUrl base docId "/permanent") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @POST /api/documents/batch@ (文書一括操作) のリクエストをドメイン検証・CSRF ヘッダ付きで構築する (M66)。
buildBatchMutateDocumentsRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentBatchRequest
    -> Either ValidationError HttpRequest
buildBatchMutateDocumentsRequest base csrf rawReq = do
    validated <- validateDocumentBatchRequest rawReq
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/documents/batch") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @GET /api/tags@ (稼働中文書対象) のリクエストを構築する。
buildListTagsRequest :: ApiBaseUrl -> HttpRequest
buildListTagsRequest base = buildListTagsRequestWithStatus base StatusActive

-- | ステータスフィルタ付きの @GET /api/tags?status=...@ のリクエストを構築する。
-- 'StatusActive' は既定値のためクエリ文字列を省略する。
buildListTagsRequestWithStatus :: ApiBaseUrl -> DocumentStatusFilter -> HttpRequest
buildListTagsRequestWithStatus base statusFilter =
    let suffix :: Text
        suffix = case statusFilter of
            StatusActive -> ""
            other        -> "?status=" <> percentEncodeQueryComponent (toText other)
    in  mkStandardHttpRequest MethodGet (endpointUrl base ("/api/tags" <> suffix)) acceptJsonHeaders Nothing

-- | @POST /api/tags/rename@ (タグ一括リネーム／統合) のリクエストをドメイン検証・CSRF ヘッダ付きで構築する (M66)。
buildRenameTagRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> RenameTagRequest
    -> Either ValidationError HttpRequest
buildRenameTagRequest base csrf rawReq = do
    validated <- validateRenameTagRequest rawReq
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/tags/rename") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @POST /api/tags/delete@ (タグ一括削除) のリクエストを CSRF ヘッダ・JSON ボディ付きで構築する (M66 / M80 RF-API-05)。
-- @POST /api/folders/delete@ と対称な JSON ボディ指定とすることで、@/@・@\\@・@.@・@..@ を含む
-- タグ名も Apache CGI 環境で安全に削除できる。
buildDeleteTagRequest :: ApiBaseUrl -> CsrfToken -> Tag -> HttpRequest
buildDeleteTagRequest base csrf targetTag =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/tags/delete") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody DeleteTagRequest { tag = targetTag }))

-- | @GET /api/folders@ (稼働中文書対象) のリクエストを構築する。
buildListFoldersRequest :: ApiBaseUrl -> HttpRequest
buildListFoldersRequest base = buildListFoldersRequestWithStatus base StatusActive

-- | ステータスフィルタ付きの @GET /api/folders?status=...@ のリクエストを構築する。
-- 'StatusActive' は既定値のためクエリ文字列を省略する。
buildListFoldersRequestWithStatus :: ApiBaseUrl -> DocumentStatusFilter -> HttpRequest
buildListFoldersRequestWithStatus base statusFilter =
    let suffix :: Text
        suffix = case statusFilter of
            StatusActive -> ""
            other        -> "?status=" <> percentEncodeQueryComponent (toText other)
    in  mkStandardHttpRequest MethodGet (endpointUrl base ("/api/folders" <> suffix)) acceptJsonHeaders Nothing

-- | @POST /api/folders/rename@ (フォルダ一括リネーム) のリクエストをドメイン検証・CSRF ヘッダ付きで構築する (M66)。
buildRenameFolderRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> RenameFolderRequest
    -> Either ValidationError HttpRequest
buildRenameFolderRequest base csrf rawReq = do
    validated <- validateRenameFolderRequest rawReq
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/folders/rename") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @POST /api/folders/delete@ (フォルダ削除) のリクエストを CSRF ヘッダ付きで構築する (M66)。
buildDeleteFolderRequest :: ApiBaseUrl -> CsrfToken -> DeleteFolderRequest -> HttpRequest
buildDeleteFolderRequest base csrf req =
    mkStandardHttpRequest MethodPost (endpointUrl base "/api/folders/delete") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @GET /api/documents/{id}/backlinks@ (バックリンク一覧取得) のリクエストを構築する (M67 Phase 3)。
buildGetDocumentBacklinksRequest :: ApiBaseUrl -> DocumentId -> HttpRequest
buildGetDocumentBacklinksRequest base docId =
    mkStandardHttpRequest MethodGet (endpointUrl base ("/api/documents/" <> percentEncodeQueryComponent (toText docId) <> "/backlinks")) acceptJsonHeaders Nothing

-- | @GET /api/documents/{id}/share@ (公開共有ステータス取得) のリクエストを構築する (M71 Phase 3)。
buildGetDocumentShareRequest :: ApiBaseUrl -> DocumentId -> HttpRequest
buildGetDocumentShareRequest base docId =
    mkStandardHttpRequest MethodGet (documentEndpointUrl base docId "/share") acceptJsonHeaders Nothing

-- | @PUT /api/documents/{id}/share@ (公開共有リンク作成・更新・トークン再発行) のリクエストを構築する (M71 Phase 3 / M80 RF-API-05)。
buildUpsertDocumentShareRequest :: ApiBaseUrl -> CsrfToken -> DocumentId -> UpsertDocumentShareRequest -> HttpRequest
buildUpsertDocumentShareRequest base csrf docId req =
    mkStandardHttpRequest MethodPut (documentEndpointUrl base docId "/share") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody req))

-- | @DELETE /api/documents/{id}/share@ (公開共有停止) のリクエストを構築する (M71 Phase 3)。
buildDeleteDocumentShareRequest :: ApiBaseUrl -> CsrfToken -> DocumentId -> HttpRequest
buildDeleteDocumentShareRequest base csrf docId =
    mkStandardHttpRequest MethodDelete (documentEndpointUrl base docId "/share") (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | @GET /api/public/shared/{token}@ (未認証読み取り専用公開文書取得) のリクエストを構築する (M71 Phase 3)。
buildGetPublicSharedDocumentRequest :: ApiBaseUrl -> ShareToken -> HttpRequest
buildGetPublicSharedDocumentRequest base token =
    mkStandardHttpRequest MethodGet (endpointUrl base ("/api/public/shared/" <> toText token)) acceptJsonHeaders Nothing

-- | @POST /api/public/shared/{token}/unlock@ (パスコード保護付き公開文書の閲覧解除) のリクエストを構築する (M71 Phase 3)。
buildUnlockPublicSharedDocumentRequest :: ApiBaseUrl -> ShareToken -> UnlockSharedDocumentRequest -> HttpRequest
buildUnlockPublicSharedDocumentRequest base token req =
    mkStandardHttpRequest MethodPost (endpointUrl base ("/api/public/shared/" <> toText token <> "/unlock")) jsonBodyHeaders (Just (encodeJsonBody req))

-- | @GET /api/templates@ (文書テンプレート一覧取得) のリクエストを構築する (M66 Phase 3)。
buildListTemplatesRequest :: ApiBaseUrl -> HttpRequest
buildListTemplatesRequest base =
    mkStandardHttpRequest MethodGet (endpointUrl base "/api/templates") acceptJsonHeaders Nothing

-- | @GET /api/templates/{id}@ (単一文書テンプレート取得) のリクエストを構築する (M80 RF-API-05)。
buildGetTemplateRequest :: ApiBaseUrl -> TemplateId -> HttpRequest
buildGetTemplateRequest base tplId =
    mkStandardHttpRequest MethodGet (endpointUrl base ("/api/templates/" <> toText tplId)) acceptJsonHeaders Nothing

-- | @POST /api/templates@ (文書テンプレート新規作成) のリクエストをドメイン検証・CSRF ヘッダ付きで構築する (M66 Phase 3)。
buildCreateTemplateRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> UpsertTemplateRequest
    -> Either ValidationError HttpRequest
buildCreateTemplateRequest base csrf rawReq = do
    validated <- validateUpsertTemplateRequest rawReq
    Right (mkStandardHttpRequest MethodPost (endpointUrl base "/api/templates") (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @PUT /api/templates/{id}@ (文書テンプレート更新) のリクエストをドメイン検証・CSRF ヘッダ付きで構築する (M66 Phase 3)。
buildUpdateTemplateRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> TemplateId
    -> UpsertTemplateRequest
    -> Either ValidationError HttpRequest
buildUpdateTemplateRequest base csrf tplId rawReq = do
    validated <- validateUpsertTemplateRequest rawReq
    Right (mkStandardHttpRequest MethodPut (endpointUrl base ("/api/templates/" <> toText tplId)) (withCsrfHeader csrf jsonBodyHeaders) (Just (encodeJsonBody validated)))

-- | @DELETE /api/templates/{id}@ (文書テンプレート削除) のリクエストを CSRF ヘッダ付きで構築する (M66 Phase 3)。
buildDeleteTemplateRequest :: ApiBaseUrl -> CsrfToken -> TemplateId -> HttpRequest
buildDeleteTemplateRequest base csrf tplId =
    mkStandardHttpRequest MethodDelete (endpointUrl base ("/api/templates/" <> toText tplId)) (withCsrfHeader csrf acceptJsonHeaders) Nothing

-- | リビジョン一覧取得用のクエリ文字列を構築する (指定なしまたは既定値のみなら空文字)。
buildRevisionListQueryString :: Maybe ListLimit -> Maybe ListOffset -> Text
buildRevisionListQueryString mLimit mOffset =
    buildRevisionListQueryStringWithFilter False Nothing mLimit mOffset Nothing

-- | 名前付きスナップショット絞り込み・キーワード検索・不透明カーソル付きのリビジョン一覧クエリ文字列を構築する (M68 Phase 1 / M80 RF-API-06)。
-- @mCursor@ が 'Just' の場合は @cursor=@ を出力して @offset=@ を省略する。
buildRevisionListQueryStringWithFilter ::
       Bool
    -> Maybe Text
    -> Maybe ListLimit
    -> Maybe ListOffset
    -> Maybe ListCursor
    -> Text
buildRevisionListQueryStringWithFilter namedOnly mQuery mLimit mOffset mCursor =
    case queryPairs of
        []    -> ""
        pairs -> "?" <> Txt.intercalate "&" (map formatPair pairs)
  where
    mTrimmedQuery :: Maybe Text
    mTrimmedQuery = case fmap Txt.strip mQuery of
        Just q | not (Txt.null q) -> Just q
        _                         -> Nothing

    paginationPairs :: [(Text, Text)]
    paginationPairs = case mCursor of
        Just cur -> [("cursor", toText cur)]
        Nothing  -> [ ("offset", toText o) | Just o <- [mOffset], o /= defaultListOffsetValue ]

    queryPairs :: [(Text, Text)]
    queryPairs =
        [ ("named_only", "true") | namedOnly ]
            <> [ ("q", q) | Just q <- [mTrimmedQuery] ]
            <> [ ("limit", toText l) | Just l <- [mLimit], l /= defaultListLimitValue ]
            <> paginationPairs

    formatPair :: (Text, Text) -> Text
    formatPair (k, v) =
        percentEncodeQueryComponent k <> "=" <> percentEncodeQueryComponent v

-- | @GET /api/documents/{id}/revisions@ のリクエストを構築する。
buildListRevisionsRequest ::
       ApiBaseUrl
    -> DocumentId
    -> Maybe ListLimit
    -> Maybe ListOffset
    -> HttpRequest
buildListRevisionsRequest base docId mLimit mOffset =
    buildListRevisionsRequestWithFilter base docId False Nothing mLimit mOffset Nothing

-- | 名前付き版フィルタ・キーワード検索・不透明カーソル付きで @GET /api/documents/{id}/revisions@ のリクエストを構築する (M68 Phase 1 / M80 RF-API-06)。
buildListRevisionsRequestWithFilter ::
       ApiBaseUrl
    -> DocumentId
    -> Bool
    -> Maybe Text
    -> Maybe ListLimit
    -> Maybe ListOffset
    -> Maybe ListCursor
    -> HttpRequest
buildListRevisionsRequestWithFilter base docId namedOnly mQuery mLimit mOffset mCursor =
    mkStandardHttpRequest
        MethodGet
        (documentEndpointUrl base docId ("/revisions" <> buildRevisionListQueryStringWithFilter namedOnly mQuery mLimit mOffset mCursor))
        acceptJsonHeaders
        Nothing

-- | @GET /api/documents/{id}/revisions/{revision}@ のリクエストを構築する。
buildGetRevisionRequest :: ApiBaseUrl -> DocumentId -> RevisionNumber -> HttpRequest
buildGetRevisionRequest base docId revNo =
    buildGetRevisionRequestWithContext base docId revNo Nothing

-- | @GET /api/documents/{id}/revisions/{revision}[?context={n}]@ のリクエストを構築する (M68 Phase 1)。
buildGetRevisionRequestWithContext ::
       ApiBaseUrl
    -> DocumentId
    -> RevisionNumber
    -> Maybe Int
    -> HttpRequest
buildGetRevisionRequestWithContext base docId revNo mContext =
    let contextSuffix :: Text
        contextSuffix = case mContext of
            Nothing  -> ""
            Just ctx -> "?context=" <> Txt.pack (show ctx)
    in  mkStandardHttpRequest
            MethodGet
            (documentEndpointUrl base docId ("/revisions/" <> toText revNo <> contextSuffix))
            acceptJsonHeaders
            Nothing

-- | @PUT /api/documents/{id}/revisions/{revision}/metadata@ のリクエストを CSRF ヘッダ付きで構築する (M68 Phase 1)。
buildUpdateRevisionMetadataRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentId
    -> RevisionNumber
    -> UpdateRevisionMetadataRequest
    -> HttpRequest
buildUpdateRevisionMetadataRequest base csrf docId revNo req =
    mkStandardHttpRequest
        MethodPut
        (documentEndpointUrl base docId ("/revisions/" <> toText revNo <> "/metadata"))
        (withCsrfHeader csrf jsonBodyHeaders)
        (Just (encodeJsonBody req))

-- | @GET /api/documents/{id}/revisions/compare?from={r1}&to={r2}@ のリクエストを構築する。
buildCompareRevisionsRequest ::
       ApiBaseUrl
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> HttpRequest
buildCompareRevisionsRequest base docId fromRev toRev =
    buildCompareRevisionsRequestWithContext base docId fromRev toRev Nothing

-- | @GET /api/documents/{id}/revisions/compare?from={r1}&to={r2}[&context={n}]@ のリクエストを構築する。
buildCompareRevisionsRequestWithContext ::
       ApiBaseUrl
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> Maybe Int
    -> HttpRequest
buildCompareRevisionsRequestWithContext base docId fromRev toRev mContext =
    let contextSuffix :: Text
        contextSuffix = case mContext of
            Nothing  -> ""
            Just ctx -> "&context=" <> Txt.pack (show ctx)
    in  mkStandardHttpRequest
            MethodGet
            (documentEndpointUrl base docId ("/revisions/compare?from=" <> toText fromRev <> "&to=" <> toText toRev <> contextSuffix))
            acceptJsonHeaders
            Nothing

-- | @POST /api/documents/{id}/revisions/{revision}/restore@ のリクエストを CSRF ヘッダ付きで構築する。
buildRestoreRevisionRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentId
    -> RevisionNumber
    -> RestoreRevisionRequest
    -> HttpRequest
buildRestoreRevisionRequest base csrf docId revNo req =
    mkStandardHttpRequest
        MethodPost
        (documentEndpointUrl base docId ("/revisions/" <> toText revNo <> "/restore"))
        (withCsrfHeader csrf jsonBodyHeaders)
        (Just (encodeJsonBody req))

-- | @POST /api/documents/{id}/revisions/prune@ のリクエストを CSRF ヘッダ付きで構築する (M93)。
buildPruneDocumentRevisionsRequest ::
       ApiBaseUrl
    -> CsrfToken
    -> DocumentId
    -> PruneRevisionsRequest
    -> HttpRequest
buildPruneDocumentRevisionsRequest base csrf docId req =
    mkStandardHttpRequest
        MethodPost
        (documentEndpointUrl base docId "/revisions/prune")
        (withCsrfHeader csrf jsonBodyHeaders)
        (Just (encodeJsonBody req))

-- | 期待する HTTP ステータスコードの JSON レスポンスを解析する。
-- 4xx/5xx の場合は構造化 'ApiError' としてのデコードを優先し、非 JSON 応答は 'ClientHttpError' へフォールバックする。
parseJsonResponse :: FromJSON a => Int -> HttpResponse -> Either ApiClientError a
parseJsonResponse expectedStatus = parseJsonResponseStatuses [expectedStatus]

parseJsonResponseWithEtag :: FromJSON a => Int -> HttpResponse -> Either ApiClientError (a, Maybe Text)
parseJsonResponseWithEtag expectedStatus res =
    case parseJsonResponse expectedStatus res of
        Left err  -> Left err
        Right val -> Right (val, res.etag)

parseJsonResponseStatuses :: FromJSON a => [Int] -> HttpResponse -> Either ApiClientError a
parseJsonResponseStatuses expectedStatuses res
    | res.statusCode `elem` expectedStatuses =
        case Aeson.eitherDecodeStrict' res.body of
            Left errMsg -> Left (ClientDecodeError (Txt.pack errMsg))
            Right val   -> Right val
    | otherwise =
        Left (classifyErrorResponse res)

-- | @204 No Content@ レスポンスを解析する。
parseNoContentResponse :: HttpResponse -> Either ApiClientError ()
parseNoContentResponse res
    | res.statusCode == 204 = Right ()
    | otherwise             = Left (classifyErrorResponse res)

-- | 条件付き GET レスポンス (@expectedStatus@ または @304 Not Modified@) を解析する。
parseConditionalJsonResponse ::
       FromJSON a
    => Int
    -> HttpResponse
    -> Either ApiClientError (ConditionalResponse a)
parseConditionalJsonResponse expectedStatus res
    | res.statusCode == 304 = Right ConditionalNotModified
    | res.statusCode == expectedStatus =
        case Aeson.eitherDecodeStrict' res.body of
            Left errMsg -> Left (ClientDecodeError (Txt.pack errMsg))
            Right val   -> Right (ConditionalModified val res.etag)
    | otherwise =
        Left (classifyErrorResponse res)

-- | 新規ユーザー登録 (@POST /api/auth/register@) を実行する。
registerUser :: ApiClient -> RegisterRequest -> IO (Either ApiClientError AuthSessionResponse)
registerUser client req =
    case buildRegisterRequest client.baseUrl req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 201)

-- | ログイン (@POST /api/auth/login@) を実行する。
loginUser :: ApiClient -> LoginRequest -> IO (Either ApiClientError AuthSessionResponse)
loginUser client req =
    executeRequest client (buildLoginRequest client.baseUrl req) (parseJsonResponse 200)

-- | ログアウト (@POST /api/auth/logout@) を実行する。
logoutUser :: ApiClient -> CsrfToken -> IO (Either ApiClientError ())
logoutUser client csrf =
    executeRequest client (buildLogoutRequest client.baseUrl csrf) parseNoContentResponse

-- | 現在の認証セッション情報 (@GET /api/me@) を取得する。
getCurrentUser :: ApiClient -> IO (Either ApiClientError AuthSessionResponse)
getCurrentUser client =
    executeRequest client (buildGetCurrentUserRequest client.baseUrl) (parseJsonResponse 200)

-- | 表示名プロフィール更新 (@PUT /api/me/profile@) を実行する。
updateUserProfile :: ApiClient -> CsrfToken -> UpdateProfileRequest -> IO (Either ApiClientError UserProfile)
updateUserProfile client csrf req =
    executeRequest client (buildUpdateProfileRequest client.baseUrl csrf req) (parseJsonResponse 200)

-- | パスワード変更と他端末セッション失効 (@PUT /api/me/password@) を実行する。
changeUserPassword :: ApiClient -> CsrfToken -> ChangePasswordRequest -> IO (Either ApiClientError AuthSessionResponse)
changeUserPassword client csrf req =
    case buildChangePasswordRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | アクティブセッション一覧 (@GET /api/auth/sessions@) を取得する。
fetchActiveSessions :: ApiClient -> IO (Either ApiClientError ActiveSessionListResponse)
fetchActiveSessions client =
    executeRequest client (buildListActiveSessionsRequest client.baseUrl) (parseJsonResponse 200)

-- | 指定セッションを個別失効 (@DELETE /api/auth/sessions/{session_id}@) する。
revokeSessionById :: ApiClient -> CsrfToken -> SessionId -> IO (Either ApiClientError ())
revokeSessionById client csrf sid =
    executeRequest client (buildRevokeSessionByIdRequest client.baseUrl csrf sid) parseNoContentResponse

-- | 現在の端末以外の全セッションを一括失効 (@POST /api/auth/sessions/revoke-others@) する。
revokeOtherSessions :: ApiClient -> CsrfToken -> IO (Either ApiClientError RevokeSessionsResponse)
revokeOtherSessions client csrf =
    executeRequest client (buildRevokeOtherSessionsRequest client.baseUrl csrf) (parseJsonResponse 200)

-- | 全端末セッション強制失効 (@POST /api/auth/sessions/revoke-all@) を実行する。
revokeAllSessions :: ApiClient -> CsrfToken -> IO (Either ApiClientError RevokeSessionsResponse)
revokeAllSessions client csrf =
    executeRequest client (buildRevokeAllSessionsRequest client.baseUrl csrf) (parseJsonResponse 200)

-- | パスワード再認証付きでセルフサービスアカウント削除 (@POST /api/me/delete@) を実行する。
deleteAccount :: ApiClient -> CsrfToken -> DeleteAccountRequest -> IO (Either ApiClientError ())
deleteAccount client csrf req =
    executeRequest client (buildDeleteAccountRequest client.baseUrl csrf req) parseNoContentResponse

-- | ストレージ使用量・クォータ・ゴミ箱保持期間設定 (@GET /api/me/storage-usage@) を取得する。
fetchStorageUsage :: ApiClient -> IO (Either ApiClientError StorageUsageResponse)
fetchStorageUsage client =
    executeRequest client (buildGetStorageUsageRequest client.baseUrl) (parseJsonResponse 200)

-- | 文書別ストレージ使用量ランキング (過去リビジョン含む、@GET /api/me/storage-usage/documents@) をオンデマンド取得する。
fetchDocumentStorageUsage ::
       ApiClient
    -> DocumentStatusFilter
    -> ListLimit
    -> ListOffset
    -> IO (Either ApiClientError DocumentStorageUsageListResponse)
fetchDocumentStorageUsage client statusFilter limit offset =
    executeRequest
        client
        (buildGetDocumentStorageUsageRequest client.baseUrl statusFilter limit offset)
        (parseJsonResponse 200)

-- | ゴミ箱自動期限削除の保持期間 (@PUT /api/me/trash-retention@) を更新する。
updateTrashRetention ::
       ApiClient
    -> CsrfToken
    -> UpdateTrashRetentionRequest
    -> IO (Either ApiClientError TrashRetentionResponse)
updateTrashRetention client csrf req =
    case buildUpdateTrashRetentionRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | サーバ同期済みユーザー設定 (@GET /api/me/preferences@) を取得する。
fetchUserPreferences :: ApiClient -> IO (Either ApiClientError UserPreferencesResponse)
fetchUserPreferences client =
    executeRequest client (buildGetUserPreferencesRequest client.baseUrl) (parseJsonResponse 200)

-- | ユーザー設定を楽観ロック付きでサーバへ保存 (@PUT /api/me/preferences@) する。
updateUserPreferences ::
       ApiClient
    -> CsrfToken
    -> UpdateUserPreferencesRequest
    -> IO (Either ApiClientError UserPreferencesResponse)
updateUserPreferences = updateUserPreferencesWithKeepalive False

-- | 離脱時 @keepalive@ 指定有無を伴ってユーザー設定をサーバへ保存 (@PUT /api/me/preferences@) する (M85 P-SYNC-02)。
updateUserPreferencesWithKeepalive ::
       Bool
    -> ApiClient
    -> CsrfToken
    -> UpdateUserPreferencesRequest
    -> IO (Either ApiClientError UserPreferencesResponse)
updateUserPreferencesWithKeepalive useKeepalive client csrf req =
    let baseReq :: HttpRequest
        baseReq = buildUpdateUserPreferencesRequest client.baseUrl csrf req

        httpReq :: HttpRequest
        httpReq = if useKeepalive then withKeepalive baseReq else baseReq
    in  executeRequest client httpReq (parseJsonResponse 200)

-- | サーバ同期済みカーソル位置一覧 (@GET /api/me/cursors@) を取得する。
fetchUserCursorPositions :: ApiClient -> IO (Either ApiClientError CursorPositionsResponse)
fetchUserCursorPositions client =
    executeRequest client (buildListUserCursorPositionsRequest client.baseUrl) (parseJsonResponse 200)

-- | 文書別カーソル位置バッチを LWW 方式でサーバへ保存 (@PUT /api/me/cursors@) する。
upsertUserCursorPositions ::
       ApiClient
    -> CsrfToken
    -> BatchUpsertCursorsRequest
    -> IO (Either ApiClientError BatchUpsertCursorsResponse)
upsertUserCursorPositions = upsertUserCursorPositionsWithKeepalive False

-- | 離脱時 @keepalive@ 指定有無を伴って文書別カーソル位置バッチをサーバへ保存 (@PUT /api/me/cursors@) する (M85 P-SYNC-02)。
upsertUserCursorPositionsWithKeepalive ::
       Bool
    -> ApiClient
    -> CsrfToken
    -> BatchUpsertCursorsRequest
    -> IO (Either ApiClientError BatchUpsertCursorsResponse)
upsertUserCursorPositionsWithKeepalive useKeepalive client csrf req =
    let baseReq :: HttpRequest
        baseReq = buildUpsertUserCursorPositionsRequest client.baseUrl csrf req

        httpReq :: HttpRequest
        httpReq = if useKeepalive then withKeepalive baseReq else baseReq
    in  executeRequest client httpReq (parseJsonResponse 200)

-- | ヘルスチェック (@GET /api/health@) を実行する。
fetchHealth :: ApiClient -> IO (Either ApiClientError HealthStatus)
fetchHealth client =
    executeRequest client (buildHealthRequest client.baseUrl) (parseJsonResponse 200)

-- | サーバのビルド・デプロイバージョン情報 (@GET /api/system/version@) を取得する (認証必須)。
fetchSystemVersion :: ApiClient -> IO (Either ApiClientError SystemVersionInfo)
fetchSystemVersion client =
    executeRequest client (buildGetSystemVersionRequest client.baseUrl) (parseJsonResponse 200)

-- | 文書サマリ一覧 (@GET /api/documents@) を取得する。
listDocuments :: ApiClient -> DocumentListQuery -> IO (Either ApiClientError DocumentListResponse)
listDocuments client query =
    executeRequest client (buildListDocumentsRequest client.baseUrl query) (parseJsonResponse 200)

-- | 新規文書を作成 (@POST /api/documents@) する。
createDocument :: ApiClient -> CsrfToken -> CreateDocumentRequest -> IO (Either ApiClientError Document)
createDocument client csrf = createDocumentWithIdempotencyKey client csrf Nothing

-- | 任意の冪等キー (@Idempotency-Key@) を付与して新規文書を作成 (@POST /api/documents@) する。
-- 初回作成時の @201 Created@ と同一冪等キー再送時の @200 OK@ の双方を成功応答として受理する (M80 RF-API-05)。
createDocumentWithIdempotencyKey ::
       ApiClient
    -> CsrfToken
    -> Maybe Text
    -> CreateDocumentRequest
    -> IO (Either ApiClientError Document)
createDocumentWithIdempotencyKey client csrf mIdempotencyKey req =
    case buildCreateDocumentRequestWithKey client.baseUrl csrf mIdempotencyKey req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponseStatuses [201, 200])

-- | 単一文書 (@GET /api/documents/{id}@) を取得する。
getDocument :: ApiClient -> DocumentId -> IO (Either ApiClientError Document)
getDocument client docId = do
    let req :: HttpRequest
        req = buildGetDocumentRequest client.baseUrl docId
    eRes <- executeRequest client req (parseJsonResponseWithEtag 200)
    case eRes of
        Left err -> pure (Left err)
        Right (doc, mEtag) -> do
            case (client.etagCache, client.expectedUserId, mEtag) of
                (Just cache, Just uid, Just etagVal) ->
                    recordKnownDocEtag cache uid req.url etagVal doc.summary
                _ -> pure ()
            pure (Right doc)

-- | 現在エディタが保持している 'DocumentSummary' と一致する既知 @ETag@ (@If-None-Match@) のみを用いて
-- 単一文書 (@GET /api/documents/{id}@) を条件付き取得する (M85 P-SYNC-03)。
-- バックグラウンド退避 ('releaseApiClientEtagCacheBodies') による本文解放後や単体上限超の大規模文書でも
-- 軽量 ETag 辞書から @If-None-Match@ を付与し、未更新時は本文転送・JSON デコードなしの 'ConditionalNotModified' を返す。
-- 別経路の 'getDocument' (複製・一括出力等) や編集中破棄された再取得で既知 ETag がエディタ保持分より先に進んでいる場合は
-- @If-None-Match@ を付与せず無条件 GET へフォールバックし、古いリビジョンでの固着を防ぐ。
getDocumentConditional ::
       ApiClient
    -> DocumentSummary
    -> IO (Either ApiClientError (ConditionalResponse Document))
getDocumentConditional client expectedSummary = do
    let baseReq :: HttpRequest
        baseReq = buildGetDocumentRequest client.baseUrl expectedSummary.id
    case (client.etagCache, client.expectedUserId) of
        (Just cache, Just uid) -> do
            mKnownEtag <- lookupMatchingKnownDocEtag cache uid baseReq.url expectedSummary
            let outgoingReq :: HttpRequest
                outgoingReq = maybe baseReq (`withIfNoneMatchHeader` baseReq) mKnownEtag
            eRaw <- client.transport.sendRequest outgoingReq
            case eRaw of
                Left netErr -> pure (Left (ClientNetworkError netErr))
                Right res -> case verifyResponseAuthOwner client.expectedUserId res of
                    Left mismatchErr -> do
                        clearEtagCache cache
                        pure (Left mismatchErr)
                    Right () -> case res.statusCode of
                        304 | Just prevEtag <- mKnownEtag -> do
                            let refreshedEtag :: Text
                                refreshedEtag = fromMaybe prevEtag res.etag
                            touchEtagCache cache uid baseReq.url refreshedEtag
                            recordKnownDocEtag cache uid baseReq.url refreshedEtag expectedSummary
                            pure (Right ConditionalNotModified)
                        200 -> do
                            let parsed :: Either ApiClientError (ConditionalResponse Document)
                                parsed = parseConditionalJsonResponse 200 res
                            case res.etag of
                                Just newEtag -> do
                                    storeEtagCache cache uid baseReq.url newEtag res.body res.authUserId
                                    case parsed of
                                        Right (ConditionalModified freshDoc _) ->
                                            recordKnownDocEtag cache uid baseReq.url newEtag freshDoc.summary
                                        _ ->
                                            deleteKnownDocEtag cache uid baseReq.url
                                Nothing ->
                                    deleteEtagCacheEntry cache uid baseReq.url
                            pure parsed
                        401 -> do
                            clearEtagCache cache
                            pure (parseConditionalJsonResponse 200 res)
                        sc | sc == 404 || sc == 403 -> do
                            deleteEtagCacheEntry cache uid baseReq.url
                            pure (parseConditionalJsonResponse 200 res)
                        _ ->
                            pure (parseConditionalJsonResponse 200 res)
        _ -> do
            eRaw <- client.transport.sendRequest baseReq
            case eRaw of
                Left netErr -> pure (Left (ClientNetworkError netErr))
                Right res -> case verifyResponseAuthOwner client.expectedUserId res of
                    Left mismatchErr -> do
                        maybe (pure ()) clearEtagCache client.etagCache
                        pure (Left mismatchErr)
                    Right () -> do
                        when (res.statusCode == 401) $
                            maybe (pure ()) clearEtagCache client.etagCache
                        pure (parseConditionalJsonResponse 200 res)

-- | 稼働中文書を更新 (@PUT /api/documents/{id}@) する。
updateDocument ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> UpdateDocumentRequest
    -> IO (Either ApiClientError Document)
updateDocument client csrf docId req =
    case buildUpdateDocumentRequest client.baseUrl csrf docId req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | 稼働中文書のピン留め状態を軽量切替 (@PUT /api/documents/{id}/pin@) する。
setDocumentPinned ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> Bool
    -> IO (Either ApiClientError DocumentSummary)
setDocumentPinned client csrf docId nextPinned =
    executeRequest
        client
        (buildSetDocumentPinnedRequest client.baseUrl csrf docId nextPinned)
        (parseJsonResponse 200)

-- | 文書を論理削除 (ゴミ箱移動: @DELETE /api/documents/{id}@) する。
softDeleteDocument :: ApiClient -> CsrfToken -> DocumentId -> IO (Either ApiClientError Document)
softDeleteDocument client csrf docId =
    executeRequest client (buildSoftDeleteDocumentRequest client.baseUrl csrf docId) (parseJsonResponse 200)

-- | ゴミ箱内の文書を復元 (@POST /api/documents/{id}/restore@) する。
restoreDocument :: ApiClient -> CsrfToken -> DocumentId -> IO (Either ApiClientError Document)
restoreDocument client csrf docId =
    executeRequest client (buildRestoreDocumentRequest client.baseUrl csrf docId) (parseJsonResponse 200)

-- | ゴミ箱内の文書を完全削除 (@DELETE /api/documents/{id}/permanent@) する。
permanentDeleteDocument :: ApiClient -> CsrfToken -> DocumentId -> IO (Either ApiClientError ())
permanentDeleteDocument client csrf docId =
    executeRequest client (buildPermanentDeleteDocumentRequest client.baseUrl csrf docId) parseNoContentResponse

-- | 複数文書を一括更新・削除 (@POST /api/documents/batch@) する (M66)。
batchMutateDocuments ::
       ApiClient
    -> CsrfToken
    -> DocumentBatchRequest
    -> IO (Either ApiClientError DocumentBatchResponse)
batchMutateDocuments client csrf req =
    case buildBatchMutateDocumentsRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | 稼働中文書のタグ一覧 (@GET /api/tags@) を取得する。
listTags :: ApiClient -> IO (Either ApiClientError TagListResponse)
listTags client = listTagsWithStatus client StatusActive

-- | 指定ステータスのタグ一覧 (@GET /api/tags?status=...@) を取得する。
listTagsWithStatus ::
       ApiClient
    -> DocumentStatusFilter
    -> IO (Either ApiClientError TagListResponse)
listTagsWithStatus client statusFilter =
    executeRequest
        client
        (buildListTagsRequestWithStatus client.baseUrl statusFilter)
        (parseJsonResponse 200)

-- | タグを一括リネーム・統合 (@POST /api/tags/rename@) する (M66)。
renameTag ::
       ApiClient
    -> CsrfToken
    -> RenameTagRequest
    -> IO (Either ApiClientError TagMutationResponse)
renameTag client csrf req =
    case buildRenameTagRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | タグを全文書から一括削除 (@POST /api/tags/delete@) する (M66 / M80 RF-API-05)。
deleteTag ::
       ApiClient
    -> CsrfToken
    -> Tag
    -> IO (Either ApiClientError TagMutationResponse)
deleteTag client csrf targetTag =
    executeRequest
        client
        (buildDeleteTagRequest client.baseUrl csrf targetTag)
        (parseJsonResponse 200)

-- | 稼働中文書のフォルダ一覧および件数 (@GET /api/folders@) を取得する。
listFolders :: ApiClient -> IO (Either ApiClientError FolderListResponse)
listFolders client = listFoldersWithStatus client StatusActive

-- | 指定ステータスのフォルダ一覧および件数 (@GET /api/folders?status=...@) を取得する。
listFoldersWithStatus ::
       ApiClient
    -> DocumentStatusFilter
    -> IO (Either ApiClientError FolderListResponse)
listFoldersWithStatus client statusFilter =
    executeRequest
        client
        (buildListFoldersRequestWithStatus client.baseUrl statusFilter)
        (parseJsonResponse 200)

-- | フォルダおよび子孫パスを一括リネーム (@POST /api/folders/rename@) する (M66)。
renameFolder ::
       ApiClient
    -> CsrfToken
    -> RenameFolderRequest
    -> IO (Either ApiClientError FolderMutationResponse)
renameFolder client csrf req =
    case buildRenameFolderRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | フォルダを削除 (ルート退避または配下文書ゴミ箱移動、@POST /api/folders/delete@) する (M66)。
deleteFolder ::
       ApiClient
    -> CsrfToken
    -> DeleteFolderRequest
    -> IO (Either ApiClientError FolderMutationResponse)
deleteFolder client csrf req =
    executeRequest
        client
        (buildDeleteFolderRequest client.baseUrl csrf req)
        (parseJsonResponse 200)

-- | 文書テンプレート一覧 (@GET /api/templates@) を取得する (M66 Phase 3)。
listTemplates :: ApiClient -> IO (Either ApiClientError TemplateListResponse)
listTemplates client =
    executeRequest
        client
        (buildListTemplatesRequest client.baseUrl)
        (parseJsonResponse 200)

-- | 単一文書テンプレート (@GET /api/templates/{id}@) を取得する (M80 RF-API-05)。
-- 'ApiClient' に 'EtagCache' と 'expectedUserId' が設定されている場合は @If-None-Match@ / @304 Not Modified@ に対応する。
getTemplate :: ApiClient -> TemplateId -> IO (Either ApiClientError DocumentTemplate)
getTemplate client tplId =
    executeRequest
        client
        (buildGetTemplateRequest client.baseUrl tplId)
        (parseJsonResponse 200)

-- | 文書テンプレートを新規登録 (@POST /api/templates@) する (M66 Phase 3)。
createTemplate ::
       ApiClient
    -> CsrfToken
    -> UpsertTemplateRequest
    -> IO (Either ApiClientError DocumentTemplate)
createTemplate client csrf req =
    case buildCreateTemplateRequest client.baseUrl csrf req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 201)

-- | 既存文書テンプレートを更新 (@PUT /api/templates/{id}@) する (M66 Phase 3)。
updateTemplate ::
       ApiClient
    -> CsrfToken
    -> TemplateId
    -> UpsertTemplateRequest
    -> IO (Either ApiClientError DocumentTemplate)
updateTemplate client csrf tplId req =
    case buildUpdateTemplateRequest client.baseUrl csrf tplId req of
        Left vErr     -> pure (Left (ClientValidationError vErr))
        Right httpReq -> executeRequest client httpReq (parseJsonResponse 200)

-- | 既存文書テンプレートを削除 (@DELETE /api/templates/{id}@) する (M66 Phase 3)。
deleteTemplate ::
       ApiClient
    -> CsrfToken
    -> TemplateId
    -> IO (Either ApiClientError ())
deleteTemplate client csrf tplId =
    executeRequest
        client
        (buildDeleteTemplateRequest client.baseUrl csrf tplId)
        parseNoContentResponse

-- | 文書へのバックリンク一覧 (@GET /api/documents/{id}/backlinks@) を取得する (M67 Phase 3)。
getDocumentBacklinks :: ApiClient -> DocumentId -> IO (Either ApiClientError BacklinksResponse)
getDocumentBacklinks client docId =
    executeRequest client (buildGetDocumentBacklinksRequest client.baseUrl docId) (parseJsonResponse 200)

-- | 文書のリビジョン履歴サマリ一覧 (@GET /api/documents/{id}/revisions@) を取得する。
listDocumentRevisions ::
       ApiClient
    -> DocumentId
    -> Maybe ListLimit
    -> Maybe ListOffset
    -> IO (Either ApiClientError RevisionListResponse)
listDocumentRevisions client docId mLimit mOffset =
    listDocumentRevisionsFiltered client docId False Nothing mLimit mOffset Nothing

-- | 名前付き版フィルタ・キーワード検索・不透明カーソル付きでリビジョン履歴サマリ一覧を取得する (M68 Phase 1 / M80 RF-API-06)。
listDocumentRevisionsFiltered ::
       ApiClient
    -> DocumentId
    -> Bool
    -> Maybe Text
    -> Maybe ListLimit
    -> Maybe ListOffset
    -> Maybe ListCursor
    -> IO (Either ApiClientError RevisionListResponse)
listDocumentRevisionsFiltered client docId namedOnly mQuery mLimit mOffset mCursor =
    executeRequest
        client
        (buildListRevisionsRequestWithFilter client.baseUrl docId namedOnly mQuery mLimit mOffset mCursor)
        (parseJsonResponse 200)

-- | 特定リビジョンの再構成済み詳細 (@GET /api/documents/{id}/revisions/{revision}@) を取得する。
getDocumentRevision ::
       ApiClient
    -> DocumentId
    -> RevisionNumber
    -> IO (Either ApiClientError RevisionDetail)
getDocumentRevision client docId revNo =
    getDocumentRevisionWithContext client docId revNo Nothing

-- | コンテキスト行数を指定して特定リビジョンの再構成済み詳細を取得する (M68 Phase 1)。
getDocumentRevisionWithContext ::
       ApiClient
    -> DocumentId
    -> RevisionNumber
    -> Maybe Int
    -> IO (Either ApiClientError RevisionDetail)
getDocumentRevisionWithContext client docId revNo mContext =
    executeRequest
        client
        (buildGetRevisionRequestWithContext client.baseUrl docId revNo mContext)
        (parseJsonResponse 200)

-- | 既存リビジョンのメモおよび名前付きスナップショットラベルを更新 (@PUT /api/documents/{id}/revisions/{revision}/metadata@) する (M68 Phase 1)。
updateRevisionMetadata ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> RevisionNumber
    -> UpdateRevisionMetadataRequest
    -> IO (Either ApiClientError RevisionSummary)
updateRevisionMetadata client csrf docId revNo req =
    executeRequest
        client
        (buildUpdateRevisionMetadataRequest client.baseUrl csrf docId revNo req)
        (parseJsonResponse 200)

-- | 任意 2 リビジョン間の差分比較 (@GET /api/documents/{id}/revisions/compare?from={r1}&to={r2}@) を取得する。
compareDocumentRevisions ::
       ApiClient
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> IO (Either ApiClientError RevisionCompareResponse)
compareDocumentRevisions client docId fromRev toRev =
    compareDocumentRevisionsWithContext client docId fromRev toRev Nothing

-- | コンテキスト行数を指定して任意 2 リビジョン間の差分比較
-- (@GET /api/documents/{id}/revisions/compare?from={r1}&to={r2}[&context={n}]@) を取得する。
compareDocumentRevisionsWithContext ::
       ApiClient
    -> DocumentId
    -> RevisionNumber
    -> RevisionNumber
    -> Maybe Int
    -> IO (Either ApiClientError RevisionCompareResponse)
compareDocumentRevisionsWithContext client docId fromRev toRev mContext =
    executeRequest
        client
        (buildCompareRevisionsRequestWithContext client.baseUrl docId fromRev toRev mContext)
        (parseJsonResponse 200)

-- | 稼働中文書を過去リビジョンへ復元 (@POST /api/documents/{id}/revisions/{revision}/restore@) する。
restoreDocumentRevision ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> RevisionNumber
    -> RestoreRevisionRequest
    -> IO (Either ApiClientError Document)
restoreDocumentRevision client csrf docId revNo req =
    executeRequest client (buildRestoreRevisionRequest client.baseUrl csrf docId revNo req) (parseJsonResponse 200)

-- | 稼働中文書の古い過去リビジョンを削除 (または @dry_run@ 見積もり) する (@POST /api/documents/{id}/revisions/prune@, M93)。
pruneDocumentRevisions ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> PruneRevisionsRequest
    -> IO (Either ApiClientError PruneRevisionsResponse)
pruneDocumentRevisions client csrf docId req =
    executeRequest client (buildPruneDocumentRevisionsRequest client.baseUrl csrf docId req) (parseJsonResponse 200)

-- | 文書の公開共有ステータスを取得 (@GET /api/documents/{id}/share@) する (M71 Phase 3)。
getDocumentShare ::
       ApiClient
    -> DocumentId
    -> IO (Either ApiClientError DocumentShareStatusResponse)
getDocumentShare client docId =
    executeRequest client (buildGetDocumentShareRequest client.baseUrl docId) (parseJsonResponse 200)

-- | 文書の公開共有リンクを作成・更新・再発行 (@PUT /api/documents/{id}/share@) する (M71 Phase 3 / M80 RF-API-05)。
upsertDocumentShare ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> UpsertDocumentShareRequest
    -> IO (Either ApiClientError DocumentShareStatusResponse)
upsertDocumentShare client csrf docId req =
    executeRequest client (buildUpsertDocumentShareRequest client.baseUrl csrf docId req) (parseJsonResponse 200)

-- | 文書の公開共有を停止 (@DELETE /api/documents/{id}/share@) する (M71 Phase 3)。
deleteDocumentShare ::
       ApiClient
    -> CsrfToken
    -> DocumentId
    -> IO (Either ApiClientError ())
deleteDocumentShare client csrf docId =
    executeRequest client (buildDeleteDocumentShareRequest client.baseUrl csrf docId) parseNoContentResponse

-- | 未認証で読み取り専用公開文書を取得 (@GET /api/public/shared/{token}@) する (M71 Phase 3)。
fetchPublicSharedDocument ::
       ApiClient
    -> ShareToken
    -> IO (Either ApiClientError PublicSharedDocumentResponse)
fetchPublicSharedDocument client token =
    executeRequest
        client { expectedUserId = Nothing }
        (buildGetPublicSharedDocumentRequest client.baseUrl token)
        (parseJsonResponse 200)

-- | パスコード保護付き公開文書を解除 (@POST /api/public/shared/{token}/unlock@) する (M71 Phase 3)。
unlockPublicSharedDocument ::
       ApiClient
    -> ShareToken
    -> UnlockSharedDocumentRequest
    -> IO (Either ApiClientError PublicSharedDocumentResponse)
unlockPublicSharedDocument client token req =
    executeRequest
        client { expectedUserId = Nothing }
        (buildUnlockPublicSharedDocumentRequest client.baseUrl token req)
        (parseJsonResponse 200)

-- | ワークスペース統合ブートストラップ (@GET /api/workspace/bootstrap@) を実行する (M77 RF-API-04)。
fetchWorkspaceBootstrap ::
       ApiClient
    -> Set BootstrapSection
    -> Maybe DocumentStatusFilter
    -> Maybe ListLimit
    -> IO (Either ApiClientError WorkspaceBootstrapResponse)
fetchWorkspaceBootstrap client sections mStatus mLimit =
    executeRequest
        client
        (buildWorkspaceBootstrapRequest client.baseUrl sections mStatus mLimit)
        (parseJsonResponse 200)

-- | 指定文書 ID 群を一括取得 (@POST /api/documents/batch-fetch@) する (M77 RF-API-04)。
batchFetchDocuments ::
       ApiClient
    -> CsrfToken
    -> [DocumentId]
    -> IO (Either ApiClientError BatchFetchDocumentsResponse)
batchFetchDocuments client csrf docIds =
    case validateBatchFetchDocumentsRequest BatchFetchDocumentsRequest { documentIds = docIds } of
        Left vErr -> pure (Left (ClientValidationError vErr))
        Right req -> executeRequest
            client
            (buildBatchFetchDocumentsRequest client.baseUrl csrf req)
            (parseJsonResponse 200)

executeRequest ::
       ApiClient
    -> HttpRequest
    -> (HttpResponse -> Either ApiClientError a)
    -> IO (Either ApiClientError a)
executeRequest client httpReq parser = do
    let hasExplicitIfNoneMatch :: Bool
        hasExplicitIfNoneMatch =
            any (\ (k, _) -> Txt.toLower k == "if-none-match") httpReq.headers

        isReadOnlyPost :: Bool
        isReadOnlyPost =
            httpReq.method == MethodPost
                && "/api/documents/batch-fetch" `Txt.isSuffixOf` httpReq.url

        isPrefsOrCursorsMutation :: Bool
        isPrefsOrCursorsMutation =
            httpReq.method == MethodPut
                && ( "/api/me/cursors" `Txt.isSuffixOf` httpReq.url
                        || "/api/me/preferences" `Txt.isSuffixOf` httpReq.url
                   )
    case (httpReq.method, client.etagCache, client.expectedUserId) of
        (MethodGet, Just cache, Just uid) | not hasExplicitIfNoneMatch -> do
            mCached <- lookupEtagCache cache uid httpReq.url
            let outgoingReq :: HttpRequest
                outgoingReq = maybe httpReq (\ entry -> withIfNoneMatchHeader entry.etagValue httpReq) mCached
            eRaw <- client.transport.sendRequest outgoingReq
            case eRaw of
                Left netErr -> pure (Left (ClientNetworkError netErr))
                Right res -> case verifyResponseAuthOwner client.expectedUserId res of
                    Left mismatchErr -> do
                        clearEtagCache cache
                        pure (Left mismatchErr)
                    Right () ->
                        case (res.statusCode, mCached) of
                            (304, Just cached) -> do
                                let refreshedEtag :: Text
                                    refreshedEtag = fromMaybe cached.etagValue res.etag
                                touchEtagCache cache uid httpReq.url refreshedEtag
                                let synthRes :: HttpResponse
                                    synthRes = HttpResponse
                                        { statusCode = 200
                                        , body       = cached.bodyBytes
                                        , authUserId = res.authUserId <|> cached.authUserId
                                        , etag       = Just refreshedEtag
                                        }
                                pure (parser synthRes)
                            (200, _) -> do
                                case res.etag of
                                    Just newEtag ->
                                        storeEtagCache cache uid httpReq.url newEtag res.body res.authUserId
                                    Nothing ->
                                        deleteEtagCacheEntry cache uid httpReq.url
                                pure (parser res)
                            (401, _) -> do
                                clearEtagCache cache
                                pure (parser res)
                            (sc, _) | sc == 404 || sc == 403 -> do
                                deleteEtagCacheEntry cache uid httpReq.url
                                pure (parser res)
                            _ ->
                                pure (parser res)
        _ -> do
            eRaw <- client.transport.sendRequest httpReq
            when (httpReq.method /= MethodGet && not isReadOnlyPost) $
                if isPrefsOrCursorsMutation
                    then maybe (pure ()) invalidateNonDocumentEtags client.etagCache
                    else maybe (pure ()) clearEtagCache client.etagCache
            case eRaw of
                Left netErr -> pure (Left (ClientNetworkError netErr))
                Right res -> case verifyResponseAuthOwner client.expectedUserId res of
                    Left mismatchErr -> do
                        maybe (pure ()) clearEtagCache client.etagCache
                        pure (Left mismatchErr)
                    Right () -> do
                        when (res.statusCode == 401) $
                            maybe (pure ()) clearEtagCache client.etagCache
                        pure (parser res)

verifyResponseAuthOwner :: Maybe UserId -> HttpResponse -> Either ApiClientError ()
verifyResponseAuthOwner (Just expectedUid) res
    | (res.statusCode >= 200 && res.statusCode < 300) || res.statusCode == 304 =
        case fmap Txt.strip res.authUserId of
            Just actualUid | not (Txt.null actualUid) && actualUid /= toText expectedUid ->
                Left (ClientAuthMismatch actualUid)
            _ -> Right ()
verifyResponseAuthOwner _ _ = Right ()

invalidateNonDocumentEtags :: EtagCache -> IO ()
invalidateNonDocumentEtags = releaseEtagCacheBodies

lookupEtagCache :: EtagCache -> UserId -> Text -> IO (Maybe EtagCacheEntry)
lookupEtagCache (EtagCache ref) uid url = do
    st <- readIORef ref
    pure (Map.lookup (uid, url) st.entries)

lookupMatchingKnownDocEtag :: EtagCache -> UserId -> Text -> DocumentSummary -> IO (Maybe Text)
lookupMatchingKnownDocEtag (EtagCache ref) uid url expectedSummary = do
    st <- readIORef ref
    pure $ case Map.lookup (uid, url) st.knownEtags of
        Just entry | entry.knownDocSummary == expectedSummary -> Just entry.knownEtagValue
        _                                                     -> Nothing

recordKnownDocEtag :: EtagCache -> UserId -> Text -> Text -> DocumentSummary -> IO ()
recordKnownDocEtag (EtagCache ref) uid url etagVal summary =
    atomicModifyIORef' ref $ \ st ->
        let nextSeq :: Int
            nextSeq = st.accessSeq + 1

            entry :: KnownDocEtagEntry
            entry = KnownDocEtagEntry
                { knownEtagValue   = etagVal
                , knownDocSummary  = summary
                , knownLastUsedSeq = nextSeq
                }
        in  ( evictKnownEtags st
                { knownEtags = Map.insert (uid, url) entry st.knownEtags
                , accessSeq  = nextSeq
                }
            , ()
            )

deleteKnownDocEtag :: EtagCache -> UserId -> Text -> IO ()
deleteKnownDocEtag (EtagCache ref) uid url =
    atomicModifyIORef' ref (\ st -> (st { knownEtags = Map.delete (uid, url) st.knownEtags }, ()))

touchEtagCache :: EtagCache -> UserId -> Text -> Text -> IO ()
touchEtagCache (EtagCache ref) uid url refreshedEtag =
    atomicModifyIORef' ref $ \ st ->
        let nextSeq :: Int
            nextSeq = st.accessSeq + 1

            updateEntry :: EtagCacheEntry -> EtagCacheEntry
            updateEntry e = e { etagValue = refreshedEtag, lastUsedSeq = nextSeq }
        in  ( st
                { entries   = Map.adjust updateEntry (uid, url) st.entries
                , accessSeq = nextSeq
                }
            , ()
            )

deleteEtagCacheEntry :: EtagCache -> UserId -> Text -> IO ()
deleteEtagCacheEntry (EtagCache ref) uid url =
    atomicModifyIORef' ref $ \ st ->
        case Map.lookup (uid, url) st.entries of
            Nothing ->
                ( st { knownEtags = Map.delete (uid, url) st.knownEtags }
                , ()
                )
            Just old ->
                ( st
                    { entries    = Map.delete (uid, url) st.entries
                    , knownEtags = Map.delete (uid, url) st.knownEtags
                    , totalBytes = max 0 (st.totalBytes - BS.length old.bodyBytes)
                    }
                , ()
                )

storeEtagCache :: EtagCache -> UserId -> Text -> Text -> ByteString -> Maybe Text -> IO ()
storeEtagCache (EtagCache ref) uid url newEtag bodyBs mAuthUid =
    atomicModifyIORef' ref $ \ st ->
        let nextSeq :: Int
            nextSeq = st.accessSeq + 1
        in  if BS.length bodyBs > st.limits.maxEntryBytes
                then
                    let trimmed :: EtagCacheState
                        trimmed = case Map.lookup (uid, url) st.entries of
                            Nothing -> st
                                { accessSeq = nextSeq
                                }
                            Just old -> st
                                { entries    = Map.delete (uid, url) st.entries
                                , totalBytes = max 0 (st.totalBytes - BS.length old.bodyBytes)
                                , accessSeq  = nextSeq
                                }
                    in  (trimmed, ())
                else
                    let oldBytes :: Int
                        oldBytes = maybe 0 (BS.length . (.bodyBytes)) (Map.lookup (uid, url) st.entries)

                        newEntry :: EtagCacheEntry
                        newEntry = EtagCacheEntry
                            { etagValue   = newEtag
                            , bodyBytes   = bodyBs
                            , authUserId  = mAuthUid
                            , lastUsedSeq = nextSeq
                            }

                        inserted :: EtagCacheState
                        inserted = EtagCacheState
                            { entries    = Map.insert (uid, url) newEntry st.entries
                            , knownEtags = st.knownEtags
                            , totalBytes = max 0 (st.totalBytes - oldBytes) + BS.length bodyBs
                            , accessSeq  = nextSeq
                            , limits     = st.limits
                            }
                    in  (evictEtagCache inserted, ())

evictKnownEtags :: EtagCacheState -> EtagCacheState
evictKnownEtags st
    | Map.size st.knownEtags <= maxKnownEtagEntries = st
    | otherwise =
        case Map.foldlWithKey' pickOlder Nothing st.knownEtags of
            Nothing             -> st
            Just (victimKey, _) -> evictKnownEtags (st { knownEtags = Map.delete victimKey st.knownEtags })
  where
    pickOlder ::
           Maybe ((UserId, Text), Int)
        -> (UserId, Text)
        -> KnownDocEtagEntry
        -> Maybe ((UserId, Text), Int)
    pickOlder Nothing k entry = Just (k, entry.knownLastUsedSeq)
    pickOlder best@(Just (_, prevSeq)) k entry
        | entry.knownLastUsedSeq < prevSeq = Just (k, entry.knownLastUsedSeq)
        | otherwise                        = best

evictEtagCache :: EtagCacheState -> EtagCacheState
evictEtagCache st
    | Map.size st.entries <= st.limits.maxEntries && st.totalBytes <= st.limits.maxTotalBytes =
        st
    | otherwise =
        case oldestEntry st.entries of
            Nothing -> st { totalBytes = 0 }
            Just (victimKey, victimEntry) ->
                let nextState :: EtagCacheState
                    nextState = st
                        { entries    = Map.delete victimKey st.entries
                        , totalBytes = max 0 (st.totalBytes - BS.length victimEntry.bodyBytes)
                        }
                in  evictEtagCache nextState
  where
    oldestEntry :: Map (UserId, Text) EtagCacheEntry -> Maybe ((UserId, Text), EtagCacheEntry)
    oldestEntry = Map.foldlWithKey' pickOlder Nothing

    pickOlder ::
           Maybe ((UserId, Text), EtagCacheEntry)
        -> (UserId, Text)
        -> EtagCacheEntry
        -> Maybe ((UserId, Text), EtagCacheEntry)
    pickOlder Nothing k e = Just (k, e)
    pickOlder best@(Just (_, prev)) k e
        | e.lastUsedSeq < prev.lastUsedSeq = Just (k, e)
        | otherwise                        = best

classifyErrorResponse :: HttpResponse -> ApiClientError
classifyErrorResponse res
    | res.statusCode >= 400 =
        case Aeson.eitherDecodeStrict' res.body of
            Right apiErr -> ClientApiError res.statusCode apiErr
            Left _       -> ClientHttpError res.statusCode (extractBodySnippet res.body)
    | otherwise =
        ClientHttpError res.statusCode (extractBodySnippet res.body)

extractBodySnippet :: ByteString -> Text
extractBodySnippet raw =
    let decoded :: Text
        decoded = Txt.strip (TxtEnc.decodeUtf8Lenient raw)
    in  if Txt.length decoded > 200
            then Txt.take 200 decoded <> "..."
            else decoded

endpointUrl :: ApiBaseUrl -> Text -> Text
endpointUrl base path = toText base <> path

documentEndpointUrl :: ApiBaseUrl -> DocumentId -> Text -> Text
documentEndpointUrl base docId suffix =
    endpointUrl base ("/api/documents/" <> toText docId <> suffix)

acceptJsonHeaders :: [(Text, Text)]
acceptJsonHeaders =
    [ ("Accept", "application/json")
    ]

jsonBodyHeaders :: [(Text, Text)]
jsonBodyHeaders =
    [ ("Accept",       "application/json")
    , ("Content-Type", "application/json; charset=utf-8")
    ]

withCsrfHeader :: CsrfToken -> [(Text, Text)] -> [(Text, Text)]
withCsrfHeader csrf baseHeaders =
    baseHeaders <> [(csrfHeaderName, toText csrf)]

encodeJsonBody :: ToJSON a => a -> ByteString
encodeJsonBody = LazyBS.toStrict . Aeson.encode

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show HttpRequest
deriving instance Show HttpResponse
deriving instance Show a => Show (ConditionalResponse a)
#endif
