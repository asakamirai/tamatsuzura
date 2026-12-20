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
import           TamaTsuzura.Client.Action            (ClientAction(..), DocumentsAction(..), TemplateAction(..))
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
import           TamaTsuzura.Client.OfflineSync       (NetworkStatus(..))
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
import           TamaTsuzura.Common.Auth              (AuthSessionResponse(..))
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
    TplActOpenModal -> do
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
                                    { tplConfirmDeleteId = Nothing
                                    , tplFormError       = Nothing
                                    }
                                }
                            )
                            base
                io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
                when (st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)) $
                    loadUserTemplatesFromServer env
    TplActCloseModal -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            when (not ws.templateModal.tplSaving && isNothing ws.templateModal.tplDeletingId) $
                modify $ \ s -> closeModalIf (== ModalTemplate) $ modifyWorkspace
                    (\ w -> w
                        { templateModal = w.templateModal
                            { tplConfirmDeleteId = Nothing
                            , tplFormError       = Nothing
                            }
                        }
                    )
                    s
    TplActReload -> do
        st <- get
        let authSeq :: SessionSeq
            authSeq = st.device.authSessionSeq
        io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
        when (st.device.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $
            loadUserTemplatesFromServer env
    TplActUpdateCreateTitle txt ->
        modifyWorkspaceM $ \ w -> w
            { templateModal = w.templateModal { tplCreateTitleInput = txt }
            }
    TplActTogglePreview tid -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws -> do
            let nextPreview :: Maybe TemplateId
                nextPreview =
                    if ws.templateModal.tplPreviewId == Just tid
                        then Nothing
                        else Just tid
            modifyWorkspaceM $ \ w -> w
                { templateModal = w.templateModal { tplPreviewId = nextPreview }
                }
            when (isJust nextPreview) $
                io (TemplateAct . TemplatePreviewTimeLoaded st.device.authSessionSeq <$> env.getCurrentUtcTime)
    TplActRequestCreateDoc tid -> do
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
                        || ws.templateModal.tplSaving
                        || isJust ws.templateModal.tplDeletingId
            unless isBusy $
                case find (\ t -> t.tplId == tid) ws.templates of
                    Nothing ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { tplFormError = Just env.messages.templateUi.errTemplateNotFoundLocal
                                }
                            }
                    Just tpl -> do
                        let fromPalette :: Bool
                            fromPalette = isCommandPaletteOpen st

                            customTitle :: Text
                            customTitle =
                                if fromPalette
                                    then ""
                                    else ws.templateModal.tplCreateTitleInput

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
                                            { tplConfirmDeleteId = Nothing
                                            , tplFormError       = Nothing
                                            }
                                        }
                                    )
                                    base
                        if isCurrentDocumentDirty st
                            then modifyWorkspaceM (\ w -> w { activeConfirm = Just (DlgPendingNav (NavCreateFromTemplate tpl customTitle)) })
                            else executeNavigation env (NavCreateFromTemplate tpl customTitle)
    TplActStartCreate ->
        modifyWorkspaceM $ \ w -> w
            { templateModal = clearTemplateForm w.templateModal
            }
    TplActStartEdit tid -> do
        st <- get
        for_ (workspaceMaybe st >>= \ ws -> find (\ t -> t.tplId == tid) ws.templates) $ \ tpl ->
            modifyWorkspaceM $ \ w -> w
                { templateModal = w.templateModal
                    { tplEditingId       = Just tpl.tplId
                    , tplConfirmDeleteId = Nothing
                    , tplNameInput       = toText tpl.tplName
                    , tplTitleInput      = toText tpl.tplTitleTemplate
                    , tplBodyInput       = toText tpl.tplBodyTemplate
                    , tplFormatInput     = tpl.tplFormat
                    , tplFolderInput     = maybe "" toText tpl.tplFolder
                    , tplTagsInput       = formatTagsInput tpl.tplTags
                    , tplFormError       = Nothing
                    }
                }
    TplActFillFromCurrentDoc -> do
        st <- get
        for_ (workspaceMaybe st) $ \ ws ->
            for_ ws.activeEditor $ \ ed ->
                let suggestedName :: Text
                    suggestedName
                        | not (Txt.null (Txt.strip ws.templateModal.tplNameInput)) = ws.templateModal.tplNameInput
                        | not (Txt.null (Txt.strip ed.draft.titleInput))           = Txt.take maxTemplateNameLength (Txt.strip ed.draft.titleInput)
                        | otherwise                                                = ""
                in  modify $ setAutoDismissNotice env.messages.templateUi.noticeFilledFromCurrentDoc . modifyWorkspace
                        (\ w -> w
                            { templateModal = w.templateModal
                                { tplNameInput   = suggestedName
                                , tplTitleInput  = ed.draft.titleInput
                                , tplBodyInput   = toText ed.draft.body
                                , tplFormatInput = ed.draft.format
                                , tplFolderInput = ed.draft.folderInput
                                , tplTagsInput   = ed.draft.tagsInput
                                , tplFormError   = Nothing
                                }
                            }
                        )
    TplActUpdateName txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplNameInput = txt, tplFormError = Nothing } })
    TplActUpdateTitlePattern txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplTitleInput = txt, tplFormError = Nothing } })
    TplActUpdateBodyPattern txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplBodyInput = txt, tplFormError = Nothing } })
    TplActUpdateFormat fmt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplFormatInput = fmt, tplFormError = Nothing } })
    TplActUpdateFolder txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplFolderInput = txt, tplFormError = Nothing } })
    TplActUpdateTags txt ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplTagsInput = txt, tplFormError = Nothing } })
    TplActSubmitForm -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.tplSaving && isNothing ws.templateModal.tplDeletingId && not (isSwrPending st)) $
                case authModeSession mode of
                    Just session | st.device.networkStatus == NetworkOnline ->
                        case validateTemplateForm ws.templateModal of
                            Left vErr ->
                                modifyWorkspaceM $ \ w -> w
                                    { templateModal = w.templateModal
                                        { tplFormError = Just (formatValidationError env.messages vErr)
                                        }
                                    }
                            Right upsertReq -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq
                                modifyWorkspaceM $ \ w -> w
                                    { templateModal = w.templateModal
                                        { tplSaving    = True
                                        , tplFormError = Nothing
                                        }
                                    }
                                case ws.templateModal.tplEditingId of
                                    Nothing ->
                                        withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq False <$> createTemplate api session.csrfToken upsertReq)
                                    Just editId ->
                                        withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq True <$> updateTemplate api session.csrfToken editId upsertReq)
                    _ ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { tplFormError = Just env.messages.templateUi.errTemplateRequiresOnline
                                }
                            }
    TplActRequestDelete tid -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.tplSaving && isNothing ws.templateModal.tplDeletingId) $
                if st.device.networkStatus == NetworkOnline && isJust (authModeSession mode)
                    then modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplConfirmDeleteId = Just tid, tplFormError = Nothing } })
                    else modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplFormError = Just env.messages.templateUi.errTemplateRequiresOnline } })
    TplActCancelDelete ->
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplConfirmDeleteId = Nothing } })
    TplActConfirmDelete tid -> do
        st <- get
        for_ (workspaceWithMode st) $ \ (mode, ws) ->
            when (not ws.templateModal.tplSaving && isNothing ws.templateModal.tplDeletingId && not (isSwrPending st)) $
                case authModeSession mode of
                    Just session | st.device.networkStatus == NetworkOnline -> do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { tplDeletingId      = Just tid
                                , tplConfirmDeleteId = Nothing
                                , tplFormError       = Nothing
                                }
                            }
                        withAuthedApi env (\ api -> TemplateAct . TemplateDeleted authSeq tid <$> deleteTemplate api session.csrfToken tid)
                    _ ->
                        modifyWorkspaceM $ \ w -> w
                            { templateModal = w.templateModal
                                { tplConfirmDeleteId = Nothing
                                , tplFormError       = Just env.messages.templateUi.errTemplateRequiresOnline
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
        modifyWorkspaceM (\ w -> w { templateModal = w.templateModal { tplPreviewNow = Just now } })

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
            when (reqSeq == ws.templateModal.tplRequestSeq) $ case eRes of
                Right res -> do
                    modifyWorkspaceM $ \ w -> w
                        { templates     = sortTemplatesDesc res.tplItems
                        , templateModal = w.templateModal
                            { tplServerLoaded = True
                            , tplLoading      = False
                            }
                        }
                    persistCachedTemplates env
                Left err ->
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { templateModal = w.templateModal
                                { tplLoading   = False
                                , tplFormError =
                                    if isTemplateModalOpen s
                                        then Just (formatApiClientError env.messages err)
                                        else w.templateModal.tplFormError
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
                            nextList = sortTemplatesDesc (savedTpl : filter (\ t -> t.tplId /= savedTpl.tplId) w.templates)
                        in  w
                                { templates     = nextList
                                , templateModal = (clearTemplateForm w.templateModal)
                                    { tplSaving       = False
                                    , tplServerLoaded = True
                                    }
                                }
                    )
                persistCachedTemplates env
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { tplSaving    = False
                        , tplFormError = Just (formatApiClientError env.messages err)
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
                            nextList = filter (\ t -> t.tplId /= deletedId) w.templates

                            wasEditing :: Bool
                            wasEditing = w.templateModal.tplEditingId == Just deletedId

                            baseModal :: TemplateModalState
                            baseModal =
                                if wasEditing
                                    then clearTemplateForm w.templateModal
                                    else w.templateModal
                        in  w
                                { templates     = nextList
                                , quickPalette  = w.quickPalette { recentCmdKeys = removeMruItem (PalKeyTemplateCreate deletedId) w.quickPalette.recentCmdKeys }
                                , templateModal = baseModal
                                    { tplDeletingId      = Nothing
                                    , tplConfirmDeleteId = Nothing
                                    , tplPreviewId       = if baseModal.tplPreviewId == Just deletedId then Nothing else baseModal.tplPreviewId
                                    , tplServerLoaded    = True
                                    }
                                }
                    )
                persistCachedTemplates env
            Left err ->
                modifyWorkspaceM $ \ w -> w
                    { templateModal = w.templateModal
                        { tplDeletingId      = Nothing
                        , tplConfirmDeleteId = Nothing
                        , tplFormError       = Just (formatApiClientError env.messages err)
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
                                { tplPendingCreateReq = Just createReq
                                , tplCreateTitleInput = ""
                                }
                            }
                        )
                    withAuthedApi env (\ api -> DocumentsAct . DocumentCreated authSeq <$> createDocument api session.csrfToken createReq)
                _ -> do
                    modifyWorkspaceM $ \ w -> w
                        { templateModal = w.templateModal
                            { tplPendingCreateReq = Just createReq
                            , tplCreateTitleInput = ""
                            }
                        }
                    createLocalOfflineDocumentFromRequest env createReq

validateTemplateForm :: TemplateModalState -> Either ValidationError UpsertTemplateRequest
validateTemplateForm tm = do
    validName   <- mkTemplateName tm.tplNameInput
    validTitle  <- mkTemplateTitlePattern tm.tplTitleInput
    validBody   <- mkTemplateBody tm.tplBodyInput
    validFolder <- parseFolderInput tm.tplFolderInput
    validTags   <- parseTagsInput tm.tplTagsInput
    Right UpsertTemplateRequest
        { reqTplName          = validName
        , reqTplTitleTemplate = validTitle
        , reqTplBodyTemplate  = validBody
        , reqTplFormat        = tm.tplFormatInput
        , reqTplFolder        = validFolder
        , reqTplTags          = validTags
        }

clearTemplateForm :: TemplateModalState -> TemplateModalState
clearTemplateForm tm = tm
    { tplEditingId   = Nothing
    , tplNameInput   = ""
    , tplTitleInput  = ""
    , tplBodyInput   = ""
    , tplFormatInput = defaultDocumentFormat
    , tplFolderInput = ""
    , tplTagsInput   = ""
    , tplFormError   = Nothing
    }

sortTemplatesDesc :: [DocumentTemplate] -> [DocumentTemplate]
sortTemplatesDesc = sortOn (\ t -> (Down t.tplUpdatedAt, t.tplId))
