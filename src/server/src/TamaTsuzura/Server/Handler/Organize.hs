{-# LANGUAGE DataKinds             #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Organize
    ( -- * タグ・フォルダ整理ハンドラ
      tagsHandlers
    , legacyTagsHandlers
    , foldersHandlers
    , handleListTags
    , handleRenameTag
    , handleDeleteTag
    , handleDeleteTagQuery
    , handleDeleteTagPath
    , handleListFolders
    , handleRenameFolder
    , handleDeleteFolder
    ) where

import           Data.Text                         (Text)
import           Servant                           (Handler, Header, Headers, Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , DeleteTagRequest(..)
    , DocumentStatusFilter
    , FolderListResponse
    , FolderMutationResponse
    , TagListResponse
    , TagMutationResponse
    , defaultDocumentStatusFilter
    , mkApiError
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawDeleteFolderRequest
    , RawDeleteTagRequest
    , RawRenameFolderRequest
    , RawRenameTagRequest
    , validateRawDeleteFolderRequest
    , validateRawDeleteTagRequest
    , validateRawRenameFolderRequest
    , validateRawRenameTagRequest
    )
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Server.Api
    ( CsrfVerifiedSession(..)
    , DocumentStatusParam(..)
    , FoldersApi
    , LegacyTagsApi
    , SessionAuthContext(..)
    , TagParam(..)
    , TagsApi
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Api.ETag       (computeJsonETag, respondWithETag)
import           TamaTsuzura.Server.Handler.Common (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/tags@ の正規 Servant サーバー定義 (M80 RF-API-05)。
tagsHandlers :: StorageRunner -> Server TagsApi
tagsHandlers storageRunner =
    handleListTags storageRunner
        :<|> handleRenameTag storageRunner
        :<|> handleDeleteTag storageRunner

-- | 旧タグ削除ルート (@DELETE /api/tags?tag=...@ / @DELETE /api/tags/:tag@) の過渡期エイリアス。
legacyTagsHandlers :: StorageRunner -> Server LegacyTagsApi
legacyTagsHandlers storageRunner =
    handleDeleteTagQuery storageRunner
        :<|> handleDeleteTagPath storageRunner

-- | @/api/folders@ の Servant サーバー定義。
foldersHandlers :: StorageRunner -> Server FoldersApi
foldersHandlers storageRunner =
    handleListFolders storageRunner
        :<|> handleRenameFolder storageRunner
        :<|> handleDeleteFolder storageRunner

-- | @GET /api/tags@ — ユーザーのタグ一覧と文書件数を取得する (ETag / 304 対応)。
handleListTags ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe DocumentStatusParam
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] TagListResponse)
handleListTags storageRunner sessionCtx mStatusParam mIfNoneMatch = do
    let statusFilter :: DocumentStatusFilter
        statusFilter = maybe defaultDocumentStatusFilter (.unWrap) mStatusParam
    res <- runStorage storageRunner (\ handle -> Storage.listTagsWithStatus handle sessionCtx.authenticated.user.id statusFilter)
    respondWithETag mIfNoneMatch (computeJsonETag res) res

-- | @POST /api/tags/rename@ — タグ名を一括リネーム／統合する。
handleRenameTag ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawRenameTagRequest
    -> Handler TagMutationResponse
handleRenameTag storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawRenameTagRequest rawReq
    runStorage storageRunner (\ handle -> Storage.renameTag handle csrfSession.authenticated.user.id req)

-- | @POST /api/tags/delete@ — ボディ指定でタグを一括削除する (M80 RF-API-05)。
handleDeleteTag ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawDeleteTagRequest
    -> Handler TagMutationResponse
handleDeleteTag storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawDeleteTagRequest rawReq
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id req.tag)

-- | @DELETE /api/tags?tag=...@ (過渡期エイリアス) — クエリパラメータ指定でタグを一括削除する。
handleDeleteTagQuery ::
       StorageRunner
    -> CsrfVerifiedSession
    -> Maybe TagParam
    -> Handler TagMutationResponse
handleDeleteTagQuery storageRunner csrfSession mTagParam = do
    targetTag <- case mTagParam of
        Nothing ->
            Servant.throwError $ apiErrorToServerError $
                mkApiError ErrValidation "Query parameter \"tag\" is required" (Just "tag")
        Just (TagParam tg) -> pure tg
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

-- | @DELETE /api/tags/:tag@ (過渡期エイリアス) — パスパラメータ指定でタグを一括削除する。
handleDeleteTagPath ::
       StorageRunner
    -> TagParam
    -> CsrfVerifiedSession
    -> Handler TagMutationResponse
handleDeleteTagPath storageRunner (TagParam targetTag) csrfSession =
    runStorage storageRunner (\ handle -> Storage.deleteTag handle csrfSession.authenticated.user.id targetTag)

-- | @GET /api/folders@ — ユーザーのフォルダ一覧と文書件数を取得する (ETag / 304 対応)。
handleListFolders ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe DocumentStatusParam
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] FolderListResponse)
handleListFolders storageRunner sessionCtx mStatusParam mIfNoneMatch = do
    let statusFilter :: DocumentStatusFilter
        statusFilter = maybe defaultDocumentStatusFilter (.unWrap) mStatusParam
    res <- runStorage storageRunner (\ handle -> Storage.listFolders handle sessionCtx.authenticated.user.id statusFilter)
    respondWithETag mIfNoneMatch (computeJsonETag res) res

-- | @POST /api/folders/rename@ — フォルダ名を一括リネームする。
handleRenameFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawRenameFolderRequest
    -> Handler FolderMutationResponse
handleRenameFolder storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawRenameFolderRequest rawReq
    runStorage storageRunner (\ handle -> Storage.renameFolder handle csrfSession.authenticated.user.id req)

-- | @POST /api/folders/delete@ — フォルダ配下文書を未分類へ移動またはゴミ箱へ一括削除する。
handleDeleteFolder ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawDeleteFolderRequest
    -> Handler FolderMutationResponse
handleDeleteFolder storageRunner csrfSession rawReq = do
    req <- validateRawOrThrow validateRawDeleteFolderRequest rawReq
    runStorage storageRunner (\ handle -> Storage.deleteFolder handle csrfSession.authenticated.user.id req)
