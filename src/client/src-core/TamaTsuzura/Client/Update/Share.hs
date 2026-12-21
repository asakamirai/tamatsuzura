{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Share
    ( handleShareAction
    ) where

import           Control.Monad                   (when)
import           Control.Monad.State.Class       (get)
import           Data.Maybe                      (isJust)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime, addUTCTime)
import           Miso                            (Effect, io, modify)
import           TamaTsuzura.Client.Action       (ClientAction(..), ShareAction(..))
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , deleteDocumentShare
    , getDocumentShare
    , isUnauthorizedError
    , unlockPublicSharedDocument
    , upsertDocumentShare
    )
import           TamaTsuzura.Client.FileTransfer (FileTransferClient(..))
import           TamaTsuzura.Client.I18n
    ( ShareUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
    )
import           TamaTsuzura.Client.Ids
    ( PublicShareFetchTag
    , ReqSeq
    , SessionSeq
    , ShareFetchTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , PreviewWritingDirection(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    , buildShareAbsoluteUrl
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveModal(..)
    , ClientEnv(..)
    , ClientState(..)
    , DeviceState(..)
    , DocumentShareModalState(..)
    , PriorSessionAuth(..)
    , PublicPasscodeGate(..)
    , PublicSharePhase(..)
    , PublicShareViewState(..)
    , SecretText(..)
    , SessionState(..)
    , ShareExpiryPreset(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WsEditorState(..)
    , WorkspaceState(..)
    , advanceResetCountersFrom
    , authModeSession
    , closeDocumentShareModal
    , closeOverflowMenusOnly
    , emptyPublicPasscodeGate
    , isSecretEmpty
    , isShareModalOpen
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , publicShareViewMaybe
    , workspaceMaybe
    , workspaceWithMode
    , RoutingState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( hasBlockingModalOpen
    , isSwrPending
    , resetWorkspaceForAuthenticated
    , resetWorkspaceForOfflineCached
    , setAutoDismissNotice
    )
import           TamaTsuzura.Client.Update.Core
    ( enterPublicShareRoute
    , guardAuthResponse
    , modifyWorkspaceM
    , syncBrowserUrl
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.Nav
    ( loadAuthenticatedWorkspace
    , loadOfflineWorkspace
    , triggerSessionBootstrap
    )
import           TamaTsuzura.Common.Api          (ApiError(..), ApiErrorCode(..), ApiErrorReason(..))
import           TamaTsuzura.Common.Auth         (AuthSessionResponse(..))
import           TamaTsuzura.Common.Document     (DocumentId, isTrashed)
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocumentResponse(..)
    , SharePasscode
    , SharePasscodeUpdate(..)
    , ShareToken
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , mkSharePasscode
    , validateNewSharePasscode
    , validatedSharePasscode
    )
import           TamaTsuzura.Common.Text         (ToText(..))

-- | 公開共有リンク管理モーダルおよび公開閲覧ビューの全 'ShareAction' を処理する。
handleShareAction :: ClientEnv -> ShareAction -> Effect () () ClientState ClientAction
handleShareAction env act = case act of
    ShareOpenModal -> handleOpenShareModal env
    ShareCloseModal -> handleCloseShareModal
    ShareOriginLoaded authSeq seqNo originTxt -> do
        st <- get
        when (st.device.authSessionSeq == authSeq) $
            modifyWorkspaceM $ \ ws ->
                if ws.ui.activeModal == Just ModalShare && ws.transfer.shareModal.fetchSeq == seqNo
                    then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { originUrl = originTxt } } }
                    else ws
    ShareStatusLoaded authSeq seqNo docId eRes ->
        handleShareStatusLoaded env authSeq seqNo docId eRes
    ShareSelectExpiry preset ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting
                then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { expiryPreset = preset, modalError = Nothing, copiedNotice = False } } }
                else ws
    ShareInputPasscode raw ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting
                then ws
                    { transfer = ws.transfer
                        { shareModal = ws.transfer.shareModal
                        { passcodeInput = raw
                        , clearPasscode = isSecretEmpty raw && ws.transfer.shareModal.clearPasscode
                        , modalError    = Nothing
                        }
                        }
                    }
                else ws
    ShareTogglePasscodeVisibility ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare
                then
                    let sm :: DocumentShareModalState
                        sm = ws.transfer.shareModal
                    in  ws
                        { transfer = ws.transfer
                            { shareModal = DocumentShareModalState
                                { docId         = sm.docId
                                , docTitle      = sm.docTitle
                                , fetchSeq      = sm.fetchSeq
                                , loading       = sm.loading
                                , submitting    = sm.submitting
                                , status        = sm.status
                                , originUrl     = sm.originUrl
                                , expiryPreset  = sm.expiryPreset
                                , passcodeInput = sm.passcodeInput
                                , showPasscode  = not sm.showPasscode
                                , clearPasscode = sm.clearPasscode
                                , confirmRotate = sm.confirmRotate
                                , confirmStop   = sm.confirmStop
                                , modalError    = sm.modalError
                                , copiedNotice  = sm.copiedNotice
                                }
                            }
                        }
                else ws
    ShareToggleClearPasscode flag ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting
                then ws
                    { transfer = ws.transfer
                        { shareModal = ws.transfer.shareModal
                        { clearPasscode = flag
                        , passcodeInput = if flag then "" else ws.transfer.shareModal.passcodeInput
                        , modalError    = Nothing
                        }
                        }
                    }
                else ws
    ShareSubmit ->
        submitShareMutation env False
    ShareRequestRotate ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting && not ws.transfer.shareModal.loading
                then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { confirmRotate = True, confirmStop = False, modalError = Nothing } } }
                else ws
    ShareCancelRotate ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare
                then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { confirmRotate = False } } }
                else ws
    ShareConfirmRotate ->
        submitShareMutation env True
    ShareSaved authSeq seqNo docId wasRotate eRes ->
        handleShareSaved env authSeq seqNo docId wasRotate eRes
    ShareRequestStop ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting && not ws.transfer.shareModal.loading
                then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { confirmStop = True, confirmRotate = False, modalError = Nothing } } }
                else ws
    ShareCancelStop ->
        modifyWorkspaceM $ \ ws ->
            if ws.ui.activeModal == Just ModalShare
                then ws { transfer = ws.transfer { shareModal = ws.transfer.shareModal { confirmStop = False } } }
                else ws
    ShareConfirmStop ->
        handleConfirmStopShare env
    ShareDeleted authSeq seqNo docId eRes ->
        handleShareDeleted env authSeq seqNo docId eRes
    ShareCopyUrl ->
        handleCopyShareUrl env
    ShareUrlCopied authSeq seqNo eRes ->
        handleShareUrlCopied env authSeq seqNo eRes
    SharePublicLoaded seqNo tok eRes ->
        handlePublicLoaded env seqNo tok eRes
    SharePublicInputPasscode raw ->
        modifyPublicShare $ \ pv -> case pv.phase of
            PublicSharePasscodeLocked gate | not gate.isUnlocking ->
                pv { phase = PublicSharePasscodeLocked gate { passcodeInput = raw, unlockError = Nothing } }
            _ -> pv
    SharePublicTogglePasscodeVisibility ->
        modifyPublicShare $ \ pv -> case pv.phase of
            PublicSharePasscodeLocked gate ->
                pv
                    { phase = PublicSharePasscodeLocked PublicPasscodeGate
                        { expiresAt     = gate.expiresAt
                        , passcodeInput = gate.passcodeInput
                        , showPasscode  = not gate.showPasscode
                        , isUnlocking   = gate.isUnlocking
                        , unlockError   = gate.unlockError
                        }
                    }
            _ -> pv
    SharePublicSubmitUnlock ->
        handlePublicSubmitUnlock env
    SharePublicUnlocked seqNo tok eRes ->
        handlePublicUnlocked env seqNo tok eRes
    SharePublicToggleWritingDirection ->
        modifyPublicShare $ \ pv ->
            let nextDir :: PreviewWritingDirection
                nextDir = case pv.writingDirection of
                    WritingHorizontal -> WritingVertical
                    WritingVertical   -> WritingHorizontal
            in  pv { writingDirection = nextDir }
    SharePublicRetry -> do
        st <- get
        case publicShareViewMaybe st of
            Just pv | Just tok <- pv.token, pv.phase /= PublicShareLoading ->
                enterPublicShareRoute env tok
            _ -> pure ()
    SharePublicExit ->
        handlePublicExit env

handleOpenShareModal :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenShareModal env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | not ws.ui.isLoggingOut && not (isSwrPending st) && (not (hasBlockingModalOpen st) || isShareModalOpen st) ->
                case ws.editor.activeEditor of
                    Nothing -> pure ()
                    Just ed
                        | isTrashed ed.selectedDoc ->
                            modify (modifyDevice (\ d -> d { lastError = Just env.messages.shareUi.errShareTrashedDocument }) . closeOverflowMenusOnly)
                        | isLocalDocumentId ed.selectedDoc.id || st.device.networkStatus /= NetworkOnline ->
                            modify (modifyDevice (\ d -> d { lastError = Just env.messages.shareUi.errShareRequiresOnline }) . closeOverflowMenusOnly)
                        | otherwise ->
                            case authModeSession mode of
                                Nothing ->
                                    modify (modifyDevice (\ d -> d { lastError = Just env.messages.shareUi.errShareRequiresOnline }) . closeOverflowMenusOnly)
                                Just _ -> do
                                    let doc = ed.selectedDoc
                                        nextSeq :: ReqSeq ShareFetchTag
                                        nextSeq = nextReqSeq ws.transfer.shareModal.fetchSeq

                                        authSeq :: SessionSeq
                                        authSeq = st.device.authSessionSeq
                                    modify $ \ s ->
                                        modifyWorkspaceWithDevice
                                            (\ d w ->
                                                ( d { lastError = Nothing }
                                                , w
                                                    { ui       = w.ui { activeModal = Just ModalShare }
                                                    , transfer = w.transfer
                                                        { shareModal = DocumentShareModalState
                                                        { docId               = Just doc.id
                                                        , docTitle            = toText doc.title
                                                        , fetchSeq            = nextSeq
                                                        , loading             = True
                                                        , submitting          = False
                                                        , status              = Nothing
                                                        , originUrl           = w.transfer.shareModal.originUrl
                                                        , expiryPreset        = ShareExpiryNever
                                                        , passcodeInput       = ""
                                                        , showPasscode        = False
                                                        , clearPasscode       = False
                                                        , confirmRotate       = False
                                                        , confirmStop         = False
                                                        , modalError          = Nothing
                                                        , copiedNotice        = False
                                                        }
                                                        }
                                                    }
                                                )
                                            )
                                            (closeOverflowMenusOnly s)
                                    io (ShareAct . ShareOriginLoaded authSeq nextSeq <$> env.readLocationOrigin)
                                    withAuthedApi env (\ api -> ShareAct . ShareStatusLoaded authSeq nextSeq doc.id <$> getDocumentShare api doc.id)
        _ -> pure ()

handleCloseShareModal :: Effect () () ClientState ClientAction
handleCloseShareModal = do
    st <- get
    case workspaceMaybe st of
        Just ws | ws.ui.activeModal == Just ModalShare && not ws.transfer.shareModal.submitting ->
            modify closeDocumentShareModal
        _ -> pure ()

handleShareStatusLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ShareFetchTag
    -> DocumentId
    -> Either ApiClientError DocumentShareStatusResponse
    -> Effect () () ClientState ClientAction
handleShareStatusLoaded env authSeq seqNo docId eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        case workspaceMaybe st of
            Just ws | ws.ui.activeModal == Just ModalShare && ws.transfer.shareModal.fetchSeq == seqNo && ws.transfer.shareModal.docId == Just docId ->
                case eRes of
                    Right statusRes ->
                        modifyWorkspaceM $ \ w -> w
                            { transfer = w.transfer
                                { shareModal = w.transfer.shareModal
                                { loading      = False
                                , status       = Just statusRes
                                , expiryPreset = defaultPresetForStatus statusRes
                                , modalError   = Nothing
                                }
                                }
                            }
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { transfer = w.transfer
                                { shareModal = w.transfer.shareModal
                                { loading    = False
                                , modalError = Just (formatApiClientError env.messages err)
                                }
                                }
                            }
            _ -> pure ()

submitShareMutation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
submitShareMutation env doRotate = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) ->
            let sm :: DocumentShareModalState
                sm = ws.transfer.shareModal
            in  when (ws.ui.activeModal == Just ModalShare && not sm.loading && not sm.submitting && not (isSwrPending st)) $
                    case (authModeSession mode, sm.docId) of
                        (Just session, Just docId)
                            | st.device.networkStatus /= NetworkOnline ->
                                modifyWorkspaceM (\ w -> w { transfer = w.transfer { shareModal = w.transfer.shareModal { modalError = Just env.messages.shareUi.errShareRequiresOnline, confirmRotate = False } } })
                            | otherwise ->
                                case parseOptionalNewPasscode sm.passcodeInput.unWrap of
                                    Left errMsg ->
                                        modifyWorkspaceM (\ w -> w { transfer = w.transfer { shareModal = w.transfer.shareModal { modalError = Just errMsg, confirmRotate = False } } })
                                    Right mPasscode -> do
                                        let authSeq :: SessionSeq
                                            authSeq = st.device.authSessionSeq

                                            reqSeq :: ReqSeq ShareFetchTag
                                            reqSeq = sm.fetchSeq

                                            existingExpires :: Maybe UTCTime
                                            existingExpires = sm.status >>= (.share) >>= (.expiresAt)

                                            chosenPreset :: ShareExpiryPreset
                                            chosenPreset = sm.expiryPreset

                                            passcodeUpd :: SharePasscodeUpdate SharePasscode
                                            passcodeUpd = case mPasscode of
                                                Just pc -> SetPasscode pc
                                                Nothing -> if sm.clearPasscode then ClearPasscode else KeepPasscode
                                        modifyWorkspaceM $ \ w -> w
                                            { transfer = w.transfer
                                                { shareModal = w.transfer.shareModal
                                                { submitting    = True
                                                , showPasscode  = False
                                                , confirmRotate = False
                                                , confirmStop   = False
                                                , modalError    = Nothing
                                                , copiedNotice  = False
                                                }
                                                }
                                            }
                                        withAuthedApi env $ \ api -> do
                                            now <- env.getCurrentUtcTime
                                            let resolvedExp :: Maybe UTCTime
                                                resolvedExp = resolveExpiryPreset now existingExpires chosenPreset

                                                req :: UpsertDocumentShareRequest
                                                req = UpsertDocumentShareRequest
                                                    { expiresAt      = resolvedExp
                                                    , passcodeUpdate = passcodeUpd
                                                    , rotateToken    = doRotate
                                                    }
                                            ShareAct . ShareSaved authSeq reqSeq docId doRotate <$> upsertDocumentShare api session.csrfToken docId req
                        _ -> pure ()
        Nothing -> pure ()
  where
    parseOptionalNewPasscode :: Text -> Either Text (Maybe SharePasscode)
    parseOptionalNewPasscode raw
        | Txt.null raw = Right Nothing
        | otherwise    = case mkSharePasscode raw >>= validateNewSharePasscode of
            Left vErr -> Left (formatValidationError env.messages vErr)
            Right pc  -> Right (Just (validatedSharePasscode pc))

handleShareSaved ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ShareFetchTag
    -> DocumentId
    -> Bool
    -> Either ApiClientError DocumentShareStatusResponse
    -> Effect () () ClientState ClientAction
handleShareSaved env authSeq seqNo docId wasRotate eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        case workspaceMaybe st of
            Just ws | ws.ui.activeModal == Just ModalShare && ws.transfer.shareModal.fetchSeq == seqNo && ws.transfer.shareModal.docId == Just docId ->
                case eRes of
                    Right statusRes -> do
                        let hadPrevious :: Bool
                            hadPrevious = isJust (ws.transfer.shareModal.status >>= (.share))

                            noticeMsg :: Text
                            noticeMsg
                                | wasRotate   = env.messages.shareUi.noticeShareRotated
                                | hadPrevious = env.messages.shareUi.noticeShareUpdated
                                | otherwise   = env.messages.shareUi.noticeShareCreated
                        modify $ \ s ->
                            setAutoDismissNotice noticeMsg
                                $ modifyWorkspace
                                    (\ w -> w
                                        { transfer = w.transfer
                                            { shareModal = w.transfer.shareModal
                                            { submitting    = False
                                            , status        = Just statusRes
                                            , expiryPreset  = defaultPresetForStatus statusRes
                                            , passcodeInput = ""
                                            , showPasscode  = False
                                            , clearPasscode = False
                                            , confirmRotate = False
                                            , confirmStop   = False
                                            , modalError    = Nothing
                                            , copiedNotice  = False
                                            }
                                            }
                                        }
                                    )
                                    s
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { transfer = w.transfer
                                { shareModal = w.transfer.shareModal
                                { submitting    = False
                                , confirmRotate = False
                                , modalError    = Just (formatShareMutationError env.messages err)
                                }
                                }
                            }
            _ -> pure ()

handleConfirmStopShare :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmStopShare env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) ->
            let sm :: DocumentShareModalState
                sm = ws.transfer.shareModal
            in  when (ws.ui.activeModal == Just ModalShare && not sm.loading && not sm.submitting && not (isSwrPending st)) $
                    case (authModeSession mode, sm.docId) of
                        (Just session, Just docId)
                            | st.device.networkStatus /= NetworkOnline ->
                                modifyWorkspaceM (\ w -> w { transfer = w.transfer { shareModal = w.transfer.shareModal { modalError = Just env.messages.shareUi.errShareRequiresOnline, confirmStop = False } } })
                            | otherwise -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq

                                    reqSeq :: ReqSeq ShareFetchTag
                                    reqSeq = sm.fetchSeq
                                modifyWorkspaceM $ \ w -> w
                                    { transfer = w.transfer
                                        { shareModal = w.transfer.shareModal
                                        { submitting    = True
                                        , confirmRotate = False
                                        , confirmStop   = False
                                        , modalError    = Nothing
                                        , copiedNotice  = False
                                        }
                                        }
                                    }
                                withAuthedApi env (\ api -> ShareAct . ShareDeleted authSeq reqSeq docId <$> deleteDocumentShare api session.csrfToken docId)
                        _ -> pure ()
        Nothing -> pure ()

handleShareDeleted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ShareFetchTag
    -> DocumentId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleShareDeleted env authSeq seqNo docId eRes =
    guardAuthResponse env authSeq eRes $ do
        st <- get
        case workspaceMaybe st of
            Just ws | ws.ui.activeModal == Just ModalShare && ws.transfer.shareModal.fetchSeq == seqNo && ws.transfer.shareModal.docId == Just docId ->
                case eRes of
                    Right () ->
                        modify $ \ s ->
                            setAutoDismissNotice env.messages.shareUi.noticeShareStopped
                                $ modifyWorkspace
                                    (\ w -> w
                                        { transfer = w.transfer
                                            { shareModal = w.transfer.shareModal
                                            { submitting    = False
                                            , status        = Just ShareNotShared
                                            , expiryPreset  = ShareExpiryNever
                                            , passcodeInput = ""
                                            , showPasscode  = False
                                            , clearPasscode = False
                                            , confirmRotate = False
                                            , confirmStop   = False
                                            , modalError    = Nothing
                                            , copiedNotice  = False
                                            }
                                            }
                                        }
                                    )
                                    s
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { transfer = w.transfer
                                { shareModal = w.transfer.shareModal
                                { submitting  = False
                                , confirmStop = False
                                , modalError  = Just (formatApiClientError env.messages err)
                                }
                                }
                            }
            _ -> pure ()

handleCopyShareUrl :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyShareUrl env = do
    st <- get
    case workspaceMaybe st of
        Just ws | ws.ui.activeModal == Just ModalShare, Just info <- ws.transfer.shareModal.status >>= (.share) -> do
            let fullUrl :: Text
                fullUrl = buildShareAbsoluteUrl ws.transfer.shareModal.originUrl st.device.routing.appBasePath info.token
            io (ShareAct . ShareUrlCopied st.device.authSessionSeq ws.transfer.shareModal.fetchSeq <$> env.fileTransfer.copyText fullUrl)
        _ -> pure ()

handleShareUrlCopied :: ClientEnv -> SessionSeq -> ReqSeq ShareFetchTag -> Either Text () -> Effect () () ClientState ClientAction
handleShareUrlCopied env authSeq seqNo eRes = do
    st <- get
    when (st.device.authSessionSeq == authSeq) $ case workspaceMaybe st of
        Just ws | ws.ui.activeModal == Just ModalShare && ws.transfer.shareModal.fetchSeq == seqNo -> case eRes of
            Right () ->
                modify $ \ s ->
                    setAutoDismissNotice env.messages.shareUi.noticeShareUrlCopied
                        $ modifyWorkspace (\ w -> w { transfer = w.transfer { shareModal = w.transfer.shareModal { copiedNotice = True, modalError = Nothing } } }) s
            Left _ ->
                modifyWorkspaceM $ \ w -> w
                    { transfer = w.transfer
                        { shareModal = w.transfer.shareModal
                        { copiedNotice = False
                        , modalError   = Just env.messages.shareUi.errShareCopyFailed
                        }
                        }
                    }
        _ -> pure ()

handlePublicLoaded ::
       ClientEnv
    -> ReqSeq PublicShareFetchTag
    -> ShareToken
    -> Either ApiClientError PublicSharedDocumentResponse
    -> Effect () () ClientState ClientAction
handlePublicLoaded env seqNo tok eRes =
    modifyPublicShare $ \ pv ->
        if pv.fetchSeq /= seqNo || pv.token /= Just tok
            then pv
            else case eRes of
                Right res
                    | res.passcodeRequired ->
                        pv { phase = PublicSharePasscodeLocked (emptyPublicPasscodeGate res.expiresAt) }
                    | Just doc <- res.document ->
                        pv { phase = PublicShareReady doc }
                    | otherwise ->
                        pv { phase = PublicShareNotFound }
                Left err
                    | isNotFoundApiError err ->
                        pv { phase = PublicShareNotFound }
                    | otherwise ->
                        pv { phase = PublicShareError (formatApiClientError env.messages err) }

handlePublicSubmitUnlock :: ClientEnv -> Effect () () ClientState ClientAction
handlePublicSubmitUnlock env = do
    st <- get
    case publicShareViewMaybe st of
        Just pv
            | Just tok <- pv.token
            , PublicSharePasscodeLocked gate <- pv.phase
            , not gate.isUnlocking ->
                case mkSharePasscode gate.passcodeInput.unWrap of
                    Left vErr ->
                        modifyPublicShare $ \ cur -> case cur.phase of
                            PublicSharePasscodeLocked g ->
                                cur { phase = PublicSharePasscodeLocked g { unlockError = Just (formatValidationError env.messages vErr) } }
                            _ -> cur
                    Right pc -> do
                        let reqSeq :: ReqSeq PublicShareFetchTag
                            reqSeq = pv.fetchSeq
                        modifyPublicShare $ \ cur -> case cur.phase of
                            PublicSharePasscodeLocked g ->
                                cur { phase = PublicSharePasscodeLocked g { isUnlocking = True, showPasscode = False, unlockError = Nothing } }
                            _ -> cur
                        io (ShareAct . SharePublicUnlocked reqSeq tok <$> unlockPublicSharedDocument env.apiClient tok UnlockSharedDocumentRequest { passcode = pc })
        _ -> pure ()

handlePublicUnlocked ::
       ClientEnv
    -> ReqSeq PublicShareFetchTag
    -> ShareToken
    -> Either ApiClientError PublicSharedDocumentResponse
    -> Effect () () ClientState ClientAction
handlePublicUnlocked env seqNo tok eRes =
    modifyPublicShare $ \ pv ->
        if pv.fetchSeq /= seqNo || pv.token /= Just tok
            then pv
            else case eRes of
                Right res
                    | res.passcodeRequired ->
                        pv { phase = PublicSharePasscodeLocked (emptyPublicPasscodeGate res.expiresAt) }
                    | Just doc <- res.document ->
                        pv { phase = PublicShareReady doc }
                    | otherwise ->
                        pv { phase = PublicShareNotFound }
                Left err
                    | isNotFoundApiError err ->
                        pv { phase = PublicShareNotFound }
                    | PublicSharePasscodeLocked gate <- pv.phase ->
                        if isRateLimitedApiError err
                            then pv { phase = PublicSharePasscodeLocked gate { isUnlocking = False, unlockError = Just env.messages.errRateLimitedMessage } }
                            else if isUnauthorizedError err
                                then pv { phase = PublicSharePasscodeLocked gate { isUnlocking = False, passcodeInput = "", showPasscode = False, unlockError = Just env.messages.shareUi.publicInvalidPasscode } }
                                else pv { phase = PublicSharePasscodeLocked gate { isUnlocking = False, unlockError = Just (formatApiClientError env.messages err) } }
                    | otherwise -> pv

handlePublicExit :: ClientEnv -> Effect () () ClientState ClientAction
handlePublicExit env = do
    st <- get
    case st.session of
        SessionPublicShare _ prior _ -> do
            syncBrowserUrl env HistoryPush RouteHome
            case prior of
                PriorOnline session -> do
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { routing = d.routing
                                    { pendingDeepLinkDocId         = Nothing
                                    , suppressInitialDraftAutoOpen = False
                                    }
                                , lastError = Nothing
                                }
                            )
                            (resetWorkspaceForAuthenticated session Nothing s)
                    loadAuthenticatedWorkspace env
                PriorOffline profile -> do
                    modify $ \ s ->
                        modifyDevice
                            (\ d -> d
                                { routing = d.routing
                                    { pendingDeepLinkDocId         = Nothing
                                    , suppressInitialDraftAutoOpen = False
                                    }
                                , lastError = Nothing
                                }
                            )
                            (resetWorkspaceForOfflineCached profile Nothing s)
                    loadOfflineWorkspace env
                PriorBooting -> do
                    modify $ \ s -> ClientState
                        { device = s.device
                            { routing = s.device.routing
                                { pendingDeepLinkDocId         = Nothing
                                , suppressInitialDraftAutoOpen = False
                                }
                            , lastError     = Nothing
                            , resetCounters = advanceResetCountersFrom s
                            }
                        , session = SessionBooting
                        }
                    triggerSessionBootstrap env
                PriorUnauthenticated form ->
                    modify $ \ s -> ClientState
                        { device = s.device
                            { routing = s.device.routing
                                { pendingDeepLinkDocId         = Nothing
                                , suppressInitialDraftAutoOpen = False
                                }
                            , lastError     = Nothing
                            , resetCounters = advanceResetCountersFrom s
                            }
                        , session = SessionUnauthenticated form Nothing False
                        }
        _ -> pure ()

modifyPublicShare :: (PublicShareViewState -> PublicShareViewState) -> Effect () () ClientState ClientAction
modifyPublicShare fn =
    modify $ \ s -> case s.session of
        SessionPublicShare pv prior mTab -> s { session = SessionPublicShare (fn pv) prior mTab }
        _                                -> s

defaultPresetForStatus :: DocumentShareStatusResponse -> ShareExpiryPreset
defaultPresetForStatus res = case res.share of
    Just info | isJust info.expiresAt && not info.isExpired -> ShareExpiryKeep
    _                                                       -> ShareExpiryNever

resolveExpiryPreset :: UTCTime -> Maybe UTCTime -> ShareExpiryPreset -> Maybe UTCTime
resolveExpiryPreset now existingExp preset = case preset of
    ShareExpiryNever -> Nothing
    ShareExpiry24h   -> Just (addUTCTime 86400 now)
    ShareExpiry7d    -> Just (addUTCTime (7 * 86400) now)
    ShareExpiry30d   -> Just (addUTCTime (30 * 86400) now)
    ShareExpiryKeep  -> case existingExp of
        Just ts | ts > now -> Just ts
        _                  -> Nothing

formatShareMutationError :: UiMessages -> ApiClientError -> Text
formatShareMutationError msgs (ClientApiError status apiErr) =
    case apiErr.reason of
        Just ReasonDocumentInTrash ->
            msgs.shareUi.errShareTrashedDocument
        Nothing
            | (status == 409 || apiErr.code == ErrConflict) && apiErr.field == Just "deleted_at" ->
                msgs.shareUi.errShareTrashedDocument
        _ ->
            formatApiClientError msgs (ClientApiError status apiErr)
formatShareMutationError msgs err = formatApiClientError msgs err

isNotFoundApiError :: ApiClientError -> Bool
isNotFoundApiError (ClientApiError 404 _)                             = True
isNotFoundApiError (ClientApiError _ ApiError { code = ErrNotFound }) = True
isNotFoundApiError (ClientHttpError 404 _)                            = True
isNotFoundApiError _                                                  = False

isRateLimitedApiError :: ApiClientError -> Bool
isRateLimitedApiError (ClientApiError 429 _)                                = True
isRateLimitedApiError (ClientApiError _ ApiError { code = ErrRateLimited }) = True
isRateLimitedApiError (ClientHttpError 429 _)                               = True
isRateLimitedApiError _                                                     = False
