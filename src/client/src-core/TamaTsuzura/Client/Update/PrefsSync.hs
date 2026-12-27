{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.PrefsSync
    ( handlePrefsSyncAction
    , persistCurrentUserPrefs
    , persistLocalRecentDocIds
    , persistCachedTemplates
    , applySyncedDisplayUpdate
    , applyDeviceLocalDisplayUpdate
    , currentUserExtensionPrefs
    , defaultSessionBaselinePayload
    , triggerPreferencesPullOnly
    , triggerPreferencesAndCursorsSync
    , applyServerPayloadToState
    , reconcileServerUserPreferences
    , pushUserPreferencesToServer
    , pushUserPreferencesToServerWithKeepalive
    , flushDirtyCursorsToServer
    , flushDirtyCursorsToServerWithKeepalive
    , renameDocIdInSet
    , mergeLoadedCursorPositions
    , reconcileServerCursorPositions
    , flushSelectedCursorPosition
    , handleServerUserPreferencesLoaded
    , handleServerUserPreferencesSaved
    , handleServerCursorPositionsLoaded
    , handleServerCursorPositionsSaved
    , handleTriggerSyncPreferencesNow
    , handleCursorPositionTimestamped
    , handleUserExtensionPrefsLoaded
    , handleCachedTemplatesLoaded
    , handleRecentDocIdsLoaded
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.List                       (sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing, mapMaybe)
import           Data.Ord                        (Down(..))
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , fetchUserCursorPositions
    , fetchUserPreferences
    , updateUserPreferencesWithKeepalive
    , upsertUserCursorPositionsWithKeepalive
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorStats(..)
    )
import           TamaTsuzura.Client.I18n
    ( formatApiClientError
    )
import           TamaTsuzura.Client.Macro
    ( defaultMacroStore
    , sanitizeMacroStore
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , LocalCursorContinuity
    , NetworkStatus(..)
    , OfflineStore(..)
    , SyncedDisplayPrefs
    , TabSyncEvent(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , clampCursorOffsetToBody
    , clampLocalCursorContinuityToBody
    , emptyLocalCursorContinuity
    , extractSyncedDisplaySettings
    , isConflictError
    , isLocalDocumentId
    , isNetworkError
    , mergeServerCursorPositions
    , normalizeScrollTop
    , sanitizePinnedQuickCommands
    , sanitizeRecentDocIds
    , sanitizeSaveHookCommands
    , sanitizeSavedSearches
    , sanitizeWritingGoalsMap
    , serverPayloadToUserExtensionPrefs
    , toSyncedCursorPosition
    , userExtensionPrefsToServerPayload
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , SessionSeq
    , UserPrefsMutationTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , sanitizeCustomShortcuts
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document     (DocumentId)
import           TamaTsuzura.Common.Template     (DocumentTemplate(..))
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    , UserPreferencesResponse(..)
    , maxCursorSyncBatchSize
    , mergeUserPreferencesPayload
    )
import           TamaTsuzura.Common.Quantity     (nonNegativeIntValue)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionId
    , ExtensionMetadata(..)
    )

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.State
    ( ClientEnv(..)
    , DeviceState(..)
    , WsAccountState(..)
    , WsCursorState(..)
    , WsEditorState(..)
    , WsOrganizeState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , currentUserId
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyWorkspace
    , ActiveEditor(..)
    , EditorDraft(..)
    , selectedDocId
    , isStatsPopoverOpen
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , ExtensionCatalogEntry(..)
    , defaultEnabledExtensions
    , ShortcutEditorState(..)
    , TemplateModalState(..)
    , ClientState(..)
    , WritingStatsState(..)
    , setWritingGoals
    , PrefsSyncState(..)
    , SavedSearchState(..)
    , setSavedSearches
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( isCurrentDocumentDirty
    , knownSaveHookCommandKeys
    , sessionOrPriorUserId
    )
import           TamaTsuzura.Client.Update.Core
    ( modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , syncDisplaySettingsToDomAndEditor
    , knownExtensionCommandKeys
    , syncEditorShortcuts
    , withAuthedApi
    , guardAuthResponse
    , syncEditorForOpen
    )

-- | 現在のユーザー設定（拡張・ショートカット・マクロ・目標文字数・同期表示設定）をローカル保存し、必要に応じサーバへプッシュする。
persistCurrentUserPrefs :: ClientEnv -> Effect () () ClientState ClientAction
persistCurrentUserPrefs env = do
    stBefore <- get
    for_ (workspaceWithMode stBefore) $ \ (modeBefore, wsBefore) -> do
        let uid :: UserId
            uid = authModeUserId modeBefore

            isOnlineAuthed :: Bool
            isOnlineAuthed =
                isJust (authModeSession modeBefore)
                    && stBefore.device.networkStatus == NetworkOnline
                    && not wsBefore.ui.isLoggingOut
        modifyWorkspaceM $ \ w -> w
            { account = w.account
                { prefsSync = w.account.prefsSync
                { prefsDirty           = True
                , prefsConflictRetries = 0
                , prefsSyncStatus      =
                    if isOnlineAuthed && w.account.prefsSync.prefsLocalLoaded
                        then PrefsSyncSyncing
                        else PrefsSyncPending
                }
                }
            }
        stNow <- get
        for_ (workspaceMaybe stNow) $ \ wsNow -> do
            -- 起動時の IndexedDB user_ext_prefs 読込進行中 (prefsLocalLoading == True) は
            -- 未読込の既定値で既存の IndexedDB 設定を上書き破壊しないよう永続化を遅延し、
            -- UserExtensionPrefsLoaded 到着時の 3-way マージ後に一括永続化する。
            unless wsNow.account.prefsSync.prefsLocalLoading $ do
                let prefs :: UserExtensionPrefs
                    prefs = currentUserExtensionPrefs stNow
                io_ $ do
                    env.offlineStore.putUserExtensionPrefs uid prefs
                    env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
            when (isOnlineAuthed && wsNow.account.prefsSync.prefsLocalLoaded && not wsNow.account.prefsSync.prefsLocalLoading && not wsNow.account.prefsSync.prefsPushInFlight) $
                if wsNow.account.prefsSync.prefsServerLoaded
                    then pushUserPreferencesToServer env
                    else withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.device.authSessionSeq uid) . fetchUserPreferences)

-- | 端末ローカル専用の最近開いた文書履歴 (@recentDocIds@) のみを独立ストア (@user_local_state@) へ軽量保存する (M78 RF-WEB-05)。
-- @user_ext_prefs@・@cached_templates@ の再シリアライズやサーバ同期 (@PUT /api/auth/preferences@) を一切発火しない。
persistLocalRecentDocIds :: ClientEnv -> Effect () () ClientState ClientAction
persistLocalRecentDocIds env = do
    stNow <- get
    for_ (workspaceWithMode stNow) $ \ (mode, ws) ->
        when (ws.tools.quickPalette.localRecentLoaded && not ws.ui.isLoggingOut) $
            io_ (env.offlineStore.putRecentDocIds (authModeUserId mode) (sanitizeRecentDocIds ws.tools.quickPalette.recentDocIds))

-- | 端末ローカル専用のテンプレートキャッシュのみを独立ストア (@cached_templates@) へ保存する (M78 RF-WEB-05)。
persistCachedTemplates :: ClientEnv -> Effect () () ClientState ClientAction
persistCachedTemplates env = do
    stNow <- get
    for_ (workspaceWithMode stNow) $ \ (mode, ws) ->
        unless ws.ui.isLoggingOut $
            io_ (env.offlineStore.putCachedTemplates (authModeUserId mode) ws.tools.templates)

-- | マルチ端末同期対象の表示設定フィールド ('SyncedDisplayPrefs') を型安全に更新し、DOM／CodeMirror 反映およびローカル／サーバ永続化を行う。
applySyncedDisplayUpdate ::
       ClientEnv
    -> (SyncedDisplayPrefs -> SyncedDisplayPrefs)
    -> Maybe (SyncedDisplayPrefs -> EditorCommand)
    -> Effect () () ClientState ClientAction
applySyncedDisplayUpdate env updateFn mEditorCmd = do
    st <- get
    let nextSynced :: SyncedDisplayPrefs
        nextSynced = updateFn st.device.displaySettings.synced

        nextDs :: DisplaySettings
        nextDs = st.device.displaySettings { synced = nextSynced }
    case st.session of
        SessionWorkspace _ ws -> do
            let preEditSnap :: Maybe SyncedDisplaySettings
                preEditSnap = case ws.account.prefsSync.prefsPreEditDisplay of
                    Just existing -> Just existing
                    Nothing       -> Just st.device.displaySettings.synced
            modifyWorkspaceWithDeviceM $ \ d w ->
                ( d { displaySettings = nextDs }
                , w
                    { account = w.account
                        { prefsSync = w.account.prefsSync
                        { prefsPreEditDisplay =
                            if nextDs.device.syncDisplaySettings
                                then preEditSnap
                                else w.account.prefsSync.prefsPreEditDisplay
                        , prefsUserDisplayLoadedOrEdited =
                            w.account.prefsSync.prefsUserDisplayLoadedOrEdited || nextDs.device.syncDisplaySettings
                        }
                        }
                    }
                )
            io_ $ do
                env.offlineStore.saveDisplaySettings nextDs
                for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextSynced))
            when nextDs.device.syncDisplaySettings $ do
                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { userPrefsMutationSeq = nextReqSeq w.account.prefsSync.userPrefsMutationSeq } } })
                persistCurrentUserPrefs env
        _ ->
            if isJust (sessionOrPriorUserId st.session)
                then do
                    modifyDeviceM (\ d -> d { displaySettings = nextDs })
                    io_ $ do
                        env.offlineStore.saveDisplaySettings nextDs
                        for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextSynced))
                else do
                    modifyDeviceM (\ d -> d { displaySettings = nextDs, guestDisplaySettings = nextDs })
                    io_ $ do
                        env.offlineStore.saveDisplaySettings nextDs
                        env.offlineStore.saveGuestDisplaySettings nextDs
                        for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextSynced))

-- | 端末ローカル専用の表示設定 ('DeviceLayoutPrefs': サイドバー開閉・分割比率等) のみを型安全に更新してローカル保存・DOM 反映する。
applyDeviceLocalDisplayUpdate ::
       ClientEnv
    -> (DeviceLayoutPrefs -> DeviceLayoutPrefs)
    -> Effect () () ClientState ClientAction
applyDeviceLocalDisplayUpdate env updateFn = do
    st <- get
    let nextDs :: DisplaySettings
        nextDs = DisplaySettings
            { synced = st.device.displaySettings.synced
            , device = updateFn st.device.displaySettings.device
            }
    case st.session of
        SessionWorkspace{} -> do
            modifyDeviceM (\ d -> d { displaySettings = nextDs })
            io_ (env.offlineStore.saveDisplaySettings nextDs)
        _ ->
            if isJust (sessionOrPriorUserId st.session)
                then do
                    modifyDeviceM (\ d -> d { displaySettings = nextDs })
                    io_ (env.offlineStore.saveDisplaySettings nextDs)
                else do
                    modifyDeviceM (\ d -> d { displaySettings = nextDs, guestDisplaySettings = nextDs })
                    io_ $ do
                        env.offlineStore.saveDisplaySettings nextDs
                        env.offlineStore.saveGuestDisplaySettings nextDs

-- | 現在のクライアント状態から IndexedDB (@user_ext_prefs@) 保存用の 'UserExtensionPrefs' スナップショットを組み立てる。
currentUserExtensionPrefs :: ClientState -> UserExtensionPrefs
currentUserExtensionPrefs stNow = case workspaceMaybe stNow of
    Nothing -> UserExtensionPrefs
        { enabledIds          = defaultEnabledExtensions stNow.device.extensionCatalog
        , commandParams       = Map.empty
        , customShortcuts     = Map.empty
        , keyboardMacros      = defaultMacroStore
        , writingGoals        = Map.empty
        , savedSearches       = []
        , pinnedQuickCommands = Nothing
        , saveHookCommands    = []
        , syncedDisplay       = Nothing
        , prefsVersion        = 0
        , prefsDirty          = False
        , lastSyncedPayload   = Nothing
        }
    Just ws ->
        let syncedDisp :: Maybe SyncedDisplaySettings
            syncedDisp
                | stNow.device.displaySettings.device.syncDisplaySettings && ws.account.prefsSync.prefsUserDisplayLoadedOrEdited =
                    Just (extractSyncedDisplaySettings stNow.device.displaySettings)
                | otherwise =
                    ws.account.prefsSync.prefsLastSyncedPayload >>= (.display)
        in  UserExtensionPrefs
                { enabledIds          = ws.tools.extRuntime.enabledExtensions
                , commandParams       = ws.tools.extRuntime.extensionParams
                , customShortcuts     = ws.tools.customShortcuts
                , keyboardMacros      = ws.tools.macroStore
                , writingGoals        = sanitizeWritingGoalsMap ws.editor.writingStats.writingGoals
                , savedSearches       = sanitizeSavedSearches ws.organize.savedSearch.savedSearches
                , pinnedQuickCommands = ws.tools.extRuntime.pinnedQuickCommands
                , saveHookCommands    = ws.tools.extRuntime.saveHookCommands
                , syncedDisplay       = syncedDisp
                , prefsVersion        = max 0 ws.account.prefsSync.prefsVersion
                , prefsDirty          = ws.account.prefsSync.prefsDirty
                , lastSyncedPayload   = ws.account.prefsSync.prefsLastSyncedPayload
                }

-- | 未変更判定の基準となるゲスト表示設定ベースの初期 'UserPreferencesPayload' を生成する。
defaultSessionBaselinePayload :: ClientState -> UserPreferencesPayload
defaultSessionBaselinePayload stNow =
    let baseDisplay :: Maybe SyncedDisplaySettings
        baseDisplay = case workspaceMaybe stNow of
            Nothing -> Nothing
            Just ws -> case ws.account.prefsSync.prefsPreEditDisplay of
                Just preEdit -> Just preEdit
                Nothing ->
                    if ws.account.prefsSync.prefsUserDisplayLoadedOrEdited
                        then Just (extractSyncedDisplaySettings stNow.device.guestDisplaySettings)
                        else Nothing
    in  userExtensionPrefsToServerPayload UserExtensionPrefs
            { enabledIds          = defaultEnabledExtensions stNow.device.extensionCatalog
            , commandParams       = Map.empty
            , customShortcuts     = Map.empty
            , keyboardMacros      = defaultMacroStore
            , writingGoals        = Map.empty
            , savedSearches       = []
            , pinnedQuickCommands = Nothing
            , saveHookCommands    = []
            , syncedDisplay       = baseDisplay
            , prefsVersion        = 0
            , prefsDirty          = False
            , lastSyncedPayload   = Nothing
            }

hasLocalPrefCustomizations :: ClientState -> Bool
hasLocalPrefCustomizations stNow = withWorkspaceOr False checkWs stNow
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        ws.account.prefsSync.prefsDirty
            || ws.tools.extRuntime.enabledExtensions /= defaultEnabledExtensions stNow.device.extensionCatalog
            || not (Map.null ws.tools.extRuntime.extensionParams)
            || not (Map.null ws.tools.customShortcuts)
            || ws.tools.macroStore /= defaultMacroStore
            || not (Map.null (Map.filterWithKey (\ did _ -> not (isLocalDocumentId did)) ws.editor.writingStats.writingGoals))
            || not (null ws.organize.savedSearch.savedSearches)
            || isJust ws.tools.extRuntime.pinnedQuickCommands
            || not (null ws.tools.extRuntime.saveHookCommands)
            || (stNow.device.displaySettings.device.syncDisplaySettings
                    && extractSyncedDisplaySettings stNow.device.displaySettings /= extractSyncedDisplaySettings stNow.device.guestDisplaySettings)

-- | サーバ上の最新ユーザー設定 (@GET /api/me/preferences@) のみをプル取得する。
triggerPreferencesPullOnly :: ClientEnv -> Effect () () ClientState ClientAction
triggerPreferencesPullOnly env = do
    stNow <- get
    case stNow.session of
        SessionWorkspace mode ws
            | Just session <- authModeSession mode
            , stNow.device.networkStatus == NetworkOnline
                && not ws.ui.isLoggingOut
                && not ws.account.prefsSync.prefsPushInFlight -> do
                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsSyncStatus = PrefsSyncSyncing } } })
                withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.device.authSessionSeq session.user.id) . fetchUserPreferences)
        _ -> pure ()

-- | サーバとのユーザー設定プルおよびダーティなカーソル位置の一括同期を開始する。
triggerPreferencesAndCursorsSync :: ClientEnv -> Effect () () ClientState ClientAction
triggerPreferencesAndCursorsSync env = do
    stNow <- get
    case stNow.session of
        SessionWorkspace mode ws
            | Just session <- authModeSession mode
            , stNow.device.networkStatus == NetworkOnline && not ws.ui.isLoggingOut -> do
                unless ws.account.prefsSync.prefsPushInFlight $ do
                    modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsSyncStatus = PrefsSyncSyncing } } })
                    withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.device.authSessionSeq session.user.id) . fetchUserPreferences)
                flushDirtyCursorsToServer env
                withAuthedApi env (fmap (PrefsSyncAct . ServerCursorPositionsLoaded stNow.device.authSessionSeq session.user.id) . fetchUserCursorPositions)
        _ -> pure ()

-- | サーバから取得またはマージした 'UserPreferencesPayload' をクライアント状態の各設定フィールドへ反映する。
applyServerPayloadToState ::
       Int
    -> Maybe UTCTime
    -> Bool
    -> Maybe UserPreferencesPayload
    -> UserPreferencesPayload
    -> ClientState
    -> ClientState
applyServerPayloadToState nextVer mUpdatedAt nextDirty nextLastSynced payload s = case s.session of
    SessionWorkspace mode ws ->
        let converted :: UserExtensionPrefs
            converted = serverPayloadToUserExtensionPrefs nextVer payload ws.editor.writingStats.writingGoals

            allCatalogIds :: Set ExtensionId
            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.device.extensionCatalog)

            knownCmdKeys :: Set (ExtensionId, CommandId)
            knownCmdKeys = knownExtensionCommandKeys s

            sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
            sanitizedParams = Map.restrictKeys converted.commandParams knownCmdKeys

            sanitizedShortcuts :: CustomShortcutMap
            sanitizedShortcuts =
                sanitizeCustomShortcuts s.device.shortcutPlatform knownCmdKeys converted.customShortcuts

            sanitizedGoals :: Map DocumentId Int
            sanitizedGoals = sanitizeWritingGoalsMap converted.writingGoals

            nextDisplay :: DisplaySettings
            nextDisplay = case converted.syncedDisplay of
                Just sd | s.device.displaySettings.device.syncDisplaySettings ->
                    applySyncedDisplaySettings sd s.device.displaySettings
                _ -> s.device.displaySettings
        in  ClientState
                { device  = s.device { displaySettings = nextDisplay }
                , session = SessionWorkspace mode ws
                    { organize = ws.organize
                        { savedSearch = setSavedSearches (sanitizeSavedSearches converted.savedSearches) ws.organize.savedSearch
                        }
                    , editor   = ws.editor
                        { writingStats = ws.editor.writingStats
                        { writingGoals = sanitizedGoals
                        , goalInput    =
                            if isStatsPopoverOpen s
                                then ws.editor.writingStats.goalInput
                                else maybe "" (Txt.pack . show) (selectedDocId s >>= (`Map.lookup` sanitizedGoals))
                        }
                        }
                    , tools    = ws.tools
                        { extRuntime      = ws.tools.extRuntime
                        { enabledExtensions   = Set.intersection converted.enabledIds allCatalogIds
                        , pinnedQuickCommands = sanitizePinnedQuickCommands knownCmdKeys converted.pinnedQuickCommands
                        , saveHookCommands    = sanitizeSaveHookCommands (knownSaveHookCommandKeys s) converted.saveHookCommands
                        , extensionParams     = sanitizedParams
                        }
                        , customShortcuts = sanitizedShortcuts
                        , macroStore      = sanitizeMacroStore converted.keyboardMacros
                        , shortcutEditor  = ws.tools.shortcutEditor
                        { pendingConflict    = Nothing
                        , confirmingResetAll = False
                        }
                        }
                    , account  = ws.account
                        { prefsSync = ws.account.prefsSync
                        { prefsVersion                   = max 0 nextVer
                        , prefsDirty                     = nextDirty
                        , prefsLastSyncedPayload         = nextLastSynced
                        , prefsUserDisplayLoadedOrEdited =
                            ws.account.prefsSync.prefsUserDisplayLoadedOrEdited || isJust converted.syncedDisplay
                        , prefsServerLoaded              = True
                        , prefsSyncStatus                =
                            if nextDirty
                                then PrefsSyncPending
                                else PrefsSyncSynced (max 0 nextVer) mUpdatedAt
                        }
                        }
                    }
                }
    _ -> s

-- | ローカル設定とサーバ設定のバージョン・ダーティ状態を突き合わせ、採用・マージ・再プッシュを調停する。
reconcileServerUserPreferences ::
       ClientEnv
    -> UserId
    -> UserPreferencesResponse
    -> Effect () () ClientState ClientAction
reconcileServerUserPreferences env uid srvResp = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let localPayload :: UserPreferencesPayload
            localPayload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)

            srvVer :: Int
            srvVer = nonNegativeIntValue srvResp.version
        if srvVer <= 0
            then if hasLocalPrefCustomizations st
                then do
                    let hasCustomDisplay :: Bool
                        hasCustomDisplay =
                            st.device.displaySettings.device.syncDisplaySettings
                                && extractSyncedDisplaySettings st.device.displaySettings /= extractSyncedDisplaySettings st.device.guestDisplaySettings
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { prefsSync = w.account.prefsSync
                            { prefsVersion                   = 0
                            , prefsDirty                     = True
                            , prefsServerLoaded              = True
                            , prefsUserDisplayLoadedOrEdited = w.account.prefsSync.prefsUserDisplayLoadedOrEdited || hasCustomDisplay
                            , prefsSyncStatus                = PrefsSyncSyncing
                            }
                            }
                        }
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    pushUserPreferencesToServer env
                else
                    modifyWorkspaceM $ \ w -> w
                        { account = w.account
                            { prefsSync = w.account.prefsSync
                            { prefsVersion         = 0
                            , prefsDirty           = False
                            , prefsServerLoaded    = True
                            , prefsConflictRetries = 0
                            , prefsSyncStatus      = PrefsSyncSynced 0 Nothing
                            }
                            }
                        }
            else if not ws.account.prefsSync.prefsDirty
                then do
                    let prevDisplay :: DisplaySettings
                        prevDisplay = st.device.displaySettings
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { account = w.account
                                { prefsSync = w.account.prefsSync
                                { prefsConflictRetries = 0
                                , prefsPreEditDisplay  = Nothing
                                }
                                }
                            }
                        )
                        (applyServerPayloadToState
                            srvVer
                            srvResp.updatedAt
                            False
                            (Just srvResp.preferences)
                            srvResp.preferences
                            s
                        )
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    when (stAfter.device.displaySettings /= prevDisplay) $
                        syncDisplaySettingsToDomAndEditor env
                    syncEditorShortcuts env
                else do
                    let effectiveBase :: Maybe UserPreferencesPayload
                        effectiveBase = case ws.account.prefsSync.prefsLastSyncedPayload of
                            Just lastSynced -> Just lastSynced
                            Nothing ->
                                let base0 :: UserPreferencesPayload
                                    base0 = fromMaybe (defaultSessionBaselinePayload st) ws.account.prefsSync.prefsLocalBasePayload
                                    baseDisp :: Maybe SyncedDisplaySettings
                                    baseDisp = base0.display <|> ws.account.prefsSync.prefsPreEditDisplay
                                in  Just UserPreferencesPayload
                                        { display           = baseDisp
                                        , enabledExtensions = base0.enabledExtensions
                                        , extensionParams   = base0.extensionParams
                                        , customShortcuts   = base0.customShortcuts
                                        , keyboardMacros    = base0.keyboardMacros
                                        , writingGoals      = base0.writingGoals
                                        , savedSearches     = base0.savedSearches
                                        , quickBarCommands  = base0.quickBarCommands
                                        , saveHookCommands  = base0.saveHookCommands
                                        }

                        mergedPayload :: UserPreferencesPayload
                        mergedPayload = mergeUserPreferencesPayload
                            effectiveBase
                            srvResp.preferences
                            localPayload

                        alreadyMatchesServer :: Bool
                        alreadyMatchesServer = mergedPayload == srvResp.preferences

                        prevDisplay :: DisplaySettings
                        prevDisplay = st.device.displaySettings
                    modify $ \ s -> modifyWorkspace
                        (\ w -> w
                            { account = w.account
                                { prefsSync = w.account.prefsSync
                                { prefsConflictRetries = if alreadyMatchesServer then 0 else w.account.prefsSync.prefsConflictRetries
                                , prefsPreEditDisplay  = Nothing
                                }
                                }
                            }
                        )
                        (applyServerPayloadToState
                            srvVer
                            srvResp.updatedAt
                            (not alreadyMatchesServer)
                            (Just srvResp.preferences)
                            mergedPayload
                            s
                        )
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    when (stAfter.device.displaySettings /= prevDisplay) $
                        syncDisplaySettingsToDomAndEditor env
                    syncEditorShortcuts env
                    unless alreadyMatchesServer $
                        pushUserPreferencesToServer env

-- | 現在のローカルユーザー設定を楽観ロック付きでサーバへ保存 (@PUT /api/me/preferences@) する。
pushUserPreferencesToServer :: ClientEnv -> Effect () () ClientState ClientAction
pushUserPreferencesToServer = pushUserPreferencesToServerWithKeepalive False

-- | 離脱時 @keepalive@ 指定有無を伴って現在のローカルユーザー設定をサーバへ保存 (@PUT /api/me/preferences@) する (M85 P-SYNC-02)。
pushUserPreferencesToServerWithKeepalive :: Bool -> ClientEnv -> Effect () () ClientState ClientAction
pushUserPreferencesToServerWithKeepalive useKeepalive env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline
                && not ws.ui.isLoggingOut
                && ws.account.prefsSync.prefsLocalLoaded
                && ws.account.prefsSync.prefsServerLoaded
                && not ws.account.prefsSync.prefsPushInFlight -> do
                let authSeq :: SessionSeq
                    authSeq = st.device.authSessionSeq

                    sentMutSeq :: ReqSeq UserPrefsMutationTag
                    sentMutSeq = ws.account.prefsSync.userPrefsMutationSeq

                    uid :: UserId
                    uid = session.user.id

                    payload :: UserPreferencesPayload
                    payload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)

                    req :: UpdateUserPreferencesRequest
                    req = UpdateUserPreferencesRequest
                        { baseVersion = Just (max 0 ws.account.prefsSync.prefsVersion)
                        , preferences = payload
                        }
                modifyWorkspaceM $ \ w -> w
                    { account = w.account
                        { prefsSync = w.account.prefsSync
                        { prefsPushInFlight = True
                        , prefsSyncStatus   = PrefsSyncSyncing
                        }
                        }
                    }
                withAuthedApi env (\ api -> PrefsSyncAct . ServerUserPreferencesSaved authSeq sentMutSeq uid <$> updateUserPreferencesWithKeepalive useKeepalive api session.csrfToken req)
        _ -> pure ()

-- | 変更済みの文書カーソル位置をバッチ上限単位でサーバへ送信 (@PUT /api/me/cursors@) する。
flushDirtyCursorsToServer :: ClientEnv -> Effect () () ClientState ClientAction
flushDirtyCursorsToServer = flushDirtyCursorsToServerWithKeepalive False

-- | 離脱時 @keepalive@ 指定有無を伴って変更済みの文書カーソル位置をサーバへ送信 (@PUT /api/me/cursors@) する (M85 P-SYNC-02)。
flushDirtyCursorsToServerWithKeepalive :: Bool -> ClientEnv -> Effect () () ClientState ClientAction
flushDirtyCursorsToServerWithKeepalive useKeepalive env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | Just session <- authModeSession mode
            , st.device.networkStatus == NetworkOnline
                && not ws.ui.isLoggingOut
                && not ws.cursorState.cursorPushInFlight
                && not (Set.null ws.cursorState.dirtyCursorDocIds) -> do
                let uid :: UserId
                    uid = session.user.id

                    candidates :: [DocumentCursorPosition]
                    candidates =
                        take maxCursorSyncBatchSize
                            $ sortOn (Down . (.updatedAt))
                            $ mapMaybe
                                (\ did ->
                                    if isLocalDocumentId did
                                        then Nothing
                                        else case Map.lookup did ws.cursorState.cursorPositions of
                                            Just pos | pos.ownerId == uid -> Just pos
                                            _                             -> Nothing)
                                (Set.toList ws.cursorState.dirtyCursorDocIds)
                if null candidates
                    then
                        modifyWorkspaceM (\ w -> w { cursorState = w.cursorState { dirtyCursorDocIds = Set.empty } })
                    else do
                        let authSeq :: SessionSeq
                            authSeq = st.device.authSessionSeq

                            needsStampSet :: Set DocumentId
                            needsStampSet = ws.cursorState.cursorNeedsStamp
                        modifyWorkspaceM (\ w -> w { cursorState = w.cursorState { cursorPushInFlight = True } })
                        withAuthedApi env $ \ api -> do
                            now <- env.getCurrentUtcTime
                            let stamped :: [DocumentCursorPosition]
                                stamped = map
                                    (\ pos -> DocumentCursorPosition
                                        { ownerId      = pos.ownerId
                                        , docId        = pos.docId
                                        , cursorOffset = pos.cursorOffset
                                        , scrollTop    = pos.scrollTop
                                        , updatedAt    =
                                            if Set.member pos.docId needsStampSet
                                                then max pos.updatedAt now
                                                else pos.updatedAt
                                        , continuity   = pos.continuity
                                        })
                                    candidates

                                sentSnapshot :: Map DocumentId (Int, Int, UTCTime)
                                sentSnapshot = Map.fromList
                                    [ (pos.docId, (pos.cursorOffset, pos.scrollTop, pos.updatedAt))
                                    | pos <- stamped
                                    ]

                                req :: BatchUpsertCursorsRequest
                                req = BatchUpsertCursorsRequest
                                    { cursors = map toSyncedCursorPosition stamped
                                    }
                            PrefsSyncAct . ServerCursorPositionsSaved authSeq uid sentSnapshot
                                <$> upsertUserCursorPositionsWithKeepalive useKeepalive api session.csrfToken req
        _ -> pure ()

-- | ローカル一時文書 ID のサーバ採番 ID 昇格に伴い、ID 集合内の該当要素を付け替える。
renameDocIdInSet :: DocumentId -> DocumentId -> Set DocumentId -> Set DocumentId
renameDocIdInSet oldId newId docIds
    | oldId == newId          = docIds
    | Set.member oldId docIds = Set.insert newId (Set.delete oldId docIds)
    | otherwise               = docIds

-- | IndexedDB から読み込んだカーソル位置マップを現在のメモリ上カーソルマップへ安全に統合する。
mergeLoadedCursorPositions ::
       Set DocumentId
    -> Map DocumentId DocumentCursorPosition
    -> Map DocumentId DocumentCursorPosition
    -> Map DocumentId DocumentCursorPosition
mergeLoadedCursorPositions dirtyIds =
    Map.unionWithKey pickWinner
  where
    pickWinner :: DocumentId -> DocumentCursorPosition -> DocumentCursorPosition -> DocumentCursorPosition
    pickWinner did cur loaded
        | Set.member did dirtyIds          = cur
        | loaded.updatedAt > cur.updatedAt = loaded
        | otherwise                        = cur

-- | サーバから取得したカーソル位置群をローカルとタイムスタンプ比較マージし、必要ならエディタ反映および再送信する。
reconcileServerCursorPositions :: ClientEnv -> UserId -> CursorPositionsResponse -> Effect () () ClientState ClientAction
reconcileServerCursorPositions env uid srvResp = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws -> do
        let eligibleServer :: [SyncedCursorPosition]
            eligibleServer =
                filter (\ pos -> not (Set.member pos.documentId ws.cursorState.dirtyCursorDocIds)) srvResp.cursors

            (mergedMap, updatedEntries) =
                mergeServerCursorPositions uid eligibleServer ws.cursorState.cursorPositions

            serverTimes :: Map DocumentId UTCTime
            serverTimes = Map.fromListWith max
                [ (c.documentId, c.updatedAt)
                | c <- srvResp.cursors
                ]

            locallyNewerIds :: Set DocumentId
            locallyNewerIds = Set.fromList
                [ did
                | (did, locPos) <- Map.toList mergedMap
                , not (isLocalDocumentId did)
                , Just srvAt <- [Map.lookup did serverTimes]
                , locPos.updatedAt > srvAt
                ]
        modifyWorkspaceM $ \ w -> w
            { cursorState = w.cursorState
                { cursorPositions   = mergedMap
                , dirtyCursorDocIds = Set.union w.cursorState.dirtyCursorDocIds locallyNewerIds
                }
            }
        unless (null updatedEntries) $
            io_ (env.offlineStore.putCursorPositions updatedEntries)
        stAfter <- get
        for_ (workspaceMaybe stAfter) $ \ wsAfter -> do
            case wsAfter.editor.activeEditor of
                Just ed
                    | any (\ p -> p.docId == ed.selectedDoc.id) updatedEntries
                        && not (Set.member ed.selectedDoc.id wsAfter.cursorState.cursorTouchedInSession)
                        && not (Set.member ed.selectedDoc.id wsAfter.cursorState.dirtyCursorDocIds)
                        && not (isCurrentDocumentDirty stAfter)
                        && not ed.hasPendingEditorBody
                        && isNothing wsAfter.editor.activeSave
                        && not ed.canUndo
                        && not ed.canRedo ->
                        syncEditorForOpen env True
                _ -> pure ()
            unless (Set.null wsAfter.cursorState.dirtyCursorDocIds) $
                flushDirtyCursorsToServer env

-- | 文書切替・離脱前に現在選択中文書の最新カーソル位置を即時確定し、ローカル保存およびサーバ同期対象へ登録する。
flushSelectedCursorPosition :: ClientEnv -> Effect () () ClientState ClientAction
flushSelectedCursorPosition env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | Just ed <- ws.editor.activeEditor ->
            let uid :: UserId
                uid = authModeUserId mode

                docId :: DocumentId
                docId = ed.selectedDoc.id

                (fallbackOffset, fallbackScroll, fallbackCont) = case Map.lookup docId ws.cursorState.cursorPositions of
                    Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop, pos.continuity)
                    _                             -> (ed.editorStats.selectionEnd, 0, emptyLocalCursorContinuity)

                clampedHead :: Int
                clampedHead = clampCursorOffsetToBody (toText ed.draft.body) fallbackOffset
            in  io_ $ do
                    now <- env.getCurrentUtcTime
                    env.offlineStore.flushCursorPosition DocumentCursorPosition
                        { ownerId      = uid
                        , docId        = docId
                        , cursorOffset = clampedHead
                        , scrollTop    = normalizeScrollTop fallbackScroll
                        , updatedAt    = now
                        , continuity   = clampLocalCursorContinuityToBody (toText ed.draft.body) clampedHead fallbackCont
                        }
        _ -> pure ()
    flushDirtyCursorsToServer env

-- | 'ServerUserPreferencesLoaded' アクションを処理する: @GET /api/auth/preferences@ の応答受信 (認証世代, ユーザー ID, 結果)
handleServerUserPreferencesLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either ApiClientError UserPreferencesResponse
    -> Effect () () ClientState ClientAction
handleServerUserPreferencesLoaded env seqNo uid eRes =
    guardAuthResponse env seqNo eRes $ do
        st <- get
        case st.session of
            SessionWorkspace mode ws
                | authModeUserId mode == uid && not ws.account.prefsSync.prefsPushInFlight -> case eRes of
                    Right srvResp ->
                        if ws.account.prefsSync.prefsLocalLoaded
                            then reconcileServerUserPreferences env uid srvResp
                            else modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsPendingServerResp = Just srvResp } } })
                    Left err ->
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { prefsSync = w.account.prefsSync
                                { prefsSyncStatus =
                                    if isNetworkError err
                                        then if w.account.prefsSync.prefsDirty then PrefsSyncPending else PrefsSyncIdle
                                        else PrefsSyncError (formatApiClientError env.messages err)
                                }
                                }
                            }
            _ -> pure ()

-- | 'ServerUserPreferencesSaved' アクションを処理する: @PUT /api/auth/preferences@ の応答受信 (認証世代, 送信時変更世代, ユーザー ID, 結果)
handleServerUserPreferencesSaved ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq UserPrefsMutationTag
    -> UserId
    -> Either ApiClientError UserPreferencesResponse
    -> Effect () () ClientState ClientAction
handleServerUserPreferencesSaved env seqNo sentMutSeq uid eRes =
    guardAuthResponse env seqNo eRes $ do
        stBefore <- get
        case stBefore.session of
            SessionWorkspace mode wsBefore | authModeUserId mode == uid -> do
                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsPushInFlight = False } } })
                case eRes of
                    Right srvResp -> do
                        let hasNewerLocalMutation :: Bool
                            hasNewerLocalMutation = wsBefore.account.prefsSync.userPrefsMutationSeq /= sentMutSeq

                            needDeferredPull :: Bool
                            needDeferredPull = wsBefore.account.prefsSync.prefsNeedPullAfterPush && not hasNewerLocalMutation

                            srvVer :: Int
                            srvVer = nonNegativeIntValue srvResp.version
                        modifyWorkspaceM $ \ w -> w
                            { account = w.account
                                { prefsSync = w.account.prefsSync
                                { prefsVersion           = srvVer
                                , prefsDirty             = hasNewerLocalMutation
                                , prefsLastSyncedPayload = Just srvResp.preferences
                                , prefsServerLoaded      = True
                                , prefsNeedPullAfterPush = wsBefore.account.prefsSync.prefsNeedPullAfterPush && hasNewerLocalMutation
                                , prefsConflictRetries   = 0
                                , prefsSyncStatus        =
                                    if hasNewerLocalMutation
                                        then PrefsSyncPending
                                        else PrefsSyncSynced srvVer srvResp.updatedAt
                                }
                                }
                            }
                        stAfter <- get
                        io_ $ do
                            env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter)
                            env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
                        if hasNewerLocalMutation && stAfter.device.networkStatus == NetworkOnline
                            then pushUserPreferencesToServer env
                            else when (needDeferredPull && stAfter.device.networkStatus == NetworkOnline) $
                                triggerPreferencesPullOnly env
                    Left err
                        | isConflictError err && wsBefore.account.prefsSync.prefsConflictRetries < maxPrefsConflictRetries -> do
                            modifyWorkspaceM $ \ w -> w
                                { account = w.account
                                    { prefsSync = w.account.prefsSync
                                    { prefsDirty             = True
                                    , prefsNeedPullAfterPush = False
                                    , prefsConflictRetries   = w.account.prefsSync.prefsConflictRetries + 1
                                    , prefsSyncStatus        = PrefsSyncSyncing
                                    }
                                    }
                                }
                            withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stBefore.device.authSessionSeq uid) . fetchUserPreferences)
                        | isNetworkError err ->
                            modifyWorkspaceM $ \ w -> w
                                { account = w.account
                                    { prefsSync = w.account.prefsSync
                                    { prefsDirty             = True
                                    , prefsNeedPullAfterPush = False
                                    , prefsConflictRetries   = 0
                                    , prefsSyncStatus        = PrefsSyncPending
                                    }
                                    }
                                }
                        | otherwise -> do
                            modifyWorkspaceM $ \ w -> w
                                { account = w.account
                                    { prefsSync = w.account.prefsSync
                                    { prefsDirty             = True
                                    , prefsNeedPullAfterPush = False
                                    , prefsConflictRetries   = 0
                                    , prefsSyncStatus        = PrefsSyncError (formatApiClientError env.messages err)
                                    }
                                    }
                                }
                            stErr <- get
                            io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stErr))
            _ -> pure ()

-- | 'ServerCursorPositionsLoaded' アクションを処理する: @GET /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 結果)
handleServerCursorPositionsLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either ApiClientError CursorPositionsResponse
    -> Effect () () ClientState ClientAction
handleServerCursorPositionsLoaded env seqNo uid eRes =
    guardAuthResponse env seqNo eRes $ do
        st <- get
        case st.session of
            SessionWorkspace mode ws | authModeUserId mode == uid -> case eRes of
                Right srvResp ->
                    if ws.cursorState.cursorPositionsLoading
                        then modifyWorkspaceM (\ w -> w { cursorState = w.cursorState { cursorPendingServerResp = Just srvResp } })
                        else reconcileServerCursorPositions env uid srvResp
                Left _ -> pure ()
            _ -> pure ()

-- | 'ServerCursorPositionsSaved' アクションを処理する: @PUT /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 送信スナップショット, 結果)
handleServerCursorPositionsSaved ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Map DocumentId (Int, Int, UTCTime)
    -> Either ApiClientError BatchUpsertCursorsResponse
    -> Effect () () ClientState ClientAction
handleServerCursorPositionsSaved env seqNo uid sentSnapshot eRes =
    guardAuthResponse env seqNo eRes $ do
        stBefore <- get
        when (currentUserId stBefore == Just uid) $ do
            modifyWorkspaceM (\ w -> w { cursorState = w.cursorState { cursorPushInFlight = False } })
            case eRes of
                Right _ -> do
                    modifyWorkspaceM $ \ w ->
                        let reconcileOne ::
                                   (Set DocumentId, Set DocumentId, Map DocumentId DocumentCursorPosition)
                                -> (DocumentId, (Int, Int, UTCTime))
                                -> (Set DocumentId, Set DocumentId, Map DocumentId DocumentCursorPosition)
                            reconcileOne (dirtyAcc, stampAcc, posAcc) (docId, (sentOff, sentScroll, sentAt)) =
                                case Map.lookup docId posAcc of
                                    Nothing ->
                                        (Set.delete docId dirtyAcc, Set.delete docId stampAcc, posAcc)
                                    Just curPos
                                        | curPos.cursorOffset == sentOff && curPos.scrollTop == sentScroll ->
                                            let stamped :: DocumentCursorPosition
                                                stamped = DocumentCursorPosition
                                                    { ownerId      = curPos.ownerId
                                                    , docId        = curPos.docId
                                                    , cursorOffset = curPos.cursorOffset
                                                    , scrollTop    = curPos.scrollTop
                                                    , updatedAt    = max curPos.updatedAt sentAt
                                                    , continuity   = curPos.continuity
                                                    }
                                            in  ( Set.delete docId dirtyAcc
                                                , Set.delete docId stampAcc
                                                , Map.insert docId stamped posAcc
                                                )
                                        | otherwise ->
                                            (dirtyAcc, stampAcc, posAcc)

                            (nextDirty, nextNeedsStamp, nextPositions) =
                                foldl' reconcileOne (w.cursorState.dirtyCursorDocIds, w.cursorState.cursorNeedsStamp, w.cursorState.cursorPositions) (Map.toList sentSnapshot)
                        in  w
                            { cursorState = w.cursorState
                                { dirtyCursorDocIds = nextDirty
                                , cursorNeedsStamp  = nextNeedsStamp
                                , cursorPositions   = nextPositions
                                }
                            }
                    stAfter <- get
                    for_ (workspaceMaybe stAfter) $ \ wsAfter -> do
                        let hasValidRemaining :: Bool
                            hasValidRemaining =
                                any (\ did -> not (isLocalDocumentId did) && Map.member did wsAfter.cursorState.cursorPositions)
                                    (Set.toList wsAfter.cursorState.dirtyCursorDocIds)
                        when hasValidRemaining (flushDirtyCursorsToServer env)
                Left _ -> pure ()

-- | 'TriggerSyncPreferencesNow' アクションを処理する: ユーザー設定・カーソル位置のサーバ同期を手動トリガする
handleTriggerSyncPreferencesNow :: ClientEnv -> Effect () () ClientState ClientAction
handleTriggerSyncPreferencesNow env = do
    st <- get
    case st.session of
        SessionWorkspace mode ws
            | isJust (authModeSession mode)
                && st.device.networkStatus == NetworkOnline
                && not ws.ui.isLoggingOut
                && not ws.account.prefsSync.prefsPushInFlight
                && ws.account.prefsSync.prefsSyncStatus /= PrefsSyncSyncing -> do
                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsConflictRetries = 0 } } })
                triggerPreferencesAndCursorsSync env
        _ -> pure ()

-- | 'CursorPositionTimestamped' アクションを処理する: タイムスタンプ未添付の 'EvtCursorPositionChanged' に対する移動時刻確定通知 (認証世代, 所有者, 文書 ID, オフセット, スクロール, 継続状態, 移動 UTC 日時)
handleCursorPositionTimestamped ::
       SessionSeq
    -> UserId
    -> DocumentId
    -> Int
    -> Int
    -> LocalCursorContinuity
    -> UTCTime
    -> Effect () () ClientState ClientAction
handleCursorPositionTimestamped seqNo uid docId off scr cont movedAt = do
    st <- get
    when (seqNo == st.device.authSessionSeq && currentUserId st == Just uid) $
        modifyWorkspaceM $ \ w -> case Map.lookup docId w.cursorState.cursorPositions of
            Just curPos
                | curPos.ownerId == uid
                    && curPos.cursorOffset == off
                    && curPos.scrollTop == scr
                    && curPos.continuity == cont ->
                    w
                        { cursorState = w.cursorState
                            { cursorPositions  = Map.insert docId DocumentCursorPosition
                            { ownerId      = curPos.ownerId
                            , docId        = curPos.docId
                            , cursorOffset = curPos.cursorOffset
                            , scrollTop    = curPos.scrollTop
                            , updatedAt    = max curPos.updatedAt movedAt
                            , continuity   = curPos.continuity
                            }
                            w.cursorState.cursorPositions
                            , cursorNeedsStamp = Set.delete docId w.cursorState.cursorNeedsStamp
                            }
                        }
            _ -> w

-- | 'UserExtensionPrefsLoaded' アクションを処理する: IndexedDB からユーザー別の拡張機能・ショートカット設定を読み込んだ結果 (認証世代, ローカル変更世代, 所有者, 結果)
handleUserExtensionPrefsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq UserPrefsMutationTag
    -> UserId
    -> Either Text (Maybe UserExtensionPrefs)
    -> Effect () () ClientState ClientAction
handleUserExtensionPrefsLoaded env seqNo expectedMutSeq uid ePrefs = do
    stBefore <- get
    case stBefore.session of
        SessionWorkspace mode wsBefore
            | stBefore.device.authSessionSeq == seqNo && authModeUserId mode == uid -> do
                let wasInitialBootLoad :: Bool
                    wasInitialBootLoad = not wsBefore.account.prefsSync.prefsLocalLoaded

                    canApply :: Bool
                    canApply = not wsBefore.account.prefsSync.prefsPushInFlight

                    mutatedDuringBoot :: Bool
                    mutatedDuringBoot =
                        canApply
                            && wasInitialBootLoad
                            && wsBefore.account.prefsSync.prefsLocalLoading
                            && wsBefore.account.prefsSync.prefsDirty
                            && wsBefore.account.prefsSync.userPrefsMutationSeq > expectedMutSeq

                    shouldApplyDirect :: Bool
                    shouldApplyDirect =
                        canApply
                            && wsBefore.account.prefsSync.userPrefsMutationSeq == expectedMutSeq

                    prevDisplay :: DisplaySettings
                    prevDisplay = stBefore.device.displaySettings
                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsLocalLoaded = True, prefsLocalLoading = False } } })
                if mutatedDuringBoot
                    then do
                        case ePrefs of
                            Right (Just loadedPrefs) -> do
                                let loadedPayload :: UserPreferencesPayload
                                    loadedPayload = userExtensionPrefsToServerPayload loadedPrefs

                                    mergedBootPayload :: UserPreferencesPayload
                                    mergedBootPayload = mergeUserPreferencesPayload
                                        (Just (defaultSessionBaselinePayload stBefore))
                                        loadedPayload
                                        (userExtensionPrefsToServerPayload (currentUserExtensionPrefs stBefore))
                                modify $ \ s ->
                                    let localOnlyLoadedGoals :: Map DocumentId Int
                                        localOnlyLoadedGoals =
                                            Map.filterWithKey (\ did _ -> isLocalDocumentId did) loadedPrefs.writingGoals

                                        prevServerLoaded :: Bool
                                        prevServerLoaded = withWorkspaceOr False (.account.prefsSync.prefsServerLoaded) s

                                        prevUserDisplayLoadedOrEdited :: Bool
                                        prevUserDisplayLoadedOrEdited = withWorkspaceOr False (.account.prefsSync.prefsUserDisplayLoadedOrEdited) s

                                        withLocalGoals :: ClientState
                                        withLocalGoals = modifyWorkspace
                                            (\ w -> w
                                                { editor  = w.editor
                                                    { writingStats = setWritingGoals (Map.union w.editor.writingStats.writingGoals localOnlyLoadedGoals) w.editor.writingStats
                                                    }
                                                , account = w.account { prefsSync = w.account.prefsSync { prefsLocalLoading = False } }
                                                }
                                            )
                                            s

                                        applied :: ClientState
                                        applied = applyServerPayloadToState
                                            loadedPrefs.prefsVersion
                                            Nothing
                                            True
                                            loadedPrefs.lastSyncedPayload
                                            mergedBootPayload
                                            withLocalGoals
                                    in  modifyWorkspace
                                            (\ w -> w
                                                { account = w.account
                                                    { prefsSync = w.account.prefsSync
                                                    { prefsServerLoaded              = prevServerLoaded
                                                    , prefsLocalBasePayload          = Just loadedPayload
                                                    , prefsUserDisplayLoadedOrEdited =
                                                        prevUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                                    }
                                                    }
                                                }
                                            )
                                            applied
                            _ ->
                                modify $ \ s -> modifyWorkspace
                                    (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } } })
                                    s
                        stMergedBoot <- get
                        io_ $ do
                            env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stMergedBoot)
                            env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
                        when (stMergedBoot.device.displaySettings /= prevDisplay) $
                            syncDisplaySettingsToDomAndEditor env
                        syncEditorShortcuts env
                        for_ (workspaceWithMode stMergedBoot) $ \ (modeM, wsM) ->
                            case wsM.account.prefsSync.prefsPendingServerResp of
                                Just srvResp -> do
                                    modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsPendingServerResp = Nothing } } })
                                    reconcileServerUserPreferences env uid srvResp
                                Nothing ->
                                    when (isJust (authModeSession modeM)
                                            && stMergedBoot.device.networkStatus == NetworkOnline
                                            && not wsM.ui.isLoggingOut
                                            && wsM.account.prefsSync.prefsServerLoaded
                                            && not wsM.account.prefsSync.prefsPushInFlight) $
                                        pushUserPreferencesToServer env
                    else do
                        when shouldApplyDirect $ case ePrefs of
                            Right (Just loadedPrefs) -> do
                                let loadedPayload :: UserPreferencesPayload
                                    loadedPayload = userExtensionPrefsToServerPayload loadedPrefs
                                modify $ \ s -> case s.session of
                                    SessionWorkspace m w ->
                                        let allCatalogIds :: Set ExtensionId
                                            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.device.extensionCatalog)

                                            knownCmdKeys :: Set (ExtensionId, CommandId)
                                            knownCmdKeys = knownExtensionCommandKeys s

                                            sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
                                            sanitizedParams = Map.restrictKeys loadedPrefs.commandParams knownCmdKeys

                                            sanitizedShortcuts :: CustomShortcutMap
                                            sanitizedShortcuts =
                                                sanitizeCustomShortcuts s.device.shortcutPlatform knownCmdKeys loadedPrefs.customShortcuts

                                            sanitizedGoals :: Map DocumentId Int
                                            sanitizedGoals = sanitizeWritingGoalsMap loadedPrefs.writingGoals

                                            nextDisplay :: DisplaySettings
                                            nextDisplay = case loadedPrefs.syncedDisplay of
                                                Just sd | s.device.displaySettings.device.syncDisplaySettings ->
                                                    applySyncedDisplaySettings sd s.device.displaySettings
                                                _ -> s.device.displaySettings

                                            nextStatus :: PrefsSyncStatus
                                            nextStatus
                                                | loadedPrefs.prefsDirty = PrefsSyncPending
                                                | loadedPrefs.prefsVersion > 0 = case w.account.prefsSync.prefsSyncStatus of
                                                    PrefsSyncSynced prevV prevAt | prevV == loadedPrefs.prefsVersion ->
                                                        PrefsSyncSynced prevV prevAt
                                                    _ ->
                                                        PrefsSyncSynced loadedPrefs.prefsVersion Nothing
                                                | otherwise = case w.account.prefsSync.prefsSyncStatus of
                                                    PrefsSyncPending -> PrefsSyncIdle
                                                    other            -> other
                                        in  ClientState
                                                { device  = s.device { displaySettings = nextDisplay }
                                                , session = SessionWorkspace m w
                                                    { organize = w.organize
                                                        { savedSearch = setSavedSearches (sanitizeSavedSearches loadedPrefs.savedSearches) w.organize.savedSearch
                                                        }
                                                    , editor   = w.editor
                                                        { writingStats = w.editor.writingStats
                                                        { writingGoals = sanitizedGoals
                                                        , goalInput    =
                                                            if isStatsPopoverOpen s
                                                                then w.editor.writingStats.goalInput
                                                                else maybe "" (Txt.pack . show) (selectedDocId s >>= (`Map.lookup` sanitizedGoals))
                                                        }
                                                        }
                                                    , tools    = w.tools
                                                        { extRuntime      = w.tools.extRuntime
                                                        { enabledExtensions   = Set.intersection loadedPrefs.enabledIds allCatalogIds
                                                        , pinnedQuickCommands = sanitizePinnedQuickCommands knownCmdKeys loadedPrefs.pinnedQuickCommands
                                                        , saveHookCommands    = sanitizeSaveHookCommands (knownSaveHookCommandKeys s) loadedPrefs.saveHookCommands
                                                        , extensionParams     = sanitizedParams
                                                        }
                                                        , customShortcuts = sanitizedShortcuts
                                                        , macroStore      = sanitizeMacroStore loadedPrefs.keyboardMacros
                                                        , shortcutEditor  = w.tools.shortcutEditor { pendingConflict = Nothing }
                                                        }
                                                    , account  = w.account
                                                        { prefsSync = w.account.prefsSync
                                                        { prefsVersion                   = loadedPrefs.prefsVersion
                                                        , prefsDirty                     = loadedPrefs.prefsDirty
                                                        , prefsLastSyncedPayload         = loadedPrefs.lastSyncedPayload
                                                        , prefsLocalBasePayload          = Just loadedPayload
                                                        , prefsUserDisplayLoadedOrEdited =
                                                            w.account.prefsSync.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                                        , prefsSyncStatus                = nextStatus
                                                        }
                                                        }
                                                    }
                                                }
                                    _ -> s
                                stAfterLocalApply <- get
                                when (stAfterLocalApply.device.displaySettings /= prevDisplay) $
                                    syncDisplaySettingsToDomAndEditor env
                                syncEditorShortcuts env
                            Right Nothing -> do
                                when wasInitialBootLoad $
                                    modify $ \ s -> modifyWorkspace
                                        (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } } })
                                        s
                                syncEditorShortcuts env
                            Left _ -> do
                                when wasInitialBootLoad $
                                    modify $ \ s -> modifyWorkspace
                                        (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } } })
                                        s
                                syncEditorShortcuts env
                        when canApply $ do
                            stAfterLocal <- get
                            for_ (workspaceMaybe stAfterLocal >>= (.account.prefsSync.prefsPendingServerResp)) $ \ srvResp -> do
                                modifyWorkspaceM (\ w -> w { account = w.account { prefsSync = w.account.prefsSync { prefsPendingServerResp = Nothing } } })
                                reconcileServerUserPreferences env uid srvResp
        _ -> pure ()

-- | 'CachedTemplatesLoaded' アクションを処理する: 独立ストア (@cached_templates@) から
-- 読み込んだユーザー別テンプレートキャッシュを反映する (M78 RF-WEB-05)。
handleCachedTemplatesLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either Text [DocumentTemplate]
    -> Effect () () ClientState ClientAction
handleCachedTemplatesLoaded env authSeq uid eTemplates = do
    stBefore <- get
    case stBefore.session of
        SessionWorkspace mode wsBefore
            | stBefore.device.authSessionSeq == authSeq && authModeUserId mode == uid -> case eTemplates of
                Right loadedTpls ->
                    if wsBefore.tools.templateModal.serverLoaded
                        then when (wsBefore.tools.templates /= loadedTpls) (persistCachedTemplates env)
                        else modifyWorkspaceM (\ w -> w { tools = w.tools { templates = loadedTpls } })
                Left _ -> pure ()
        _ -> pure ()

-- | 'RecentDocIdsLoaded' アクションを処理する: 独立ストア (@user_local_state@) から
-- 読み込んだ最近開いた文書 ID 履歴をマージ反映し、以後の変更を軽量保存可能にする (M78 RF-WEB-05)。
handleRecentDocIdsLoaded ::
       ClientEnv
    -> SessionSeq
    -> UserId
    -> Either Text [DocumentId]
    -> Effect () () ClientState ClientAction
handleRecentDocIdsLoaded env authSeq uid eRecent = do
    stBefore <- get
    case stBefore.session of
        SessionWorkspace mode wsBefore
            | stBefore.device.authSessionSeq == authSeq
                && authModeUserId mode == uid
                && not wsBefore.tools.quickPalette.localRecentLoaded -> case eRecent of
                Right loadedIds -> do
                    let merged :: [DocumentId]
                        merged = sanitizeRecentDocIds (wsBefore.tools.quickPalette.recentDocIds <> loadedIds)
                    modifyWorkspaceM $ \ w -> w
                        { tools = w.tools
                            { quickPalette = w.tools.quickPalette
                            { recentDocIds      = merged
                            , localRecentLoaded = True
                            }
                            }
                        }
                    when (merged /= loadedIds) (persistLocalRecentDocIds env)
                Left _ -> do
                    modifyWorkspaceM $ \ w -> w
                        { tools = w.tools { quickPalette = w.tools.quickPalette { localRecentLoaded = True } }
                        }
                    unless (null wsBefore.tools.quickPalette.recentDocIds) (persistLocalRecentDocIds env)
        _ -> pure ()

-- | ユーザー設定・テンプレートキャッシュ・最近開いた文書・カーソル位置の同期サブアクションを処理する。
handlePrefsSyncAction :: ClientEnv -> PrefsSyncAction -> Effect () () ClientState ClientAction
handlePrefsSyncAction env action = case action of
    UserExtensionPrefsLoaded a1 a2 a3 a4 ->
        handleUserExtensionPrefsLoaded env a1 a2 a3 a4
    CachedTemplatesLoaded a1 a2 a3 ->
        handleCachedTemplatesLoaded env a1 a2 a3
    RecentDocIdsLoaded a1 a2 a3 ->
        handleRecentDocIdsLoaded env a1 a2 a3
    ServerUserPreferencesLoaded a1 a2 a3 ->
        handleServerUserPreferencesLoaded env a1 a2 a3
    ServerUserPreferencesSaved a1 a2 a3 a4 ->
        handleServerUserPreferencesSaved env a1 a2 a3 a4
    ServerCursorPositionsLoaded a1 a2 a3 ->
        handleServerCursorPositionsLoaded env a1 a2 a3
    ServerCursorPositionsSaved a1 a2 a3 a4 ->
        handleServerCursorPositionsSaved env a1 a2 a3 a4
    TriggerSyncPreferencesNow ->
        handleTriggerSyncPreferencesNow env
    CursorPositionTimestamped a1 a2 a3 a4 a5 a6 a7 ->
        handleCursorPositionTimestamped a1 a2 a3 a4 a5 a6 a7
