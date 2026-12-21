{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE TypeApplications      #-}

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

import qualified Data.Char                            as Char
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Servant                              (Handler, Header, Headers, NoContent(..), Server, Union, WithStatus(..), respond, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiError
    , ApiErrorCode(..)
    , DocumentBatchResponse
    , DocumentListQuery
    , DocumentListResponse
    , UpdateDocumentPinRequest(..)
    , mkApiError
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawCreateDocumentRequest
    , RawDocumentBatchRequest
    , RawUpdateDocumentRequest
    , validateRawCreateDocumentRequest
    , validateRawDocumentBatchRequest
    , validateRawUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Auth              (UserId, UserProfile(..))
import           TamaTsuzura.Common.DocLink           (BacklinksResponse)
import           TamaTsuzura.Common.Document          (Document, DocumentId, DocumentSummary)
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentByIdApi
    , DocumentIdParam(..)
    , DocumentsApi
    , SessionAuthContext(..)
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Api.ETag
    ( computeDocumentETag
    , computeJsonETag
    , respondWithETag
    )
import           TamaTsuzura.Server.Config            (AuthSessionConfig)
import           TamaTsuzura.Server.Handler.Common    (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Handler.Revision  (documentRevisionsHandlers)
import           TamaTsuzura.Server.Handler.Share     (documentShareHandlers)
import           TamaTsuzura.Server.Handler.Workspace (handleBatchFetchDocuments)
import           TamaTsuzura.Server.Storage           (StorageRunner)
import qualified TamaTsuzura.Server.Storage           as Storage
import           TamaTsuzura.Server.Storage.Auth      (AuthenticatedSession(..))

-- | @/api/documents@ 配下の全エンドポイントを束ねる Servant サーバー定義。
documentsHandlers :: AuthSessionConfig -> StorageRunner -> Server DocumentsApi
documentsHandlers authCfg storageRunner =
    handleListDocuments storageRunner
        :<|> handleCreateDocument storageRunner
        :<|> handleBatchMutateDocuments storageRunner
        :<|> handleBatchFetchDocuments storageRunner
        :<|> documentByIdHandlers authCfg storageRunner

-- | @/api/documents/:id@ 配下のエンドポイントを束ねる Servant サーバー定義。
documentByIdHandlers :: AuthSessionConfig -> StorageRunner -> DocumentIdParam -> Server DocumentByIdApi
documentByIdHandlers authCfg storageRunner (DocumentIdParam docId) =
    handleGetDocument storageRunner docId
        :<|> handleUpdateDocument storageRunner docId
        :<|> handleSetDocumentPinned storageRunner docId
        :<|> handleSoftDeleteDocument storageRunner docId
        :<|> handleRestoreDocument storageRunner docId
        :<|> handlePermanentDeleteDocument storageRunner docId
        :<|> handleListDocumentBacklinks storageRunner docId
        :<|> documentShareHandlers authCfg storageRunner docId
        :<|> documentRevisionsHandlers storageRunner docId

-- | @GET /api/documents@ — 検索・フィルタ・ソート・ページネーション付き文書一覧取得 (ETag / 304 対応)。
handleListDocuments ::
       StorageRunner
    -> SessionAuthContext
    -> DocumentListQuery
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] DocumentListResponse)
handleListDocuments storageRunner sessionCtx query mIfNoneMatch = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    res <- runStorage storageRunner (\ handle -> Storage.listDocuments handle ownerId query)
    respondWithETag mIfNoneMatch (computeJsonETag res) res

-- | @POST /api/documents@ — 新規文書を作成する (任意の @Idempotency-Key@ 対応)。
-- 新規作成時は @201 Created@、同一 @Idempotency-Key@ による冪等再送時は @200 OK@ で既存文書を返す (M80 RF-API-05)。
handleCreateDocument ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe Text
    -> RawCreateDocumentRequest
    -> Handler (Union '[WithStatus 201 Document, WithStatus 200 Document])
handleCreateDocument storageRunner csrfSession mRawIdempotencyKey rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    mIdempotencyKey <-
        either
            (Servant.throwError . apiErrorToServerError)
            pure
            (parseIdempotencyKeyHeader mRawIdempotencyKey)
    validatedReq <- validateRawOrThrow validateRawCreateDocumentRequest rawReq
    (doc, created) <- runStorage storageRunner
        (\ handle -> Storage.createDocumentWithIdempotencyStatus handle ownerId mIdempotencyKey validatedReq)
    if created
        then respond (WithStatus @201 doc)
        else respond (WithStatus @200 doc)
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
                    else Left $ mkApiError
                        ErrValidation
                        "Idempotency-Key must be 1 to 64 ASCII alphanumeric, hyphen, or underscore characters"
                        (Just "Idempotency-Key")

    isKeyChar :: Char -> Bool
    isKeyChar ch = (Char.isAscii ch && Char.isAlphaNum ch) || ch == '-' || ch == '_'

-- | @POST /api/documents/batch@ — 複数文書の一括操作を行う。
handleBatchMutateDocuments ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawDocumentBatchRequest
    -> Handler DocumentBatchResponse
handleBatchMutateDocuments storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawDocumentBatchRequest rawReq
    runStorage storageRunner (\ handle -> Storage.batchMutateDocuments handle csrfSession.authenticated.user.id req)

-- | @GET /api/documents/:id@ — 文書詳細を取得する (ETag / 304 対応)。
handleGetDocument ::
       StorageRunner
    -> DocumentId
    -> SessionAuthContext
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] Document)
handleGetDocument storageRunner docId sessionCtx mIfNoneMatch = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    doc <- runStorage storageRunner (\ handle -> Storage.getDocument handle ownerId docId)
    respondWithETag mIfNoneMatch (computeDocumentETag doc) doc

-- | @PUT /api/documents/:id@ — 文書を更新する (楽観ロック付き)。
handleUpdateDocument ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> RawUpdateDocumentRequest
    -> Handler Document
handleUpdateDocument storageRunner docId csrfSession rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    validatedReq <- validateRawOrThrow validateRawUpdateDocumentRequest rawReq
    runStorage storageRunner (\ handle -> Storage.updateDocument handle ownerId docId validatedReq)

-- | @PUT /api/documents/:id/pin@ — 文書のピン留め状態を更新する。
handleSetDocumentPinned ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> UpdateDocumentPinRequest
    -> Handler DocumentSummary
handleSetDocumentPinned storageRunner docId csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    runStorage storageRunner (\ handle -> Storage.setDocumentPinned handle ownerId docId req.isPinned)

-- | @DELETE /api/documents/:id@ — 文書をゴミ箱へ論理削除する。
handleSoftDeleteDocument ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> Handler Document
handleSoftDeleteDocument storageRunner docId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    runStorage storageRunner (\ handle -> Storage.softDeleteDocument handle ownerId docId)

-- | @POST /api/documents/:id/restore@ — ゴミ箱の文書を復元する。
handleRestoreDocument ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> Handler Document
handleRestoreDocument storageRunner docId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    runStorage storageRunner (\ handle -> Storage.restoreDocument handle ownerId docId)

-- | @DELETE /api/documents/:id/permanent@ — ゴミ箱の文書を完全削除する。
handlePermanentDeleteDocument ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> Handler NoContent
handlePermanentDeleteDocument storageRunner docId csrfSession = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    () <- runStorage storageRunner (\ handle -> Storage.permanentDeleteDocument handle ownerId docId)
    pure NoContent

-- | @GET /api/documents/:id/backlinks@ — 文書を参照しているバックリンク一覧を取得する。
handleListDocumentBacklinks ::
       StorageRunner
    -> DocumentId
    -> SessionAuthContext
    -> Handler BacklinksResponse
handleListDocumentBacklinks storageRunner docId authCtx = do
    let ownerId :: UserId
        ownerId = authCtx.authenticated.user.id
    runStorage storageRunner (\ handle -> Storage.listDocumentBacklinks handle ownerId docId)
