{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Revision
    ( -- * リビジョン履歴・差分比較・復元ハンドラ
      documentRevisionsHandlers
    , documentRevisionByNumberHandlers
    , handleListDocumentRevisions
    , handleCompareDocumentRevisions
    , handleGetDocumentRevision
    , handleUpdateRevisionMetadata
    , handleRestoreDocumentRevision
    ) where

import           Data.Text                         (Text)
import           Servant                           (Handler, Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Auth           (UserId, UserProfile(..))
import           TamaTsuzura.Common.Document       (Document)
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest
    , RevisionCompareResponse
    , RevisionDetail
    , RevisionListResponse
    , RevisionSummary
    , UpdateRevisionMetadataRequest
    )
import           TamaTsuzura.Server.Api
    ( CompareRevisionsQuery(..)
    , CsrfVerifiedSession(..)
    , DocumentRevisionByNumberApi
    , DocumentRevisionsApi
    , RawRevisionListQuery(..)
    , RevisionListQuery(..)
    , SessionAuthContext(..)
    , apiErrorToServerError
    , parseCompareRevisionsQuery
    , parseDiffContextParam
    , parseRevisionListQuery
    )
import           TamaTsuzura.Server.Handler.Common (parseIdOrThrow, parseRevisionOrThrow, runStorage)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/documents/:id/revisions@ の Servant サーバー定義。
documentRevisionsHandlers :: StorageRunner -> Text -> Server DocumentRevisionsApi
documentRevisionsHandlers storageRunner rawId =
    handleListDocumentRevisions storageRunner rawId
        :<|> handleCompareDocumentRevisions storageRunner rawId
        :<|> documentRevisionByNumberHandlers storageRunner rawId

-- | @/api/documents/:id/revisions/:rev@ の Servant サーバー定義。
documentRevisionByNumberHandlers :: StorageRunner -> Text -> Text -> Server DocumentRevisionByNumberApi
documentRevisionByNumberHandlers storageRunner rawId rawRev =
    handleGetDocumentRevision storageRunner rawId rawRev
        :<|> handleUpdateRevisionMetadata storageRunner rawId rawRev
        :<|> handleRestoreDocumentRevision storageRunner rawId rawRev

-- | @GET /api/documents/:id/revisions@ — リビジョン一覧をフィルタ付きで取得する。
handleListDocumentRevisions ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionListResponse
handleListDocumentRevisions storageRunner rawId sessionCtx mNamedOnly mSearch mLimit mOffset = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id

        rawQuery :: RawRevisionListQuery
        rawQuery = RawRevisionListQuery
            { rawNamedOnly = mNamedOnly
            , rawSearch    = mSearch
            , rawLimit     = mLimit
            , rawOffset    = mOffset
            }
    docId <- parseIdOrThrow rawId
    query <- either (Servant.throwError . apiErrorToServerError) pure (parseRevisionListQuery rawQuery)
    let flt :: Storage.RevisionListFilter
        flt = Storage.RevisionListFilter
            { namedOnly = query.namedOnly
            , search    = query.search
            }
    runStorage storageRunner (\ handle -> Storage.listDocumentRevisionsFiltered handle ownerId docId flt query.limit query.offset)

-- | @GET /api/documents/:id/revisions/compare@ — 2 つのリビジョン間差分を比較する。
handleCompareDocumentRevisions ::
       StorageRunner
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Maybe Text
    -> Maybe Text
    -> Handler RevisionCompareResponse
handleCompareDocumentRevisions storageRunner rawId sessionCtx mFrom mTo mContext = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    cmpQuery <- either (Servant.throwError . apiErrorToServerError) pure (parseCompareRevisionsQuery mFrom mTo mContext)
    runStorage storageRunner
        (\ handle -> Storage.compareDocumentRevisionsWithContext handle ownerId docId cmpQuery.fromRevision cmpQuery.toRevision cmpQuery.contextLines)

-- | @GET /api/documents/:id/revisions/:rev@ — 指定リビジョンの詳細スナップショットと差分を取得する。
handleGetDocumentRevision ::
       StorageRunner
    -> Text
    -> Text
    -> SessionAuthContext
    -> Maybe Text
    -> Handler RevisionDetail
handleGetDocumentRevision storageRunner rawId rawRev sessionCtx mContext = do
    let ownerId :: UserId
        ownerId = sessionCtx.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    ctxLines <- either (Servant.throwError . apiErrorToServerError) pure (parseDiffContextParam mContext)
    runStorage storageRunner (\ handle -> Storage.getDocumentRevisionWithContext handle ownerId docId targetRev ctxLines)

-- | @PUT /api/documents/:id/revisions/:rev/metadata@ — リビジョンのラベル・メモを更新する。
handleUpdateRevisionMetadata ::
       StorageRunner
    -> Text
    -> Text
    -> CsrfVerifiedSession
    -> UpdateRevisionMetadataRequest
    -> Handler RevisionSummary
handleUpdateRevisionMetadata storageRunner rawId rawRev csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageRunner (\ handle -> Storage.updateRevisionMetadata handle ownerId docId targetRev req)

-- | @POST /api/documents/:id/revisions/:rev/restore@ — 指定リビジョンのスナップショットを新リビジョンとして復元する。
handleRestoreDocumentRevision ::
       StorageRunner
    -> Text
    -> Text
    -> CsrfVerifiedSession
    -> RestoreRevisionRequest
    -> Handler Document
handleRestoreDocumentRevision storageRunner rawId rawRev csrfSession req = do
    let ownerId :: UserId
        ownerId = csrfSession.authenticated.user.id
    docId <- parseIdOrThrow rawId
    targetRev <- parseRevisionOrThrow rawRev
    runStorage storageRunner (\ handle -> Storage.restoreDocumentRevision handle ownerId docId targetRev req)
