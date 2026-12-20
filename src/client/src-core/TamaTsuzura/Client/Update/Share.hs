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
import           TamaTsuzura.Client.Action       (ClientAction(..))
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , deleteDocumentShare
    , getDocumentShare
    , isAuthMismatchError
    , isUnauthorizedError
    , unlockPublicSharedDocument
    , upsertDocumentShare
    )
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer (FileTransferClient(..))
import           TamaTsuzura.Client.I18n
    ( ShareUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatValidationError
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
    ( AuthState(..)
    , ClientEnv(..)
    , ClientState(..)
    , DocumentShareModalState(..)
    , PublicShareViewState(..)
    , ShareAction(..)
    , ShareExpiryPreset(..)
    , currentAuthSession
    , resetDocumentShareModalState
    , RoutingState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( hasBlockingModalOpen
    , isSwrPending
    , setAutoDismissNotice
    )
import           TamaTsuzura.Client.Update.Core
    ( enterPublicShareRoute
    , handleAuthUserMismatch
    , handleSessionExpired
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
    ShareActOriginLoaded seqNo originTxt ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && s.shareModal.shareFetchSeq == seqNo
                then s { shareModal = s.shareModal { shareOriginUrl = originTxt } }
                else s
    ShareActStatusLoaded authSeq seqNo docId eRes ->
        handleShareStatusLoaded env authSeq seqNo docId eRes
    ShareActSelectExpiry preset ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && not s.shareModal.shareSubmitting
                then s { shareModal = s.shareModal { shareExpiryPreset = preset, shareModalError = Nothing, shareCopiedNotice = False } }
                else s
    ShareActInputPasscode raw ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && not s.shareModal.shareSubmitting
                then s
                    { shareModal = s.shareModal
                        { sharePasscodeInput = raw
                        , shareClearPasscode = Txt.null raw && s.shareModal.shareClearPasscode
                        , shareModalError    = Nothing
                        }
                    }
                else s
    ShareActTogglePasscodeVisibility ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen
                then s { shareModal = s.shareModal { shareShowPasscode = not s.shareModal.shareShowPasscode } }
                else s
    ShareActToggleClearPasscode flag ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && not s.shareModal.shareSubmitting
                then s
                    { shareModal = s.shareModal
                        { shareClearPasscode = flag
                        , sharePasscodeInput = if flag then "" else s.shareModal.sharePasscodeInput
                        , shareModalError    = Nothing
                        }
                    }
                else s
    ShareActSubmit ->
        submitShareMutation env False
    ShareActRequestRotate ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && not s.shareModal.shareSubmitting && not s.shareModal.shareLoading
                then s { shareModal = s.shareModal { shareConfirmRotate = True, shareConfirmStop = False, shareModalError = Nothing } }
                else s
    ShareActCancelRotate ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen
                then s { shareModal = s.shareModal { shareConfirmRotate = False } }
                else s
    ShareActConfirmRotate ->
        submitShareMutation env True
    ShareActSaved authSeq seqNo docId wasRotate eRes ->
        handleShareSaved env authSeq seqNo docId wasRotate eRes
    ShareActRequestStop ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen && not s.shareModal.shareSubmitting && not s.shareModal.shareLoading
                then s { shareModal = s.shareModal { shareConfirmStop = True, shareConfirmRotate = False, shareModalError = Nothing } }
                else s
    ShareActCancelStop ->
        modify $ \ s ->
            if s.shareModal.shareModalOpen
                then s { shareModal = s.shareModal { shareConfirmStop = False } }
                else s
    ShareActConfirmStop ->
        handleConfirmStopShare env
    ShareActDeleted authSeq seqNo docId eRes ->
        handleShareDeleted env authSeq seqNo docId eRes
    ShareActCopyUrl ->
        handleCopyShareUrl env
    ShareActUrlCopied seqNo eRes ->
        handleShareUrlCopied env seqNo eRes
    ShareActPublicLoaded seqNo tok eRes ->
        handlePublicLoaded env seqNo tok eRes
    ShareActPublicInputPasscode raw ->
        modifyPublicShare $ \ pv ->
            if pv.pubShareUnlocking
                then pv
                else pv { pubSharePasscodeInput = raw, pubShareUnlockError = Nothing }
    ShareActPublicTogglePasscodeVisibility ->
        modifyPublicShare $ \ pv -> pv { pubShareShowPasscode = not pv.pubShareShowPasscode }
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
        case st.publicShareView of
            Just pv | Just tok <- pv.pubShareToken, not pv.pubShareLoading ->
                enterPublicShareRoute env tok
            _ -> pure ()
    ShareActPublicExit ->
        handlePublicExit env

handleOpenShareModal :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenShareModal env = do
    st <- get
    when (not st.isLoggingOut && not (isSwrPending st) && (not (hasBlockingModalOpen st) || st.shareModal.shareModalOpen)) $
        case st.selectedDocument of
            Nothing -> pure ()
            Just doc
                | isTrashed doc ->
                    modify (\ s -> s { toolbarMenuOpen = False, lastError = Just env.messages.shareUi.errShareTrashedDocument })
                | isLocalDocumentId doc.id || st.networkStatus /= NetworkOnline ->
                    modify (\ s -> s { toolbarMenuOpen = False, lastError = Just env.messages.shareUi.errShareRequiresOnline })
                | otherwise ->
                    case currentAuthSession st of
                        Nothing ->
                            modify (\ s -> s { toolbarMenuOpen = False, lastError = Just env.messages.shareUi.errShareRequiresOnline })
                        Just _ -> do
                            let nextSeq :: Int
                                nextSeq = st.shareModal.shareFetchSeq + 1

                                authSeq :: Int
                                authSeq = st.authSessionSeq
                            modify $ \ s -> s
                                { toolbarMenuOpen = False
                                , headerMenuOpen  = False
                                , lastError       = Nothing
                                , shareModal      = DocumentShareModalState
                                    { shareModalOpen      = True
                                    , shareDocId          = Just doc.id
                                    , shareDocTitle       = toText doc.title
                                    , shareFetchSeq       = nextSeq
                                    , shareLoading        = True
                                    , shareSubmitting     = False
                                    , shareStatus         = Nothing
                                    , shareOriginUrl      = s.shareModal.shareOriginUrl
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
                            io (ShareAct . ShareActOriginLoaded nextSeq <$> Ffi.readLocationOrigin)
                            withAuthedApi env (\ api -> ShareAct . ShareActStatusLoaded authSeq nextSeq doc.id <$> getDocumentShare api doc.id)

handleCloseShareModal :: Effect () () ClientState ClientAction
handleCloseShareModal = do
    st <- get
    when (st.shareModal.shareModalOpen && not st.shareModal.shareSubmitting) $
        modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })

handleShareStatusLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> Either ApiClientError DocumentShareStatusResponse
    -> Effect () () ClientState ClientAction
handleShareStatusLoaded env authSeq seqNo docId eRes = do
    st <- get
    when (authSeq == st.authSessionSeq && st.shareModal.shareModalOpen && st.shareModal.shareFetchSeq == seqNo && st.shareModal.shareDocId == Just docId) $
        case eRes of
            Right statusRes ->
                modify $ \ s -> s
                    { shareModal = s.shareModal
                        { shareLoading      = False
                        , shareStatus       = Just statusRes
                        , shareExpiryPreset = defaultPresetForStatus statusRes
                        , shareModalError   = Nothing
                        }
                    }
            Left err
                | isUnauthorizedError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleSessionExpired env
                | isAuthMismatchError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleAuthUserMismatch env
                | otherwise ->
                    modify $ \ s -> s
                        { shareModal = s.shareModal
                            { shareLoading    = False
                            , shareModalError = Just (formatApiClientError env.messages err)
                            }
                        }

submitShareMutation :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
submitShareMutation env doRotate = do
    st <- get
    let sm :: DocumentShareModalState
        sm = st.shareModal
    when (sm.shareModalOpen && not sm.shareLoading && not sm.shareSubmitting && not (isSwrPending st)) $
        case (currentAuthSession st, sm.shareDocId) of
            (Just session, Just docId)
                | st.networkStatus /= NetworkOnline ->
                    modify (\ s -> s { shareModal = s.shareModal { shareModalError = Just env.messages.shareUi.errShareRequiresOnline, shareConfirmRotate = False } })
                | otherwise ->
                    case parseOptionalNewPasscode sm.sharePasscodeInput of
                        Left errMsg ->
                            modify (\ s -> s { shareModal = s.shareModal { shareModalError = Just errMsg, shareConfirmRotate = False } })
                        Right mPasscode -> do
                            let authSeq :: Int
                                authSeq = st.authSessionSeq

                                reqSeq :: Int
                                reqSeq = sm.shareFetchSeq

                                existingExpires :: Maybe UTCTime
                                existingExpires = sm.shareStatus >>= (.share) >>= (.expiresAt)

                                chosenPreset :: ShareExpiryPreset
                                chosenPreset = sm.shareExpiryPreset

                                passcodeUpd :: SharePasscodeUpdate SharePasscode
                                passcodeUpd = case mPasscode of
                                    Just pc -> SetPasscode pc
                                    Nothing -> if sm.shareClearPasscode then ClearPasscode else KeepPasscode
                            modify $ \ s -> s
                                { shareModal = s.shareModal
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
  where
    parseOptionalNewPasscode :: Text -> Either Text (Maybe SharePasscode)
    parseOptionalNewPasscode raw
        | Txt.null raw = Right Nothing
        | otherwise    = case mkSharePasscode raw >>= validateNewSharePasscode of
            Left vErr -> Left (formatValidationError env.messages vErr)
            Right pc  -> Right (Just (validatedSharePasscode pc))

handleShareSaved ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> Bool
    -> Either ApiClientError DocumentShareStatusResponse
    -> Effect () () ClientState ClientAction
handleShareSaved env authSeq seqNo docId wasRotate eRes = do
    st <- get
    when (authSeq == st.authSessionSeq && st.shareModal.shareModalOpen && st.shareModal.shareFetchSeq == seqNo && st.shareModal.shareDocId == Just docId) $
        case eRes of
            Right statusRes -> do
                let hadPrevious :: Bool
                    hadPrevious = isJust (st.shareModal.shareStatus >>= (.share))

                    noticeMsg :: Text
                    noticeMsg
                        | wasRotate   = env.messages.shareUi.noticeShareRotated
                        | hadPrevious = env.messages.shareUi.noticeShareUpdated
                        | otherwise   = env.messages.shareUi.noticeShareCreated
                modify $ \ s ->
                    setAutoDismissNotice noticeMsg s
                        { shareModal = s.shareModal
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
            Left err
                | isUnauthorizedError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleSessionExpired env
                | isAuthMismatchError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleAuthUserMismatch env
                | otherwise ->
                    modify $ \ s -> s
                        { shareModal = s.shareModal
                            { shareSubmitting    = False
                            , shareConfirmRotate = False
                            , shareModalError    = Just (formatShareMutationError env.messages err)
                            }
                        }

handleConfirmStopShare :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmStopShare env = do
    st <- get
    let sm :: DocumentShareModalState
        sm = st.shareModal
    when (sm.shareModalOpen && not sm.shareLoading && not sm.shareSubmitting && not (isSwrPending st)) $
        case (currentAuthSession st, sm.shareDocId) of
            (Just session, Just docId)
                | st.networkStatus /= NetworkOnline ->
                    modify (\ s -> s { shareModal = s.shareModal { shareModalError = Just env.messages.shareUi.errShareRequiresOnline, shareConfirmStop = False } })
                | otherwise -> do
                    let authSeq :: Int
                        authSeq = st.authSessionSeq

                        reqSeq :: Int
                        reqSeq = sm.shareFetchSeq
                    modify $ \ s -> s
                        { shareModal = s.shareModal
                            { shareSubmitting    = True
                            , shareConfirmRotate = False
                            , shareConfirmStop   = False
                            , shareModalError    = Nothing
                            , shareCopiedNotice  = False
                            }
                        }
                    withAuthedApi env (\ api -> ShareAct . ShareActDeleted authSeq reqSeq docId <$> deleteDocumentShare api session.csrfToken docId)
            _ -> pure ()

handleShareDeleted ::
       ClientEnv
    -> Int
    -> Int
    -> DocumentId
    -> Either ApiClientError ()
    -> Effect () () ClientState ClientAction
handleShareDeleted env authSeq seqNo docId eRes = do
    st <- get
    when (authSeq == st.authSessionSeq && st.shareModal.shareModalOpen && st.shareModal.shareFetchSeq == seqNo && st.shareModal.shareDocId == Just docId) $
        case eRes of
            Right () ->
                modify $ \ s ->
                    setAutoDismissNotice env.messages.shareUi.noticeShareStopped s
                        { shareModal = s.shareModal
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
            Left err
                | isUnauthorizedError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleSessionExpired env
                | isAuthMismatchError err -> do
                    modify (\ s -> s { shareModal = resetDocumentShareModalState s.shareModal })
                    handleAuthUserMismatch env
                | otherwise ->
                    modify $ \ s -> s
                        { shareModal = s.shareModal
                            { shareSubmitting  = False
                            , shareConfirmStop = False
                            , shareModalError  = Just (formatApiClientError env.messages err)
                            }
                        }

handleCopyShareUrl :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyShareUrl env = do
    st <- get
    let sm :: DocumentShareModalState
        sm = st.shareModal
    case sm.shareStatus >>= (.share) of
        Just info | sm.shareModalOpen -> do
            let fullUrl :: Text
                fullUrl = buildShareAbsoluteUrl sm.shareOriginUrl st.routing.appBasePath info.token
            io (ShareAct . ShareActUrlCopied sm.shareFetchSeq <$> env.fileTransfer.copyText fullUrl)
        _ -> pure ()

handleShareUrlCopied :: ClientEnv -> Int -> Either Text () -> Effect () () ClientState ClientAction
handleShareUrlCopied env seqNo eRes = do
    st <- get
    when (st.shareModal.shareModalOpen && st.shareModal.shareFetchSeq == seqNo) $ case eRes of
        Right () ->
            modify $ \ s ->
                setAutoDismissNotice env.messages.shareUi.noticeShareUrlCopied s
                    { shareModal = s.shareModal { shareCopiedNotice = True, shareModalError = Nothing }
                    }
        Left _ ->
            modify $ \ s -> s
                { shareModal = s.shareModal
                    { shareCopiedNotice = False
                    , shareModalError   = Just env.messages.shareUi.errShareCopyFailed
                    }
                }

handlePublicLoaded ::
       ClientEnv
    -> Int
    -> ShareToken
    -> Either ApiClientError PublicSharedDocumentResponse
    -> Effect () () ClientState ClientAction
handlePublicLoaded env seqNo tok eRes =
    modifyPublicShare $ \ pv ->
        if pv.pubShareFetchSeq /= seqNo || pv.pubShareToken /= Just tok
            then pv
            else case eRes of
                Right res -> pv
                    { pubShareLoading          = False
                    , pubShareUnlocking        = False
                    , pubSharePasscodeRequired = res.passcodeRequired
                    , pubShareExpiresAt        = res.expiresAt
                    , pubShareDocument         = res.document
                    , pubShareErrorMessage     = Nothing
                    , pubShareNotFound         = False
                    , pubShareUnlockError      = Nothing
                    }
                Left err
                    | isNotFoundApiError err -> pv
                        { pubShareLoading          = False
                        , pubShareUnlocking        = False
                        , pubSharePasscodeRequired = False
                        , pubShareDocument         = Nothing
                        , pubShareErrorMessage     = Nothing
                        , pubShareNotFound         = True
                        , pubShareUnlockError      = Nothing
                        }
                    | otherwise -> pv
                        { pubShareLoading      = False
                        , pubShareUnlocking    = False
                        , pubShareErrorMessage = Just (formatApiClientError env.messages err)
                        , pubShareNotFound     = False
                        }

handlePublicSubmitUnlock :: ClientEnv -> Effect () () ClientState ClientAction
handlePublicSubmitUnlock env = do
    st <- get
    case st.publicShareView of
        Just pv | Just tok <- pv.pubShareToken, pv.pubSharePasscodeRequired, not pv.pubShareUnlocking ->
            case mkSharePasscode pv.pubSharePasscodeInput of
                Left vErr ->
                    modifyPublicShare (\ cur -> cur { pubShareUnlockError = Just (formatValidationError env.messages vErr) })
                Right pc -> do
                    let reqSeq :: Int
                        reqSeq = pv.pubShareFetchSeq
                    modifyPublicShare (\ cur -> cur { pubShareUnlocking = True, pubShareShowPasscode = False, pubShareUnlockError = Nothing })
                    io (ShareAct . ShareActPublicUnlocked reqSeq tok <$> unlockPublicSharedDocument env.apiClient tok UnlockSharedDocumentRequest { passcode = pc })
        _ -> pure ()

handlePublicUnlocked ::
       ClientEnv
    -> Int
    -> ShareToken
    -> Either ApiClientError PublicSharedDocumentResponse
    -> Effect () () ClientState ClientAction
handlePublicUnlocked env seqNo tok eRes =
    modifyPublicShare $ \ pv ->
        if pv.pubShareFetchSeq /= seqNo || pv.pubShareToken /= Just tok
            then pv
            else case eRes of
                Right res -> pv
                    { pubShareLoading          = False
                    , pubShareUnlocking        = False
                    , pubSharePasscodeRequired = res.passcodeRequired
                    , pubSharePasscodeInput    = ""
                    , pubShareShowPasscode     = False
                    , pubShareExpiresAt        = res.expiresAt
                    , pubShareDocument         = res.document
                    , pubShareErrorMessage     = Nothing
                    , pubShareNotFound         = False
                    , pubShareUnlockError      = Nothing
                    }
                Left err
                    | isNotFoundApiError err -> pv
                        { pubShareUnlocking        = False
                        , pubSharePasscodeRequired = False
                        , pubSharePasscodeInput    = ""
                        , pubShareShowPasscode     = False
                        , pubShareDocument         = Nothing
                        , pubShareNotFound         = True
                        , pubShareUnlockError      = Nothing
                        }
                    | isRateLimitedApiError err -> pv
                        { pubShareUnlocking   = False
                        , pubShareUnlockError = Just env.messages.errRateLimitedMessage
                        }
                    | isUnauthorizedError err -> pv
                        { pubShareUnlocking     = False
                        , pubSharePasscodeInput = ""
                        , pubShareShowPasscode  = False
                        , pubShareUnlockError   = Just env.messages.shareUi.publicInvalidPasscode
                        }
                    | otherwise -> pv
                        { pubShareUnlocking   = False
                        , pubShareUnlockError = Just (formatApiClientError env.messages err)
                        }

handlePublicExit :: ClientEnv -> Effect () () ClientState ClientAction
handlePublicExit env = do
    st <- get
    modify $ \ s -> s
        { publicShareView              = Nothing
        , settingsModalTab             = Nothing
        , routing = s.routing
            { pendingDeepLinkDocId         = Nothing
            , suppressInitialDraftAutoOpen = False
            }
        , lastError                    = Nothing
        }
    syncBrowserUrl env HistoryPush RouteHome
    case st.authState of
        AuthAuthenticated{}   -> loadAuthenticatedWorkspace env
        AuthOfflineCached{}   -> loadOfflineWorkspace env
        AuthChecking          -> triggerSessionBootstrap env
        AuthUnauthenticated{} -> pure ()

modifyPublicShare :: (PublicShareViewState -> PublicShareViewState) -> Effect () () ClientState ClientAction
modifyPublicShare fn =
    modify $ \ s -> case s.publicShareView of
        Nothing -> s
        Just pv -> s { publicShareView = Just (fn pv) }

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
