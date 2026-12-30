{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | HTTP リクエストボディの 2 段階検証 (第 1 段階: JSON 構文・プリミティブ型デコード /
-- 第 2 段階: ドメイン制約検証) を提供する純粋モジュール (M77 RF-API-01)。
-- Servant の @ReqBody '[JSON]@ 境界で本モジュールの @Raw*@ 型を受理してから @validateRaw*@ を
-- 適用することで、すべてのドメイン制約違反が正確な @ApiError.field@ 付き構造化エラーへ写像される。
module TamaTsuzura.Common.Api.Raw
    ( -- * 認証・アカウント系生リクエスト
      RawRegisterRequest(..)
    , validateRawRegisterRequest
    , RawLoginRequest(..)
    , validateRawLoginRequest
    , RawUpdateProfileRequest(..)
    , validateRawUpdateProfileRequest
    , RawChangePasswordRequest(..)
    , validateRawChangePasswordRequest
    , RawDeleteAccountRequest(..)
    , validateRawDeleteAccountRequest
      -- * 文書 CRUD・バッチ操作系生リクエスト
    , RawCreateDocumentRequest(..)
    , validateRawCreateDocumentRequest
    , RawUpdateDocumentRequest(..)
    , validateRawUpdateDocumentRequest
    , RawDocumentBatchRequest(..)
    , validateRawDocumentBatchRequest
    , RawBatchFetchDocumentsRequest(..)
    , validateRawBatchFetchDocumentsRequest
      -- * 共有・リビジョン系生リクエスト
    , RawUpsertDocumentShareRequest(..)
    , validateRawUpsertDocumentShareRequest
    , RawUnlockSharedDocumentRequest(..)
    , validateRawUnlockSharedDocumentRequest
    , RawUpdateRevisionMetadataRequest(..)
    , validateRawUpdateRevisionMetadataRequest
    , RawRestoreRevisionRequest(..)
    , validateRawRestoreRevisionRequest
    , RawPruneRevisionsRequest(..)
    , validateRawPruneRevisionsRequest
      -- * タグ・フォルダ・テンプレート系生リクエスト
    , RawRenameTagRequest(..)
    , validateRawRenameTagRequest
    , RawDeleteTagRequest(..)
    , validateRawDeleteTagRequest
    , RawRenameFolderRequest(..)
    , validateRawRenameFolderRequest
    , RawDeleteFolderRequest(..)
    , validateRawDeleteFolderRequest
    , RawUpsertTemplateRequest(..)
    , validateRawUpsertTemplateRequest
      -- * ユーザー設定・カーソル同期系生リクエスト
    , RawSyncedDisplaySettings(..)
    , RawSavedSearch(..)
    , RawUserPreferencesPayload(..)
    , RawUpdateUserPreferencesRequest(..)
    , validateRawUpdateUserPreferencesRequest
    , RawSyncedCursorPosition(..)
    , RawBatchUpsertCursorsRequest(..)
    , validateRawBatchUpsertCursorsRequest
    ) where

import           Control.Monad                            (when)
import           Data.Aeson                               (FromJSON(..))
import qualified Data.Aeson                               as Aeson
import qualified Data.Aeson.Types                         as AesonTypes
import           Data.Bifunctor                           (first)
import           Data.Map.Strict                          (Map)
import qualified Data.Map.Strict                          as Map
import           Data.Text                                (Text)
import qualified Data.Text                                as Txt
import           Data.Time.Clock                          (UTCTime)
import           TamaTsuzura.Common.Api.Documents
    ( CreateDocumentRequest(..)
    , UpdateDocumentRequest(..)
    )
import           TamaTsuzura.Common.Api.Error
    ( FieldValidationFailure(..)
    , mkFieldValidationFailure
    , withFieldOverride
    )
import           TamaTsuzura.Common.Api.Organize
    ( DeleteFolderRequest(..)
    , DeleteTagRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , FolderDeleteMode
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , parseFolderDeleteMode
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    )
import           TamaTsuzura.Common.Api.Query
    ( DocumentSortOrder
    , FolderFilter(..)
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode
    , mkSearchQuery
    , parseDocumentSortOrder
    , parseTagFilterMode
    )
import           TamaTsuzura.Common.Api.Workspace
    ( BatchFetchDocumentsRequest(..)
    , validateBatchFetchDocumentsRequest
    )
import           TamaTsuzura.Common.Auth
    ( ChangePasswordRequest(..)
    , DeleteAccountRequest(..)
    , LoginRequest(..)
    , RegisterRequest(..)
    , UpdateProfileRequest(..)
    , ValidatedChangePasswordRequest
    , ValidatedRegisterRequest
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateChangePasswordRequest
    , validateRegisterRequest
    )
import           TamaTsuzura.Common.Display
    ( EditorContentWidth
    , EditorFontFamily
    , EditorFontSize
    , EditorLineHeight
    , PreviewWritingDirection
    , ThemeMode
    , UiLocale
    , parseEditorContentWidth
    , parseEditorFontFamily
    , parseEditorFontSize
    , parseEditorLineHeight
    , parsePreviewWritingDirection
    , parseThemeMode
    , parseUiLocale
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , Tag
    , TagSet
    , mkDocumentBody
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , parseDocumentFormat
    , tagSetSize
    )
import           TamaTsuzura.Common.Macro                 (MacroStore)
import           TamaTsuzura.Common.Preferences.Types
    ( BatchUpsertCursorsRequest(..)
    , SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    )
import           TamaTsuzura.Common.Preferences.Validation
    ( maxCursorSyncBatchSize
    , validateBatchUpsertCursorsRequest
    , validateUpdateUserPreferencesRequest
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsTarget(..)
    , RestoreRevisionRequest(..)
    , UpdateRevisionMetadataRequest(..)
    , mkPruneKeepLatest
    , mkRevisionNote
    , mkSnapshotLabel
    )
import           TamaTsuzura.Common.Share
    ( SharePasscodeUpdate(..)
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , ValidatedUpsertDocumentShareRequest
    , mkSharePasscode
    , validateUpsertDocumentShareRequest
    )
import           TamaTsuzura.Common.Template
    ( UpsertTemplateRequest(..)
    , mkTemplateBody
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.ToText                (ToText(..))
import           TamaTsuzura.Common.Util                  (dedupPreserveOrder, showInt)
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , PreferencesValidationError(..)
    , QueryValidationError(..)
    , RevisionValidationError(..)
    , ShareValidationError(..)
    , ValidationError(..)
    , maxBatchDocumentIds
    , maxBatchFetchDocumentIds
    , maxTagsPerDocument
    )

-- | @POST /api/auth/register@ の構文デコード済み生リクエスト。
data RawRegisterRequest = RawRegisterRequest
    { username    :: !Text
    , displayName :: !(Maybe Text)
    , password    :: !Text
    } deriving (Eq)

instance Show RawRegisterRequest where
    show req =
        "RawRegisterRequest { username = " <> show req.username
            <> ", displayName = " <> show req.displayName
            <> ", password = <redacted> }"

instance FromJSON RawRegisterRequest where
    parseJSON = Aeson.withObject "RegisterRequest" $ \ obj ->
        RawRegisterRequest
            <$> obj Aeson..:  "username"
            <*> obj Aeson..:? "display_name"
            <*> obj Aeson..:  "password"

-- | 'RawRegisterRequest' をドメイン制約検証し 'ValidatedRegisterRequest' へ変換する。
validateRawRegisterRequest :: RawRegisterRequest -> Either FieldValidationFailure ValidatedRegisterRequest
validateRawRegisterRequest raw = do
    uname    <- first mkFieldValidationFailure (mkUsername raw.username)
    mDisp    <- first mkFieldValidationFailure (traverse mkDisplayName raw.displayName)
    pw       <- first mkFieldValidationFailure (mkPassword raw.password)
    first mkFieldValidationFailure $ validateRegisterRequest RegisterRequest
        { username    = uname
        , displayName = mDisp
        , password    = pw
        }

-- | @POST /api/auth/login@ の構文デコード済み生リクエスト。
data RawLoginRequest = RawLoginRequest
    { username :: !Text
    , password :: !Text
    } deriving (Eq)

instance Show RawLoginRequest where
    show req =
        "RawLoginRequest { username = " <> show req.username
            <> ", password = <redacted> }"

instance FromJSON RawLoginRequest where
    parseJSON = Aeson.withObject "LoginRequest" $ \ obj ->
        RawLoginRequest
            <$> obj Aeson..: "username"
            <*> obj Aeson..: "password"

-- | 'RawLoginRequest' をドメイン制約検証し 'LoginRequest' へ変換する。
validateRawLoginRequest :: RawLoginRequest -> Either FieldValidationFailure LoginRequest
validateRawLoginRequest raw = do
    uname <- first mkFieldValidationFailure (mkUsername raw.username)
    pw    <- first mkFieldValidationFailure (mkPassword raw.password)
    Right LoginRequest
        { username = uname
        , password = pw
        }

-- | @PUT /api/me/profile@ の構文デコード済み生リクエスト。
newtype RawUpdateProfileRequest = RawUpdateProfileRequest
    { displayName :: Maybe Text
    } deriving (Eq, Show)

instance FromJSON RawUpdateProfileRequest where
    parseJSON = Aeson.withObject "UpdateProfileRequest" $ \ obj ->
        RawUpdateProfileRequest <$> obj Aeson..:? "display_name"

-- | 'RawUpdateProfileRequest' をドメイン制約検証し 'UpdateProfileRequest' へ変換する。
validateRawUpdateProfileRequest :: RawUpdateProfileRequest -> Either FieldValidationFailure UpdateProfileRequest
validateRawUpdateProfileRequest raw = do
    mDisp <- first mkFieldValidationFailure (traverse mkDisplayName raw.displayName)
    Right UpdateProfileRequest { displayName = mDisp }

-- | @PUT /api/me/password@ の構文デコード済み生リクエスト。
data RawChangePasswordRequest = RawChangePasswordRequest
    { currentPassword :: !Text
    , newPassword     :: !Text
    } deriving (Eq)

instance Show RawChangePasswordRequest where
    show _ = "RawChangePasswordRequest { currentPassword = <redacted>, newPassword = <redacted> }"

instance FromJSON RawChangePasswordRequest where
    parseJSON = Aeson.withObject "ChangePasswordRequest" $ \ obj ->
        RawChangePasswordRequest
            <$> obj Aeson..: "current_password"
            <*> obj Aeson..: "new_password"

-- | 'RawChangePasswordRequest' をドメイン制約検証し 'ValidatedChangePasswordRequest' へ変換する。
validateRawChangePasswordRequest :: RawChangePasswordRequest -> Either FieldValidationFailure ValidatedChangePasswordRequest
validateRawChangePasswordRequest raw = do
    curPw <- withFieldOverride "current_password" (mkPassword raw.currentPassword)
    newPw <- withFieldOverride "new_password" (mkPassword raw.newPassword)
    withFieldOverride "new_password" $ validateChangePasswordRequest ChangePasswordRequest
        { currentPassword = curPw
        , newPassword     = newPw
        }

-- | @POST /api/me/delete@ の構文デコード済み生リクエスト。
newtype RawDeleteAccountRequest = RawDeleteAccountRequest
    { currentPassword :: Text
    } deriving (Eq)

instance Show RawDeleteAccountRequest where
    show _ = "RawDeleteAccountRequest { currentPassword = <redacted> }"

instance FromJSON RawDeleteAccountRequest where
    parseJSON = Aeson.withObject "DeleteAccountRequest" $ \ obj ->
        RawDeleteAccountRequest <$> obj Aeson..: "current_password"

-- | 'RawDeleteAccountRequest' をドメイン制約検証し 'DeleteAccountRequest' へ変換する。
validateRawDeleteAccountRequest :: RawDeleteAccountRequest -> Either FieldValidationFailure DeleteAccountRequest
validateRawDeleteAccountRequest raw = do
    curPw <- withFieldOverride "current_password" (mkPassword raw.currentPassword)
    Right DeleteAccountRequest { currentPassword = curPw }

-- | @POST /api/documents@ の構文デコード済み生リクエスト。
data RawCreateDocumentRequest = RawCreateDocumentRequest
    { title         :: !Text
    , body          :: !Text
    , format        :: !Text
    , folder        :: !(Maybe Text)
    , tags          :: ![Text]
    , isPinned      :: !Bool
    , revisionNote  :: !(Maybe Text)
    , snapshotLabel :: !(Maybe Text)
    } deriving (Eq, Show)

instance FromJSON RawCreateDocumentRequest where
    parseJSON = Aeson.withObject "CreateDocumentRequest" $ \ obj ->
        RawCreateDocumentRequest
            <$> obj Aeson..:! "title"     Aeson..!= ""
            <*> obj Aeson..:! "body"      Aeson..!= ""
            <*> obj Aeson..:! "format"    Aeson..!= "markdown"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"      Aeson..!= []
            <*> obj Aeson..:! "is_pinned" Aeson..!= False
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 'RawCreateDocumentRequest' をドメイン制約検証し 'CreateDocumentRequest' へ変換する。
validateRawCreateDocumentRequest :: RawCreateDocumentRequest -> Either FieldValidationFailure CreateDocumentRequest
validateRawCreateDocumentRequest raw = do
    validTitle  <- first mkFieldValidationFailure (mkDocumentTitle raw.title)
    validBody   <- first mkFieldValidationFailure (mkDocumentBody raw.body)
    validFormat <- first mkFieldValidationFailure (parseDocumentFormat raw.format)
    validFolder <- first mkFieldValidationFailure (traverse mkFolderPath raw.folder)
    validTags   <- first mkFieldValidationFailure (validateRawTagList raw.tags)
    validNote   <- first mkFieldValidationFailure (traverse mkRevisionNote raw.revisionNote)
    validLabel  <- first mkFieldValidationFailure (traverse mkSnapshotLabel raw.snapshotLabel)
    Right CreateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = validFormat
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = raw.isPinned
        , revisionNote  = validNote
        , snapshotLabel = validLabel
        }

-- | @PUT /api/documents/{id}@ の構文デコード済み生リクエスト。
data RawUpdateDocumentRequest = RawUpdateDocumentRequest
    { title         :: !Text
    , body          :: !Text
    , format        :: !Text
    , folder        :: !(Maybe Text)
    , tags          :: ![Text]
    , isPinned      :: !(Maybe Bool)
    , baseRevision  :: !(Maybe Int)
    , baseUpdatedAt :: !(Maybe UTCTime)
    , revisionNote  :: !(Maybe Text)
    , snapshotLabel :: !(Maybe Text)
    } deriving (Eq, Show)

instance FromJSON RawUpdateDocumentRequest where
    parseJSON = Aeson.withObject "UpdateDocumentRequest" $ \ obj ->
        RawUpdateDocumentRequest
            <$> obj Aeson..:  "title"
            <*> obj Aeson..:  "body"
            <*> obj Aeson..:  "format"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:  "tags"
            <*> obj Aeson..:? "is_pinned"
            <*> obj Aeson..:? "base_revision"
            <*> obj Aeson..:? "base_updated_at"
            <*> obj Aeson..:? "revision_note"
            <*> obj Aeson..:? "snapshot_label"

-- | 'RawUpdateDocumentRequest' をドメイン制約検証し 'UpdateDocumentRequest' へ変換する。
validateRawUpdateDocumentRequest :: RawUpdateDocumentRequest -> Either FieldValidationFailure UpdateDocumentRequest
validateRawUpdateDocumentRequest raw = do
    validTitle   <- first mkFieldValidationFailure (mkDocumentTitle raw.title)
    validBody    <- first mkFieldValidationFailure (mkDocumentBody raw.body)
    validFormat  <- first mkFieldValidationFailure (parseDocumentFormat raw.format)
    validFolder  <- first mkFieldValidationFailure (traverse mkFolderPath raw.folder)
    validTags    <- first mkFieldValidationFailure (validateRawTagList raw.tags)
    validBaseRev <- withFieldOverride "base_revision" (traverse mkRevisionNumber raw.baseRevision)
    validNote    <- first mkFieldValidationFailure (traverse mkRevisionNote raw.revisionNote)
    validLabel   <- first mkFieldValidationFailure (traverse mkSnapshotLabel raw.snapshotLabel)
    Right UpdateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = validFormat
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = raw.isPinned
        , baseRevision  = validBaseRev
        , baseUpdatedAt = raw.baseUpdatedAt
        , revisionNote  = validNote
        , snapshotLabel = validLabel
        }

-- | @POST /api/documents/batch@ の構文デコード済み生リクエスト。
data RawDocumentBatchRequest = RawDocumentBatchRequest
    { documentIds :: ![Text]
    , action      :: !Text
    , folder      :: !(Maybe Text)
    , tags        :: !(Maybe [Text])
    , isPinned    :: !(Maybe Bool)
    } deriving (Eq, Show)

instance FromJSON RawDocumentBatchRequest where
    parseJSON = Aeson.withObject "DocumentBatchRequest" $ \ obj ->
        RawDocumentBatchRequest
            <$> obj Aeson..:  "document_ids"
            <*> obj Aeson..:  "action"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:? "tags"
            <*> obj Aeson..:? "is_pinned"

-- | 'RawDocumentBatchRequest' をドメイン制約検証し 'DocumentBatchRequest' へ変換する。
validateRawDocumentBatchRequest :: RawDocumentBatchRequest -> Either FieldValidationFailure DocumentBatchRequest
validateRawDocumentBatchRequest raw = do
    let rawCount :: Int
        rawCount = length raw.documentIds
    when (rawCount == 0) $
        Left (mkFieldValidationFailure (QueryValError EmptyBatchDocuments))
    when (rawCount > maxBatchDocumentIds) $
        Left (mkFieldValidationFailure (QueryValError (TooManyBatchDocuments rawCount maxBatchDocumentIds)))
    validIds <- withFieldOverride "document_ids" (traverse mkDocumentId raw.documentIds)
    validAct <- validateBatchAction raw
    first mkFieldValidationFailure $ validateDocumentBatchRequest DocumentBatchRequest
        { documentIds = validIds
        , action      = validAct
        }
  where
    validateBatchAction :: RawDocumentBatchRequest -> Either FieldValidationFailure DocumentBatchAction
    validateBatchAction req = case req.action of
        "set_folder" ->
            BatchSetFolder <$> first mkFieldValidationFailure (traverse mkFolderPath req.folder)
        "add_tags" -> case req.tags of
            Nothing      -> Left (mkFieldValidationFailure (QueryValError (MissingBatchField "tags" "add_tags")))
            Just rawTags -> BatchAddTags <$> first mkFieldValidationFailure (validateRawTagList rawTags)
        "remove_tags" -> case req.tags of
            Nothing      -> Left (mkFieldValidationFailure (QueryValError (MissingBatchField "tags" "remove_tags")))
            Just rawTags -> BatchRemoveTags <$> first mkFieldValidationFailure (validateRawTagList rawTags)
        "set_pinned" -> case req.isPinned of
            Nothing -> Left (mkFieldValidationFailure (QueryValError (MissingBatchField "is_pinned" "set_pinned")))
            Just b  -> Right (BatchSetPinned b)
        "soft_delete"      -> Right BatchSoftDelete
        "restore"          -> Right BatchRestore
        "permanent_delete" -> Right BatchPermanentDelete
        other              -> Left (mkFieldValidationFailure (QueryValError (InvalidBatchAction other)))

-- | @POST /api/documents/batch-fetch@ の構文デコード済み生リクエスト。
newtype RawBatchFetchDocumentsRequest = RawBatchFetchDocumentsRequest
    { documentIds :: [Text]
    } deriving (Eq, Show)

instance FromJSON RawBatchFetchDocumentsRequest where
    parseJSON = Aeson.withObject "BatchFetchDocumentsRequest" $ \ obj ->
        RawBatchFetchDocumentsRequest <$> obj Aeson..: "document_ids"

-- | 'RawBatchFetchDocumentsRequest' をドメイン制約検証し 'BatchFetchDocumentsRequest' へ変換する。
validateRawBatchFetchDocumentsRequest ::
       RawBatchFetchDocumentsRequest
    -> Either FieldValidationFailure BatchFetchDocumentsRequest
validateRawBatchFetchDocumentsRequest raw = do
    let rawCount :: Int
        rawCount = length raw.documentIds
    when (rawCount == 0) $
        Left (mkFieldValidationFailure (QueryValError EmptyBatchDocuments))
    when (rawCount > maxBatchFetchDocumentIds) $
        Left (mkFieldValidationFailure (QueryValError (TooManyBatchDocuments rawCount maxBatchFetchDocumentIds)))
    validIds <- withFieldOverride "document_ids" (traverse mkDocumentId raw.documentIds)
    first mkFieldValidationFailure (validateBatchFetchDocumentsRequest (BatchFetchDocumentsRequest validIds))

-- | @POST /api/documents/{id}/share@ の構文デコード済み生リクエスト。
data RawUpsertDocumentShareRequest = RawUpsertDocumentShareRequest
    { expiresAt     :: !(Maybe UTCTime)
    , passcode      :: !(Maybe Text)
    , clearPasscode :: !Bool
    , rotateToken   :: !Bool
    } deriving (Eq)

instance Show RawUpsertDocumentShareRequest where
    show req =
        "RawUpsertDocumentShareRequest { expiresAt = " <> show req.expiresAt
            <> ", passcode = " <> maybe "Nothing" (const "<redacted>") req.passcode
            <> ", clearPasscode = " <> show req.clearPasscode
            <> ", rotateToken = " <> show req.rotateToken <> " }"

instance FromJSON RawUpsertDocumentShareRequest where
    parseJSON = Aeson.withObject "UpsertDocumentShareRequest" $ \ obj ->
        RawUpsertDocumentShareRequest
            <$> obj Aeson..:? "expires_at"
            <*> obj Aeson..:? "passcode"
            <*> obj Aeson..:! "clear_passcode" Aeson..!= False
            <*> obj Aeson..:! "rotate_token"   Aeson..!= False

-- | 'RawUpsertDocumentShareRequest' をドメイン制約検証し 'ValidatedUpsertDocumentShareRequest' へ変換する。
validateRawUpsertDocumentShareRequest ::
       UTCTime
    -> RawUpsertDocumentShareRequest
    -> Either FieldValidationFailure ValidatedUpsertDocumentShareRequest
validateRawUpsertDocumentShareRequest now raw = do
    pcUpdate <- case (raw.passcode, raw.clearPasscode) of
        (Just _, True) ->
            Left (mkFieldValidationFailure (ShareValError SharePasscodeClearConflict))
        (Just rawPc, False) ->
            SetPasscode <$> first mkFieldValidationFailure (mkSharePasscode rawPc)
        (Nothing, True) ->
            Right ClearPasscode
        (Nothing, False) ->
            Right KeepPasscode
    first mkFieldValidationFailure $ validateUpsertDocumentShareRequest now UpsertDocumentShareRequest
        { expiresAt      = raw.expiresAt
        , passcodeUpdate = pcUpdate
        , rotateToken    = raw.rotateToken
        }

-- | @POST /api/public/shared/{token}/unlock@ の構文デコード済み生リクエスト。
newtype RawUnlockSharedDocumentRequest = RawUnlockSharedDocumentRequest
    { passcode :: Text
    } deriving (Eq)

instance Show RawUnlockSharedDocumentRequest where
    show _ = "RawUnlockSharedDocumentRequest { passcode = <redacted> }"

instance FromJSON RawUnlockSharedDocumentRequest where
    parseJSON = Aeson.withObject "UnlockSharedDocumentRequest" $ \ obj ->
        RawUnlockSharedDocumentRequest <$> obj Aeson..: "passcode"

-- | 'RawUnlockSharedDocumentRequest' をドメイン制約検証し 'UnlockSharedDocumentRequest' へ変換する。
validateRawUnlockSharedDocumentRequest ::
       RawUnlockSharedDocumentRequest
    -> Either FieldValidationFailure UnlockSharedDocumentRequest
validateRawUnlockSharedDocumentRequest raw = do
    pc <- first mkFieldValidationFailure (mkSharePasscode raw.passcode)
    Right UnlockSharedDocumentRequest { passcode = pc }

-- | @PUT /api/documents/{id}/revisions/{revision}/metadata@ の構文デコード済み生リクエスト。
data RawUpdateRevisionMetadataRequest = RawUpdateRevisionMetadataRequest
    { note          :: !(Maybe Text)
    , snapshotLabel :: !(Maybe Text)
    } deriving (Eq, Show)

instance FromJSON RawUpdateRevisionMetadataRequest where
    parseJSON = Aeson.withObject "UpdateRevisionMetadataRequest" $ \ obj ->
        RawUpdateRevisionMetadataRequest
            <$> obj Aeson..:? "note"
            <*> obj Aeson..:? "snapshot_label"

-- | 'RawUpdateRevisionMetadataRequest' をドメイン制約検証し 'UpdateRevisionMetadataRequest' へ変換する。
validateRawUpdateRevisionMetadataRequest ::
       RawUpdateRevisionMetadataRequest
    -> Either FieldValidationFailure UpdateRevisionMetadataRequest
validateRawUpdateRevisionMetadataRequest raw = do
    validNote  <- withFieldOverride "note" (traverse mkRevisionNote raw.note)
    validLabel <- first mkFieldValidationFailure (traverse mkSnapshotLabel raw.snapshotLabel)
    Right UpdateRevisionMetadataRequest
        { note          = validNote
        , snapshotLabel = validLabel
        }

-- | @POST /api/documents/{id}/revisions/{revision}/restore@ の構文デコード済み生リクエスト。
newtype RawRestoreRevisionRequest = RawRestoreRevisionRequest
    { baseRevision :: Maybe Int
    } deriving (Eq, Show)

instance FromJSON RawRestoreRevisionRequest where
    parseJSON = Aeson.withObject "RestoreRevisionRequest" $ \ obj ->
        RawRestoreRevisionRequest <$> obj Aeson..:? "base_revision"

-- | 'RawRestoreRevisionRequest' をドメイン制約検証し 'RestoreRevisionRequest' へ変換する。
validateRawRestoreRevisionRequest ::
       RawRestoreRevisionRequest
    -> Either FieldValidationFailure RestoreRevisionRequest
validateRawRestoreRevisionRequest raw = do
    validBaseRev <- withFieldOverride "base_revision" (traverse mkRevisionNumber raw.baseRevision)
    Right RestoreRevisionRequest { baseRevision = validBaseRev }

-- | @POST /api/documents/{id}/revisions/prune@ の構文デコード済み生リクエスト。
data RawPruneRevisionsRequest = RawPruneRevisionsRequest
    { keepLatest     :: !(Maybe Int)
    , beforeRevision :: !(Maybe Int)
    , baseRevision   :: !(Maybe Int)
    , dryRun         :: !Bool
    } deriving (Eq, Show)

instance FromJSON RawPruneRevisionsRequest where
    parseJSON = Aeson.withObject "PruneRevisionsRequest" $ \ obj ->
        RawPruneRevisionsRequest
            <$> obj Aeson..:? "keep_latest"
            <*> obj Aeson..:? "before_revision"
            <*> obj Aeson..:? "base_revision"
            <*> obj Aeson..:! "dry_run" Aeson..!= False

-- | 'RawPruneRevisionsRequest' をドメイン制約検証し 'PruneRevisionsRequest' へ変換する。
validateRawPruneRevisionsRequest ::
       RawPruneRevisionsRequest
    -> Either FieldValidationFailure PruneRevisionsRequest
validateRawPruneRevisionsRequest raw = do
    validTarget <- case (raw.keepLatest, raw.beforeRevision) of
        (Just _, Just _) ->
            Left (mkFieldValidationFailure (RevisionValError PruneRevisionsConflictingTarget))
        (Nothing, Nothing) ->
            Left (mkFieldValidationFailure (RevisionValError PruneRevisionsMissingTarget))
        (Just rawKeep, Nothing) ->
            PruneKeepLatest <$> withFieldOverride "keep_latest" (mkPruneKeepLatest rawKeep)
        (Nothing, Just rawBefore) ->
            PruneBeforeRevision <$> withFieldOverride "before_revision" (mkRevisionNumber rawBefore)
    validBaseRev <- withFieldOverride "base_revision" (traverse mkRevisionNumber raw.baseRevision)
    Right PruneRevisionsRequest
        { target       = validTarget
        , baseRevision = validBaseRev
        , dryRun       = raw.dryRun
        }

-- | @POST /api/tags/rename@ の構文デコード済み生リクエスト。
data RawRenameTagRequest = RawRenameTagRequest
    { fromTag :: !Text
    , toTag   :: !Text
    } deriving (Eq, Show)

instance FromJSON RawRenameTagRequest where
    parseJSON = Aeson.withObject "RenameTagRequest" $ \ obj ->
        RawRenameTagRequest
            <$> obj Aeson..: "from_tag"
            <*> obj Aeson..: "to_tag"

-- | 'RawRenameTagRequest' をドメイン制約検証し 'RenameTagRequest' へ変換する。
validateRawRenameTagRequest :: RawRenameTagRequest -> Either FieldValidationFailure RenameTagRequest
validateRawRenameTagRequest raw = do
    src <- withFieldOverride "from_tag" (mkTag raw.fromTag)
    dst <- withFieldOverride "to_tag" (mkTag raw.toTag)
    first mkFieldValidationFailure $ validateRenameTagRequest RenameTagRequest
        { fromTag = src
        , toTag   = dst
        }

-- | @POST /api/tags/delete@ の構文デコード済み生リクエスト (M80 RF-API-05)。
newtype RawDeleteTagRequest = RawDeleteTagRequest
    { tag :: Text
    } deriving (Eq, Show)

instance FromJSON RawDeleteTagRequest where
    parseJSON = Aeson.withObject "DeleteTagRequest" $ \ obj ->
        RawDeleteTagRequest <$> obj Aeson..: "tag"

-- | 'RawDeleteTagRequest' をドメイン制約検証し 'DeleteTagRequest' へ変換する。
validateRawDeleteTagRequest :: RawDeleteTagRequest -> Either FieldValidationFailure DeleteTagRequest
validateRawDeleteTagRequest raw = do
    validTag <- withFieldOverride "tag" (mkTag raw.tag)
    Right DeleteTagRequest
        { tag = validTag
        }

-- | @POST /api/folders/rename@ の構文デコード済み生リクエスト。
data RawRenameFolderRequest = RawRenameFolderRequest
    { fromFolder :: !Text
    , toFolder   :: !Text
    } deriving (Eq, Show)

instance FromJSON RawRenameFolderRequest where
    parseJSON = Aeson.withObject "RenameFolderRequest" $ \ obj ->
        RawRenameFolderRequest
            <$> obj Aeson..: "from_folder"
            <*> obj Aeson..: "to_folder"

-- | 'RawRenameFolderRequest' をドメイン制約検証し 'RenameFolderRequest' へ変換する。
validateRawRenameFolderRequest :: RawRenameFolderRequest -> Either FieldValidationFailure RenameFolderRequest
validateRawRenameFolderRequest raw = do
    src <- withFieldOverride "from_folder" (mkFolderPath raw.fromFolder)
    dst <- withFieldOverride "to_folder" (mkFolderPath raw.toFolder)
    first mkFieldValidationFailure $ validateRenameFolderRequest RenameFolderRequest
        { fromFolder = src
        , toFolder   = dst
        }

-- | @POST /api/folders/delete@ の構文デコード済み生リクエスト。
data RawDeleteFolderRequest = RawDeleteFolderRequest
    { folder :: !Text
    , mode   :: !Text
    } deriving (Eq, Show)

instance FromJSON RawDeleteFolderRequest where
    parseJSON = Aeson.withObject "DeleteFolderRequest" $ \ obj ->
        RawDeleteFolderRequest
            <$> obj Aeson..: "folder"
            <*> obj Aeson..: "mode"

-- | 'RawDeleteFolderRequest' をドメイン制約検証し 'DeleteFolderRequest' へ変換する。
validateRawDeleteFolderRequest :: RawDeleteFolderRequest -> Either FieldValidationFailure DeleteFolderRequest
validateRawDeleteFolderRequest raw = do
    validFolder <- first mkFieldValidationFailure (mkFolderPath raw.folder)
    validMode   <- parseDeleteMode raw.mode
    Right DeleteFolderRequest
        { folder = validFolder
        , mode   = validMode
        }
  where
    parseDeleteMode :: Text -> Either FieldValidationFailure FolderDeleteMode
    parseDeleteMode rawMode = case parseFolderDeleteMode rawMode of
        Right m -> Right m
        Left _  -> Left (mkFieldValidationFailure (QueryValError (InvalidFolderDeleteMode rawMode)))

-- | @POST /api/templates@ / @PUT /api/templates/{id}@ の構文デコード済み生リクエスト。
data RawUpsertTemplateRequest = RawUpsertTemplateRequest
    { name          :: !Text
    , titleTemplate :: !Text
    , bodyTemplate  :: !Text
    , format        :: !Text
    , folder        :: !(Maybe Text)
    , tags          :: ![Text]
    } deriving (Eq, Show)

instance FromJSON RawUpsertTemplateRequest where
    parseJSON = Aeson.withObject "UpsertTemplateRequest" $ \ obj ->
        RawUpsertTemplateRequest
            <$> obj Aeson..:  "name"
            <*> obj Aeson..:! "title_template" Aeson..!= ""
            <*> obj Aeson..:! "body_template"  Aeson..!= ""
            <*> obj Aeson..:! "format"         Aeson..!= "markdown"
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "tags"           Aeson..!= []

-- | 'RawUpsertTemplateRequest' をドメイン制約検証し 'UpsertTemplateRequest' へ変換する。
validateRawUpsertTemplateRequest :: RawUpsertTemplateRequest -> Either FieldValidationFailure UpsertTemplateRequest
validateRawUpsertTemplateRequest raw = do
    validName   <- first mkFieldValidationFailure (mkTemplateName raw.name)
    validTitle  <- first mkFieldValidationFailure (mkTemplateTitlePattern raw.titleTemplate)
    validBody   <- first mkFieldValidationFailure (mkTemplateBody raw.bodyTemplate)
    validFormat <- first mkFieldValidationFailure (parseDocumentFormat raw.format)
    validFolder <- first mkFieldValidationFailure (traverse mkFolderPath raw.folder)
    validTags   <- first mkFieldValidationFailure (validateRawTagList raw.tags)
    Right UpsertTemplateRequest
        { name          = validName
        , titleTemplate = validTitle
        , bodyTemplate  = validBody
        , format        = validFormat
        , folder        = validFolder
        , tags          = validTags
        }

-- | 'SyncedDisplaySettings' の構文デコード済み生表現。
data RawSyncedDisplaySettings = RawSyncedDisplaySettings
    { theme                   :: !Text
    , fontSize                :: !Text
    , fontFamily              :: !Text
    , lineHeight              :: !Text
    , contentWidth            :: !Text
    , showLineNumbers         :: !Bool
    , lineWrapping            :: !Bool
    , typewriterScroll        :: !Bool
    , showInvisibles          :: !Bool
    , scrollSyncEnabled       :: !Bool
    , previewWritingDirection :: !Text
    , locale                  :: !Text
    } deriving (Eq, Show)

instance FromJSON RawSyncedDisplaySettings where
    parseJSON = Aeson.withObject "SyncedDisplaySettings" $ \ obj ->
        RawSyncedDisplaySettings
            <$> obj Aeson..:! "theme"                     Aeson..!= "system"
            <*> obj Aeson..:! "font_size"                 Aeson..!= "medium"
            <*> obj Aeson..:! "font_family"               Aeson..!= "mono"
            <*> obj Aeson..:! "line_height"               Aeson..!= "normal"
            <*> obj Aeson..:! "content_width"             Aeson..!= "full"
            <*> obj Aeson..:! "show_line_numbers"         Aeson..!= True
            <*> obj Aeson..:! "line_wrapping"             Aeson..!= True
            <*> obj Aeson..:! "typewriter_scroll"         Aeson..!= False
            <*> obj Aeson..:! "show_invisibles"           Aeson..!= False
            <*> obj Aeson..:! "scroll_sync_enabled"       Aeson..!= True
            <*> obj Aeson..:! "preview_writing_direction" Aeson..!= "horizontal"
            <*> obj Aeson..:! "locale"                    Aeson..!= "auto"

-- | 'SavedSearch' の構文デコード済み生表現。
data RawSavedSearch = RawSavedSearch
    { id         :: !Text
    , name       :: !Text
    , query      :: !Text
    , tags       :: ![Text]
    , tagMode    :: !Text
    , untagged   :: !Bool
    , folder     :: !(Maybe Text)
    , unfoldered :: !Bool
    , includeSub :: !Bool
    , format     :: !(Maybe Text)
    , pinned     :: !Bool
    , sort       :: !(Maybe Text)
    } deriving (Eq, Show)

instance FromJSON RawSavedSearch where
    parseJSON = Aeson.withObject "SavedSearch" $ \ obj ->
        RawSavedSearch
            <$> obj Aeson..:  "id"
            <*> obj Aeson..:  "name"
            <*> obj Aeson..:! "query"              Aeson..!= ""
            <*> obj Aeson..:! "tags"               Aeson..!= []
            <*> obj Aeson..:! "tag_mode"           Aeson..!= "and"
            <*> obj Aeson..:! "untagged"           Aeson..!= False
            <*> obj Aeson..:? "folder"
            <*> obj Aeson..:! "unfoldered"         Aeson..!= False
            <*> obj Aeson..:! "include_subfolders" Aeson..!= True
            <*> obj Aeson..:? "format"
            <*> obj Aeson..:! "pinned"             Aeson..!= False
            <*> obj Aeson..:? "sort"

-- | 'UserPreferencesPayload' の構文デコード済み生表現。
data RawUserPreferencesPayload = RawUserPreferencesPayload
    { display           :: !(Maybe RawSyncedDisplaySettings)
    , enabledExtensions :: ![Text]
    , extensionParams   :: !(Map Text (Map Text Text))
    , customShortcuts   :: !(Map Text (Maybe Text))
    , keyboardMacros    :: !(Maybe Aeson.Value)
    , writingGoals      :: !(Map Text Int)
    , savedSearches     :: ![RawSavedSearch]
    , quickBarCommands  :: !(Maybe [Text])
    , saveHookCommands  :: ![Text]
    } deriving (Eq, Show)

instance FromJSON RawUserPreferencesPayload where
    parseJSON = Aeson.withObject "UserPreferencesPayload" $ \ obj ->
        RawUserPreferencesPayload
            <$> obj Aeson..:? "display"
            <*> obj Aeson..:! "enabled_extensions" Aeson..!= []
            <*> obj Aeson..:! "extension_params"   Aeson..!= Map.empty
            <*> obj Aeson..:! "custom_shortcuts"   Aeson..!= Map.empty
            <*> obj Aeson..:? "keyboard_macros"
            <*> obj Aeson..:! "writing_goals"      Aeson..!= Map.empty
            <*> obj Aeson..:! "saved_searches"     Aeson..!= []
            <*> obj Aeson..:? "quick_bar_commands"
            <*> obj Aeson..:! "save_hook_commands" Aeson..!= []

-- | @PUT /api/me/preferences@ の構文デコード済み生リクエスト。
data RawUpdateUserPreferencesRequest = RawUpdateUserPreferencesRequest
    { baseVersion :: !(Maybe Int)
    , preferences :: !RawUserPreferencesPayload
    } deriving (Eq, Show)

instance FromJSON RawUpdateUserPreferencesRequest where
    parseJSON = Aeson.withObject "UpdateUserPreferencesRequest" $ \ obj ->
        RawUpdateUserPreferencesRequest
            <$> obj Aeson..:? "base_version"
            <*> obj Aeson..:  "preferences"

-- | 'RawUpdateUserPreferencesRequest' をドメイン制約検証し、正規化済みリクエスト・正規 JSON テキスト・バイト長を返す。
validateRawUpdateUserPreferencesRequest ::
       RawUpdateUserPreferencesRequest
    -> Either FieldValidationFailure (UpdateUserPreferencesRequest, Text, Int)
validateRawUpdateUserPreferencesRequest raw = do
    validDisplay <- traverse validateRawDisplay raw.preferences.display
    validMacros  <- traverse validateRawMacros raw.preferences.keyboardMacros
    validGoals   <- validateRawGoals raw.preferences.writingGoals
    validSaved   <- traverse validateRawSavedSearch raw.preferences.savedSearches
    let decodedReq :: UpdateUserPreferencesRequest
        decodedReq = UpdateUserPreferencesRequest
            { baseVersion = raw.baseVersion
            , preferences = UserPreferencesPayload
                { display           = validDisplay
                , enabledExtensions = raw.preferences.enabledExtensions
                , extensionParams   = raw.preferences.extensionParams
                , customShortcuts   = raw.preferences.customShortcuts
                , keyboardMacros    = validMacros
                , writingGoals      = validGoals
                , savedSearches     = validSaved
                , quickBarCommands  = raw.preferences.quickBarCommands
                , saveHookCommands  = raw.preferences.saveHookCommands
                }
            }
    first mkFieldValidationFailure (validateUpdateUserPreferencesRequest decodedReq)
  where
    prefFieldErr :: Text -> Text -> FieldValidationFailure
    prefFieldErr fld msg =
        mkFieldValidationFailure (PreferencesValError (PreferencesFieldInvalid fld msg))

    parseDisplayEnum :: Text -> Text -> (Text -> Maybe a) -> Text -> Either FieldValidationFailure a
    parseDisplayEnum fld label parser val = case parser val of
        Just ok -> Right ok
        Nothing -> Left (prefFieldErr fld ("Invalid " <> label <> " value: " <> val))

    validateRawDisplay :: RawSyncedDisplaySettings -> Either FieldValidationFailure SyncedDisplaySettings
    validateRawDisplay ds = do
        th  <- parseDisplayEnum "display.theme"                     "theme"                     parseThemeMode               ds.theme :: Either FieldValidationFailure ThemeMode
        fs  <- parseDisplayEnum "display.font_size"                 "font_size"                 parseEditorFontSize          ds.fontSize :: Either FieldValidationFailure EditorFontSize
        ff  <- parseDisplayEnum "display.font_family"               "font_family"               parseEditorFontFamily        ds.fontFamily :: Either FieldValidationFailure EditorFontFamily
        lh  <- parseDisplayEnum "display.line_height"               "line_height"               parseEditorLineHeight        ds.lineHeight :: Either FieldValidationFailure EditorLineHeight
        cw  <- parseDisplayEnum "display.content_width"             "content_width"             parseEditorContentWidth      ds.contentWidth :: Either FieldValidationFailure EditorContentWidth
        wd  <- parseDisplayEnum "display.preview_writing_direction" "preview_writing_direction" parsePreviewWritingDirection ds.previewWritingDirection :: Either FieldValidationFailure PreviewWritingDirection
        loc <- parseDisplayEnum "display.locale"                    "locale"                    parseUiLocale                ds.locale :: Either FieldValidationFailure UiLocale
        Right SyncedDisplaySettings
            { theme                   = th
            , fontSize                = fs
            , fontFamily              = ff
            , lineHeight              = lh
            , contentWidth            = cw
            , showLineNumbers         = ds.showLineNumbers
            , lineWrapping            = ds.lineWrapping
            , typewriterScroll        = ds.typewriterScroll
            , showInvisibles          = ds.showInvisibles
            , scrollSyncEnabled       = ds.scrollSyncEnabled
            , previewWritingDirection = wd
            , locale                  = loc
            }

    validateRawMacros :: Aeson.Value -> Either FieldValidationFailure MacroStore
    validateRawMacros val =
        case AesonTypes.parseEither parseJSON val of
            Left err -> Left (prefFieldErr "keyboard_macros" (Txt.pack err))
            Right ms -> Right ms

    validateRawGoals :: Map Text Int -> Either FieldValidationFailure (Map DocumentId Int)
    validateRawGoals rawMap = do
        pairs <- traverse validateGoalKey (Map.toList rawMap)
        Right (Map.fromList pairs)
      where
        validateGoalKey :: (Text, Int) -> Either FieldValidationFailure (DocumentId, Int)
        validateGoalKey (rawDocId, goalVal) =
            case mkDocumentId rawDocId of
                Left err  -> Left (prefFieldErr "writing_goals" (toText err))
                Right did -> Right (did, goalVal)

    validateRawSavedSearch :: RawSavedSearch -> Either FieldValidationFailure SavedSearch
    validateRawSavedSearch ss = do
        parsedQuery <- first (prefFieldErr "saved_searches" . toText) (mkSearchQuery ss.query) :: Either FieldValidationFailure (Maybe SearchQuery)
        tagMode     <- first (prefFieldErr "saved_searches" . toText) (parseTagFilterMode ss.tagMode) :: Either FieldValidationFailure TagFilterMode
        tagFlt      <- buildSavedTagFilter ss.untagged tagMode ss.tags
        folderFlt   <- buildSavedFolderFilter ss.unfoldered ss.includeSub ss.folder
        mFmt        <- first (prefFieldErr "saved_searches" . toText) (traverse parseDocumentFormat ss.format) :: Either FieldValidationFailure (Maybe DocumentFormat)
        mSort       <- first (prefFieldErr "saved_searches" . toText) (traverse parseDocumentSortOrder ss.sort) :: Either FieldValidationFailure (Maybe DocumentSortOrder)
        Right SavedSearch
            { id           = ss.id
            , name         = ss.name
            , query        = parsedQuery
            , tagFilter    = tagFlt
            , folderFilter = folderFlt
            , format       = mFmt
            , pinned       = ss.pinned
            , sort         = mSort
            }
      where
        buildSavedTagFilter :: Bool -> TagFilterMode -> [Text] -> Either FieldValidationFailure TagFilter
        buildSavedTagFilter True _ _ = Right TagFilterUntagged
        buildSavedTagFilter False mode rawTags = do
            parsedTags <- first (prefFieldErr "saved_searches" . toText) (traverse mkTag rawTags) :: Either FieldValidationFailure [Tag]
            ts <- first (prefFieldErr "saved_searches" . toText) (mkTagSet (dedupPreserveOrder parsedTags))
            if tagSetSize ts == 0
                then Right TagFilterAll
                else Right (TagFilterTags ts mode)

        buildSavedFolderFilter :: Bool -> Bool -> Maybe Text -> Either FieldValidationFailure FolderFilter
        buildSavedFolderFilter True _ _ = Right FolderFilterRoot
        buildSavedFolderFilter False _ Nothing = Right FolderFilterAll
        buildSavedFolderFilter False incSub (Just rawFp) =
            first (prefFieldErr "saved_searches" . toText) ((`FolderFilterPath` incSub) <$> mkFolderPath rawFp)

-- | 'SyncedCursorPosition' の構文デコード済み生表現。
data RawSyncedCursorPosition = RawSyncedCursorPosition
    { documentId   :: !Text
    , cursorOffset :: !Int
    , scrollTop    :: !Int
    , updatedAt    :: !UTCTime
    } deriving (Eq, Show)

instance FromJSON RawSyncedCursorPosition where
    parseJSON = Aeson.withObject "SyncedCursorPosition" $ \ obj ->
        RawSyncedCursorPosition
            <$> obj Aeson..: "document_id"
            <*> obj Aeson..: "cursor_offset"
            <*> obj Aeson..: "scroll_top"
            <*> obj Aeson..: "updated_at"

-- | @PUT /api/me/cursors@ の構文デコード済み生リクエスト。
newtype RawBatchUpsertCursorsRequest = RawBatchUpsertCursorsRequest
    { cursors :: [RawSyncedCursorPosition]
    } deriving (Eq, Show)

instance FromJSON RawBatchUpsertCursorsRequest where
    parseJSON = Aeson.withObject "BatchUpsertCursorsRequest" $ \ obj ->
        RawBatchUpsertCursorsRequest <$> obj Aeson..: "cursors"

-- | 'RawBatchUpsertCursorsRequest' をドメイン制約検証し 'BatchUpsertCursorsRequest' へ変換する。
validateRawBatchUpsertCursorsRequest ::
       RawBatchUpsertCursorsRequest
    -> Either FieldValidationFailure BatchUpsertCursorsRequest
validateRawBatchUpsertCursorsRequest raw
    | length raw.cursors > maxCursorSyncBatchSize =
        Left $ mkFieldValidationFailure $ PreferencesValError $
            PreferencesFieldInvalid "cursors" ("Too many cursor entries in batch (max " <> showInt maxCursorSyncBatchSize <> ")")
    | otherwise = do
        decoded <- traverse decodeCursor raw.cursors
        first mkFieldValidationFailure (validateBatchUpsertCursorsRequest (BatchUpsertCursorsRequest decoded))
  where
    decodeCursor :: RawSyncedCursorPosition -> Either FieldValidationFailure SyncedCursorPosition
    decodeCursor pos = do
        docId <- withFieldOverride "document_id" (mkDocumentId pos.documentId)
        Right SyncedCursorPosition
            { documentId   = docId
            , cursorOffset = pos.cursorOffset
            , scrollTop    = pos.scrollTop
            , updatedAt    = pos.updatedAt
            }

validateRawTagList :: [Text] -> Either ValidationError TagSet
validateRawTagList rawTags
    | rawCount > maxTagsPerDocument = Left (DocumentValError (TooManyTags rawCount maxTagsPerDocument))
    | otherwise                     = mkTagSetFromTexts rawTags
  where
    rawCount :: Int
    rawCount = length rawTags
