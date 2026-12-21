{-# LANGUAGE DataKinds             #-}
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

import           Data.Text                         (Text)
import           Servant                           (Handler, Header, Headers, Server, (:<|>)(..))
import           TamaTsuzura.Common.Api.Raw
    ( RawBatchUpsertCursorsRequest
    , RawUpdateUserPreferencesRequest
    , validateRawBatchUpsertCursorsRequest
    , validateRawUpdateUserPreferencesRequest
    )
import           TamaTsuzura.Common.Auth           (UserProfile(..))
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse
    , CursorPositionsResponse
    , UserPreferencesResponse
    )
import           TamaTsuzura.Server.Api
    ( AuthPreferencesApi
    , CsrfVerifiedSession(..)
    , SessionAuthContext(..)
    )
import           TamaTsuzura.Server.Api.ETag       (computePreferencesETag, respondWithETag)
import           TamaTsuzura.Server.Handler.Common (runStorage, validateRawOrThrow)
import           TamaTsuzura.Server.Storage        (StorageRunner)
import qualified TamaTsuzura.Server.Storage        as Storage
import           TamaTsuzura.Server.Storage.Auth   (AuthenticatedSession(..))

-- | 旧 @/api/auth/preferences@ 系過渡期エイリアスの Servant サーバー定義。
authPreferencesHandlers :: StorageRunner -> Server AuthPreferencesApi
authPreferencesHandlers storageRunner =
    handleGetUserPreferences storageRunner
        :<|> handleUpsertUserPreferences storageRunner
        :<|> handleListUserCursorPositions storageRunner
        :<|> handleUpsertUserCursorPositions storageRunner

-- | @GET /api/me/preferences@ (過渡期エイリアス @GET /api/auth/preferences@) — ユーザー同期設定を取得する (ETag / 304 対応)。
handleGetUserPreferences ::
       StorageRunner
    -> SessionAuthContext
    -> Maybe Text
    -> Handler (Headers '[Header "ETag" Text] UserPreferencesResponse)
handleGetUserPreferences storageRunner authCtx mIfNoneMatch = do
    res <- runStorage storageRunner (`Storage.getUserPreferences` authCtx.authenticated.user.id)
    respondWithETag mIfNoneMatch (computePreferencesETag res) res

-- | @PUT /api/me/preferences@ (過渡期エイリアス @PUT /api/auth/preferences@) — 検証済みの正規化 JSON を再利用して保存する (二重エンコード回避)。
handleUpsertUserPreferences ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawUpdateUserPreferencesRequest
    -> Handler UserPreferencesResponse
handleUpsertUserPreferences storageRunner csrfSession rawReq = do
    (validReq, canonicalText, _) <- validateRawOrThrow validateRawUpdateUserPreferencesRequest rawReq
    runStorage storageRunner $ \ handle ->
        Storage.upsertUserPreferencesCanonical
            handle
            csrfSession.authenticated.user.id
            validReq
            canonicalText

-- | @GET /api/me/cursors@ (過渡期エイリアス @GET /api/auth/preferences/cursors@) — 文書別カーソル位置一覧を取得する。
handleListUserCursorPositions ::
       StorageRunner
    -> SessionAuthContext
    -> Handler CursorPositionsResponse
handleListUserCursorPositions storageRunner authCtx =
    runStorage storageRunner (`Storage.listUserCursorPositions` authCtx.authenticated.user.id)

-- | @PUT /api/me/cursors@ (過渡期エイリアス @PUT /api/auth/preferences/cursors@) — 文書別カーソル位置バッチを LWW 更新する。
handleUpsertUserCursorPositions ::
       StorageRunner
    -> CsrfVerifiedSession
    -> RawBatchUpsertCursorsRequest
    -> Handler BatchUpsertCursorsResponse
handleUpsertUserCursorPositions storageRunner csrfSession rawReq = do
    validReq <- validateRawOrThrow validateRawBatchUpsertCursorsRequest rawReq
    runStorage storageRunner (\ handle -> Storage.upsertUserCursorPositions handle csrfSession.authenticated.user.id validReq)
