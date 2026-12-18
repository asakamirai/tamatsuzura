{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

module TamaTsuzura.Server.Handler.Preferences
    ( -- * ユーザー設定・カーソル同期ハンドラ
      authPreferencesHandlers
    , handleGetUserPreferences
    , handleUpsertUserPreferences
    , handleListUserCursorPositions
    , handleUpsertUserCursorPositions
    ) where

import           Servant                           (Handler, Server, (:<|>)(..))
import qualified Servant
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest
    , BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UpdateUserPreferencesRequest
    , UserPreferencesResponse
    , validateBatchUpsertCursorsRequest
    , validateUpdateUserPreferencesRequest
    )
import           TamaTsuzura.Server.Api
    ( AuthPreferencesApi
    , CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    , apiErrorToServerError
    )
import           TamaTsuzura.Server.Handler.Common (runStorage)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | @/api/auth/preferences@ 系エンドポイントの Servant サーバー定義。
authPreferencesHandlers :: StorageRunner -> Server AuthPreferencesApi
authPreferencesHandlers storageRunner =
    handleGetUserPreferences storageRunner
        :<|> handleUpsertUserPreferences storageRunner
        :<|> handleListUserCursorPositions storageRunner
        :<|> handleUpsertUserCursorPositions storageRunner

-- | @GET /api/auth/preferences@ — ユーザー同期設定を取得する。
handleGetUserPreferences ::
       StorageRunner
    -> SessionAuthContext
    -> Handler UserPreferencesResponse
handleGetUserPreferences storageRunner authCtx =
    runStorage storageRunner (`Storage.getUserPreferences` authCtx.authenticated.user.id)

-- | @PUT /api/auth/preferences@ — 検証済みの正規化 JSON を再利用して保存する (二重エンコード回避)。
handleUpsertUserPreferences ::
       StorageRunner
    -> CsrfVerifiedSession
    -> UpdateUserPreferencesRequest
    -> Handler UserPreferencesResponse
handleUpsertUserPreferences storageRunner csrfSession req =
    case validateUpdateUserPreferencesRequest req of
        Left apiErr -> Servant.throwError (apiErrorToServerError apiErr)
        Right (validReq, canonicalText, _) ->
            runStorage storageRunner $ \ handle ->
                Storage.upsertUserPreferencesCanonical
                    handle
                    csrfSession.authenticated.user.id
                    validReq
                    canonicalText

-- | @GET /api/auth/preferences/cursors@ — 文書別カーソル位置一覧を取得する。
handleListUserCursorPositions ::
       StorageRunner
    -> SessionAuthContext
    -> Handler CursorPositionsResponse
handleListUserCursorPositions storageRunner authCtx =
    runStorage storageRunner (`Storage.listUserCursorPositions` authCtx.authenticated.user.id)

-- | @PUT /api/auth/preferences/cursors@ — 文書別カーソル位置バッチを LWW 更新する。
handleUpsertUserCursorPositions ::
       StorageRunner
    -> CsrfVerifiedSession
    -> BatchUpsertCursorsRequest
    -> Handler BatchUpsertCursorsResponse
handleUpsertUserCursorPositions storageRunner csrfSession req =
    case validateBatchUpsertCursorsRequest req of
        Left apiErr -> Servant.throwError (apiErrorToServerError apiErr)
        Right validReq ->
            runStorage storageRunner (\ handle -> Storage.upsertUserCursorPositions handle csrfSession.authenticated.user.id validReq)
