{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Revision
    ( -- * リビジョン履歴・差分比較・復元ハンドラ
      documentRevisionsHandlers
    , documentRevisionByNumberHandlers
    , handleListDocumentRevisions
    , handleCompareDocumentRevisions
    , handlePruneDocumentRevisions
    , handleGetDocumentRevision
    , handleUpdateRevisionMetadata
    , handleRestoreDocumentRevision
    ) where

import           Servant                           (Handler, Server, (:<|>)(..))
import           TamaTsuzura.Common.Api.Raw
    ( RawPruneRevisionsRequest
    , RawRestoreRevisionRequest
    , RawUpdateRevisionMetadataRequest
    , validateRawPruneRevisionsRequest
    , validateRawRestoreRevisionRequest
    , validateRawUpdateRevisionMetadataRequest
    )
import           TamaTsuzura.Common.Auth           (UserId, UserProfile(..))
import           TamaTsuzura.Common.Diff           (defaultContextLines)
import           TamaTsuzura.Common.Document       (Document, DocumentId, RevisionNumber)
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsResponse
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    , RevisionSummary
    )
import           TamaTsuzura.Server.Api
    ( CompareRevisionsQuery(..)
    , CsrfVerifiedSession(..)
    , DiffContextParam(..)
    , DocumentRevisionByNumberApi
    , DocumentRevisionsApi
    , RevisionListQuery(..)
    , RevisionNumberParam(..)
    , SessionAuthContext(..)
    )
import           TamaTsuzura.Server.Handler.Common (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/documents/:id/revisions@ の Servant サーバー定義。
documentRevisionsHandlers :: StorageRunner -> DocumentId -> Server DocumentRevisionsApi
documentRevisionsHandlers storageRunner docId =
    handleListDocumentRevisions storageRunner docId
        :<|> handleCompareDocumentRevisions storageRunner docId
        :<|> handlePruneDocumentRevisions storageRunner docId
        :<|> documentRevisionByNumberHandlers storageRunner docId

-- | @/api/documents/:id/revisions/:rev@ の Servant サーバー定義。
documentRevisionByNumberHandlers ::
       StorageRunner
    -> DocumentId
    -> RevisionNumberParam
    -> Server DocumentRevisionByNumberApi
documentRevisionByNumberHandlers storageRunner docId (RevisionNumberParam targetRev) =
    handleGetDocumentRevision storageRunner docId targetRev
        :<|> handleUpdateRevisionMetadata storageRunner docId targetRev
        :<|> handleRestoreDocumentRevision storageRunner docId targetRev

-- | @GET /api/documents/:id/revisions@ — リビジョン一覧をフィルタ付きで取得する。
handleListDocumentRevisions ::
       StorageRunner
    -> DocumentId
    -> SessionAuthContext
    -> RevisionListQuery
    -> Handler RevisionListResponse
handleListDocumentRevisions storageRunner docId sessionCtx query = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        flt :: Storage.RevisionListFilter
        flt = Storage.RevisionListFilter
            { namedOnly = query.namedOnly
            , search    = query.search
            }
    runStorage storageRunner
        (\ handle -> Storage.listDocumentRevisionsFilteredWithCursor handle ownerId docId flt query.limit query.offset query.cursor)

-- | @GET /api/documents/:id/revisions/compare@ — 2 つのリビジョン間差分を比較する。
handleCompareDocumentRevisions ::
       StorageRunner
    -> DocumentId
    -> SessionAuthContext
    -> CompareRevisionsQuery
    -> Handler RevisionCompareResponse
handleCompareDocumentRevisions storageRunner docId sessionCtx cmpQuery = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    runStorage storageRunner
        (\ handle -> Storage.compareDocumentRevisionsWithContext handle ownerId docId cmpQuery.fromRevision cmpQuery.toRevision cmpQuery.contextLines)

-- | @POST /api/documents/:id/revisions/prune@ — 古い過去リビジョンを連続削除 (またはドライラン見積もり) する。
handlePruneDocumentRevisions ::
       StorageRunner
    -> DocumentId
    -> CsrfVerifiedSession
    -> RawPruneRevisionsRequest
    -> Handler PruneRevisionsResponse
handlePruneDocumentRevisions storageRunner docId csrfSession rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    req <- validateRawOrThrow validateRawPruneRevisionsRequest rawReq
    runStorage storageRunner (\ handle -> Storage.pruneDocumentRevisions handle ownerId docId req)

-- | @GET /api/documents/:id/revisions/:rev@ — 指定リビジョンの詳細スナップショットと差分を取得する。
handleGetDocumentRevision ::
       StorageRunner
    -> DocumentId
    -> RevisionNumber
    -> SessionAuthContext
    -> Maybe DiffContextParam
    -> Handler RevisionDetail
handleGetDocumentRevision storageRunner docId targetRev sessionCtx mCtxParam = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        ctxLines :: Int
        ctxLines = maybe defaultContextLines (.unWrap) mCtxParam
    runStorage storageRunner (\ handle -> Storage.getDocumentRevisionWithContext handle ownerId docId targetRev ctxLines)

-- | @PUT /api/documents/:id/revisions/:rev/metadata@ — リビジョンのラベル・メモを更新する。
handleUpdateRevisionMetadata ::
       StorageRunner
    -> DocumentId
    -> RevisionNumber
    -> CsrfVerifiedSession
    -> RawUpdateRevisionMetadataRequest
    -> Handler RevisionSummary
handleUpdateRevisionMetadata storageRunner docId targetRev csrfSession rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    req <- validateRawOrThrow validateRawUpdateRevisionMetadataRequest rawReq
    runStorage storageRunner (\ handle -> Storage.updateRevisionMetadata handle ownerId docId targetRev req)

-- | @POST /api/documents/:id/revisions/:rev/restore@ — 指定リビジョンのスナップショットを新リビジョンとして復元する。
handleRestoreDocumentRevision ::
       StorageRunner
    -> DocumentId
    -> RevisionNumber
    -> CsrfVerifiedSession
    -> RawRestoreRevisionRequest
    -> Handler Document
handleRestoreDocumentRevision storageRunner docId targetRev csrfSession rawReq = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    req <- validateRawOrThrow validateRawRestoreRevisionRequest rawReq
    runStorage storageRunner (\ handle -> Storage.restoreDocumentRevision handle ownerId docId targetRev req)
