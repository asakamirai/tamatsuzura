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
    , flushDirtyCursorsToServer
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
    , updateUserPreferences
    , upsertUserCursorPositions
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
    , NetworkStatus(..)
    , OfflineStore(..)
    , SyncedDisplayPrefs
    , TabSyncEvent(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , clampCursorOffsetToBody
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
    , AuthState(..)
    , currentAuthSession
    , currentUserId
    , EditorDraft(..)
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
    )
import           TamaTsuzura.Client.Update.Core
    ( syncDisplaySettingsToDomAndEditor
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
    for_ (currentUserId stBefore) $ \ uid -> do
        let isOnlineAuthed :: Bool
            isOnlineAuthed =
                isJust (currentAuthSession stBefore)
                    && stBefore.networkStatus == NetworkOnline
                    && not stBefore.isLoggingOut
        modify $ \ s -> s
            { prefsSync = s.prefsSync
                { prefsDirty           = True
                , prefsConflictRetries = 0
                , prefsSyncStatus      =
                if isOnlineAuthed && s.prefsSync.prefsLocalLoaded
                    then PrefsSyncSyncing
                    else PrefsSyncPending
                }
            }
        stNow <- get
        -- 起動時の IndexedDB user_ext_prefs 読込進行中 (prefsLocalLoading == True) は
        -- 未読込の既定値で既存の IndexedDB 設定を上書き破壊しないよう永続化を遅延し、
        -- UserExtensionPrefsLoaded 到着時の 3-way マージ後に一括永続化する。
        unless stNow.prefsSync.prefsLocalLoading $ do
            let prefs :: UserExtensionPrefs
                prefs = currentUserExtensionPrefs stNow
            io_ $ do
                env.offlineStore.putUserExtensionPrefs uid prefs
                env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
        when (isOnlineAuthed && stNow.prefsSync.prefsLocalLoaded && not stNow.prefsSync.prefsLocalLoading && not stNow.prefsSync.prefsPushInFlight) $
            if stNow.prefsSync.prefsServerLoaded
                then pushUserPreferencesToServer env
                else withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.authSessionSeq uid) . fetchUserPreferences)

-- | 端末ローカル専用の最近開いた文書履歴 (@recentDocIds@) のみを独立ストア (@user_local_state@) へ軽量保存する (M78 RF-WEB-05)。
-- @user_ext_prefs@・@cached_templates@ の再シリアライズやサーバ同期 (@PUT /api/auth/preferences@) を一切発火しない。
persistLocalRecentDocIds :: ClientEnv -> Effect () () ClientState ClientAction
persistLocalRecentDocIds env = do
    stNow <- get
    when (stNow.quickPalette.localRecentLoaded && not stNow.isLoggingOut) $
        for_ (currentUserId stNow) $ \ uid ->
            io_ (env.offlineStore.putRecentDocIds uid (sanitizeRecentDocIds stNow.quickPalette.recentDocIds))

-- | 端末ローカル専用のテンプレートキャッシュのみを独立ストア (@cached_templates@) へ保存する (M78 RF-WEB-05)。
persistCachedTemplates :: ClientEnv -> Effect () () ClientState ClientAction
persistCachedTemplates env = do
    stNow <- get
    unless stNow.isLoggingOut $
        for_ (currentUserId stNow) $ \ uid ->
            io_ (env.offlineStore.putCachedTemplates uid stNow.templates)

-- | マルチ端末同期対象の表示設定フィールド ('SyncedDisplayPrefs') を型安全に更新し、DOM／CodeMirror 反映およびローカル／サーバ永続化を行う。
applySyncedDisplayUpdate ::
       ClientEnv
    -> (SyncedDisplayPrefs -> SyncedDisplayPrefs)
    -> Maybe (SyncedDisplayPrefs -> EditorCommand)
    -> Effect () () ClientState ClientAction
applySyncedDisplayUpdate env updateFn mEditorCmd = do
    st <- get
    let nextSynced :: SyncedDisplayPrefs
        nextSynced = updateFn st.displaySettings.synced

        nextDs :: DisplaySettings
        nextDs = st.displaySettings { synced = nextSynced }

        isAuthed :: Bool
        isAuthed = isJust (currentUserId st)
    if isAuthed
        then do
            let preEditSnap :: Maybe SyncedDisplaySettings
                preEditSnap = case st.prefsSync.prefsPreEditDisplay of
                    Just existing -> Just existing
                    Nothing       -> Just st.displaySettings.synced
            modify $ \ s -> s
                { displaySettings                = nextDs
                , prefsSync = s.prefsSync
                    { prefsPreEditDisplay            =
                    if nextDs.device.syncDisplaySettings
                        then preEditSnap
                        else s.prefsSync.prefsPreEditDisplay
                    , prefsUserDisplayLoadedOrEdited =
                    s.prefsSync.prefsUserDisplayLoadedOrEdited || nextDs.device.syncDisplaySettings
                    }
                }
            io_ $ do
                env.offlineStore.saveDisplaySettings nextDs
                for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextSynced))
            when nextDs.device.syncDisplaySettings $ do
                modify (\ s -> s { prefsSync = s.prefsSync { userPrefsMutationSeq = nextReqSeq s.prefsSync.userPrefsMutationSeq } })
                persistCurrentUserPrefs env
        else do
            modify (\ s -> s { displaySettings = nextDs, guestDisplaySettings = nextDs })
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
        nextDs = st.displaySettings { device = updateFn st.displaySettings.device }

        isAuthed :: Bool
        isAuthed = isJust (currentUserId st)
    if isAuthed
        then do
            modify (\ s -> s { displaySettings = nextDs })
            io_ (env.offlineStore.saveDisplaySettings nextDs)
        else do
            modify (\ s -> s { displaySettings = nextDs, guestDisplaySettings = nextDs })
            io_ $ do
                env.offlineStore.saveDisplaySettings nextDs
                env.offlineStore.saveGuestDisplaySettings nextDs

-- | 現在のクライアント状態から IndexedDB (@user_ext_prefs@) 保存用の 'UserExtensionPrefs' スナップショットを組み立てる。
currentUserExtensionPrefs :: ClientState -> UserExtensionPrefs
currentUserExtensionPrefs stNow =
    let syncedDisp :: Maybe SyncedDisplaySettings
        syncedDisp
            | stNow.displaySettings.device.syncDisplaySettings && stNow.prefsSync.prefsUserDisplayLoadedOrEdited =
                Just (extractSyncedDisplaySettings stNow.displaySettings)
            | otherwise =
                stNow.prefsSync.prefsLastSyncedPayload >>= (.display)
    in  UserExtensionPrefs
            { enabledIds        = stNow.extRuntime.enabledExtensions
            , commandParams     = stNow.extRuntime.extensionParams
            , customShortcuts   = stNow.customShortcuts
            , keyboardMacros    = stNow.macroStore
            , writingGoals      = sanitizeWritingGoalsMap stNow.writingStats.writingGoals
            , savedSearches     = sanitizeSavedSearches stNow.savedSearch.savedSearches
            , pinnedQuickCommands = stNow.extRuntime.pinnedQuickCommands
            , saveHookCommands    = stNow.extRuntime.saveHookCommands
            , syncedDisplay     = syncedDisp
            , prefsVersion      = max 0 stNow.prefsSync.prefsVersion
            , prefsDirty        = stNow.prefsSync.prefsDirty
            , lastSyncedPayload = stNow.prefsSync.prefsLastSyncedPayload
            }

-- | 未変更判定の基準となるゲスト表示設定ベースの初期 'UserPreferencesPayload' を生成する。
defaultSessionBaselinePayload :: ClientState -> UserPreferencesPayload
defaultSessionBaselinePayload stNow =
    let baseDisplay :: Maybe SyncedDisplaySettings
        baseDisplay = case stNow.prefsSync.prefsPreEditDisplay of
            Just preEdit -> Just preEdit
            Nothing ->
                if stNow.prefsSync.prefsUserDisplayLoadedOrEdited
                    then Just (extractSyncedDisplaySettings stNow.guestDisplaySettings)
                    else Nothing
    in  userExtensionPrefsToServerPayload UserExtensionPrefs
            { enabledIds        = defaultEnabledExtensions stNow.extRuntime.extensionCatalog
            , commandParams     = Map.empty
            , customShortcuts   = Map.empty
            , keyboardMacros    = defaultMacroStore
            , writingGoals      = Map.empty
            , savedSearches     = []
            , pinnedQuickCommands = Nothing
            , saveHookCommands    = []
            , syncedDisplay     = baseDisplay
            , prefsVersion      = 0
            , prefsDirty        = False
            , lastSyncedPayload = Nothing
            }

hasLocalPrefCustomizations :: ClientState -> Bool
hasLocalPrefCustomizations stNow =
    stNow.prefsSync.prefsDirty
        || stNow.extRuntime.enabledExtensions /= defaultEnabledExtensions stNow.extRuntime.extensionCatalog
        || not (Map.null stNow.extRuntime.extensionParams)
        || not (Map.null stNow.customShortcuts)
        || stNow.macroStore /= defaultMacroStore
        || not (Map.null (Map.filterWithKey (\ did _ -> not (isLocalDocumentId did)) stNow.writingStats.writingGoals))
        || not (null stNow.savedSearch.savedSearches)
        || isJust stNow.extRuntime.pinnedQuickCommands
        || not (null stNow.extRuntime.saveHookCommands)
        || (stNow.displaySettings.device.syncDisplaySettings
                && extractSyncedDisplaySettings stNow.displaySettings /= extractSyncedDisplaySettings stNow.guestDisplaySettings)

-- | サーバ上の最新ユーザー設定 (@GET /api/me/preferences@) のみをプル取得する。
triggerPreferencesPullOnly :: ClientEnv -> Effect () () ClientState ClientAction
triggerPreferencesPullOnly env = do
    stNow <- get
    case stNow.authState of
        AuthAuthenticated session
            | stNow.networkStatus == NetworkOnline
                && not stNow.isLoggingOut
                && not stNow.prefsSync.prefsPushInFlight -> do
                modify (\ s -> s { prefsSync = s.prefsSync { prefsSyncStatus = PrefsSyncSyncing } })
                withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.authSessionSeq session.user.id) . fetchUserPreferences)
        _ -> pure ()

-- | サーバとのユーザー設定プルおよびダーティなカーソル位置の一括同期を開始する。
triggerPreferencesAndCursorsSync :: ClientEnv -> Effect () () ClientState ClientAction
triggerPreferencesAndCursorsSync env = do
    stNow <- get
    case stNow.authState of
        AuthAuthenticated session
            | stNow.networkStatus == NetworkOnline && not stNow.isLoggingOut -> do
                unless stNow.prefsSync.prefsPushInFlight $ do
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsSyncStatus = PrefsSyncSyncing } })
                    withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stNow.authSessionSeq session.user.id) . fetchUserPreferences)
                flushDirtyCursorsToServer env
                withAuthedApi env (fmap (PrefsSyncAct . ServerCursorPositionsLoaded stNow.authSessionSeq session.user.id) . fetchUserCursorPositions)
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
applyServerPayloadToState nextVer mUpdatedAt nextDirty nextLastSynced payload s =
    let converted :: UserExtensionPrefs
        converted = serverPayloadToUserExtensionPrefs nextVer payload s.writingStats.writingGoals

        allCatalogIds :: Set ExtensionId
        allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.extRuntime.extensionCatalog)

        knownCmdKeys :: Set (ExtensionId, CommandId)
        knownCmdKeys = knownExtensionCommandKeys s

        sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
        sanitizedParams = Map.restrictKeys converted.commandParams knownCmdKeys

        sanitizedShortcuts :: CustomShortcutMap
        sanitizedShortcuts =
            sanitizeCustomShortcuts s.shortcutPlatform knownCmdKeys converted.customShortcuts

        sanitizedGoals :: Map DocumentId Int
        sanitizedGoals = sanitizeWritingGoalsMap converted.writingGoals

        nextDisplay :: DisplaySettings
        nextDisplay = case converted.syncedDisplay of
            Just sd | s.displaySettings.device.syncDisplaySettings ->
                applySyncedDisplaySettings sd s.displaySettings
            _ -> s.displaySettings
    in  s
            { extRuntime = s.extRuntime
                { enabledExtensions              = Set.intersection converted.enabledIds allCatalogIds
                , pinnedQuickCommands            = sanitizePinnedQuickCommands knownCmdKeys converted.pinnedQuickCommands
                , saveHookCommands               = sanitizeSaveHookCommands (knownSaveHookCommandKeys s) converted.saveHookCommands
                , extensionParams                = sanitizedParams
                }
            , customShortcuts                = sanitizedShortcuts
            , macroStore                     = sanitizeMacroStore converted.keyboardMacros
            , writingStats = s.writingStats
                { writingGoals                   = sanitizedGoals
                , goalInput                      =
                if s.writingStats.statsPopoverOpen
                    then s.writingStats.goalInput
                    else maybe "" (Txt.pack . show) (s.selectedDocument >>= (\ doc -> Map.lookup doc.id sanitizedGoals))
                }
            , savedSearch = setSavedSearches (sanitizeSavedSearches converted.savedSearches) s.savedSearch
            , displaySettings                = nextDisplay
            , prefsSync = s.prefsSync
                { prefsVersion                   = max 0 nextVer
                , prefsDirty                     = nextDirty
                , prefsLastSyncedPayload         = nextLastSynced
                , prefsUserDisplayLoadedOrEdited =
                s.prefsSync.prefsUserDisplayLoadedOrEdited || isJust converted.syncedDisplay
                , prefsServerLoaded              = True
                , prefsSyncStatus                =
                if nextDirty
                    then PrefsSyncPending
                    else PrefsSyncSynced (max 0 nextVer) mUpdatedAt
                }
            , shortcutEditor                 = s.shortcutEditor
                { pendingConflict    = Nothing
                , confirmingResetAll = False
                }
            }

-- | ローカル設定とサーバ設定のバージョン・ダーティ状態を突き合わせ、採用・マージ・再プッシュを調停する。
reconcileServerUserPreferences ::
       ClientEnv
    -> UserId
    -> UserPreferencesResponse
    -> Effect () () ClientState ClientAction
reconcileServerUserPreferences env uid srvResp = do
    st <- get
    let localPayload :: UserPreferencesPayload
        localPayload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)

        srvVer :: Int
        srvVer = nonNegativeIntValue srvResp.version
    if srvVer <= 0
        then if hasLocalPrefCustomizations st
            then do
                let hasCustomDisplay :: Bool
                    hasCustomDisplay =
                        st.displaySettings.device.syncDisplaySettings
                            && extractSyncedDisplaySettings st.displaySettings /= extractSyncedDisplaySettings st.guestDisplaySettings
                modify $ \ s -> s
                    { prefsSync = s.prefsSync
                        { prefsVersion                   = 0
                        , prefsDirty                     = True
                        , prefsServerLoaded              = True
                        , prefsUserDisplayLoadedOrEdited = s.prefsSync.prefsUserDisplayLoadedOrEdited || hasCustomDisplay
                        , prefsSyncStatus                = PrefsSyncSyncing
                        }
                    }
                stAfter <- get
                io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                pushUserPreferencesToServer env
            else
                modify $ \ s -> s
                    { prefsSync = s.prefsSync
                        { prefsVersion           = 0
                        , prefsDirty             = False
                        , prefsServerLoaded      = True
                        , prefsConflictRetries   = 0
                        , prefsSyncStatus        = PrefsSyncSynced 0 Nothing
                        }
                    }
        else if not st.prefsSync.prefsDirty
            then do
                let prevDisplay :: DisplaySettings
                    prevDisplay = st.displaySettings
                modify $ \ s ->
                    (applyServerPayloadToState
                        srvVer
                        srvResp.updatedAt
                        False
                        (Just srvResp.preferences)
                        srvResp.preferences
                        s)
                        { prefsSync = (applyServerPayloadToState
                        srvVer
                        srvResp.updatedAt
                        False
                        (Just srvResp.preferences)
                        srvResp.preferences
                        s).prefsSync
                            { prefsConflictRetries = 0
                            , prefsPreEditDisplay  = Nothing
                            }
                        }
                stAfter <- get
                io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                when (stAfter.displaySettings /= prevDisplay) $
                    syncDisplaySettingsToDomAndEditor env
                syncEditorShortcuts env
            else do
                let effectiveBase :: Maybe UserPreferencesPayload
                    effectiveBase = case st.prefsSync.prefsLastSyncedPayload of
                        Just lastSynced -> Just lastSynced
                        Nothing ->
                            let base0 :: UserPreferencesPayload
                                base0 = fromMaybe (defaultSessionBaselinePayload st) st.prefsSync.prefsLocalBasePayload
                                baseDisp :: Maybe SyncedDisplaySettings
                                baseDisp = base0.display <|> st.prefsSync.prefsPreEditDisplay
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
                    prevDisplay = st.displaySettings
                modify $ \ s ->
                    (applyServerPayloadToState
                        srvVer
                        srvResp.updatedAt
                        (not alreadyMatchesServer)
                        (Just srvResp.preferences)
                        mergedPayload
                        s)
                        { prefsSync = (applyServerPayloadToState
                        srvVer
                        srvResp.updatedAt
                        (not alreadyMatchesServer)
                        (Just srvResp.preferences)
                        mergedPayload
                        s).prefsSync
                            { prefsConflictRetries = if alreadyMatchesServer then 0 else s.prefsSync.prefsConflictRetries
                            , prefsPreEditDisplay  = Nothing
                            }
                        }
                stAfter <- get
                io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                when (stAfter.displaySettings /= prevDisplay) $
                    syncDisplaySettingsToDomAndEditor env
                syncEditorShortcuts env
                unless alreadyMatchesServer $
                    pushUserPreferencesToServer env

-- | 現在のローカルユーザー設定を楽観ロック付きでサーバへ保存 (@PUT /api/me/preferences@) する。
pushUserPreferencesToServer :: ClientEnv -> Effect () () ClientState ClientAction
pushUserPreferencesToServer env = do
    st <- get
    case st.authState of
        AuthAuthenticated session
            | st.networkStatus == NetworkOnline
                && not st.isLoggingOut
                && st.prefsSync.prefsLocalLoaded
                && st.prefsSync.prefsServerLoaded
                && not st.prefsSync.prefsPushInFlight -> do
                let authSeq :: SessionSeq
                    authSeq = st.authSessionSeq

                    sentMutSeq :: ReqSeq UserPrefsMutationTag
                    sentMutSeq = st.prefsSync.userPrefsMutationSeq

                    uid :: UserId
                    uid = session.user.id

                    payload :: UserPreferencesPayload
                    payload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)

                    req :: UpdateUserPreferencesRequest
                    req = UpdateUserPreferencesRequest
                        { baseVersion = Just (max 0 st.prefsSync.prefsVersion)
                        , preferences = payload
                        }
                modify $ \ s -> s
                    { prefsSync = s.prefsSync
                        { prefsPushInFlight = True
                        , prefsSyncStatus   = PrefsSyncSyncing
                        }
                    }
                withAuthedApi env (\ api -> PrefsSyncAct . ServerUserPreferencesSaved authSeq sentMutSeq uid <$> updateUserPreferences api session.csrfToken req)
        _ -> pure ()

-- | 変更済みの文書カーソル位置をバッチ上限単位でサーバへ送信 (@PUT /api/me/cursors@) する。
flushDirtyCursorsToServer :: ClientEnv -> Effect () () ClientState ClientAction
flushDirtyCursorsToServer env = do
    st <- get
    case st.authState of
        AuthAuthenticated session
            | st.networkStatus == NetworkOnline
                && not st.isLoggingOut
                && not st.cursorPushInFlight
                && not (Set.null st.dirtyCursorDocIds) -> do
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
                                        else case Map.lookup did st.cursorPositions of
                                            Just pos | pos.ownerId == uid -> Just pos
                                            _                             -> Nothing)
                                (Set.toList st.dirtyCursorDocIds)
                if null candidates
                    then
                        modify (\ s -> s { dirtyCursorDocIds = Set.empty })
                    else do
                        let authSeq :: SessionSeq
                            authSeq = st.authSessionSeq

                            needsStampSet :: Set DocumentId
                            needsStampSet = st.cursorNeedsStamp
                        modify (\ s -> s { cursorPushInFlight = True })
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
                                <$> upsertUserCursorPositions api session.csrfToken req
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
    let eligibleServer :: [SyncedCursorPosition]
        eligibleServer =
            filter (\ pos -> not (Set.member pos.documentId st.dirtyCursorDocIds)) srvResp.cursors

        (mergedMap, updatedEntries) =
            mergeServerCursorPositions uid eligibleServer st.cursorPositions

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
    modify $ \ s -> s
        { cursorPositions   = mergedMap
        , dirtyCursorDocIds = Set.union s.dirtyCursorDocIds locallyNewerIds
        }
    unless (null updatedEntries) $
        io_ (env.offlineStore.putCursorPositions updatedEntries)
    stAfter <- get
    case stAfter.selectedDocument of
        Just selDoc
            | any (\ p -> p.docId == selDoc.id) updatedEntries
                && not (Set.member selDoc.id stAfter.cursorTouchedInSession)
                && not (Set.member selDoc.id stAfter.dirtyCursorDocIds)
                && not (isCurrentDocumentDirty stAfter)
                && not stAfter.hasPendingEditorBody
                && isNothing stAfter.savingDocument
                && not stAfter.canUndo
                && not stAfter.canRedo ->
                syncEditorForOpen env True
        _ -> pure ()
    unless (Set.null stAfter.dirtyCursorDocIds) $
        flushDirtyCursorsToServer env

-- | 文書切替・離脱前に現在選択中文書の最新カーソル位置を即時確定し、ローカル保存およびサーバ同期対象へ登録する。
flushSelectedCursorPosition :: ClientEnv -> Effect () () ClientState ClientAction
flushSelectedCursorPosition env = do
    st <- get
    case (currentUserId st, st.selectedDocument) of
        (Just uid, Just doc) ->
            let (fallbackOffset, fallbackScroll) = case Map.lookup doc.id st.cursorPositions of
                    Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop)
                    _                             -> (st.editorStats.selectionEnd, 0)
            in  io_ $ do
                    now <- env.getCurrentUtcTime
                    env.offlineStore.flushCursorPosition DocumentCursorPosition
                        { ownerId      = uid
                        , docId        = doc.id
                        , cursorOffset = clampCursorOffsetToBody (toText st.draft.body) fallbackOffset
                        , scrollTop    = normalizeScrollTop fallbackScroll
                        , updatedAt    = now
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
        when (currentUserId st == Just uid && not st.prefsSync.prefsPushInFlight) $ case eRes of
            Right srvResp ->
                if st.prefsSync.prefsLocalLoaded
                    then reconcileServerUserPreferences env uid srvResp
                    else modify (\ s -> s { prefsSync = s.prefsSync { prefsPendingServerResp = Just srvResp } })
            Left err ->
                modify $ \ s -> s
                    { prefsSync = s.prefsSync
                        { prefsSyncStatus =
                        if isNetworkError err
                            then if s.prefsSync.prefsDirty then PrefsSyncPending else PrefsSyncIdle
                            else PrefsSyncError (formatApiClientError env.messages err)
                        }
                    }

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
        when (currentUserId stBefore == Just uid) $ do
            modify (\ s -> s { prefsSync = s.prefsSync { prefsPushInFlight = False } })
            case eRes of
                Right srvResp -> do
                    let hasNewerLocalMutation :: Bool
                        hasNewerLocalMutation = stBefore.prefsSync.userPrefsMutationSeq /= sentMutSeq

                        needDeferredPull :: Bool
                        needDeferredPull = stBefore.prefsSync.prefsNeedPullAfterPush && not hasNewerLocalMutation

                        srvVer :: Int
                        srvVer = nonNegativeIntValue srvResp.version
                    modify $ \ s -> s
                        { prefsSync = s.prefsSync
                            { prefsVersion           = srvVer
                            , prefsDirty             = hasNewerLocalMutation
                            , prefsLastSyncedPayload = Just srvResp.preferences
                            , prefsServerLoaded      = True
                            , prefsNeedPullAfterPush = stBefore.prefsSync.prefsNeedPullAfterPush && hasNewerLocalMutation
                            , prefsConflictRetries   = 0
                            , prefsSyncStatus        =
                            if hasNewerLocalMutation
                                then PrefsSyncPending
                                else PrefsSyncSynced srvVer srvResp.updatedAt
                            }
                        }
                    stAfter <- get
                    io_ $ do
                        env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter)
                        env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
                    if hasNewerLocalMutation && stAfter.networkStatus == NetworkOnline
                        then pushUserPreferencesToServer env
                        else when (needDeferredPull && stAfter.networkStatus == NetworkOnline) $
                            triggerPreferencesPullOnly env
                Left err
                    | isConflictError err && stBefore.prefsSync.prefsConflictRetries < maxPrefsConflictRetries -> do
                        modify $ \ s -> s
                            { prefsSync = s.prefsSync
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = s.prefsSync.prefsConflictRetries + 1
                                , prefsSyncStatus        = PrefsSyncSyncing
                                }
                            }
                        withAuthedApi env (fmap (PrefsSyncAct . ServerUserPreferencesLoaded stBefore.authSessionSeq uid) . fetchUserPreferences)
                    | isNetworkError err ->
                        modify $ \ s -> s
                            { prefsSync = s.prefsSync
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = 0
                                , prefsSyncStatus        = PrefsSyncPending
                                }
                            }
                    | otherwise -> do
                        modify $ \ s -> s
                            { prefsSync = s.prefsSync
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = 0
                                , prefsSyncStatus        = PrefsSyncError (formatApiClientError env.messages err)
                                }
                            }
                        stErr <- get
                        io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stErr))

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
        when (currentUserId st == Just uid) $ case eRes of
            Right srvResp ->
                if st.cursorPositionsLoading
                    then modify (\ s -> s { cursorPendingServerResp = Just srvResp })
                    else reconcileServerCursorPositions env uid srvResp
            Left _ -> pure ()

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
            modify (\ s -> s { cursorPushInFlight = False })
            case eRes of
                Right _ -> do
                    modify $ \ s ->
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
                                                    }
                                            in  ( Set.delete docId dirtyAcc
                                                , Set.delete docId stampAcc
                                                , Map.insert docId stamped posAcc
                                                )
                                        | otherwise ->
                                            (dirtyAcc, stampAcc, posAcc)

                            (nextDirty, nextNeedsStamp, nextPositions) =
                                foldl' reconcileOne (s.dirtyCursorDocIds, s.cursorNeedsStamp, s.cursorPositions) (Map.toList sentSnapshot)
                        in  s
                                { dirtyCursorDocIds = nextDirty
                                , cursorNeedsStamp  = nextNeedsStamp
                                , cursorPositions   = nextPositions
                                }
                    stAfter <- get
                    let hasValidRemaining :: Bool
                        hasValidRemaining =
                            any (\ did -> not (isLocalDocumentId did) && Map.member did stAfter.cursorPositions)
                                (Set.toList stAfter.dirtyCursorDocIds)
                    when hasValidRemaining (flushDirtyCursorsToServer env)
                Left _ -> pure ()

-- | 'TriggerSyncPreferencesNow' アクションを処理する: ユーザー設定・カーソル位置のサーバ同期を手動トリガする
handleTriggerSyncPreferencesNow :: ClientEnv -> Effect () () ClientState ClientAction
handleTriggerSyncPreferencesNow env = do
    st <- get
    case st.authState of
        AuthAuthenticated{}
            | isNothing st.publicShareView
                && st.networkStatus == NetworkOnline
                && not st.isLoggingOut
                && not st.prefsSync.prefsPushInFlight
                && st.prefsSync.prefsSyncStatus /= PrefsSyncSyncing -> do
                modify (\ s -> s { prefsSync = s.prefsSync { prefsConflictRetries = 0 } })
                triggerPreferencesAndCursorsSync env
        _ -> pure ()

-- | 'CursorPositionTimestamped' アクションを処理する: タイムスタンプ未添付の 'EvtCursorPositionChanged' に対する移動時刻確定通知 (認証世代, 所有者, 文書 ID, オフセット, スクロール, 移動 UTC 日時)
handleCursorPositionTimestamped ::
       SessionSeq
    -> UserId
    -> DocumentId
    -> Int
    -> Int
    -> UTCTime
    -> Effect () () ClientState ClientAction
handleCursorPositionTimestamped seqNo uid docId off scr movedAt = do
    st <- get
    when (seqNo == st.authSessionSeq && currentUserId st == Just uid) $
        modify $ \ s -> case Map.lookup docId s.cursorPositions of
            Just curPos
                | curPos.ownerId == uid
                    && curPos.cursorOffset == off
                    && curPos.scrollTop == scr ->
                    s
                        { cursorPositions  = Map.insert docId DocumentCursorPosition
                            { ownerId      = curPos.ownerId
                            , docId        = curPos.docId
                            , cursorOffset = curPos.cursorOffset
                            , scrollTop    = curPos.scrollTop
                            , updatedAt    = max curPos.updatedAt movedAt
                            }
                            s.cursorPositions
                        , cursorNeedsStamp = Set.delete docId s.cursorNeedsStamp
                        }
            _ -> s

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
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == seqNo
                && currentUserId stBefore == Just uid

        wasInitialBootLoad :: Bool
        wasInitialBootLoad = not stBefore.prefsSync.prefsLocalLoaded

        canApply :: Bool
        canApply = sameSession && not stBefore.prefsSync.prefsPushInFlight

        mutatedDuringBoot :: Bool
        mutatedDuringBoot =
            canApply
                && wasInitialBootLoad
                && stBefore.prefsSync.prefsLocalLoading
                && stBefore.prefsSync.prefsDirty
                && stBefore.prefsSync.userPrefsMutationSeq > expectedMutSeq

        shouldApplyDirect :: Bool
        shouldApplyDirect =
            canApply
                && stBefore.prefsSync.userPrefsMutationSeq == expectedMutSeq

        prevDisplay :: DisplaySettings
        prevDisplay = stBefore.displaySettings
    when sameSession $
        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalLoaded = True, prefsLocalLoading = False } })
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

                            withLocalGoals :: ClientState
                            withLocalGoals = s
                                { writingStats = setWritingGoals (Map.union s.writingStats.writingGoals localOnlyLoadedGoals) s.writingStats
                                , prefsSync    = s.prefsSync { prefsLocalLoading = False }
                                }

                            applied :: ClientState
                            applied = applyServerPayloadToState
                                loadedPrefs.prefsVersion
                                Nothing
                                True
                                loadedPrefs.lastSyncedPayload
                                mergedBootPayload
                                withLocalGoals
                        in  applied
                                { prefsSync = applied.prefsSync
                                    { prefsServerLoaded              = s.prefsSync.prefsServerLoaded
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                        s.prefsSync.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    }
                                }
                _ ->
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
            stMergedBoot <- get
            io_ $ do
                env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stMergedBoot)
                env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
            when (stMergedBoot.displaySettings /= prevDisplay) $
                syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            case stMergedBoot.prefsSync.prefsPendingServerResp of
                Just srvResp -> do
                    modify (\ s -> s { prefsSync = s.prefsSync { prefsPendingServerResp = Nothing } })
                    reconcileServerUserPreferences env uid srvResp
                Nothing ->
                    when (isJust (currentAuthSession stMergedBoot)
                            && stMergedBoot.networkStatus == NetworkOnline
                            && not stMergedBoot.isLoggingOut
                            && stMergedBoot.prefsSync.prefsServerLoaded
                            && not stMergedBoot.prefsSync.prefsPushInFlight) $
                        pushUserPreferencesToServer env
        else do
            when shouldApplyDirect $ case ePrefs of
                Right (Just loadedPrefs) -> do
                    let loadedPayload :: UserPreferencesPayload
                        loadedPayload = userExtensionPrefsToServerPayload loadedPrefs
                    modify $ \ s ->
                        let allCatalogIds :: Set ExtensionId
                            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.extRuntime.extensionCatalog)

                            knownCmdKeys :: Set (ExtensionId, CommandId)
                            knownCmdKeys = knownExtensionCommandKeys s

                            sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
                            sanitizedParams = Map.restrictKeys loadedPrefs.commandParams knownCmdKeys

                            sanitizedShortcuts :: CustomShortcutMap
                            sanitizedShortcuts =
                                sanitizeCustomShortcuts s.shortcutPlatform knownCmdKeys loadedPrefs.customShortcuts

                            sanitizedGoals :: Map DocumentId Int
                            sanitizedGoals = sanitizeWritingGoalsMap loadedPrefs.writingGoals

                            nextDisplay :: DisplaySettings
                            nextDisplay = case loadedPrefs.syncedDisplay of
                                Just sd | s.displaySettings.device.syncDisplaySettings ->
                                    applySyncedDisplaySettings sd s.displaySettings
                                _ -> s.displaySettings

                            nextStatus :: PrefsSyncStatus
                            nextStatus
                                | loadedPrefs.prefsDirty = PrefsSyncPending
                                | loadedPrefs.prefsVersion > 0 = case s.prefsSync.prefsSyncStatus of
                                    PrefsSyncSynced prevV prevAt | prevV == loadedPrefs.prefsVersion ->
                                        PrefsSyncSynced prevV prevAt
                                    _ ->
                                        PrefsSyncSynced loadedPrefs.prefsVersion Nothing
                                | otherwise = case s.prefsSync.prefsSyncStatus of
                                    PrefsSyncPending -> PrefsSyncIdle
                                    other            -> other
                        in  s
                                { extRuntime = s.extRuntime
                                    { enabledExtensions   = Set.intersection loadedPrefs.enabledIds allCatalogIds
                                    , pinnedQuickCommands = sanitizePinnedQuickCommands knownCmdKeys loadedPrefs.pinnedQuickCommands
                                    , saveHookCommands    = sanitizeSaveHookCommands (knownSaveHookCommandKeys s) loadedPrefs.saveHookCommands
                                    , extensionParams     = sanitizedParams
                                    }
                                , customShortcuts = sanitizedShortcuts
                                , macroStore      = sanitizeMacroStore loadedPrefs.keyboardMacros
                                , writingStats    = s.writingStats
                                    { writingGoals = sanitizedGoals
                                    , goalInput    =
                                        if s.writingStats.statsPopoverOpen
                                            then s.writingStats.goalInput
                                            else maybe "" (Txt.pack . show) (s.selectedDocument >>= (\ doc -> Map.lookup doc.id sanitizedGoals))
                                    }
                                , savedSearch     = setSavedSearches (sanitizeSavedSearches loadedPrefs.savedSearches) s.savedSearch
                                , displaySettings = nextDisplay
                                , prefsSync       = s.prefsSync
                                    { prefsVersion                   = loadedPrefs.prefsVersion
                                    , prefsDirty                     = loadedPrefs.prefsDirty
                                    , prefsLastSyncedPayload         = loadedPrefs.lastSyncedPayload
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                        s.prefsSync.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    , prefsSyncStatus                = nextStatus
                                    }
                                , shortcutEditor  = s.shortcutEditor { pendingConflict = Nothing }
                                }
                    stAfterLocalApply <- get
                    when (stAfterLocalApply.displaySettings /= prevDisplay) $
                        syncDisplaySettingsToDomAndEditor env
                    syncEditorShortcuts env
                Right Nothing -> do
                    when wasInitialBootLoad $
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
                    syncEditorShortcuts env
                Left _ -> do
                    when wasInitialBootLoad $
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) } })
                    syncEditorShortcuts env
            when canApply $ do
                stAfterLocal <- get
                case stAfterLocal.prefsSync.prefsPendingServerResp of
                    Just srvResp -> do
                        modify (\ s -> s { prefsSync = s.prefsSync { prefsPendingServerResp = Nothing } })
                        reconcileServerUserPreferences env uid srvResp
                    Nothing -> pure ()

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
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == authSeq
                && currentUserId stBefore == Just uid
    when sameSession $ case eTemplates of
        Right loadedTpls ->
            if stBefore.templateModal.tplServerLoaded
                then when (stBefore.templates /= loadedTpls) (persistCachedTemplates env)
                else modify (\ s -> s { templates = loadedTpls })
        Left _ -> pure ()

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
    let sameSession :: Bool
        sameSession =
            stBefore.authSessionSeq == authSeq
                && currentUserId stBefore == Just uid
    when (sameSession && not stBefore.quickPalette.localRecentLoaded) $ case eRecent of
        Right loadedIds -> do
            let merged :: [DocumentId]
                merged = sanitizeRecentDocIds (stBefore.quickPalette.recentDocIds <> loadedIds)
            modify $ \ s -> s
                { quickPalette = s.quickPalette
                    { recentDocIds      = merged
                    , localRecentLoaded = True
                    }
                }
            when (merged /= loadedIds) (persistLocalRecentDocIds env)
        Left _ -> do
            modify $ \ s -> s
                { quickPalette = s.quickPalette { localRecentLoaded = True }
                }
            unless (null stBefore.quickPalette.recentDocIds) (persistLocalRecentDocIds env)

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
    CursorPositionTimestamped a1 a2 a3 a4 a5 a6 ->
        handleCursorPositionTimestamped a1 a2 a3 a4 a5 a6
