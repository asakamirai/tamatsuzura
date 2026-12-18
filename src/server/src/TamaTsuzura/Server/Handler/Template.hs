{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Template
    ( -- * 文書テンプレート CRUD ハンドラ
      templatesHandlers
    , templateByIdHandlers
    , handleListTemplates
    , handleCreateTemplate
    , handleUpdateTemplate
    , handleDeleteTemplate
    ) where

import           Data.Text                         (Text)
import           Servant                           (Handler, NoContent(..), Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api            (validationErrorToApiError)
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Common.Template
    ( DocumentTemplate
    , TemplateListResponse
    , UpsertTemplateRequest
    , validateUpsertTemplateRequest
    )
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    , TemplateByIdApi
    , TemplatesApi
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Handler.Common (parseTemplateIdOrThrow, runStorage)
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
templateByIdHandlers :: StorageRunner -> Text -> Server TemplateByIdApi
templateByIdHandlers storageRunner rawId =
    handleUpdateTemplate storageRunner rawId
        :<|> handleDeleteTemplate storageRunner rawId

-- | @GET /api/templates@ — ユーザーの文書テンプレート一覧を取得する。
handleListTemplates :: StorageRunner -> SessionAuthContext -> Handler TemplateListResponse
handleListTemplates storageRunner sessionCtx =
    runStorage storageRunner (\ handle -> Storage.listUserTemplates handle sessionCtx.authenticated.user.id)

-- | @POST /api/templates@ — 新規文書テンプレートを作成する。
handleCreateTemplate ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpsertTemplateRequest
    -> Handler DocumentTemplate
handleCreateTemplate storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateUpsertTemplateRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.createUserTemplate handle csrfSession.authenticated.user.id req)

-- | @PUT /api/templates/:id@ — 既存文書テンプレートを更新する。
handleUpdateTemplate ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> UpsertTemplateRequest
    -> Handler DocumentTemplate
handleUpdateTemplate storageRunner rawId csrfSession rawReq = do
    tplId <- parseTemplateIdOrThrow rawId
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateUpsertTemplateRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.updateUserTemplate handle csrfSession.authenticated.user.id tplId req)

-- | @DELETE /api/templates/:id@ — 文書テンプレートを削除する。
handleDeleteTemplate ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler NoContent
handleDeleteTemplate storageRunner rawId csrfSession = do
    tplId <- parseTemplateIdOrThrow rawId
    runStorage storageRunner (\ handle -> Storage.deleteUserTemplate handle csrfSession.authenticated.user.id tplId)
    pure NoContent
