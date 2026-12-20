{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

-- | キャッシュ先行表示 (Stale-While-Revalidate: SWR) の起動プローブ・非破壊昇格／降格・
-- バックグラウンド最新版再検証・多層防御リセットを集約した疎結合モジュール (M73 Phase 2)。
-- 実機 UX 評価に応じて将来的に SWR 無効化または設定切替へ移行する際は、
-- 本モジュールの 'swrCacheFirstEnabled' を起点に他起動処理へ影響せず切り替えられる。
module TamaTsuzura.Client.Update.Swr
    ( swrCacheFirstEnabled
    , triggerSwrBootProbe
    , handleSwrBootProbeLoaded
    , promoteSwrToAuthenticated
    , demoteSwrToOfflineCached
    , teardownSwrOnAuthFailure
    , handleSwrDocumentRevalidated
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Text                       (Text)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , clearApiClientEtagCache
    , getDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , PendingEditorBody(..)
    , computeTextStats
    )
import           TamaTsuzura.Client.I18n
    ( UiMessages(..)
    , formatApiClientError
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , EditorViewMode
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , isCachedAuthProfileExpired
    , isLocalDocumentId
    , isNetworkError
    , isNotFoundError
    , mergeLoadedPendingSaves
    , resetSyncedDisplayToBaseline
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.QuickPalette (removeMruItem)
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , parseAppRoute
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentId
    , isTrashed
    )
import           TamaTsuzura.Common.Text         (ToText(..))

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , SwrBootPayload(..)
    , LifecycleAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , SessionSeq
    , UserPrefsMutationTag
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentLoaded
    )
import           TamaTsuzura.Client.State
    ( AuthState(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , MacroUiState(..)
    , MobilePane(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , setRecentDocIds
    , RoutingState(..)
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , currentUserId
    , emptyAuthFormState
    )
import           TamaTsuzura.Client.State.Helpers
    ( applyPendingSaveToDocument
    , clearSelectedDocumentState
    , documentFromPendingSave
    , draftFromDocument
    , insertCachedDocWithLru
    , isCurrentDocumentDirty
    , isDraftDirty
    , mergeLoadedDocViewModes
    , reconcileDocumentWithDraft
    , resetWorkspaceForUnauthenticated
    , setStickyNotice
    , toStoredDraft
    , touchCachedDoc
    )
import           TamaTsuzura.Client.Update.Core
    ( abortAllTransferHandles
    , cacheDocumentLocally
    , ensureHealthFetchedForUnauth
    , ensureSidebarWorkspaceLoaded
    , guardAuthResponse
    , loadDocLocalBootstrapWithFallback
    , releaseSyncLockIfHeld
    , resetEditorForDocumentLeave
    , schedulePostOpenIdleHydration
    , syncBrowserUrl
    , syncDisplaySettingsToDomAndEditor
    , syncEditorForOpen
    , syncEditorFromCurrentState
    , syncEditorShortcuts
    , syncLocalDraftForCurrentState
    , triggerSaveCurrentDocument
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( mergeLoadedCursorPositions
    )

-- | キャッシュ先行表示 (SWR) パスの有効化スイッチ。
-- 将来的に実機 UX 評価から SWR 無効化またはユーザー設定化を行う場合は、ここを起点に切り替える。
swrCacheFirstEnabled :: Bool
swrCacheFirstEnabled = True

-- | 起動直後に有効期限内 'CachedAuthProfile' と対象文書 1 件のローカルキャッシュを確認するプローブを実行する。
-- 公開共有ルート (@/shared/\<token\>@)・不正パス・通常ブラウザのルート (@/@) では IndexedDB へ触れず即終了する。
triggerSwrBootProbe :: ClientEnv -> Effect () () ClientState ClientAction
triggerSwrBootProbe env = when swrCacheFirstEnabled $ do
    st <- get
    let authSeq :: SessionSeq
        authSeq = st.authSessionSeq

        mutSeq :: ReqSeq UserPrefsMutationTag
        mutSeq = st.prefsSync.userPrefsMutationSeq

        appBase :: Text
        appBase = toText st.routing.appBasePath
    io $ do
        rawPath    <- env.router.readPathname
        standalone <- env.offlineStore.isPwaStandalone
        case parseAppRoute st.routing.appBasePath rawPath of
            ParsedRoute (RouteDocument docId) ->
                probeForTarget authSeq mutSeq docId False
            ParsedRoute RouteHome
                | standalone -> do
                    now  <- env.getCurrentUtcTime
                    eCap <- env.offlineStore.loadCachedAuthProfile
                    case eCap of
                        Right (Just cap) | not (isCachedAuthProfileExpired now cap) -> do
                            mPwaDoc <- env.offlineStore.loadPwaLastOpenedDoc appBase cap.user.id
                            case mPwaDoc of
                                Nothing ->
                                    pure (LifecycleAct (SwrBootProbeLoaded authSeq mutSeq Nothing Nothing))
                                Just pwaDocId ->
                                    probeWithVerifiedProfile authSeq mutSeq cap pwaDocId True
                        _ ->
                            pure (LifecycleAct (SwrBootProbeLoaded authSeq mutSeq Nothing Nothing))
            _ ->
                pure (LifecycleAct (SwrBootProbeLoaded authSeq mutSeq Nothing Nothing))
  where
    probeForTarget :: SessionSeq -> ReqSeq UserPrefsMutationTag -> DocumentId -> Bool -> IO ClientAction
    probeForTarget authSeq mutSeq docId fromPwa = do
        now  <- env.getCurrentUtcTime
        eCap <- env.offlineStore.loadCachedAuthProfile
        case eCap of
            Right (Just cap) | not (isCachedAuthProfileExpired now cap) ->
                probeWithVerifiedProfile authSeq mutSeq cap docId fromPwa
            _ ->
                pure (LifecycleAct (SwrBootProbeLoaded authSeq mutSeq Nothing Nothing))

    probeWithVerifiedProfile :: SessionSeq -> ReqSeq UserPrefsMutationTag -> CachedAuthProfile -> DocumentId -> Bool -> IO ClientAction
    probeWithVerifiedProfile authSeq mutSeq cap docId fromPwa = do
        let mPwaOut :: Maybe DocumentId
            mPwaOut = if fromPwa then Just docId else Nothing
        eBoot <- loadDocLocalBootstrapWithFallback env cap.user.id docId
        pure $ case eBoot of
            Right boot | hasOwnedDocRecord cap.user.id docId boot ->
                LifecycleAct . SwrBootProbeLoaded authSeq mutSeq mPwaOut $ Just SwrBootPayload
                    { cachedProfile  = cap
                    , targetDocId    = docId
                    , fromPwaRestore = fromPwa
                    , bootstrap      = boot
                    }
            _ ->
                LifecycleAct (SwrBootProbeLoaded authSeq mutSeq mPwaOut Nothing)

    hasOwnedDocRecord :: UserId -> DocumentId -> DocumentLocalBootstrap -> Bool
    hasOwnedDocRecord uid docId boot =
        let hasCache :: Bool
            hasCache = case boot.cachedDocument of
                Just c  -> c.ownerId == uid && c.document.id == docId
                Nothing -> False

            hasPending :: Bool
            hasPending = case boot.pendingSave of
                Just ps -> ps.ownerId == uid && ps.docId == docId
                Nothing -> False
        in  hasCache || hasPending

-- | 'SwrBootProbeLoaded' アクションを処理する: 有効期限内キャッシュプロフィールと一致所有者の
-- ローカル文書が見つかった場合、@GET /api/auth/me@ 完了を待たず即座に CodeMirror へ描画する。
handleSwrBootProbeLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq UserPrefsMutationTag
    -> Maybe DocumentId
    -> Maybe SwrBootPayload
    -> Effect () () ClientState ClientAction
handleSwrBootProbeLoaded env seqNo expectedMutSeq mPwaRestoreDoc mPayload = do
    st <- get
    when (seqNo == st.authSessionSeq && isNothing st.publicShareView) $ do
        for_ mPwaRestoreDoc $ \ pwaDocId ->
            when (st.workspaceLoad.pwaStandaloneMode
                    && isNothing st.routing.pendingDeepLinkDocId
                    && not st.routing.suppressInitialDraftAutoOpen) $
                modify (\ s -> s { workspaceLoad = s.workspaceLoad { pwaRestoreDocId = Just pwaDocId } })
        stNow <- get
        when (swrCacheFirstEnabled
                && stNow.authState == AuthChecking
                && isNothing stNow.selectedDocument
                && stNow.workspaceLoad.swrStatus == SwrInactive) $
            for_ mPayload $ \ payload -> do
                let uid :: UserId
                    uid = payload.cachedProfile.user.id

                    docId :: DocumentId
                    docId = payload.targetDocId

                    boot :: DocumentLocalBootstrap
                    boot = payload.bootstrap

                    mCached :: Maybe CachedDocument
                    mCached = case boot.cachedDocument of
                        Just c | c.ownerId == uid && c.document.id == docId -> Just c
                        _                                                   -> Nothing

                    mDraft :: Maybe StoredDraft
                    mDraft = case boot.storedDraft of
                        Just sd | sd.ownerId == Just uid && sd.docId == docId -> Just sd
                        _                                                     -> Nothing

                    mPending :: Maybe PendingSyncSave
                    mPending = case boot.pendingSave of
                        Just ps | ps.ownerId == uid && ps.docId == docId -> Just ps
                        _                                                -> Nothing

                    mConflict :: Maybe SyncConflict
                    mConflict = case boot.syncConflict of
                        Just sc | sc.ownerId == uid && sc.docId == docId -> Just sc
                        _                                                -> Nothing

                    mCursor :: Maybe DocumentCursorPosition
                    mCursor = case boot.cursorPosition of
                        Just cp | cp.ownerId == uid && cp.docId == docId -> Just cp
                        _                                                -> Nothing

                    mViewMode :: Maybe DocumentViewMode
                    mViewMode = case boot.docViewMode of
                        Just vm | vm.ownerId == uid && vm.docId == docId -> Just vm
                        _                                                -> Nothing

                    mEffectiveDoc :: Maybe Document
                    mEffectiveDoc = case (mCached, mPending) of
                        (Just cached, _)   -> Just (maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending)
                        (Nothing, Just p)  -> Just (documentFromPendingSave p)
                        (Nothing, Nothing) -> Nothing
                for_ mEffectiveDoc $ \ effectiveDoc -> do
                    modify $ \ s ->
                        let withCached :: ClientState
                            withCached = case mCached of
                                Just c -> (insertCachedDocWithLru c s)
                                    { cachedDocSummaries = Map.insert c.document.id (toCachedDocumentSummary c) s.cachedDocSummaries
                                    }
                                Nothing -> s

                            nextDrafts :: Map DocumentId StoredDraft
                            nextDrafts = case mDraft of
                                Just sd -> Map.insertWith (\ _ existing -> existing) sd.docId sd withCached.storedDrafts
                                Nothing -> withCached.storedDrafts

                            nextPending :: Map DocumentId PendingSyncSave
                            nextPending = case mPending of
                                Just ps -> mergeLoadedPendingSaves withCached.pendingSaves (Map.singleton ps.docId ps)
                                Nothing -> withCached.pendingSaves

                            nextConflicts :: Map DocumentId SyncConflict
                            nextConflicts = case mConflict of
                                Just sc -> Map.insertWith (\ _ existing -> existing) sc.docId sc withCached.syncConflicts
                                Nothing -> withCached.syncConflicts

                            nextCursors :: Map DocumentId DocumentCursorPosition
                            nextCursors = case mCursor of
                                Just cp -> mergeLoadedCursorPositions withCached.dirtyCursorDocIds withCached.cursorPositions (Map.singleton cp.docId cp)
                                Nothing -> withCached.cursorPositions

                            nextViewModes :: Map DocumentId EditorViewMode
                            nextViewModes = case mViewMode of
                                Just vm -> mergeLoadedDocViewModes withCached.docViewModes (Map.singleton vm.docId vm.viewMode)
                                Nothing -> withCached.docViewModes

                            prepared :: ClientState
                            prepared = (touchCachedDoc docId withCached)
                                { authState             = AuthOfflineCached payload.cachedProfile.user
                                , connectionStatus      = ConnChecking
                                , isServingOfflineCache = False
                                , storedDrafts          = nextDrafts
                                , pendingSaves          = nextPending
                                , syncConflicts         = nextConflicts
                                , cursorPositions       = nextCursors
                                , docViewModes          = nextViewModes
                                , openingDocumentId     = Just docId
                                , autoOpeningDraftId    = Nothing
                                , mobilePane            = PaneEditor
                                , routing               = withCached.routing
                                    { pendingDeepLinkDocId = Nothing
                                    , openingHistoryMode   = Just HistoryReplace
                                    , openingFromDeepLink  = True
                                    }
                                , prefsSync             =
                                    if withCached.prefsSync.prefsLocalLoaded
                                        then withCached.prefsSync
                                        else withCached.prefsSync { prefsLocalLoading = True }
                                , workspaceLoad         = withCached.workspaceLoad
                                    { workspaceBootstrapped   = True
                                    , isDocumentFirstBoot     = True
                                    , swrStatus               = SwrActive payload.cachedProfile.user docId
                                    , swrPendingSave          = False
                                    , swrRevalidateDocPending = False
                                    , pwaRestoreDocId         =
                                        if payload.fromPwaRestore
                                            then Just docId
                                            else withCached.workspaceLoad.pwaRestoreDocId
                                    }
                                , lastError             = Nothing
                                }
                        in  applyDocumentLoaded env.messages docId (Right effectiveDoc) prepared
                    let shouldCleanRedundant :: Bool
                        shouldCleanRedundant =
                            reconcileDocumentWithDraft effectiveDoc mDraft == RedundantLocalDraft
                    when shouldCleanRedundant $
                        io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Right boot.userExtPrefs))))
                    io (pure (PrefsSyncAct (CachedTemplatesLoaded seqNo uid (Right boot.cachedTemplates))))
                    io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Right boot.recentDocIds))))
                    syncBrowserUrl env HistoryReplace (RouteDocument effectiveDoc.id)
                    syncEditorForOpen env False

-- | SWR 先行表示中に @GET /api/auth/me@ が同一ユーザーで成功した際の非破壊昇格。
-- 'selectedDocument'・'draft'・'canUndo'・CodeMirror 状態を一切破壊せずに 'AuthAuthenticated' へ昇格し、
-- 対象文書がローカル仮 ID でなければ裏で @GET /api/documents/\<id\>@（JS 先行プリフェッチ引継ぎ含む）を再検証する。
promoteSwrToAuthenticated ::
       ClientEnv
    -> SessionSeq
    -> AuthSessionResponse
    -> DocumentId
    -> Effect () () ClientState ClientAction
promoteSwrToAuthenticated env seqNo session swrDocId = do
    let shouldRevalidateRemote :: Bool
        shouldRevalidateRemote = not (isLocalDocumentId swrDocId)
    modify $ \ s -> s
        { authState        = AuthAuthenticated session
        , connectionStatus = ConnOnline
        , networkStatus    = NetworkOnline
        , workspaceLoad    = s.workspaceLoad
            { workspaceBootstrapped   = True
            , isDocumentFirstBoot     = True
            , bootAuthScrubPending    = False
            , swrStatus               =
                if shouldRevalidateRemote
                    then s.workspaceLoad.swrStatus
                    else SwrInactive
            , swrRevalidateDocPending = shouldRevalidateRemote
            }
        }
    stPromoted <- get
    io_ $ do
        now <- env.getCurrentUtcTime
        env.offlineStore.putCachedAuthProfile CachedAuthProfile
            { user             = session.user
            , cachedAt         = now
            , sessionExpiresAt = session.sessionExpiresAt
            }
        unless shouldRevalidateRemote $
            for_ stPromoted.selectedDocument $ \ selDoc ->
                unless (isTrashed selDoc) $
                    env.offlineStore.savePwaLastOpenedDoc (toText stPromoted.routing.appBasePath) session.user.id selDoc.id
    if shouldRevalidateRemote
        then withAuthedApi env (\ api -> LifecycleAct . SwrDocumentRevalidated seqNo swrDocId <$> getDocument api swrDocId)
        else do
            stAfter <- get
            when stAfter.workspaceLoad.swrPendingSave $ do
                modify (\ s -> s { workspaceLoad = s.workspaceLoad { swrPendingSave = False } })
                triggerSaveCurrentDocument env
            schedulePostOpenIdleHydration env

-- | SWR 先行表示中に通信不能でオフラインキャッシュ認証へ確定した際の非破壊降格。
-- 'selectedDocument'・'draft'・'canUndo'・CodeMirror 状態を維持したまま 'AuthOfflineCached' へ確定する。
demoteSwrToOfflineCached ::
       ClientEnv
    -> UserProfile
    -> Effect () () ClientState ClientAction
demoteSwrToOfflineCached env cachedUser = do
    stBefore <- get
    let hadPendingSave :: Bool
        hadPendingSave = stBefore.workspaceLoad.swrPendingSave
    modify $ \ s -> s
        { authState             = AuthOfflineCached cachedUser
        , isServingOfflineCache = False
        , workspaceLoad         = s.workspaceLoad
            { swrStatus               = SwrInactive
            , swrPendingSave          = False
            , swrRevalidateDocPending = False
            , isDocumentFirstBoot     = True
            , workspaceBootstrapped   = True
            }
        }
        & setStickyNotice env.messages.noticeOfflineAuthRestored
    io_ $ do
        env.sendEditorCmd (CmdSetShortcutRecording False)
        for_ stBefore.selectedDocument $ \ selDoc ->
            unless (isTrashed selDoc) $
                env.offlineStore.savePwaLastOpenedDoc (toText stBefore.routing.appBasePath) cachedUser.id selDoc.id
    syncEditorShortcuts env
    when hadPendingSave (triggerSaveCurrentDocument env)
    schedulePostOpenIdleHydration env

-- | SWR 先行表示中に 401・別ユーザー切替・キャッシュ期限切れを検知した際の M33 多層防御リセット。
-- 未保存ドラフト・未同期保存キューを一切消去せず、進行中ローカル書込キャンセル・ユーザーキャッシュ消去・
-- 認証プロフィール削除・PWA 最終閲覧消去・表示設定のゲスト基準スクラブ・エディタリセットを即時実行する。
teardownSwrOnAuthFailure ::
       ClientEnv
    -> UserProfile
    -> Bool
    -> Maybe Text
    -> Effect () () ClientState ClientAction
teardownSwrOnAuthFailure env swrUser transitionToUnauth mErrMsg = do
    st <- get
    abortAllTransferHandles env st
    releaseSyncLockIfHeld env
    io_ $ do
        env.discardBootPrefetch
        clearApiClientEtagCache env.apiClient
        env.offlineStore.cancelPendingLocalWrites swrUser.id
        -- 編集開始済みだった場合は 401 失効と同じく未フラッシュ入力を回収して IndexedDB ドラフトへ退避保護する。
        for_ st.selectedDocument $ \ doc ->
            unless (isTrashed doc) $ do
                mPending <- env.consumePendingBody
                let finalDraft :: EditorDraft
                    finalDraft = case mPending of
                        Just p
                            | p.docId == Just (toText doc.id)
                                && p.syncVersion == Just st.editorSyncVersion ->
                                EditorDraft
                                    { titleInput  = st.draft.titleInput
                                    , body        = DocumentBody p.body
                                    , format      = st.draft.format
                                    , folderInput = st.draft.folderInput
                                    , tagsInput   = st.draft.tagsInput
                                    }
                        _ -> st.draft
                when (isCurrentDocumentDirty st || isDraftDirty doc finalDraft) $ do
                    now <- env.getCurrentUtcTime
                    env.draftStorage.saveDraftImmediately (toStoredDraft swrUser.id doc finalDraft now)
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        env.offlineStore.clearUserCachedDocs swrUser.id
        -- 別ユーザー遷移 (transitionToUnauth = False) では直後の runStandardAuthenticatedSession が
        -- putCachedAuthProfile で単一キー "current" を原子的に上書きするため、非同期 delete との競合を避ける。
        when transitionToUnauth env.offlineStore.deleteCachedAuthProfile
        env.offlineStore.clearPwaLastOpenedDoc (toText st.routing.appBasePath) Nothing Nothing
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    if transitionToUnauth
        then do
            modify $ \ s ->
                let resetSt :: ClientState
                    resetSt = resetWorkspaceForUnauthenticated emptyAuthFormState mErrMsg Nothing s
                in  resetSt
                        { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings resetSt.displaySettings
                        , routing         = resetSt.routing { pendingDeepLinkDocId = Nothing }
                        }
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            when (isNothing st.publicShareView) $
                syncBrowserUrl env HistoryReplace RouteHome
            ensureHealthFetchedForUnauth env
        else do
            modify $ \ s -> s
                { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings
                , workspaceLoad   = s.workspaceLoad
                    { swrStatus               = SwrInactive
                    , swrPendingSave          = False
                    , swrRevalidateDocPending = False
                    }
                }
            syncDisplaySettingsToDomAndEditor env
            when (isNothing st.publicShareView) $
                syncBrowserUrl env HistoryReplace RouteHome

-- | 'SwrDocumentRevalidated' アクションを処理する: SWR 同一ユーザー昇格後の裏 @GET /api/documents/\<id\>@ 応答。
-- 一致時はシームレス継続、クリーン＋新リビジョン時は静かに反映、ダーティ時は決して上書きせず
-- 競合／ゴミ箱移動／404 孤立ドラフト救出へ安全に誘導する。
handleSwrDocumentRevalidated ::
       ClientEnv
    -> SessionSeq
    -> DocumentId
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleSwrDocumentRevalidated env seqNo docId eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        if stBefore.hasPendingEditorBody
            then io (PendingBodySynced (LifecycleAct (SwrDocumentRevalidated seqNo docId eDoc)) <$> env.consumePendingBody)
            else do
                let hadPendingSave :: Bool
                    hadPendingSave = stBefore.workspaceLoad.swrPendingSave
                modify $ \ s -> s
                    { workspaceLoad = s.workspaceLoad
                        { swrStatus               = SwrInactive
                        , swrPendingSave          = False
                        , swrRevalidateDocPending = False
                        }
                    }
                st <- get
                case st.selectedDocument of
                    Just curDoc | curDoc.id == docId ->
                        let hasLocalPending :: Bool
                            hasLocalPending = Map.member docId st.pendingSaves

                            isDirty :: Bool
                            isDirty =
                                isCurrentDocumentDirty st
                                    || isDraftDirty curDoc st.draft
                                    || st.hasPendingEditorBody

                            appBase :: Text
                            appBase = toText st.routing.appBasePath

                            persistPwaActive :: Effect () () ClientState ClientAction
                            persistPwaActive =
                                for_ (currentUserId st) $ \ uid ->
                                    io_ (env.offlineStore.savePwaLastOpenedDoc appBase uid docId)
                        in  case eDoc of
                                Right serverDoc
                                    | isTrashed serverDoc -> do
                                        for_ (currentUserId st) $ \ uid ->
                                            io_ (env.offlineStore.clearPwaLastOpenedDoc appBase (Just uid) (Just docId))
                                        if not isDirty && not hasLocalPending
                                            then do
                                                modify $ \ s -> s
                                                    { selectedDocument  = Just serverDoc
                                                    , draft             = draftFromDocument serverDoc
                                                    , editorSyncVersion = s.editorSyncVersion + 1
                                                    , editorStats       = computeTextStats (toText serverDoc.body)
                                                    , canUndo           = False
                                                    , canRedo           = False
                                                    }
                                                cacheDocumentLocally env serverDoc
                                                syncEditorFromCurrentState env False
                                            else do
                                                syncLocalDraftForCurrentState env
                                                modify (setStickyNotice env.messages.noticeSwrServerTrashed)
                                        schedulePostOpenIdleHydration env
                                    | hasLocalPending -> do
                                        persistPwaActive
                                        when (hadPendingSave && isDirty) (triggerSaveCurrentDocument env)
                                        schedulePostOpenIdleHydration env
                                    | serverDocMatchesLocal curDoc serverDoc -> do
                                        persistPwaActive
                                        cacheDocumentLocally env serverDoc
                                        when hadPendingSave (triggerSaveCurrentDocument env)
                                        schedulePostOpenIdleHydration env
                                    | not isDirty -> do
                                        persistPwaActive
                                        modify $ \ s -> s
                                            { selectedDocument  = Just serverDoc
                                            , draft             = draftFromDocument serverDoc
                                            , editorSyncVersion = s.editorSyncVersion + 1
                                            , editorStats       = computeTextStats (toText serverDoc.body)
                                            , canUndo           = False
                                            , canRedo           = False
                                            }
                                        cacheDocumentLocally env serverDoc
                                        syncEditorFromCurrentState env False
                                        schedulePostOpenIdleHydration env
                                    | otherwise -> do
                                        -- ローカル編集開始済みの状態でサーバ側に新リビジョンあり:
                                        -- 入力を決して上書きせず curDoc をベースに保持し、保存時の 409 3-way マージ保護へ繋ぐ。
                                        persistPwaActive
                                        modify (setStickyNotice env.messages.noticeSwrServerUpdated)
                                        schedulePostOpenIdleHydration env
                                Left err
                                    | isNotFoundError err -> do
                                        for_ (currentUserId st) $ \ uid ->
                                            io_ $ do
                                                env.offlineStore.clearPwaLastOpenedDoc appBase (Just uid) (Just docId)
                                                env.offlineStore.deleteCachedDocument uid docId
                                        if hasLocalPending
                                            then schedulePostOpenIdleHydration env
                                            else if isDirty || Map.member docId st.storedDrafts
                                                then do
                                                    let mOrphan :: Maybe StoredDraft
                                                        mOrphan = case Map.lookup docId st.storedDrafts of
                                                            Just existingSd | not isDirty -> Just existingSd
                                                            _ ->
                                                                fmap (\ uid -> toStoredDraft uid curDoc st.draft curDoc.updatedAt) (currentUserId st)

                                                        wasRecording :: Bool
                                                        wasRecording = st.macroUiState.macroRecording

                                                        wasReplaying :: Bool
                                                        wasReplaying = isJust st.macroUiState.macroActiveReplayId
                                                    -- 未フラッシュ入力回収 → 孤立ドラフト即時永続化 → エディタリセットを単一 io_ で直列化し、
                                                    -- 非同期の CmdResetEditor による直前キー入力の破棄レースを確実に防ぐ。
                                                    io_ $ do
                                                        mPending <- env.consumePendingBody
                                                        for_ (currentUserId st) $ \ uid -> do
                                                            now <- env.getCurrentUtcTime
                                                            let finalDraft :: EditorDraft
                                                                finalDraft = case mPending of
                                                                    Just p
                                                                        | p.docId == Just (toText curDoc.id)
                                                                            && p.syncVersion == Just st.editorSyncVersion ->
                                                                            EditorDraft
                                                                                { titleInput  = st.draft.titleInput
                                                                                , body        = DocumentBody p.body
                                                                                , format      = st.draft.format
                                                                                , folderInput = st.draft.folderInput
                                                                                , tagsInput   = st.draft.tagsInput
                                                                                }
                                                                    _ -> st.draft

                                                                hasLateBody :: Bool
                                                                hasLateBody = finalDraft /= st.draft

                                                                sdToSave :: StoredDraft
                                                                sdToSave = case Map.lookup docId st.storedDrafts of
                                                                    Just existingSd | not isDirty && not hasLateBody -> existingSd
                                                                    _                                                -> toStoredDraft uid curDoc finalDraft now
                                                            env.draftStorage.saveDraftImmediately sdToSave
                                                        env.draftStorage.setActiveDraftContext Nothing
                                                        env.offlineStore.setActiveCursorContext Nothing
                                                        when wasRecording (env.sendEditorCmd CmdMacroStopRecording)
                                                        when wasReplaying (env.sendEditorCmd CmdMacroCancelReplay)
                                                        env.sendEditorCmd CmdResetEditor
                                                    modify $ \ s ->
                                                        let cleared :: ClientState
                                                            cleared = clearSelectedDocumentState s
                                                        in  cleared
                                                                { cachedDocuments    = Map.delete docId cleared.cachedDocuments
                                                                , cachedDocSummaries = Map.delete docId cleared.cachedDocSummaries
                                                                , quickPalette       = setRecentDocIds (removeMruItem docId cleared.quickPalette.recentDocIds) cleared.quickPalette
                                                                , storedDrafts       = case mOrphan of
                                                                    Just sd -> Map.insert docId sd cleared.storedDrafts
                                                                    Nothing -> cleared.storedDrafts
                                                                , orphanedDrafts     = case mOrphan of
                                                                    Just sd -> Map.insert docId sd cleared.orphanedDrafts
                                                                    Nothing -> cleared.orphanedDrafts
                                                                , macroUiState       = cleared.macroUiState
                                                                    { macroRecording      = False
                                                                    , macroStepCount      = 0
                                                                    , macroActiveReplayId = Nothing
                                                                    }
                                                                , mobilePane         = PaneList
                                                                , lastError          = Just env.messages.errDeepLinkUnavailable
                                                                }
                                                    syncBrowserUrl env HistoryReplace RouteHome
                                                    ensureSidebarWorkspaceLoaded env
                                                    schedulePostOpenIdleHydration env
                                                else do
                                                    modify $ \ s ->
                                                        let cleared :: ClientState
                                                            cleared = clearSelectedDocumentState s
                                                        in  cleared
                                                                { cachedDocuments    = Map.delete docId cleared.cachedDocuments
                                                                , cachedDocSummaries = Map.delete docId cleared.cachedDocSummaries
                                                                , quickPalette       = setRecentDocIds (removeMruItem docId cleared.quickPalette.recentDocIds) cleared.quickPalette
                                                                , mobilePane         = PaneList
                                                                , lastError          = Just env.messages.errDeepLinkUnavailable
                                                                }
                                                    resetEditorForDocumentLeave env
                                                    syncBrowserUrl env HistoryReplace RouteHome
                                                    ensureSidebarWorkspaceLoaded env
                                                    schedulePostOpenIdleHydration env
                                    | isNetworkError err -> do
                                        persistPwaActive
                                        when hadPendingSave (triggerSaveCurrentDocument env)
                                        schedulePostOpenIdleHydration env
                                    | otherwise -> do
                                        modify (\ s -> s { lastError = Just (formatApiClientError env.messages err) })
                                        schedulePostOpenIdleHydration env
                    _ ->
                        schedulePostOpenIdleHydration env

serverDocMatchesLocal :: Document -> Document -> Bool
serverDocMatchesLocal localDoc serverDoc =
    localDoc.revision == serverDoc.revision
        && localDoc.updatedAt == serverDoc.updatedAt
        && localDoc.title == serverDoc.title
        && localDoc.body == serverDoc.body
        && localDoc.format == serverDoc.format
        && localDoc.folder == serverDoc.folder
        && localDoc.tags == serverDoc.tags
        && localDoc.isPinned == serverDoc.isPinned
        && localDoc.deletedAt == serverDoc.deletedAt
