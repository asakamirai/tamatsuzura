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
    ( AuthState(..)
    , BulkOrganizeState(..)
    , ClientEnv(..)
    , ClientState(..)
    , EditorDraft(..)
    , FilterState(..)
    , PendingNavigation(..)
    , TemplateModalState(..)
    , currentAuthSession
    , currentUserProfile
    , BulkTrashState(..)
    , WritingStatsState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( hasBlockingModalOpen
    , isCurrentDocumentDirty
    , isSwrPending
    , parseFolderInput
    , parseTagsInput
    , resetQuickSwitcherSearchState
    , setAutoDismissNotice
    , formatTagsInput
    )
import           TamaTsuzura.Client.Update.Core
    ( createLocalOfflineDocumentFromRequest
    , guardAuthResponse
    , loadUserTemplatesFromServer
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
        when (isJust (currentUserProfile st)
                && not st.isLoggingOut
                && not (isSwrPending st)
                && (st.templateModal.tplModalOpen || not (hasBlockingModalOpen st))) $ do
            let authSeq :: SessionSeq
                authSeq = st.authSessionSeq
            modify $ \ s -> (resetQuickSwitcherSearchState s)
                { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                    { commandPaletteOpen  = False
                    , commandPaletteQuery = ""
                    , paletteActiveIndex  = 0
                    }
                , exportModalOpen     = False
                , settingsModalTab    = Nothing
                , headerMenuOpen      = False
                , listBottomMenuOpen  = False
                , toolbarMenuOpen     = False
                , openDocRowMenuId    = Nothing
                , writingStats = (resetQuickSwitcherSearchState s).writingStats { statsPopoverOpen    = False }
                , templateModal       = s.templateModal
                    { tplModalOpen       = True
                    , tplConfirmDeleteId = Nothing
                    , tplFormError       = Nothing
                    }
                }
            io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
            when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $
                loadUserTemplatesFromServer env
    TplActCloseModal -> do
        st <- get
        when (not st.templateModal.tplSaving && isNothing st.templateModal.tplDeletingId) $
            modify $ \ s -> s
                { templateModal = s.templateModal
                    { tplModalOpen       = False
                    , tplConfirmDeleteId = Nothing
                    , tplFormError       = Nothing
                    }
                }
    TplActReload -> do
        st <- get
        let authSeq :: SessionSeq
            authSeq = st.authSessionSeq
        io (TemplateAct . TemplatePreviewTimeLoaded authSeq <$> env.getCurrentUtcTime)
        when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $
            loadUserTemplatesFromServer env
    TplActUpdateCreateTitle txt ->
        modify $ \ s -> s
            { templateModal = s.templateModal { tplCreateTitleInput = txt }
            }
    TplActTogglePreview tid -> do
        st <- get
        let nextPreview :: Maybe TemplateId
            nextPreview =
                if st.templateModal.tplPreviewId == Just tid
                    then Nothing
                    else Just tid
        modify $ \ s -> s
            { templateModal = s.templateModal { tplPreviewId = nextPreview }
            }
        when (isJust nextPreview) $
            io (TemplateAct . TemplatePreviewTimeLoaded st.authSessionSeq <$> env.getCurrentUtcTime)
    TplActRequestCreateDoc tid -> do
        st <- get
        let isBusy :: Bool
            isBusy =
                isNothing (currentUserProfile st)
                    || isSwrPending st
                    || st.isCreatingDocument
                    || st.isImportingDocument
                    || isJust st.duplicatingDocId
                    || st.bulkOrganize.isMutating
                    || st.bulkTrash.isBulkTrashMutating
                    || st.templateModal.tplSaving
                    || isJust st.templateModal.tplDeletingId
        unless isBusy $
            case find (\ t -> t.tplId == tid) st.templates of
                Nothing ->
                    modify $ \ s -> s
                        { templateModal = s.templateModal
                            { tplFormError = Just env.messages.templateUi.errTemplateNotFoundLocal
                            }
                        }
                Just tpl -> do
                    let fromPalette :: Bool
                        fromPalette = st.quickPalette.commandPaletteOpen

                        customTitle :: Text
                        customTitle =
                            if fromPalette
                                then ""
                                else st.templateModal.tplCreateTitleInput

                        nextRecent :: [PaletteCommandKey]
                        nextRecent =
                            if fromPalette
                                then recordMruItem maxRecentCommands (PalKeyTemplateCreate tid) st.quickPalette.recentCmdKeys
                                else st.quickPalette.recentCmdKeys
                    modify $ \ s -> (if fromPalette then resetQuickSwitcherSearchState s else s)
                        { quickPalette = (if fromPalette then resetQuickSwitcherSearchState s else s).quickPalette
                            { commandPaletteOpen  = False
                            , commandPaletteQuery = ""
                            , paletteActiveIndex  = 0
                            , recentCmdKeys       = nextRecent
                            }
                        , templateModal       = s.templateModal
                            { tplModalOpen       = False
                            , tplConfirmDeleteId = Nothing
                            , tplFormError       = Nothing
                            }
                        }
                    if isCurrentDocumentDirty st
                        then modify (\ s -> s { pendingNavigation = Just (NavCreateFromTemplate tpl customTitle) })
                        else executeNavigation env (NavCreateFromTemplate tpl customTitle)
    TplActStartCreate ->
        modify $ \ s -> s
            { templateModal = clearTemplateForm s.templateModal
            }
    TplActStartEdit tid -> do
        st <- get
        case find (\ t -> t.tplId == tid) st.templates of
            Nothing -> pure ()
            Just tpl ->
                modify $ \ s -> s
                    { templateModal = s.templateModal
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
        case st.selectedDocument of
            Nothing -> pure ()
            Just _ ->
                let suggestedName :: Text
                    suggestedName
                        | not (Txt.null (Txt.strip st.templateModal.tplNameInput)) = st.templateModal.tplNameInput
                        | not (Txt.null (Txt.strip st.draft.titleInput))           = Txt.take maxTemplateNameLength (Txt.strip st.draft.titleInput)
                        | otherwise                                                = ""
                in  modify $ \ s -> setAutoDismissNotice env.messages.templateUi.noticeFilledFromCurrentDoc s
                        { templateModal = s.templateModal
                            { tplNameInput   = suggestedName
                            , tplTitleInput  = s.draft.titleInput
                            , tplBodyInput   = toText s.draft.body
                            , tplFormatInput = s.draft.format
                            , tplFolderInput = s.draft.folderInput
                            , tplTagsInput   = s.draft.tagsInput
                            , tplFormError   = Nothing
                            }
                        }
    TplActUpdateName txt ->
        modify (\ s -> s { templateModal = s.templateModal { tplNameInput = txt, tplFormError = Nothing } })
    TplActUpdateTitlePattern txt ->
        modify (\ s -> s { templateModal = s.templateModal { tplTitleInput = txt, tplFormError = Nothing } })
    TplActUpdateBodyPattern txt ->
        modify (\ s -> s { templateModal = s.templateModal { tplBodyInput = txt, tplFormError = Nothing } })
    TplActUpdateFormat fmt ->
        modify (\ s -> s { templateModal = s.templateModal { tplFormatInput = fmt, tplFormError = Nothing } })
    TplActUpdateFolder txt ->
        modify (\ s -> s { templateModal = s.templateModal { tplFolderInput = txt, tplFormError = Nothing } })
    TplActUpdateTags txt ->
        modify (\ s -> s { templateModal = s.templateModal { tplTagsInput = txt, tplFormError = Nothing } })
    TplActSubmitForm -> do
        st <- get
        when (not st.templateModal.tplSaving && isNothing st.templateModal.tplDeletingId && not (isSwrPending st)) $
            case currentAuthSession st of
                Just session | st.networkStatus == NetworkOnline ->
                    case validateTemplateForm st.templateModal of
                        Left vErr ->
                            modify $ \ s -> s
                                { templateModal = s.templateModal
                                    { tplFormError = Just (formatValidationError env.messages vErr)
                                    }
                                }
                        Right upsertReq -> do
                            let authSeq :: SessionSeq
                                authSeq = st.authSessionSeq
                            modify $ \ s -> s
                                { templateModal = s.templateModal
                                    { tplSaving    = True
                                    , tplFormError = Nothing
                                    }
                                }
                            case st.templateModal.tplEditingId of
                                Nothing ->
                                    withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq False <$> createTemplate api session.csrfToken upsertReq)
                                Just editId ->
                                    withAuthedApi env (\ api -> TemplateAct . TemplateSaved authSeq True <$> updateTemplate api session.csrfToken editId upsertReq)
                _ ->
                    modify $ \ s -> s
                        { templateModal = s.templateModal
                            { tplFormError = Just env.messages.templateUi.errTemplateRequiresOnline
                            }
                        }
    TplActRequestDelete tid -> do
        st <- get
        when (not st.templateModal.tplSaving && isNothing st.templateModal.tplDeletingId) $
            if st.networkStatus == NetworkOnline && isJust (currentAuthSession st)
                then modify (\ s -> s { templateModal = s.templateModal { tplConfirmDeleteId = Just tid, tplFormError = Nothing } })
                else modify (\ s -> s { templateModal = s.templateModal { tplFormError = Just env.messages.templateUi.errTemplateRequiresOnline } })
    TplActCancelDelete ->
        modify (\ s -> s { templateModal = s.templateModal { tplConfirmDeleteId = Nothing } })
    TplActConfirmDelete tid -> do
        st <- get
        when (not st.templateModal.tplSaving && isNothing st.templateModal.tplDeletingId && not (isSwrPending st)) $
            case currentAuthSession st of
                Just session | st.networkStatus == NetworkOnline -> do
                    let authSeq :: SessionSeq
                        authSeq = st.authSessionSeq
                    modify $ \ s -> s
                        { templateModal = s.templateModal
                            { tplDeletingId      = Just tid
                            , tplConfirmDeleteId = Nothing
                            , tplFormError       = Nothing
                            }
                        }
                    withAuthedApi env (\ api -> TemplateAct . TemplateDeleted authSeq tid <$> deleteTemplate api session.csrfToken tid)
                _ ->
                    modify $ \ s -> s
                        { templateModal = s.templateModal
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
    when (authSeq == st.authSessionSeq) $
        modify (\ s -> s { templateModal = s.templateModal { tplPreviewNow = Just now } })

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
        when (reqSeq == st.templateModal.tplRequestSeq) $ case eRes of
            Right res -> do
                modify $ \ s -> s
                    { templates     = sortTemplatesDesc res.tplItems
                    , templateModal = s.templateModal
                        { tplServerLoaded = True
                        , tplLoading      = False
                        }
                    }
                persistCachedTemplates env
            Left err ->
                modify $ \ s -> s
                    { templateModal = s.templateModal
                        { tplLoading   = False
                        , tplFormError =
                            if s.templateModal.tplModalOpen
                                then Just (formatApiClientError env.messages err)
                                else s.templateModal.tplFormError
                        }
                    }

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
                modify $ \ s ->
                    let nextList :: [DocumentTemplate]
                        nextList = sortTemplatesDesc (savedTpl : filter (\ t -> t.tplId /= savedTpl.tplId) s.templates)
                    in  setAutoDismissNotice noticeTxt s
                            { templates     = nextList
                            , templateModal = (clearTemplateForm s.templateModal)
                                { tplSaving       = False
                                , tplServerLoaded = True
                                }
                            }
                persistCachedTemplates env
            Left err ->
                modify $ \ s -> s
                    { templateModal = s.templateModal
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
                modify $ \ s ->
                    let nextList :: [DocumentTemplate]
                        nextList = filter (\ t -> t.tplId /= deletedId) s.templates

                        wasEditing :: Bool
                        wasEditing = s.templateModal.tplEditingId == Just deletedId

                        baseModal :: TemplateModalState
                        baseModal =
                            if wasEditing
                                then clearTemplateForm s.templateModal
                                else s.templateModal
                    in  setAutoDismissNotice env.messages.templateUi.noticeTemplateDeleted s
                            { templates     = nextList
                            , quickPalette = s.quickPalette { recentCmdKeys = removeMruItem (PalKeyTemplateCreate deletedId) s.quickPalette.recentCmdKeys }
                            , templateModal = baseModal
                                { tplDeletingId      = Nothing
                                , tplConfirmDeleteId = Nothing
                                , tplPreviewId       = if baseModal.tplPreviewId == Just deletedId then Nothing else baseModal.tplPreviewId
                                , tplServerLoaded    = True
                                }
                            }
                persistCachedTemplates env
            Left err ->
                modify $ \ s -> s
                    { templateModal = s.templateModal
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
    when (authSeq == st.authSessionSeq && not (isSwrPending st) && not st.isCreatingDocument && not st.isImportingDocument) $
        case st.authState of
            AuthAuthenticated session
                | st.networkStatus == NetworkOnline -> do
                    let fromTrash :: Bool
                        fromTrash = st.filterState.status == StatusTrashed
                    modify $ \ s -> s
                        { isCreatingDocument           = True
                        , pendingListReloadAfterCreate = fromTrash
                        , savedSearch = s.savedSearch { pendingSearchJump            = Nothing }
                        , bulkOrganize                 = s.bulkOrganize { pendingCreateFolder = Nothing }
                        , templateModal                = s.templateModal
                            { tplPendingCreateReq = Just createReq
                            , tplCreateTitleInput = ""
                            }
                        , lastError                    = Nothing
                        , statusNotice                 = Nothing
                        }
                    withAuthedApi env (\ api -> DocumentsAct . DocumentCreated authSeq <$> createDocument api session.csrfToken createReq)
                | otherwise -> do
                    modify $ \ s -> s
                        { templateModal = s.templateModal
                            { tplPendingCreateReq = Just createReq
                            , tplCreateTitleInput = ""
                            }
                        }
                    createLocalOfflineDocumentFromRequest env createReq
            AuthOfflineCached{} -> do
                modify $ \ s -> s
                    { templateModal = s.templateModal
                        { tplPendingCreateReq = Just createReq
                        , tplCreateTitleInput = ""
                        }
                    }
                createLocalOfflineDocumentFromRequest env createReq
            _ -> pure ()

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
