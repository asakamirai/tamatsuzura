{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Template
    ( -- * 文書テンプレート CRUD ハンドラ
      templatesHandlers
    , templateByIdHandlers
    , handleListTemplates
    , handleGetTemplate
    , handleCreateTemplate
    , handleUpdateTemplate
    , handleDeleteTemplate
    ) where

import           Data.Text                         (Text)
import           Servant                           (Handler, Header, Headers, NoContent(..), Server, (:<|>)(..))
import           TamaTsuzura.Common.Api.Raw
    ( RawUpsertTemplateRequest
    , validateRawUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , TemplateId
    , TemplateListResponse
    )
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    , TemplateByIdApi
    , TemplateIdParam(..)
    , TemplatesApi
    )
import           TamaTsuzura.Server.Api.ETag       (computeJsonETag, respondWithETag)
import           TamaTsuzura.Server.Handler.Common (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/templates@ の Servant サーバー定義。
templatesHandlers :: StorageRunner -> Server TemplatesApi
templatesHandlers storageRunner =
    handleListTemplates storageRunner
        :<|> handleCreateTemplate storageRunner
        :<|> templateByIdHandlers storageRunner

-- | @/api/templates/:id@ の Servant サーバー定義。
templateByIdHandlers :: StorageRunner -> TemplateIdParam -> Server TemplateByIdApi
templateByIdHandlers storageRunner (TemplateIdParam tplId) =
    handleGetTemplate storageRunner tplId
        :<|> handleUpdateTemplate storageRunner tplId
        :<|> handleDeleteTemplate storageRunner tplId

-- | @GET /api/templates@ — ユーザーの文書テンプレート一覧を取得する (ETag / 304 対応)。
handleListTemplates ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] TemplateListResponse)
handleListTemplates storageRunner sessionCtx mIfNoneMatch = do
    res <- runStorage storageRunner (\ handle -> Storage.listUserTemplates handle sessionCtx.authenticated.user.id)
    respondWithETag mIfNoneMatch (computeJsonETag res) res

-- | @GET /api/templates/:id@ — 指定テンプレートを単体取得する (所有者分離・ETag / 304 対応、M80 RF-API-05)。
handleGetTemplate ::
       StorageRunner
    -> TemplateId
    -> SessionAuthContext
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] DocumentTemplate)
handleGetTemplate storageRunner tplId sessionCtx mIfNoneMatch = do
    tpl <- runStorage storageRunner (\ handle -> Storage.getUserTemplate handle sessionCtx.authenticated.user.id tplId)
    respondWithETag mIfNoneMatch (computeJsonETag tpl) tpl

-- | @POST /api/templates@ — 新規文書テンプレートを作成する。
handleCreateTemplate ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawUpsertTemplateRequest
    -> Handler DocumentTemplate
handleCreateTemplate storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawUpsertTemplateRequest rawReq
    runStorage storageRunner (\ handle -> Storage.createUserTemplate handle csrfSession.authenticated.user.id req)

-- | @PUT /api/templates/:id@ — 既存文書テンプレートを更新する。
handleUpdateTemplate ::
       StorageRunner
    -> TemplateId
    -> CsrfVerifiedSession
    -> RawUpsertTemplateRequest
    -> Handler DocumentTemplate
handleUpdateTemplate storageRunner tplId csrfSession rawReq = do
    req <- validateRawOrThrow validateRawUpsertTemplateRequest rawReq
    runStorage storageRunner (\ handle -> Storage.updateUserTemplate handle csrfSession.authenticated.user.id tplId req)

-- | @DELETE /api/templates/:id@ — 文書テンプレートを削除する。
handleDeleteTemplate ::
       StorageRunner
    -> TemplateId
    -> CsrfVerifiedSession
    -> Handler NoContent
handleDeleteTemplate storageRunner tplId csrfSession = do
    runStorage storageRunner (\ handle -> Storage.deleteUserTemplate handle csrfSession.authenticated.user.id tplId)
    pure NoContent
