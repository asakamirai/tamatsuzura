{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Templates
    ( handleTemplateAction
    , handleTemplatePreviewTimeLoaded
    , handleTemplatesLoaded
    , handleTemplateSaved
    , handleTemplateDeleted
    , handleTemplateDocReadyToCreate
    ) where

import           Control.Monad                        (unless, when)
import           Control.Monad.State.Class            (get)
import           Data.Foldable                        (for_)
import           Data.List                            (find, sortOn)
import           Data.Maybe                           (isJust, isNothing)
import           Data.Ord                             (Down(..))
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Data.Time.Clock                      (UTCTime)
import           Miso                                 (Effect, io, modify)
import           TamaTsuzura.Client.Action            (ClientAction(..), DocumentsAction(..), PrefsSyncAction(..), TemplateAction(..))
import           TamaTsuzura.Client.Api
    ( ApiClientError
    , createDocument
    , createTemplate
    , deleteTemplate
    , updateTemplate
    )
import           TamaTsuzura.Client.I18n
    ( TemplateUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , SessionSeq
    , TemplatesFetchTag
    )
import           TamaTsuzura.Client.OfflineSync       (NetworkStatus(..), OfflineStore(..))
import           TamaTsuzura.Client.QuickPalette
    ( PaletteCommandKey(..)
    , maxRecentCommands
    , recordMruItem
    , removeMruItem
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveModal(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , DeviceState(..)
    , EditorDraft(..)
    , FilterState(..)
    , PendingNavigation(..)
    , QuickPaletteState(..)
    , SavedSearchState(..)
    , TemplateModalState(..)
    , WorkspaceState(..)
    , authModeSession
    , authModeUserId
    , closeAllMenus
    , closeModalIf
    , currentAuthSession
    , isCommandPaletteOpen
    , isTemplateModalOpen
    , modifyWorkspace
    , workspaceMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.State.Helpers
    ( formatTagsInput
    , hasBlockingModalOpen
    , isCurrentDocumentDirty
    , isSwrPending
    , parseFolderInput
    , parseTagsInput
    , resetQuickSwitcherSearchState
    , setAutoDismissNotice
    )
import           TamaTsuzura.Client.Update.Core
    ( createLocalOfflineDocumentFromRequest
    , guardAuthResponse
    , loadUserTemplatesFromServer
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.Nav        (executeNavigation)
import           TamaTsuzura.Client.Update.PrefsSync  (persistCachedTemplates)
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    )
import           TamaTsuzura.Common.Auth              (AuthSessionResponse(..), UserId)
import           TamaTsuzura.Common.Document          (defaultDocumentFormat)
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateId
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , mkTemplateBody
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxTemplateNameLength
    )

-- | 文書テンプレートモーダルおよびコマンドパレットからのテンプレート操作 ('TemplateAction') を処理する。
handleTemplateAction :: ClientEnv -> TemplateAction -> Effect () () ClientState ClientAction
handleTemplateAction env act = case act of
    TemplateOpenModal -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.isLoggingOut
                    && not (isSwrPending st)
                    && (isTemplateModalOpen st || not (hasBlockingModalOpen st))) $ do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq
                modify $ \ s ->
                    let base :: ClientState
                        base = closeAllMenus (resetQuickSwitcherSearchState s)
                    in  modifyWorkspace
                            (\ w -> w
                                { activeModal   = Just ModalTemplate
                                , quickPalette  = w.quickPalette
                                    { commandPaletteQuery = ""
                                    , paletteActiveIndex  = 0
                                    }
                                , templateModal = w.templateModal
                                    { confirmDeleteId = Nothing
                                    , formError       = Nothing
                                    }
                                }
                            )
                            base
                io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
                when (not ws.templateModal.serverLoaded && null ws.templates) $ do
                    let uid :: UserId
                        uid = authModeUserId mode
                    io (PrefsSyncAct . CachedTemplatesLoaded authSeq uid <$> env.offlineStore.loadCachedTemplates uid)
                when (st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)) $
                    loadUserTemplatesFromServer env
    TemplateCloseModal -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (not ws.templateModal.saving && isNothing ws.templateModal.deletingId) $
                modify $ \ s -> closeModalIf (== ModalTemplate) $ modifyWorkspace
                    (\ w -> w
                        { templateModal = w.templateModal
                            { confirmDeleteId = Nothing
                            , formError       = Nothing
                            }
                        }
                    )
                    s
    TemplateReload -> do
        st <- get
        let authSeq :: SessionSeq
            authSeq = st.device.authSessionSeq
        io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
        when (st.device.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $
            loadUserTemplatesFromServer env
    TemplateUpdateCreateTitle txt ->
        modifyWorkspaceM $ \ w -> w
            { templateModal = w.templateModal { createTitleInput = txt }
            }
    TemplateTogglePreview tid -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws -> do
            let nextPreview :: Maybe TemplateId
                nextPreview =
                    if ws.templateModal.previewId == Just tid
                        then Nothing
                        else Just tid
            modifyWorkspaceM $ \ w -> w
                { templateModal = w.templateModal { previewId = nextPreview }
                }
            when (isJust nextPreview) $
                io (TemplateAct . TemplatePreviewTimeLoaded st.device.authSessionSeq <$> env.getCurrentUtcTime)
    TemplateRequestCreateDoc tid -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws -> do
            let isBusy :: Bool
                isBusy =
                    isSwrPending st
                        || ws.isCreatingDocument
                        || ws.isImportingDocument
                        || isJust ws.duplicatingDocId
                        || ws.bulkOrganize.isMutating
                        || ws.bulkTrash.isBulkTrashMutating
                        || ws.templateModal.saving
                        || isJust ws.templateModal.deletingId
            unless isBusy $
                case find (\ t -> t.id == tid) ws.templates of
                    Nothing ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { formError = Just env.messages.templateUi.errTemplateNotFoundLocal
                                }
                            }
                    Just tpl -> do
                        let fromPalette :: Bool
                            fromPalette = isCommandPaletteOpen st

                            customTitle :: Text
                            customTitle =
                                if fromPalette
                                    then ""
                                    else ws.templateModal.createTitleInput

                            nextRecent :: [PaletteCommandKey]
                            nextRecent =
                                if fromPalette
                                    then recordMruItem maxRecentCommands (PalKeyTemplateCreate tid) ws.quickPalette.recentCmdKeys
                                    else ws.quickPalette.recentCmdKeys
                        modify $ \ s ->
                            let base :: ClientState
                                base = if fromPalette then resetQuickSwitcherSearchState s else s
                            in  closeModalIf (\ m -> m == ModalCommandPalette || m == ModalTemplate) $ modifyWorkspace
                                    (\ w -> w
                                        { quickPalette  = w.quickPalette
                                            { commandPaletteQuery = ""
                                            , paletteActiveIndex  = 0
                                            , recentCmdKeys       = nextRecent
                                            }
                                        , templateModal = w.templateModal
                                            { confirmDeleteId = Nothing
                                            , formError       = Nothing
                                            }
                                        }
                                    )
                                    base
                        if isCurrentDocumentDirty st
                            then modifyWorkspaceM (\ w -> w { activeConfirm = Just (DlgPendingNav (NavCreateFromTemplate tpl customTitle)) })
                            else executeNavigation env (NavCreateFromTemplate tpl customTitle)
    TemplateStartCreate ->
        modifyWorkspaceM $ \ w -> w
            { templateModal = clearTemplateForm w.templateModal
            }
    TemplateStartEdit tid -> do
        st <- get
        for_ (workspaceMaybe st >>= \ ws -> find (\ t -> t.id == tid) ws.templates) $ \ tpl ->
            modifyWorkspaceM $ \ w -> w
                { templateModal = w.templateModal
                    { editingId       = Just tpl.id
                    , confirmDeleteId = Nothing
                    , nameInput       = toText tpl.name
                    , titleInput      = toText tpl.titleTemplate
                    , bodyInput       = toText tpl.bodyTemplate
                    , formatInput     = tpl.format
                    , folderInput     = maybe "" toText tpl.folder
                    , tagsInput       = formatTagsInput tpl.tags
                    , formError       = Nothing
                    }
                }
    TemplateFillFromCurrentDoc -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            for_ ws.activeEditor $ \ ed ->
                let suggestedName :: Text
                    suggestedName
                        | not (Txt.null (Txt.strip ws.templateModal.nameInput)) = ws.templateModal.nameInput
                        | not (Txt.null (Txt.strip ed.draft.titleInput))           = Txt.take maxTemplateNameLength (Txt.strip ed.draft.titleInput)
                        | otherwise                                                = ""
                in  modify $ setAutoDismissNotice env.messages.templateUi.noticeFilledFromCurrentDoc . modifyWorkspace
                        (\ w -> w
                            { templateModal = w.templateModal
                                { nameInput   = suggestedName
                                , titleInput  = ed.draft.titleInput
                                , bodyInput   = toText ed.draft.body
                                , formatInput = ed.draft.format
                                , folderInput = ed.draft.folderInput
                                , tagsInput   = ed.draft.tagsInput
                                , formError   = Nothing
                                }
                            }
                        )
    TemplateUpdateName txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { nameInput = txt, formError = Nothing } })
    TemplateUpdateTitlePattern txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { titleInput = txt, formError = Nothing } })
    TemplateUpdateBodyPattern txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { bodyInput = txt, formError = Nothing } })
    TemplateUpdateFormat fmt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { formatInput = fmt, formError = Nothing } })
    TemplateUpdateFolder txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { folderInput = txt, formError = Nothing } })
    TemplateUpdateTags txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tagsInput = txt, formError = Nothing } })
    TemplateSubmitForm -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.saving && isNothing ws.templateModal.deletingId && not (isSwrPending st)) $
                case authModeSession mode of
                    Just session | st.device.networkStatus == NetworkOnline ->
                        case validateTemplateForm ws.templateModal of
                            Left vErr ->
                                modifyWorkspaceM $ \ w -> w
                                    { templateModal = w.templateModal
                                        { formError = Just (formatValidationError env.messages vErr)
                                        }
                                    }
                            Right upsertReq -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq
                                modifyWorkspaceM $ \ w -> w
                                    { templateModal = w.templateModal
                                        { saving    = True
                                        , formError = Nothing
                                        }
                                    }
                                case ws.templateModal.editingId of
                                    Nothing ->
                                        withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq False <$> createTemplate api session.csrfToken upsertReq)
                                    Just editId ->
                                        withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq True <$> updateTemplate api session.csrfToken editId upsertReq)
                    _ ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { formError = Just env.messages.templateUi.errTemplateRequiresOnline
                                }
                            }
    TemplateRequestDelete tid -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.saving && isNothing ws.templateModal.deletingId) $
                if st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)
                    then modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { confirmDeleteId = Just tid, formError = Nothing } })
                    else modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { formError = Just env.messages.templateUi.errTemplateRequiresOnline } })
    TemplateCancelDelete ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { confirmDeleteId = Nothing } })
    TemplateConfirmDelete tid -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.saving && isNothing ws.templateModal.deletingId && not (isSwrPending st)) $
                case authModeSession mode of
                    Just session | st.device.networkStatus == NetworkOnline -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { deletingId      = Just tid
                                , confirmDeleteId = Nothing
                                , formError       = Nothing
                                }
                            }
                        withAuthedApi env (\ api -> TemplateAct . TemplateDeleted authSeq tid <$> deleteTemplate api session.csrfToken tid)
                    _ ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { confirmDeleteId = Nothing
                                , formError       = Just env.messages.templateUi.errTemplateRequiresOnline
                                }
                            }
    TemplatePreviewTimeLoaded a1 a2 ->
        handleTemplatePreviewTimeLoaded a1 a2
    TemplatesLoaded a1 a2 a3 ->
        handleTemplatesLoaded env a1 a2 a3
    TemplateSaved a1 a2 a3 ->
        handleTemplateSaved env a1 a2 a3
    TemplateDeleted a1 a2 a3 ->
        handleTemplateDeleted env a1 a2 a3
    TemplateDocReadyToCreate a1 a2 ->
        handleTemplateDocReadyToCreate env a1 a2

-- | プレビュー描画用の現在 UTC 時刻をモーダル状態へ反映する。
handleTemplatePreviewTimeLoaded :: SessionSeq -> UTCTime -> Effect () () ClientState ClientAction
handleTemplatePreviewTimeLoaded authSeq now = do
    st <- get
    when (authSeq == st.device.authSessionSeq) $
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { previewNow = Just now } })

-- | @GET /api/templates@ の結果を受信し、一覧更新と IndexedDB ローカルキャッシュ永続化を行う。
handleTemplatesLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq TemplatesFetchTag
    -> Either ApiClientError TemplateListResponse
    -> Effect () () ClientState ClientAction
handleTemplatesLoaded env authSeq reqSeq eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (reqSeq == ws.templateModal.requestSeq) $ case eRes of
                Right res -> do
                    modifyWorkspaceM $ \ w -> w
                        { templates     = sortTemplatesDesc res.templates
                        , templateModal = w.templateModal
                            { serverLoaded = True
                            , loading      = False
                            }
                        }
                    persistCachedTemplates env
                Left err ->
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { templateModal = w.templateModal
                                { loading   = False
                                , formError =
                                    if isTemplateModalOpen s
                                        then Just (formatApiClientError env.messages err)
                                        else w.templateModal.formError
                                }
                            }
                        )
                        s

-- | @POST /api/templates@ または @PUT /api/templates/{id}@ の結果を反映し、IndexedDB へもキャッシュする。
handleTemplateSaved ::
       ClientEnv
    -> SessionSeq
    -> Bool
    -> Either ApiClientError DocumentTemplate
    -> Effect () () ClientState ClientAction
handleTemplateSaved env authSeq isUpdate eTpl =
    guardAuthResponse env authSeq eTpl $
        case eTpl of
            Right savedTpl -> do
                let noticeTxt :: Text
                    noticeTxt =
                        if isUpdate
                            then env.messages.templateUi.noticeTemplateUpdated
                            else env.messages.templateUi.noticeTemplateCreated
                modify $ setAutoDismissNotice noticeTxt . modifyWorkspace
                    (\ w ->
                        let nextList :: [DocumentTemplate]
                            nextList = sortTemplatesDesc (savedTpl : filter (\ t -> t.id /= savedTpl.id) w.templates)
                        in  w
                                { templates     = nextList
                                , templateModal = (clearTemplateForm w.templateModal)
                                    { saving       = False
                                    , serverLoaded = True
                                    }
                                }
                    )
                persistCachedTemplates env
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { saving    = False
                        , formError = Just (formatApiClientError env.messages err)
                        }
                    }

-- | @DELETE /api/templates/{id}@ の結果を反映し、IndexedDB へもキャッシュする。
handleTemplateDeleted ::
       ClientEnv
    -> SessionSeq
    -> TemplateId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleTemplateDeleted env authSeq deletedId eRes =
    guardAuthResponse env authSeq eRes $
        case eRes of
            Right () -> do
                modify $ setAutoDismissNotice env.messages.templateUi.noticeTemplateDeleted . modifyWorkspace
                    (\ w ->
                        let nextList :: [DocumentTemplate]
                            nextList = filter (\ t -> t.id /= deletedId) w.templates

                            wasEditing :: Bool
                            wasEditing = w.templateModal.editingId == Just deletedId

                            baseModal :: TemplateModalState
                            baseModal =
                                if wasEditing
                                    then clearTemplateForm w.templateModal
                                    else w.templateModal
                        in  w
                                { templates     = nextList
                                , quickPalette  = w.quickPalette { recentCmdKeys = removeMruItem (PalKeyTemplateCreate deletedId) w.quickPalette.recentCmdKeys }
                                , templateModal = baseModal
                                    { deletingId      = Nothing
                                    , confirmDeleteId = Nothing
                                    , previewId       = if baseModal.previewId == Just deletedId then Nothing else baseModal.previewId
                                    , serverLoaded    = True
                                    }
                                }
                    )
                persistCachedTemplates env
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { deletingId      = Nothing
                        , confirmDeleteId = Nothing
                        , formError       = Just (formatApiClientError env.messages err)
                        }
                    }

-- | 変数展開済みのテンプレート新規文書作成リクエストをオンライン API またはオフラインローカル作成へ投入する。
handleTemplateDocReadyToCreate ::
       ClientEnv
    -> SessionSeq
    -> CreateDocumentRequest
    -> Effect () () ClientState ClientAction
handleTemplateDocReadyToCreate env authSeq createReq = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (authSeq == st.device.authSessionSeq && not (isSwrPending st) && not ws.isCreatingDocument && not ws.isImportingDocument) $
            case authModeSession mode of
                Just session | st.device.networkStatus == NetworkOnline -> do
                    let fromTrash :: Bool
                        fromTrash = ws.filterState.status == StatusTrashed
                    modifyWorkspaceWithDeviceM $ \ d w ->
                        ( d
                            { lastError    = Nothing
                            , statusNotice = Nothing
                            }
                        , w
                            { isCreatingDocument           = True
                            , pendingListReloadAfterCreate = fromTrash
                            , savedSearch                  = w.savedSearch { pendingSearchJump = Nothing }
                            , bulkOrganize                 = w.bulkOrganize { pendingCreateFolder = Nothing }
                            , templateModal                = w.templateModal
                                { pendingCreateReq = Just createReq
                                , createTitleInput = ""
                                }
                            }
                        )
                    withAuthedApi env (\ api -> DocumentsAct . DocumentCreated authSeq <$> createDocument api session.csrfToken createReq)
                _ -> do
                    modifyWorkspaceM $ \ w -> w
                        { templateModal = w.templateModal
                            { pendingCreateReq = Just createReq
                            , createTitleInput = ""
                            }
                        }
                    createLocalOfflineDocumentFromRequest env createReq

validateTemplateForm :: TemplateModalState -> Either ValidationError UpsertTemplateRequest
validateTemplateForm tm = do
    validName   <- mkTemplateName tm.nameInput
    validTitle  <- mkTemplateTitlePattern tm.titleInput
    validBody   <- mkTemplateBody tm.bodyInput
    validFolder <- parseFolderInput tm.folderInput
    validTags   <- parseTagsInput tm.tagsInput
    Right UpsertTemplateRequest
        { name          = validName
        , titleTemplate = validTitle
        , bodyTemplate  = validBody
        , format        = tm.formatInput
        , folder        = validFolder
        , tags          = validTags
        }

clearTemplateForm :: TemplateModalState -> TemplateModalState
clearTemplateForm tm = tm
    { editingId   = Nothing
    , nameInput   = ""
    , titleInput  = ""
    , bodyInput   = ""
    , formatInput = defaultDocumentFormat
    , folderInput = ""
    , tagsInput   = ""
    , formError   = Nothing
    }

sortTemplatesDesc :: [DocumentTemplate] -> [DocumentTemplate]
sortTemplatesDesc = sortOn (\ t -> (Down t.updatedAt, t.id))
