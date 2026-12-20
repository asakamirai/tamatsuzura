{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

-- | ワークスペース統合ブートストラップおよび文書一括取得 API ハンドラ (M77 RF-API-04)。
module TamaTsuzura.Server.Handler.Workspace
    ( workspaceHandlers
    , handleWorkspaceBootstrap
    , handleBatchFetchDocuments
    ) where

import           Data.Text                           (Text)
import           Servant                             (Handler, Header, Headers, Server)
import           TamaTsuzura.Common.Api
    ( BatchFetchDocumentsRequest(..)
    , BatchFetchDocumentsResponse
    , WorkspaceBootstrapResponse
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawBatchFetchDocumentsRequest
    , validateRawBatchFetchDocumentsRequest
    )
import           TamaTsuzura.Common.Auth             (UserProfile(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    , WorkspaceApi
    , WorkspaceBootstrapQuery(..)
    )
import           TamaTsuzura.Server.Api.ETag         (computeJsonETag, respondWithETag)
import           TamaTsuzura.Server.Handler.Common   (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Storage          (StorageRunner)
import qualified TamaTsuzura.Server.Storage          as Storage
import           TamaTsuzura.Server.Storage.Auth     (AuthenticatedSession(..))

-- | @/api/workspace@ 配下の Servant サーバー定義。
workspaceHandlers :: StorageRunner -> Server WorkspaceApi
workspaceHandlers = handleWorkspaceBootstrap

-- | @GET /api/workspace/bootstrap@ — 初回起動・サイドバー展開に必要な複数セクションを
-- 単一 CGI リクエスト・単一 SQLite 読み取りトランザクションで一括返却する (ETag / 304 対応)。
handleWorkspaceBootstrap ::
       StorageRunner
    -> SessionAuthContext
    -> WorkspaceBootstrapQuery
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] WorkspaceBootstrapResponse)
handleWorkspaceBootstrap storageRunner sessionCtx query mIfNoneMatch = do
    res <- runStorage storageRunner $ \ handle ->
        Storage.fetchWorkspaceBootstrap
            handle
            sessionCtx.authenticated.user.id
            query.sections
            query.status
            query.limit
    respondWithETag mIfNoneMatch (computeJsonETag res) res

-- | @POST /api/documents/batch-fetch@ — 指定文書 ID 群を累積本文バイト上限付きで一括取得する。
handleBatchFetchDocuments ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawBatchFetchDocumentsRequest
    -> Handler BatchFetchDocumentsResponse
handleBatchFetchDocuments storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawBatchFetchDocumentsRequest rawReq
    runStorage storageRunner $ \ handle ->
        Storage.batchFetchDocuments handle csrfSession.authenticated.user.id req.documentIds
