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
    ShareActOpenModal -> handleOpenShareModal env
    ShareActCloseModal -> handleCloseShareModal
    ShareActOriginLoaded authSeq seqNo originTxt -> do
        st <- get
        when (st.device.authSessionSeq == authSeq) $
            modifyWorkspaceM $ \ ws ->
                if ws.activeModal == Just ModalShare && ws.shareModal.shareFetchSeq == seqNo
                    then ws { shareModal = ws.shareModal { shareOriginUrl = originTxt } }
                    else ws
    ShareActStatusLoaded authSeq seqNo docId eRes ->
        handleShareStatusLoaded env authSeq seqNo docId eRes
    ShareActSelectExpiry preset ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting
                then ws { shareModal = ws.shareModal { shareExpiryPreset = preset, shareModalError = Nothing, shareCopiedNotice = False } }
                else ws
    ShareActInputPasscode raw ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting
                then ws
                    { shareModal = ws.shareModal
                        { sharePasscodeInput = raw
                        , shareClearPasscode = isSecretEmpty raw && ws.shareModal.shareClearPasscode
                        , shareModalError    = Nothing
                        }
                    }
                else ws
    ShareActTogglePasscodeVisibility ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare
                then ws { shareModal = ws.shareModal { shareShowPasscode = not ws.shareModal.shareShowPasscode } }
                else ws
    ShareActToggleClearPasscode flag ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting
                then ws
                    { shareModal = ws.shareModal
                        { shareClearPasscode = flag
                        , sharePasscodeInput = if flag then "" else ws.shareModal.sharePasscodeInput
                        , shareModalError    = Nothing
                        }
                    }
                else ws
    ShareActSubmit ->
        submitShareMutation env False
    ShareActRequestRotate ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting && not ws.shareModal.shareLoading
                then ws { shareModal = ws.shareModal { shareConfirmRotate = True, shareConfirmStop = False, shareModalError = Nothing } }
                else ws
    ShareActCancelRotate ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare
                then ws { shareModal = ws.shareModal { shareConfirmRotate = False } }
                else ws
    ShareActConfirmRotate ->
        submitShareMutation env True
    ShareActSaved authSeq seqNo docId wasRotate eRes ->
        handleShareSaved env authSeq seqNo docId wasRotate eRes
    ShareActRequestStop ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting && not ws.shareModal.shareLoading
                then ws { shareModal = ws.shareModal { shareConfirmStop = True, shareConfirmRotate = False, shareModalError = Nothing } }
                else ws
    ShareActCancelStop ->
        modifyWorkspaceM $ \ ws ->
            if ws.activeModal == Just ModalShare
                then ws { shareModal = ws.shareModal { shareConfirmStop = False } }
                else ws
    ShareActConfirmStop ->
        handleConfirmStopShare env
    ShareActDeleted authSeq seqNo docId eRes ->
        handleShareDeleted env authSeq seqNo docId eRes
    ShareActCopyUrl ->
        handleCopyShareUrl env
    ShareActUrlCopied authSeq seqNo eRes ->
        handleShareUrlCopied env authSeq seqNo eRes
    ShareActPublicLoaded seqNo tok eRes ->
        handlePublicLoaded env seqNo tok eRes
    ShareActPublicInputPasscode raw ->
        modifyPublicShare $ \ pv -> case pv.pubSharePhase of
            PublicSharePasscodeLocked gate | not gate.isUnlocking ->
                pv { pubSharePhase = PublicSharePasscodeLocked gate { passcodeInput = raw, unlockError = Nothing } }
            _ -> pv
    ShareActPublicTogglePasscodeVisibility ->
        modifyPublicShare $ \ pv -> case pv.pubSharePhase of
            PublicSharePasscodeLocked gate ->
                pv { pubSharePhase = PublicSharePasscodeLocked gate { showPasscode = not gate.showPasscode } }
            _ -> pv
    ShareActPublicSubmitUnlock ->
        handlePublicSubmitUnlock env
    ShareActPublicUnlocked seqNo tok eRes ->
        handlePublicUnlocked env seqNo tok eRes
    ShareActPublicToggleWritingDirection ->
        modifyPublicShare $ \ pv ->
            let nextDir :: PreviewWritingDirection
                nextDir = case pv.pubShareWritingDirection of
                    WritingHorizontal -> WritingVertical
                    WritingVertical   -> WritingHorizontal
            in  pv { pubShareWritingDirection = nextDir }
    ShareActPublicRetry -> do
        st <- get
        case publicShareViewMaybe st of
            Just pv | Just tok <- pv.pubShareToken, pv.pubSharePhase /= PublicShareLoading ->
                enterPublicShareRoute env tok
            _ -> pure ()
    ShareActPublicExit ->
        handlePublicExit env

handleOpenShareModal :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenShareModal env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws)
            | not ws.isLoggingOut && not (isSwrPending st) && (not (hasBlockingModalOpen st) || isShareModalOpen st) ->
                case ws.activeEditor of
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
                                        nextSeq = nextReqSeq ws.shareModal.shareFetchSeq

                                        authSeq :: SessionSeq
                                        authSeq = st.device.authSessionSeq
                                    modify $ \ s ->
                                        modifyWorkspaceWithDevice
                                            (\ d w ->
                                                ( d { lastError = Nothing }
                                                , w
                                                    { activeModal = Just ModalShare
                                                    , shareModal  = DocumentShareModalState
                                                        { shareDocId          = Just doc.id
                                                        , shareDocTitle       = toText doc.title
                                                        , shareFetchSeq       = nextSeq
                                                        , shareLoading        = True
                                                        , shareSubmitting     = False
                                                        , shareStatus         = Nothing
                                                        , shareOriginUrl      = w.shareModal.shareOriginUrl
                                                        , shareExpiryPreset   = ShareExpiryNever
                                                        , sharePasscodeInput  = ""
                                                        , shareShowPasscode   = False
                                                        , shareClearPasscode  = False
                                                        , shareConfirmRotate  = False
                                                        , shareConfirmStop    = False
                                                        , shareModalError     = Nothing
                                                        , shareCopiedNotice   = False
                                                        }
                                                    }
                                                )
                                            )
                                            (closeOverflowMenusOnly s)
                                    io (ShareAct . ShareActOriginLoaded authSeq nextSeq <$> env.readLocationOrigin)
                                    withAuthedApi env (\ api -> ShareAct . ShareActStatusLoaded authSeq nextSeq doc.id <$> getDocumentShare api doc.id)
        _ -> pure ()

handleCloseShareModal :: Effect () () ClientState ClientAction
handleCloseShareModal = do
    st <- get
    case workspaceMaybe st of
        Just ws | ws.activeModal == Just ModalShare && not ws.shareModal.shareSubmitting ->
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
            Just ws | ws.activeModal == Just ModalShare && ws.shareModal.shareFetchSeq == seqNo && ws.shareModal.shareDocId == Just docId ->
                case eRes of
                    Right statusRes ->
                        modifyWorkspaceM $ \ w -> w
                            { shareModal = w.shareModal
                                { shareLoading      = False
                                , shareStatus       = Just statusRes
                                , shareExpiryPreset = defaultPresetForStatus statusRes
                                , shareModalError   = Nothing
                                }
                            }
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { shareModal = w.shareModal
                                { shareLoading    = False
                                , shareModalError = Just (formatApiClientError env.messages err)
                                }
                            }
            _ -> pure ()

submitShareMutation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
submitShareMutation env doRotate = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) ->
            let sm :: DocumentShareModalState
                sm = ws.shareModal
            in  when (ws.activeModal == Just ModalShare && not sm.shareLoading && not sm.shareSubmitting && not (isSwrPending st)) $
                    case (authModeSession mode, sm.shareDocId) of
                        (Just session, Just docId)
                            | st.device.networkStatus /= NetworkOnline ->
                                modifyWorkspaceM (\ w -> w { shareModal = w.shareModal { shareModalError = Just env.messages.shareUi.errShareRequiresOnline, shareConfirmRotate = False } })
                            | otherwise ->
                                case parseOptionalNewPasscode sm.sharePasscodeInput.unWrap of
                                    Left errMsg ->
                                        modifyWorkspaceM (\ w -> w { shareModal = w.shareModal { shareModalError = Just errMsg, shareConfirmRotate = False } })
                                    Right mPasscode -> do
                                        let authSeq :: SessionSeq
                                            authSeq = st.device.authSessionSeq

                                            reqSeq :: ReqSeq ShareFetchTag
                                            reqSeq = sm.shareFetchSeq

                                            existingExpires :: Maybe UTCTime
                                            existingExpires = sm.shareStatus >>= (.share) >>= (.expiresAt)

                                            chosenPreset :: ShareExpiryPreset
                                            chosenPreset = sm.shareExpiryPreset

                                            passcodeUpd :: SharePasscodeUpdate SharePasscode
                                            passcodeUpd = case mPasscode of
                                                Just pc -> SetPasscode pc
                                                Nothing -> if sm.shareClearPasscode then ClearPasscode else KeepPasscode
                                        modifyWorkspaceM $ \ w -> w
                                            { shareModal = w.shareModal
                                                { shareSubmitting    = True
                                                , shareShowPasscode  = False
                                                , shareConfirmRotate = False
                                                , shareConfirmStop   = False
                                                , shareModalError    = Nothing
                                                , shareCopiedNotice  = False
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
                                            ShareAct . ShareActSaved authSeq reqSeq docId doRotate <$> upsertDocumentShare api session.csrfToken docId req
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
            Just ws | ws.activeModal == Just ModalShare && ws.shareModal.shareFetchSeq == seqNo && ws.shareModal.shareDocId == Just docId ->
                case eRes of
                    Right statusRes -> do
                        let hadPrevious :: Bool
                            hadPrevious = isJust (ws.shareModal.shareStatus >>= (.share))

                            noticeMsg :: Text
                            noticeMsg
                                | wasRotate   = env.messages.shareUi.noticeShareRotated
                                | hadPrevious = env.messages.shareUi.noticeShareUpdated
                                | otherwise   = env.messages.shareUi.noticeShareCreated
                        modify $ \ s ->
                            setAutoDismissNotice noticeMsg
                                $ modifyWorkspace
                                    (\ w -> w
                                        { shareModal = w.shareModal
                                            { shareSubmitting    = False
                                            , shareStatus        = Just statusRes
                                            , shareExpiryPreset  = defaultPresetForStatus statusRes
                                            , sharePasscodeInput = ""
                                            , shareShowPasscode  = False
                                            , shareClearPasscode = False
                                            , shareConfirmRotate = False
                                            , shareConfirmStop   = False
                                            , shareModalError    = Nothing
                                            , shareCopiedNotice  = False
                                            }
                                        }
                                    )
                                    s
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { shareModal = w.shareModal
                                { shareSubmitting    = False
                                , shareConfirmRotate = False
                                , shareModalError    = Just (formatShareMutationError env.messages err)
                                }
                            }
            _ -> pure ()

handleConfirmStopShare :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmStopShare env = do
    st <- get
    case workspaceWithMode st of
        Just (mode, ws) ->
            let sm :: DocumentShareModalState
                sm = ws.shareModal
            in  when (ws.activeModal == Just ModalShare && not sm.shareLoading && not sm.shareSubmitting && not (isSwrPending st)) $
                    case (authModeSession mode, sm.shareDocId) of
                        (Just session, Just docId)
                            | st.device.networkStatus /= NetworkOnline ->
                                modifyWorkspaceM (\ w -> w { shareModal = w.shareModal { shareModalError = Just env.messages.shareUi.errShareRequiresOnline, shareConfirmStop = False } })
                            | otherwise -> do
                                let authSeq :: SessionSeq
                                    authSeq = st.device.authSessionSeq

                                    reqSeq :: ReqSeq ShareFetchTag
                                    reqSeq = sm.shareFetchSeq
                                modifyWorkspaceM $ \ w -> w
                                    { shareModal = w.shareModal
                                        { shareSubmitting    = True
                                        , shareConfirmRotate = False
                                        , shareConfirmStop   = False
                                        , shareModalError    = Nothing
                                        , shareCopiedNotice  = False
                                        }
                                    }
                                withAuthedApi env (\ api -> ShareAct . ShareActDeleted authSeq reqSeq docId <$> deleteDocumentShare api session.csrfToken docId)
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
            Just ws | ws.activeModal == Just ModalShare && ws.shareModal.shareFetchSeq == seqNo && ws.shareModal.shareDocId == Just docId ->
                case eRes of
                    Right () ->
                        modify $ \ s ->
                            setAutoDismissNotice env.messages.shareUi.noticeShareStopped
                                $ modifyWorkspace
                                    (\ w -> w
                                        { shareModal = w.shareModal
                                            { shareSubmitting    = False
                                            , shareStatus        = Just ShareNotShared
                                            , shareExpiryPreset  = ShareExpiryNever
                                            , sharePasscodeInput = ""
                                            , shareShowPasscode  = False
                                            , shareClearPasscode = False
                                            , shareConfirmRotate = False
                                            , shareConfirmStop   = False
                                            , shareModalError    = Nothing
                                            , shareCopiedNotice  = False
                                            }
                                        }
                                    )
                                    s
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { shareModal = w.shareModal
                                { shareSubmitting  = False
                                , shareConfirmStop = False
                                , shareModalError  = Just (formatApiClientError env.messages err)
                                }
                            }
            _ -> pure ()

handleCopyShareUrl :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyShareUrl env = do
    st <- get
    case workspaceMaybe st of
        Just ws | ws.activeModal == Just ModalShare, Just info <- ws.shareModal.shareStatus >>= (.share) -> do
            let fullUrl :: Text
                fullUrl = buildShareAbsoluteUrl ws.shareModal.shareOriginUrl st.device.routing.appBasePath info.token
            io (ShareAct . ShareActUrlCopied st.device.authSessionSeq ws.shareModal.shareFetchSeq <$> env.fileTransfer.copyText fullUrl)
        _ -> pure ()

handleShareUrlCopied :: ClientEnv -> SessionSeq -> ReqSeq ShareFetchTag -> Either Text () -> Effect () () ClientState ClientAction
handleShareUrlCopied env authSeq seqNo eRes = do
    st <- get
    when (st.device.authSessionSeq == authSeq) $ case workspaceMaybe st of
        Just ws | ws.activeModal == Just ModalShare && ws.shareModal.shareFetchSeq == seqNo -> case eRes of
            Right () ->
                modify $ \ s ->
                    setAutoDismissNotice env.messages.shareUi.noticeShareUrlCopied
                        $ modifyWorkspace (\ w -> w { shareModal = w.shareModal { shareCopiedNotice = True, shareModalError = Nothing } }) s
            Left _ ->
                modifyWorkspaceM $ \ w -> w
                    { shareModal = w.shareModal
                        { shareCopiedNotice = False
                        , shareModalError   = Just env.messages.shareUi.errShareCopyFailed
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
        if pv.pubShareFetchSeq /= seqNo || pv.pubShareToken /= Just tok
            then pv
            else case eRes of
                Right res
                    | res.passcodeRequired ->
                        pv { pubSharePhase = PublicSharePasscodeLocked (emptyPublicPasscodeGate res.expiresAt) }
                    | Just doc <- res.document ->
                        pv { pubSharePhase = PublicShareReady doc }
                    | otherwise ->
                        pv { pubSharePhase = PublicShareNotFound }
                Left err
                    | isNotFoundApiError err ->
                        pv { pubSharePhase = PublicShareNotFound }
                    | otherwise ->
                        pv { pubSharePhase = PublicShareError (formatApiClientError env.messages err) }

handlePublicSubmitUnlock :: ClientEnv -> Effect () () ClientState ClientAction
handlePublicSubmitUnlock env = do
    st <- get
    case publicShareViewMaybe st of
        Just pv
            | Just tok <- pv.pubShareToken
            , PublicSharePasscodeLocked gate <- pv.pubSharePhase
            , not gate.isUnlocking ->
                case mkSharePasscode gate.passcodeInput.unWrap of
                    Left vErr ->
                        modifyPublicShare $ \ cur -> case cur.pubSharePhase of
                            PublicSharePasscodeLocked g ->
                                cur { pubSharePhase = PublicSharePasscodeLocked g { unlockError = Just (formatValidationError env.messages vErr) } }
                            _ -> cur
                    Right pc -> do
                        let reqSeq :: ReqSeq PublicShareFetchTag
                            reqSeq = pv.pubShareFetchSeq
                        modifyPublicShare $ \ cur -> case cur.pubSharePhase of
                            PublicSharePasscodeLocked g ->
                                cur { pubSharePhase = PublicSharePasscodeLocked g { isUnlocking = True, showPasscode = False, unlockError = Nothing } }
                            _ -> cur
                        io (ShareAct . ShareActPublicUnlocked reqSeq tok <$> unlockPublicSharedDocument env.apiClient tok UnlockSharedDocumentRequest { passcode = pc })
        _ -> pure ()

handlePublicUnlocked ::
       ClientEnv
    -> ReqSeq PublicShareFetchTag
    -> ShareToken
    -> Either ApiClientError PublicSharedDocumentResponse
    -> Effect () () ClientState ClientAction
handlePublicUnlocked env seqNo tok eRes =
    modifyPublicShare $ \ pv ->
        if pv.pubShareFetchSeq /= seqNo || pv.pubShareToken /= Just tok
            then pv
            else case eRes of
                Right res
                    | res.passcodeRequired ->
                        pv { pubSharePhase = PublicSharePasscodeLocked (emptyPublicPasscodeGate res.expiresAt) }
                    | Just doc <- res.document ->
                        pv { pubSharePhase = PublicShareReady doc }
                    | otherwise ->
                        pv { pubSharePhase = PublicShareNotFound }
                Left err
                    | isNotFoundApiError err ->
                        pv { pubSharePhase = PublicShareNotFound }
                    | PublicSharePasscodeLocked gate <- pv.pubSharePhase ->
                        if isRateLimitedApiError err
                            then pv { pubSharePhase = PublicSharePasscodeLocked gate { isUnlocking = False, unlockError = Just env.messages.errRateLimitedMessage } }
                            else if isUnauthorizedError err
                                then pv { pubSharePhase = PublicSharePasscodeLocked gate { isUnlocking = False, passcodeInput = "", showPasscode = False, unlockError = Just env.messages.shareUi.publicInvalidPasscode } }
                                else pv { pubSharePhase = PublicSharePasscodeLocked gate { isUnlocking = False, unlockError = Just (formatApiClientError env.messages err) } }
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
