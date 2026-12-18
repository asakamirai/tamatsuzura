{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Document
    ( -- * 文書 CRUD・ピン・ゴミ箱・バックリンク・一括操作ハンドラ
      documentsHandlers
    , documentByIdHandlers
    , handleListDocuments
    , handleCreateDocument
    , handleBatchMutateDocuments
    , handleGetDocument
    , handleUpdateDocument
    , handleSetDocumentPinned
    , handleSoftDeleteDocument
    , handleRestoreDocument
    , handlePermanentDeleteDocument
    , handleListDocumentBacklinks
    ) where

import qualified Data.Char                           as Char
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import           Servant                             (Handler, NoContent(..), Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest
    , DocumentBatchRequest
    , DocumentBatchResponse
    , DocumentListResponse
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth             (UserId, UserProfile(..))
import           TamaTsuzura.Common.DocLink          (BacklinksResponse)
import           TamaTsuzura.Common.Document         (Document, DocumentSummary)
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentByIdApi
    , DocumentsApi
    , RawDocumentListQuery(..)
    , SessionAuthContext(..)
    , apiErrorToServerError
    , parseDocumentListQuery
    )
import           TamaTsuzura.Server.Config           (AuthSessionConfig)
import           TamaTsuzura.Server.Handler.Common   (parseIdOrThrow, runStorage)
import           TamaTsuzura.Server.Handler.Revision (documentRevisionsHandlers)
import           TamaTsuzura.Server.Handler.Share    (documentShareHandlers)
import           TamaTsuzura.Server.Storage          (StorageRunner)
import qualified TamaTsuzura.Server.Storage          as Storage
import           TamaTsuzura.Server.Storage.Auth     (AuthenticatedSession(..))

-- | @/api/documents@ 配下の全エンドポイントを束ねる Servant サーバー定義。
documentsHandlers :: AuthSessionConfig -> StorageRunner -> Server DocumentsApi
documentsHandlers authCfg storageRunner =
    handleListDocuments storageRunner
        :<|> handleCreateDocument storageRunner
        :<|> handleBatchMutateDocuments storageRunner
        :<|> documentByIdHandlers authCfg storageRunner

-- | @/api/documents/:id@ 配下のエンドポイントを束ねる Servant サーバー定義。
documentByIdHandlers :: AuthSessionConfig -> StorageRunner -> Text -> Server DocumentByIdApi
documentByIdHandlers authCfg storageRunner rawId =
    handleGetDocument storageRunner rawId
        :<|> handleUpdateDocument storageRunner rawId
        :<|> handleSetDocumentPinned storageRunner rawId
        :<|> handleSoftDeleteDocument storageRunner rawId
        :<|> handleRestoreDocument storageRunner rawId
        :<|> handlePermanentDeleteDocument storageRunner rawId
        :<|> handleListDocumentBacklinks storageRunner rawId
        :<|> documentShareHandlers authCfg storageRunner rawId
        :<|> documentRevisionsHandlers storageRunner rawId

-- | @GET /api/documents@ — 検索・フィルタ・ソート・ページネーション付き文書一覧取得。
handleListDocuments ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler DocumentListResponse
handleListDocuments storageRunner sessionCtx mStatus mTag mTags mTagMode mUntagged mFolder mIncludeSub mUnfoldered mFormat mPinned mSearch mSort mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawDocumentListQuery
        rawQuery = RawDocumentListQuery
            { rawStatus            = mStatus
            , rawTag               = mTag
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
            }
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseDocumentListQuery rawQuery)
    runStorage storageRunner (\ handle -> Storage.listDocuments handle ownerId query)

-- | @POST /api/documents@ — 新規文書を作成する (任意の @Idempotency-Key@ 対応)。
handleCreateDocument ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe Text
    -> CreateDocumentRequest
    -> Handler Document
handleCreateDocument storageRunner csrfSession mRawIdempotencyKey req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    mIdempotencyKey <-
        either
            (Servant.throwError . apiErrorToServerError)
            pure
            (parseIdempotencyKeyHeader mRawIdempotencyKey)
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateCreateDocumentRequest req)
    runStorage storageRunner (\ handle -> Storage.createDocumentWithIdempotency handle ownerId mIdempotencyKey validatedReq)
  where
    parseIdempotencyKeyHeader :: Maybe Text -> Either ApiError (Maybe Text)
    parseIdempotencyKeyHeader Nothing = Right Nothing
    parseIdempotencyKeyHeader (Just rawKey) =
        let trimmed :: Text
            trimmed = Txt.strip rawKey
        in  if Txt.null trimmed
                then Right Nothing
                else if Txt.length trimmed <= 64 && Txt.all isKeyChar trimmed
                    then Right (Just trimmed)
                    else Left ApiError
                        { code    = ErrValidation
                        , message = "Idempotency-Key must be 1 to 64 ASCII alphanumeric, hyphen, or underscore characters"
                        , field   = Just "Idempotency-Key"
                        }

    isKeyChar :: Char -> Bool
    isKeyChar ch = (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

-- | @POST /api/documents/batch@ — 複数文書の一括操作を行う。
handleBatchMutateDocuments ::
       StorageRunner
    -> CsrfVerifiedSession
    -> DocumentBatchRequest
    -> Handler DocumentBatchResponse
handleBatchMutateDocuments storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateDocumentBatchRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.batchMutateDocuments handle csrfSession.authenticated.user.id req)

-- | @GET /api/documents/:id@ — 文書詳細を取得する。
handleGetDocument ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Handler Document
handleGetDocument storageRunner rawId sessionCtx = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.getDocument handle ownerId docId)

-- | @PUT /api/documents/:id@ — 文書を更新する (楽観ロック付き)。
handleUpdateDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpdateDocumentRequest
    -> Handler Document
handleUpdateDocument storageRunner rawId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    validatedReq <-
        either
            (Servant.throwError . apiErrorToServerError . validationErrorToApiError)
            pure
            (validateUpdateDocumentRequest req)
    runStorage storageRunner (\ handle -> Storage.updateDocument handle ownerId docId validatedReq)

-- | @PUT /api/documents/:id/pin@ — 文書のピン留め状態を更新する。
handleSetDocumentPinned ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpdateDocumentPinRequest
    -> Handler DocumentSummary
handleSetDocumentPinned storageRunner rawId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.setDocumentPinned handle ownerId docId req.isPinned)

-- | @DELETE /api/documents/:id@ — 文書をゴミ箱へ論理削除する。
handleSoftDeleteDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleSoftDeleteDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.softDeleteDocument handle ownerId docId)

-- | @POST /api/documents/:id/restore@ — ゴミ箱の文書を復元する。
handleRestoreDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler Document
handleRestoreDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.restoreDocument handle ownerId docId)

-- | @DELETE /api/documents/:id/permanent@ — ゴミ箱の文書を完全削除する。
handlePermanentDeleteDocument ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handlePermanentDeleteDocument storageRunner rawId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    () <- runStorage storageRunner (\ handle -> Storage.permanentDeleteDocument handle ownerId docId)
    pure NoContent

-- | @GET /api/documents/:id/backlinks@ — 文書を参照しているバックリンク一覧を取得する。
handleListDocumentBacklinks ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Handler BacklinksResponse
handleListDocumentBacklinks storageRunner rawId authCtx = do
    let ownerId :: UserId
        ownerId = authCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.listDocumentBacklinks handle ownerId docId)
