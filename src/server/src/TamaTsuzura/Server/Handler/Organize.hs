{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Organize
    ( -- * タグ・フォルダ整理ハンドラ
      tagsHandlers
    , foldersHandlers
    , handleListTags
    , handleRenameTag
    , handleDeleteTagQuery
    , handleDeleteTagPath
    , handleListFolders
    , handleRenameFolder
    , handleDeleteFolder
    ) where

import           Data.Text                         (Text)
import           Servant                           (Handler, Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , DeleteFolderRequest
    , FolderListResponse
    , FolderMutationResponse
    , RenameFolderRequest
    , RenameTagRequest
    , TagListResponse
    , TagMutationResponse
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , FoldersApi
    , SessionAuthContext(..)
    , TagsApi
    , apiErrorToServerError
    , parseFoldersStatusQuery
    )
import           TamaTsuzura.Server.Handler.Common (parseTagParamOrThrow, runStorage)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/tags@ の Servant サーバー定義。
tagsHandlers :: StorageRunner -> Server TagsApi
tagsHandlers storageRunner =
    handleListTags storageRunner
        :<|> handleRenameTag storageRunner
        :<|> handleDeleteTagQuery storageRunner
        :<|> handleDeleteTagPath storageRunner

-- | @/api/folders@ の Servant サーバー定義。
foldersHandlers :: StorageRunner -> Server FoldersApi
foldersHandlers storageRunner =
    handleListFolders storageRunner
        :<|> handleRenameFolder storageRunner
        :<|> handleDeleteFolder storageRunner

-- | @GET /api/tags@ — ユーザーのタグ一覧と文書件数を取得する。
handleListTags :: StorageRunner -> SessionAuthContext -> Maybe Text -> Handler TagListResponse
handleListTags storageRunner sessionCtx mRawStatus = do
    statusFilter <- either (Servant.throwError . apiErrorToServerError) pure (parseFoldersStatusQuery mRawStatus)
    runStorage storageRunner (\ handle -> Storage.listTagsWithStatus handle sessionCtx.authenticated.user.id statusFilter)

-- | @POST /api/tags/rename@ — タグ名を一括リネーム／統合する。
handleRenameTag ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RenameTagRequest
    -> Handler TagMutationResponse
handleRenameTag storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateRenameTagRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.renameTag handle csrfSession.authenticated.user.id req)

-- | @DELETE /api/tags?tag=...@ — クエリパラメータ指定でタグを一括削除する。
handleDeleteTagQuery ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe Text
    -> Handler TagMutationResponse
handleDeleteTagQuery storageRunner csrfSession mRawTag = do
    rawTag <- case mRawTag of
        Nothing ->
            Servant.throwError $ apiErrorToServerError ApiError
                { code    = ErrValidation
                , message = "Query parameter \"tag\" is required"
                , field   = Just "tag"
                }
        Just t -> pure t
    targetTag <- parseTagParamOrThrow rawTag
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

-- | @DELETE /api/tags/:tag@ — パスパラメータ指定でタグを一括削除する。
handleDeleteTagPath ::
       StorageRunner
    -> Text
    -> CsrfVerifiedSession
    -> Handler TagMutationResponse
handleDeleteTagPath storageRunner rawTag csrfSession = do
    targetTag <- parseTagParamOrThrow rawTag
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

-- | @GET /api/folders@ — ユーザーのフォルダ一覧と文書件数を取得する。
handleListFolders :: StorageRunner -> SessionAuthContext -> Maybe Text -> Handler FolderListResponse
handleListFolders storageRunner sessionCtx mRawStatus = do
    statusFilter <- either (Servant.throwError . apiErrorToServerError) pure (parseFoldersStatusQuery mRawStatus)
    runStorage storageRunner (\ handle -> Storage.listFolders handle sessionCtx.authenticated.user.id statusFilter)

-- | @POST /api/folders/rename@ — フォルダ名を一括リネームする。
handleRenameFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RenameFolderRequest
    -> Handler FolderMutationResponse
handleRenameFolder storageRunner csrfSession rawReq = do
    req <- either (Servant.throwError . apiErrorToServerError . validationErrorToApiError) pure (validateRenameFolderRequest rawReq)
    runStorage storageRunner (\ handle -> Storage.renameFolder handle csrfSession.authenticated.user.id req)

-- | @POST /api/folders/delete@ — フォルダ配下文書を未分類へ移動またはゴミ箱へ一括削除する。
handleDeleteFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> DeleteFolderRequest
    -> Handler FolderMutationResponse
handleDeleteFolder storageRunner csrfSession req =
    runStorage storageRunner (\ handle -> Storage.deleteFolder handle csrfSession.authenticated.user.id req)
