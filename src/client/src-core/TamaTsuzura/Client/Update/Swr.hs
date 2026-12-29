{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | キャッシュ先行表示 (Stale-While-Revalidate: SWR) の起動プローブ・Miso 初回同期ブートストラップ・
-- 非破壊昇格／降格・バックグラウンド最新版再検証・多層防御リセットを集約した疎結合モジュール (M73 Phase 2 / M88 Phase 1)。
-- 実機 UX 評価に応じて将来的に SWR 無効化または設定切替へ移行する際は、
-- 本モジュールの 'swrCacheFirstEnabled' を起点に他起動処理へ影響せず切り替えられる。
module TamaTsuzura.Client.Update.Swr
    ( swrCacheFirstEnabled
    , buildSyncBootClientState
    , resolveInitialClientState
    , handleSyncBootInitialize
    , triggerSwrBootProbe
    , handleSwrBootProbeLoaded
    , promoteSwrToAuthenticated
    , demoteSwrToOfflineCached
    , teardownSwrOnAuthFailure
    , handleSwrDocumentRevalidated
    ) where

import           Control.Monad                   (guard, unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , AppBasePath
    , clearApiClientEtagCache
    , getDocument
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSyncPayload
    , PendingEditorBody(..)
    )
import           TamaTsuzura.Client.I18n
    ( ResolvedLocale
    , UiMessages(..)
    , formatApiClientError
    , parseBrowserLocale
    )
import           TamaTsuzura.Client.Macro
    ( sanitizeMacroStore
    )
import           TamaTsuzura.Client.OfflineSync
    ( BootDeviceSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , EditorViewMode(..)
    , InspectorTab(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SessionUiSnapshot(..)
    , SyncBootInitPayload(..)
    , SyncConflict(..)
    , SyncedDisplaySettings(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , isCachedAuthProfileExpired
    , isLocalDocumentId
    , isNetworkError
    , isNotFoundError
    , mergeLoadedPendingSaves
    , resetSyncedDisplayToBaseline
    , sanitizePinnedQuickCommands
    , sanitizeRecentDocIds
    , sanitizeSaveHookCommands
    , sanitizeSavedSearches
    , sanitizeWritingGoalsMap
    , toCachedDocumentSummary
    , userExtensionPrefsToServerPayload
    )
import qualified TamaTsuzura.Client.OfflineSync as OS
    ( SessionDocUiState(..)
    , SessionSearchUiState(..)
    )
import           TamaTsuzura.Client.QuickPalette (removeMruItem)
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , formatAppRoute
    , parseAppRoute
    , parsePwaShortcutAction
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutPlatform
    , sanitizeCustomShortcuts
    , shortcutPlatformFromBool
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , isTrashed
    )
import           TamaTsuzura.Common.Preferences
    ( UserPreferencesPayload
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , Extension
    , ExtensionId
    , ExtensionMetadata(..)
    )

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , SwrBootPayload(..)
    , AuthAction(..)
    , LifecycleAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( ReqSeq
    , SessionSeq
    , UserPrefsMutationTag
    , initialReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentLoaded
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , NoticePersistence(..)
    , NoticeTimerClient(..)
    , PrefsSyncStatus(..)
    , SearchPanelState(..)
    , ShortcutEditorState(..)
    , StatusNotice(..)
    , SyncBootPendingEffects(..)
    , WorkspaceAuthMode(..)
    , WritingStatsState(..)
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeUserId
    , defaultNoticeAutoDismissMs
    , effectiveCachedDocCap
    , initialClientStateWithBase
    , workspaceMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceMode
    , modifyWorkspaceWithDevice
    , isBootingSession
    , isPublicShareSession
    , freshWorkspaceState
    , hasPendingBody
    , selectedDocumentMaybe
    , setSavedSearches
    , setWritingGoals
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
    , WorkspaceLoadState(..)
    , lruDelete
    , emptyAuthFormState
    )
import           TamaTsuzura.Client.State.Helpers
    ( applyPendingSaveToDocument
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
    , clearSelectedDocumentState
    , currentDocWritingGoal
    , documentFromPendingSave
    , mkCleanActiveEditor
    , insertCachedDocWithLru
    , isCurrentDocumentDirty
    , isDraftDirty
    , knownSaveHookCommandKeys
    , mergeLoadedDocViewModes
    , reconcileDocumentWithDraft
    , resetWorkspaceForUnauthenticated
    , resolveStateMessages
    , setStickyNotice
    , syncDocTimestampsCache
    , syncPreviewCache
    , syncPreviewSearchStatus
    , syncWritingStatsCache
    , toStoredDraft
    , touchCachedDoc
    )
import           TamaTsuzura.Client.Update.Core
    ( abortAllTransferHandles
    , applyPendingSearchJumpIfMatched
    , cacheDocumentLocally
    , ensureHealthFetchedForUnauth
    , ensureSidebarWorkspaceLoaded
    , getCurrentUserWithDozeRetry
    , guardAuthResponse
    , knownExtensionCommandKeys
    , loadDocLocalBootstrapWithFallback
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , releaseSyncLockIfHeld
    , resetEditorForDocumentLeave
    , schedulePostOpenIdleHydration
    , syncBrowserUrl
    , syncDisplaySettingsToDomAndEditor
    , syncEditorForOpen
    , syncEditorFromCurrentState
    , syncEditorShortcuts
    , syncLocalDraftForCurrentState
    , syncMemoryLimitsForDevice
    , triggerSaveCurrentDocument
    , withAuthedApi
    )
import           TamaTsuzura.Client.Update.Nav
    ( consumePendingWorkspaceShortcut
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( defaultSessionBaselinePayload
    , mergeLoadedCursorPositions
    , persistLocalRecentDocIds
    )

-- | キャッシュ先行表示 (SWR) パスの有効化スイッチ。
-- 将来的に実機 UX 評価から SWR 無効化またはユーザー設定化を行う場合は、ここを起点に切り替える。
swrCacheFirstEnabled :: Bool
swrCacheFirstEnabled = True

-- | @hs_start@ 時点で解決済みの端末スナップショットと単一文書ローカルブートストラップから、
-- 'SessionBooting' 中間状態を介さず直接 @SessionWorkspace (ModeSwrPending ...)@ の初期 'ClientState' を
-- 純粋に構築する (M88 Phase 1)。
-- M33 有効期限・所有者一致・初期ルート整合 (通常ブラウザ @/@・@/shared/\<token\>@・App Shortcuts 除外) の
-- いずれかを満たさない場合はフェイルクローズで 'Nothing' を返し、従来の非同期起動へフォールバックする。
buildSyncBootClientState ::
       AppBasePath
    -> [Extension]
    -> UTCTime
    -> SyncBootInitPayload
    -> Maybe ClientState
buildSyncBootClientState appBase exts now initPayload = do
    guard swrCacheFirstEnabled
    let snap :: BootDeviceSnapshot
        snap = initPayload.deviceSnapshot

        cap :: CachedAuthProfile
        cap = initPayload.cachedProfile

        uid :: UserId
        uid = cap.user.id

        docId :: DocumentId
        docId = initPayload.targetDocId

        boot :: DocumentLocalBootstrap
        boot = initPayload.bootstrap
    guard (not (isCachedAuthProfileExpired now cap))
    guard (isNothing (parsePwaShortcutAction appBase snap.snapInitialPathname))
    guard $ case parseAppRoute appBase snap.snapInitialPathname of
        ParsedRoute (RouteDocument routeDocId) ->
            not initPayload.fromPwaRestore && routeDocId == docId
        ParsedRoute RouteHome ->
            snap.snapIsPwaStandalone && initPayload.fromPwaRestore
        _ ->
            False
    let mCached :: Maybe CachedDocument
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
    effectiveDoc <- case (mCached, mPending) of
        (Just cached, _)   -> Just (maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending)
        (Nothing, Just ps) -> Just (documentFromPendingSave ps)
        (Nothing, Nothing) -> Nothing
    let seedState :: ClientState
        seedState = initialClientStateWithBase appBase exts

        effNarrow :: Bool
        effNarrow = snap.snapIsViewportNarrow || snap.snapIsViewportCompact

        platform :: ShortcutPlatform
        platform = shortcutPlatformFromBool snap.snapIsMacPlatform

        nextNetwork :: NetworkStatus
        nextNetwork = if snap.snapIsBrowserOnline then NetworkOnline else NetworkOffline

        parsedLocale :: ResolvedLocale
        parsedLocale = parseBrowserLocale snap.snapBrowserLocale

        resolvedBootSessionUi :: Maybe SessionUiSnapshot
        resolvedBootSessionUi = case snap.snapSessionUiState of
            Just s | s.ownerId == uid -> Just s
            _                         -> Nothing

        bootHistoryMode :: HistoryMode
        bootHistoryMode
            | initPayload.fromPwaRestore && snap.snapIsPwaStandalone =
                HistoryReplaceWithPwaBackBase (formatAppRoute appBase RouteHome)
            | otherwise =
                HistoryReplace

        bootAuthSeq :: SessionSeq
        bootAuthSeq = nextSessionSeq seedState.device.authSessionSeq

        nextDisplay :: DisplaySettings
        nextDisplay = case boot.userExtPrefs of
            Just loadedPrefs
                | Just sd <- loadedPrefs.syncedDisplay
                , snap.snapDisplaySettings.device.syncDisplaySettings ->
                    applySyncedDisplaySettings sd snap.snapDisplaySettings
            _ ->
                snap.snapDisplaySettings

        configuredDev :: DeviceState
        configuredDev = seedState.device
            { connectionStatus        = ConnChecking
            , networkStatus           = nextNetwork
            , authSessionSeq          = bootAuthSeq
            , tzOffsetMinutes         = snap.snapTzOffsetMinutes
            , displaySettings         = nextDisplay
            , exportOptions           = nextDisplay.device.lastExportOptions
            , displaySettingsResolved = True
            , guestDisplaySettings    = snap.snapGuestDisplaySettings
            , isNarrowViewport        = effNarrow
            , isCompactViewport       = snap.snapIsViewportCompact
            , viewportNarrowResolved  = True
            , hasCoarsePointer        = snap.snapIsCoarsePointer
            , shortcutPlatform        = platform
            , browserLocale           = parsedLocale
            , pwaStandaloneMode       = snap.snapIsPwaStandalone
            , wasPageDiscarded        = snap.snapWasPageDiscarded
            , pwaRestoreDocId         = if initPayload.fromPwaRestore then Just docId else Nothing
            , bootSessionUi           = resolvedBootSessionUi
            , routing                 = seedState.device.routing
                { initialRoutePending          = False
                , pendingDeepLinkDocId         = Nothing
                , pendingShortcutAction        = Nothing
                , suppressInitialDraftAutoOpen = False
                , openingHistoryMode           = Just bootHistoryMode
                , openingFromDeepLink          = True
                }
            , lastError               = Nothing
            }

        baseWs :: WorkspaceState
        baseWs = freshWorkspaceState
            configuredDev.extensionCatalog
            configuredDev.resetCounters
            True
            False
            (effectiveCachedDocCap configuredDev)

        entered :: ClientState
        entered = ClientState
            { device  = configuredDev
            , session = SessionWorkspace (ModeSwrPending cap.user docId) baseWs
            }

        withCached :: ClientState
        withCached = case mCached of
            Just c -> modifyWorkspace
                (\ w -> w { cache = w.cache { cachedDocSummaries = Map.insert c.document.id (toCachedDocumentSummary c) w.cache.cachedDocSummaries } })
                (insertCachedDocWithLru c entered)
            Nothing -> entered

        shouldCleanRedundant :: Bool
        shouldCleanRedundant =
            reconcileDocumentWithDraft effectiveDoc mDraft == RedundantLocalDraft

        prepared :: ClientState
        prepared = modifyWorkspace
            (\ w ->
                let nextDrafts :: Map DocumentId StoredDraft
                    nextDrafts = case mDraft of
                        Just sd -> Map.insertWith (\ _ existing -> existing) sd.docId sd w.drafts.storedDrafts
                        Nothing -> w.drafts.storedDrafts

                    nextPending :: Map DocumentId PendingSyncSave
                    nextPending = case mPending of
                        Just ps -> mergeLoadedPendingSaves w.sync.pendingSaves (Map.singleton ps.docId ps)
                        Nothing -> w.sync.pendingSaves

                    nextConflicts :: Map DocumentId SyncConflict
                    nextConflicts = case mConflict of
                        Just sc -> Map.insertWith (\ _ existing -> existing) sc.docId sc w.sync.syncConflicts
                        Nothing -> w.sync.syncConflicts

                    nextCursors :: Map DocumentId DocumentCursorPosition
                    nextCursors = case mCursor of
                        Just cp -> mergeLoadedCursorPositions w.cursorState.dirtyCursorDocIds w.cursorState.cursorPositions (Map.singleton cp.docId cp)
                        Nothing -> w.cursorState.cursorPositions

                    nextViewModes :: Map DocumentId EditorViewMode
                    nextViewModes = case mViewMode of
                        Just vm -> mergeLoadedDocViewModes w.cache.docViewModes (Map.singleton vm.docId vm.viewMode)
                        Nothing -> w.cache.docViewModes
                in  w
                    { editor      = w.editor
                        { openingDocumentId  = Just docId
                        , autoOpeningDraftId = Nothing
                        , mobilePane         = PaneEditor
                        }
                    , drafts      = w.drafts { storedDrafts = nextDrafts }
                    , cache       = w.cache
                        { isServingOfflineCache = False
                        , docViewModes          = nextViewModes
                        }
                    , sync        = w.sync
                        { pendingSaves  = nextPending
                        , syncConflicts = nextConflicts
                        }
                    , cursorState = w.cursorState { cursorPositions = nextCursors }
                    , account     = w.account
                        { workspaceLoad = w.account.workspaceLoad
                            { workspaceBootstrapped = True
                            , isDocumentFirstBoot   = True
                            , swrPendingSave        = False
                            }
                        }
                    }
            )
            (touchCachedDoc docId withCached)

        withPrefs :: ClientState
        withPrefs = applySyncBootUserExtPrefs boot.userExtPrefs prepared

        msgs :: UiMessages
        msgs = resolveStateMessages withPrefs

        opened :: ClientState
        opened = applyDocumentLoaded msgs docId (Right effectiveDoc) withPrefs

        (withDocUi, shouldResumeHighlight, shouldShowResumeChip) =
            applySyncBootSessionDocUi uid docId snap.snapWasPageDiscarded opened

        (withMeta, shouldPersistMergedRecent) = applySyncBootOptionalMeta boot withDocUi

        nextGoalTxt :: Text
        nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal withMeta)

        pendingEffects :: SyncBootPendingEffects
        pendingEffects = SyncBootPendingEffects
            { bootHistoryMode         = bootHistoryMode
            , cleanRedundantDraft     = shouldCleanRedundant
            , persistMergedRecentIds  = shouldPersistMergedRecent
            , rawLocalDisplaySettings = snap.snapDisplaySettings
            , resumeHighlight         = shouldResumeHighlight
            , showResumeFocusChip     = shouldShowResumeChip
            }

        withGoalAndPending :: ClientState
        withGoalAndPending = modifyWorkspace
            (\ w -> w
                { editor  = w.editor
                    { writingStats = w.editor.writingStats { goalInput = nextGoalTxt }
                    }
                , account = w.account
                    { workspaceLoad = w.account.workspaceLoad
                        { syncBootPendingEffects = Just pendingEffects
                        }
                    }
                }
            )
            withMeta
    pure
        ( syncDocTimestampsCache msgs
            $ syncWritingStatsCache
            $ syncPreviewSearchStatus Nothing
            $ syncPreviewCache withGoalAndPending
        )
  where
    applySyncBootSessionDocUi ::
           UserId
        -> DocumentId
        -> Bool
        -> ClientState
        -> (ClientState, Bool, Bool)
    applySyncBootSessionDocUi ownerUid targetId wasDiscarded st =
        case workspaceMaybe st >>= (.editor.activeEditor) of
            Nothing ->
                (st, False, False)
            Just ed ->
                let doc :: Document
                    doc = ed.selectedDoc

                    mDocUi :: Maybe OS.SessionDocUiState
                    mDocUi = do
                        snapUi <- st.device.bootSessionUi
                        if snapUi.ownerId == ownerUid
                            then Map.lookup targetId snapUi.docs
                            else Nothing

                    restoredInspector :: Maybe InspectorTab
                    restoredInspector = case mDocUi >>= (.inspectorTab) of
                        Just tab
                            | tab /= InspectorOutline || ed.draft.format == FormatMarkdown ->
                                Just tab
                        _ -> Nothing

                    shouldShowChip :: Bool
                    shouldShowChip =
                        wasDiscarded
                            && maybe False (.wasEditorFocused) mDocUi
                            && not (isTrashed doc)

                    nextSt :: ClientState
                    nextSt = modifyWorkspace
                        (\ w ->
                            let nextSearch :: SearchPanelState
                                nextSearch = case mDocUi of
                                    Just docUi ->
                                        let sp :: OS.SessionSearchUiState
                                            sp = docUi.searchPanel

                                            allowReplace :: Bool
                                            allowReplace = not (isTrashed doc) && w.editor.editorViewMode /= ModePreview
                                        in  w.editor.searchPanel
                                            { isOpen        = sp.isOpen
                                            , showReplace   = sp.showReplace && allowReplace
                                            , query         = sp.query
                                            , replacement   = sp.replacement
                                            , caseSensitive = sp.caseSensitive
                                            , wholeWord     = sp.wholeWord
                                            , useRegex      = sp.useRegex
                                            , regexError    = Nothing
                                            }
                                    Nothing -> w.editor.searchPanel

                                nextUi :: WsUiState
                                nextUi = case restoredInspector of
                                    Just tab -> w.ui
                                        { inspectorTab     = Just tab
                                        , lastInspectorTab = tab
                                        }
                                    Nothing -> w.ui
                            in  w
                                { editor  = w.editor { searchPanel = nextSearch }
                                , ui      = nextUi
                                , account = w.account
                                    { workspaceLoad = w.account.workspaceLoad
                                        { initialDocUiRestorePending = False
                                        }
                                    }
                                }
                        )
                        st
                in  (nextSt, wasDiscarded, shouldShowChip)

    applySyncBootUserExtPrefs :: Maybe UserExtensionPrefs -> ClientState -> ClientState
    applySyncBootUserExtPrefs Nothing st = modifyWorkspace
        (\ w -> w
            { account = w.account
                { prefsSync = w.account.prefsSync
                    { prefsLocalLoaded      = True
                    , prefsLocalLoading     = False
                    , prefsLocalBasePayload = Just (defaultSessionBaselinePayload st)
                    }
                }
            }
        )
        st
    applySyncBootUserExtPrefs (Just loadedPrefs) st =
        let loadedPayload :: UserPreferencesPayload
            loadedPayload = userExtensionPrefsToServerPayload loadedPrefs

            allCatalogIds :: Set ExtensionId
            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) st.device.extensionCatalog)

            knownCmdKeys :: Set (ExtensionId, CommandId)
            knownCmdKeys = knownExtensionCommandKeys st

            sanitizedParams :: Map (ExtensionId, CommandId) (Map Text Text)
            sanitizedParams = Map.restrictKeys loadedPrefs.commandParams knownCmdKeys

            sanitizedShortcuts :: CustomShortcutMap
            sanitizedShortcuts =
                sanitizeCustomShortcuts st.device.shortcutPlatform knownCmdKeys loadedPrefs.customShortcuts

            sanitizedGoals :: Map DocumentId Int
            sanitizedGoals = sanitizeWritingGoalsMap loadedPrefs.writingGoals

            nextStatus :: PrefsSyncStatus
            nextStatus
                | loadedPrefs.prefsDirty      = PrefsSyncPending
                | loadedPrefs.prefsVersion > 0 = PrefsSyncSynced loadedPrefs.prefsVersion Nothing
                | otherwise                   = PrefsSyncIdle
        in  modifyWorkspace
                (\ w -> w
                    { organize = w.organize
                        { savedSearch = setSavedSearches (sanitizeSavedSearches loadedPrefs.savedSearches) w.organize.savedSearch
                        }
                    , editor   = w.editor
                        { writingStats = setWritingGoals sanitizedGoals w.editor.writingStats
                        }
                    , tools    = w.tools
                        { extRuntime      = w.tools.extRuntime
                            { enabledExtensions   = Set.intersection loadedPrefs.enabledIds allCatalogIds
                            , pinnedQuickCommands = sanitizePinnedQuickCommands knownCmdKeys loadedPrefs.pinnedQuickCommands
                            , saveHookCommands    = sanitizeSaveHookCommands (knownSaveHookCommandKeys st) loadedPrefs.saveHookCommands
                            , extensionParams     = sanitizedParams
                            }
                        , customShortcuts = sanitizedShortcuts
                        , macroStore      = sanitizeMacroStore loadedPrefs.keyboardMacros
                        , shortcutEditor  = w.tools.shortcutEditor { pendingConflict = Nothing }
                        }
                    , account  = w.account
                        { prefsSync = w.account.prefsSync
                            { prefsLocalLoaded               = True
                            , prefsLocalLoading              = False
                            , prefsVersion                   = loadedPrefs.prefsVersion
                            , prefsDirty                     = loadedPrefs.prefsDirty
                            , prefsLastSyncedPayload         = loadedPrefs.lastSyncedPayload
                            , prefsLocalBasePayload          = Just loadedPayload
                            , prefsUserDisplayLoadedOrEdited = isJust loadedPrefs.syncedDisplay
                            , prefsSyncStatus                = nextStatus
                            }
                        }
                    }
                )
                st

    applySyncBootOptionalMeta :: DocumentLocalBootstrap -> ClientState -> (ClientState, Bool)
    applySyncBootOptionalMeta boot st
        | boot.deferredMeta = (st, False)
        | otherwise = case workspaceMaybe st of
            Nothing -> (st, False)
            Just ws ->
                let mergedRecent :: [DocumentId]
                    mergedRecent = sanitizeRecentDocIds (ws.tools.quickPalette.recentDocIds <> boot.recentDocIds)

                    changedRecent :: Bool
                    changedRecent = mergedRecent /= boot.recentDocIds

                    nextSt :: ClientState
                    nextSt = modifyWorkspace
                        (\ w -> w
                            { tools = w.tools
                                { templates    = boot.cachedTemplates
                                , quickPalette = w.tools.quickPalette
                                    { recentDocIds      = mergedRecent
                                    , localRecentLoaded = True
                                    }
                                }
                            }
                        )
                        st
                in  (nextSt, changedRecent)

-- | @hs_start@ 時点で同期ブートストラップが可能なら @SessionWorkspace (ModeSwrPending ...)@ の初期状態を構築し、
-- IDB プリリード未解決・対象外ルート・期限切れ・別ユーザー不一致時は既定の 'SessionBooting' へフォールバックする (M88 Phase 1)。
resolveInitialClientState :: ClientEnv -> IO ClientState
resolveInitialClientState env = do
    mSyncPayload <- env.offlineStore.consumeSyncBootInit
    case mSyncPayload of
        Nothing ->
            pure (initialClientStateWithBase env.router.appBasePath env.extensions)
        Just syncPayload -> do
            now <- env.getCurrentUtcTime
            case buildSyncBootClientState env.router.appBasePath env.extensions now syncPayload of
                Just syncState -> pure syncState
                Nothing        -> pure (initialClientStateWithBase env.router.appBasePath env.extensions)

-- | 同期ブートストラップ済み初期状態でマウントした直後の 'Initialize' Effect を実行する (M88 Phase 1)。
-- 'SessionBooting' へのリセットや中間アクション往復を行わず、表示設定・ショートカット・URL 正規化・
-- 初期エディタ／プレビュー同期・冗長ドラフト削除および並列 @GET /api/me@ 再検証のみを 1 パスで接続する。
handleSyncBootInitialize ::
       ClientEnv
    -> UserProfile
    -> DocumentId
    -> SyncBootPendingEffects
    -> Effect () () ClientState ClientAction
handleSyncBootInitialize env swrUser docId pending = do
    modifyWorkspaceM $ \ w -> w
        { account = w.account
            { workspaceLoad = w.account.workspaceLoad { syncBootPendingEffects = Nothing }
            }
        }
    st <- get
    let effDs :: DisplaySettings
        effDs = st.device.displaySettings

        resolvedEnv :: ClientEnv
        resolvedEnv = env { messages = resolveStateMessages st }

        authSeq :: SessionSeq
        authSeq = st.device.authSessionSeq
    unless (st.device.networkStatus == NetworkOnline) $
        releaseSyncLockIfHeld resolvedEnv
    when (effDs /= pending.rawLocalDisplaySettings) $
        io_ (resolvedEnv.offlineStore.saveDisplaySettings effDs)
    io_ $ do
        resolvedEnv.sendEditorCmd (CmdSetShowInvisibles effDs.synced.showInvisibles)
        resolvedEnv.sendEditorCmd (CmdSetEditorOptions effDs.synced.showLineNumbers effDs.synced.lineWrapping effDs.synced.typewriterScroll)
    syncMemoryLimitsForDevice resolvedEnv
    syncEditorShortcuts resolvedEnv
    when pending.cleanRedundantDraft $
        io_ (resolvedEnv.draftStorage.deleteStoredDraft swrUser.id docId)
    when pending.persistMergedRecentIds $
        persistLocalRecentDocIds resolvedEnv
    for_ st.device.statusNotice $ \ notice ->
        when (notice.persistence == NoticeAutoDismiss && not notice.isPaused) $
            io_ (resolvedEnv.noticeTimer.startTimer notice.noticeSeq defaultNoticeAutoDismissMs)
    syncBrowserUrl resolvedEnv pending.bootHistoryMode (RouteDocument docId)
    stForEditor <- get
    when (withWorkspaceOr False (\ ws -> ws.editor.editorViewMode == ModePreview) stForEditor) $
        io_ (resolvedEnv.sendEditorCmd CmdClearSearch)
    let mEditorPayload :: Maybe EditorSyncPayload
        mEditorPayload =
            if pending.resumeHighlight || pending.showResumeFocusChip
                then buildEditorSyncPayloadForOpenWithResume
                        resolvedEnv.messages
                        False
                        pending.resumeHighlight
                        pending.showResumeFocusChip
                        stForEditor
                else buildEditorSyncPayloadForOpen resolvedEnv.messages False stForEditor
    for_ mEditorPayload (io_ . resolvedEnv.sendEditorCmd . CmdSyncDocument)
    applyPendingSearchJumpIfMatched resolvedEnv
    io (AuthAct . AuthSessionChecked authSeq <$> getCurrentUserWithDozeRetry resolvedEnv resolvedEnv.apiClient)

-- | 起動直後に有効期限内 'CachedAuthProfile' と対象文書 1 件のローカルキャッシュを確認するプローブを実行する。
-- 公開共有ルート (@/shared/\<token\>@)・不正パス・通常ブラウザのルート (@/@) では IndexedDB へ触れず即終了する。
triggerSwrBootProbe :: ClientEnv -> Effect () () ClientState ClientAction
triggerSwrBootProbe env = when swrCacheFirstEnabled $ do
    st <- get
    let authSeq :: SessionSeq
        authSeq = st.device.authSessionSeq

        mutSeq :: ReqSeq UserPrefsMutationTag
        mutSeq = withWorkspaceOr initialReqSeq (\ ws -> ws.account.prefsSync.userPrefsMutationSeq) st

        appBase :: Text
        appBase = toText st.device.routing.appBasePath
    io $ do
        rawPath    <- env.router.readPathname
        standalone <- env.offlineStore.isPwaStandalone
        case parsePwaShortcutAction st.device.routing.appBasePath rawPath of
            Just _ ->
                pure (LifecycleAct (SwrBootProbeLoaded authSeq mutSeq Nothing Nothing))
            Nothing -> case parseAppRoute st.device.routing.appBasePath rawPath of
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
    when (seqNo == st.device.authSessionSeq && not (isPublicShareSession st)) $ do
        for_ mPwaRestoreDoc $ \ pwaDocId ->
            when (st.device.pwaStandaloneMode
                    && isNothing st.device.routing.pendingDeepLinkDocId
                    && isNothing st.device.routing.pendingShortcutAction
                    && not st.device.routing.suppressInitialDraftAutoOpen) $
                modifyDeviceM (\ d -> d { pwaRestoreDocId = Just pwaDocId })
        stNow <- get
        when (swrCacheFirstEnabled
                && isBootingSession stNow
                && isNothing stNow.device.routing.pendingShortcutAction
                && not stNow.device.routing.suppressInitialDraftAutoOpen) $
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
                    let bootHistoryMode :: HistoryMode
                        bootHistoryMode
                            | payload.fromPwaRestore && stNow.device.pwaStandaloneMode && isNothing stNow.device.routing.pendingDeepLinkDocId =
                                HistoryReplaceWithPwaBackBase (formatAppRoute env.router.appBasePath RouteHome)
                            | otherwise =
                                HistoryReplace
                    modify $ \ s ->
                        let baseWs :: WorkspaceState
                            baseWs = freshWorkspaceState
                                s.device.extensionCatalog
                                s.device.resetCounters
                                True
                                False
                                (effectiveCachedDocCap s.device)

                            entered :: ClientState
                            entered = ClientState
                                { device = s.device
                                    { connectionStatus = ConnChecking
                                    , routing          = s.device.routing
                                        { pendingDeepLinkDocId = Nothing
                                        , openingHistoryMode   = Just bootHistoryMode
                                        , openingFromDeepLink  = True
                                        }
                                    , pwaRestoreDocId  =
                                        if payload.fromPwaRestore
                                            then Just docId
                                            else s.device.pwaRestoreDocId
                                    , lastError        = Nothing
                                    }
                                , session = SessionWorkspace (ModeSwrPending payload.cachedProfile.user docId) baseWs
                                }

                            withCached :: ClientState
                            withCached = case mCached of
                                Just c -> modifyWorkspace
                                    (\ w -> w { cache = w.cache { cachedDocSummaries = Map.insert c.document.id (toCachedDocumentSummary c) w.cache.cachedDocSummaries } })
                                    (insertCachedDocWithLru c entered)
                                Nothing -> entered

                            prepared :: ClientState
                            prepared = modifyWorkspace
                                (\ w ->
                                    let nextDrafts :: Map DocumentId StoredDraft
                                        nextDrafts = case mDraft of
                                            Just sd -> Map.insertWith (\ _ existing -> existing) sd.docId sd w.drafts.storedDrafts
                                            Nothing -> w.drafts.storedDrafts

                                        nextPending :: Map DocumentId PendingSyncSave
                                        nextPending = case mPending of
                                            Just ps -> mergeLoadedPendingSaves w.sync.pendingSaves (Map.singleton ps.docId ps)
                                            Nothing -> w.sync.pendingSaves

                                        nextConflicts :: Map DocumentId SyncConflict
                                        nextConflicts = case mConflict of
                                            Just sc -> Map.insertWith (\ _ existing -> existing) sc.docId sc w.sync.syncConflicts
                                            Nothing -> w.sync.syncConflicts

                                        nextCursors :: Map DocumentId DocumentCursorPosition
                                        nextCursors = case mCursor of
                                            Just cp -> mergeLoadedCursorPositions w.cursorState.dirtyCursorDocIds w.cursorState.cursorPositions (Map.singleton cp.docId cp)
                                            Nothing -> w.cursorState.cursorPositions

                                        nextViewModes :: Map DocumentId EditorViewMode
                                        nextViewModes = case mViewMode of
                                            Just vm -> mergeLoadedDocViewModes w.cache.docViewModes (Map.singleton vm.docId vm.viewMode)
                                            Nothing -> w.cache.docViewModes
                                    in  w
                                        { editor  = w.editor
                                            { openingDocumentId  = Just docId
                                            , autoOpeningDraftId = Nothing
                                            , mobilePane         = PaneEditor
                                            }
                                        , drafts  = w.drafts { storedDrafts = nextDrafts }
                                        , cache   = w.cache
                                            { isServingOfflineCache = False
                                            , docViewModes          = nextViewModes
                                            }
                                        , sync    = w.sync
                                            { pendingSaves  = nextPending
                                            , syncConflicts = nextConflicts
                                            }
                                        , cursorState = w.cursorState { cursorPositions = nextCursors }
                                        , account = w.account
                                            { prefsSync     = if w.account.prefsSync.prefsLocalLoaded
                                                    then w.account.prefsSync
                                                    else w.account.prefsSync { prefsLocalLoading = True }
                                            , workspaceLoad = w.account.workspaceLoad
                                                { workspaceBootstrapped = True
                                                , isDocumentFirstBoot   = True
                                                , swrPendingSave        = False
                                                }
                                            }
                                        }
                                )
                                (touchCachedDoc docId withCached)
                        in  applyDocumentLoaded env.messages docId (Right effectiveDoc) prepared
                    let shouldCleanRedundant :: Bool
                        shouldCleanRedundant =
                            reconcileDocumentWithDraft effectiveDoc mDraft == RedundantLocalDraft
                    when shouldCleanRedundant $
                        io_ (env.draftStorage.deleteStoredDraft uid docId)
                    io (pure (PrefsSyncAct (UserExtensionPrefsLoaded seqNo expectedMutSeq uid (Right boot.userExtPrefs))))
                    unless boot.deferredMeta $ do
                        io (pure (PrefsSyncAct (CachedTemplatesLoaded seqNo uid (Right boot.cachedTemplates))))
                        io (pure (PrefsSyncAct (RecentDocIdsLoaded seqNo uid (Right boot.recentDocIds))))
                    syncBrowserUrl env bootHistoryMode (RouteDocument effectiveDoc.id)
                    syncEditorForOpen env False

-- | SWR 先行表示中に @GET /api/auth/me@ が同一ユーザーで成功した際の非破壊昇格。
-- 'ActiveEditor'・CodeMirror 状態を一切破壊せずにオンラインモードへ昇格し、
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

        nextMode :: WorkspaceAuthMode
        nextMode =
            if shouldRevalidateRemote
                then ModeOnlineRevalidating session swrDocId
                else ModeOnline session
    modify $ \ s ->
        modifyWorkspaceMode (const nextMode)
            $ modifyWorkspaceWithDevice
                (\ d w ->
                    ( d
                        { connectionStatus = ConnOnline
                        , networkStatus    = NetworkOnline
                        }
                    , w
                        { account = w.account
                            { workspaceLoad = w.account.workspaceLoad
                            { workspaceBootstrapped = True
                            , isDocumentFirstBoot   = True
                            , bootAuthScrubPending  = False
                            }
                            }
                        }
                    )
                )
                s
    stPromoted <- get
    io_ $ do
        now <- env.getCurrentUtcTime
        env.offlineStore.putCachedAuthProfile CachedAuthProfile
            { user             = session.user
            , cachedAt         = now
            , sessionExpiresAt = session.sessionExpiresAt
            }
        unless shouldRevalidateRemote $
            for_ (selectedDocumentMaybe stPromoted) $ \ selDoc ->
                unless (isTrashed selDoc) $
                    env.offlineStore.savePwaLastOpenedDoc (toText stPromoted.device.routing.appBasePath) session.user.id selDoc.id
    if shouldRevalidateRemote
        then withAuthedApi env (\ api -> LifecycleAct . SwrDocumentRevalidated seqNo swrDocId <$> getDocument api swrDocId)
        else do
            stAfter <- get
            when (withWorkspaceOr False (\ w -> w.account.workspaceLoad.swrPendingSave) stAfter) $ do
                modifyWorkspaceM (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { swrPendingSave = False } } })
                triggerSaveCurrentDocument env
            schedulePostOpenIdleHydration env
            consumePendingWorkspaceShortcut env

-- | SWR 先行表示中に通信不能でオフラインキャッシュ認証へ確定した際の非破壊降格。
-- 'ActiveEditor'・CodeMirror 状態を維持したまま 'ModeOffline' へ確定する。
demoteSwrToOfflineCached ::
       ClientEnv
    -> UserProfile
    -> Effect () () ClientState ClientAction
demoteSwrToOfflineCached env cachedUser = do
    stBefore <- get
    let hadPendingSave :: Bool
        hadPendingSave = withWorkspaceOr False (\ w -> w.account.workspaceLoad.swrPendingSave) stBefore
    modify $ \ s ->
        setStickyNotice env.messages.noticeOfflineAuthRestored
            $ modifyWorkspaceMode (const (ModeOffline cachedUser))
            $ modifyWorkspace
                (\ w -> w
                    { cache   = w.cache { isServingOfflineCache = False }
                    , account = w.account
                        { workspaceLoad = w.account.workspaceLoad
                        { swrPendingSave        = False
                        , isDocumentFirstBoot   = True
                        , workspaceBootstrapped = True
                        }
                        }
                    }
                )
                s
    io_ $ do
        env.sendEditorCmd (CmdSetShortcutRecording False)
        for_ (selectedDocumentMaybe stBefore) $ \ selDoc ->
            unless (isTrashed selDoc) $
                env.offlineStore.savePwaLastOpenedDoc (toText stBefore.device.routing.appBasePath) cachedUser.id selDoc.id
    syncEditorShortcuts env
    when hadPendingSave (triggerSaveCurrentDocument env)
    schedulePostOpenIdleHydration env
    consumePendingWorkspaceShortcut env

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
        for_ (workspaceMaybe st >>= (.editor.activeEditor)) $ \ ed ->
            let doc :: Document
                doc = ed.selectedDoc
            in  unless (isTrashed doc) $ do
                    mPending <- env.consumePendingBody
                    let finalDraft :: EditorDraft
                        finalDraft = case mPending of
                            Just p
                                | p.docId == Just (toText doc.id)
                                    && p.syncVersion == Just st.device.editorSyncVersion ->
                                    EditorDraft
                                        { titleInput  = ed.draft.titleInput
                                        , body        = DocumentBody p.body
                                        , format      = ed.draft.format
                                        , folderInput = ed.draft.folderInput
                                        , tagsInput   = ed.draft.tagsInput
                                        }
                            _ -> ed.draft
                    when (isCurrentDocumentDirty st || isDraftDirty doc finalDraft) $ do
                        now <- env.getCurrentUtcTime
                        env.draftStorage.saveDraftImmediately (toStoredDraft swrUser.id doc finalDraft now)
        env.draftStorage.setActiveDraftContext Nothing
        env.offlineStore.setActiveCursorContext Nothing
        env.offlineStore.clearUserCachedDocs swrUser.id
        -- 別ユーザー遷移 (transitionToUnauth = False) では直後の runStandardAuthenticatedSession が
        -- putCachedAuthProfile で単一キー "current" を原子的に上書きするため、非同期 delete との競合を避ける。
        when transitionToUnauth env.offlineStore.deleteCachedAuthProfile
        env.offlineStore.clearPwaLastOpenedDoc (toText st.device.routing.appBasePath) Nothing Nothing
        env.offlineStore.clearSessionUiState (toText st.device.routing.appBasePath) Nothing
        env.sendEditorCmd CmdResetEditor
        env.sendEditorCmd (CmdSetShortcutRecording False)
    if transitionToUnauth
        then do
            modify $ \ s ->
                let resetSt :: ClientState
                    resetSt = resetWorkspaceForUnauthenticated emptyAuthFormState mErrMsg Nothing s
                in  modifyDevice
                        (\ d -> d
                            { displaySettings = resetSyncedDisplayToBaseline s.device.guestDisplaySettings d.displaySettings
                            , routing         = d.routing
                                { pendingDeepLinkDocId  = Nothing
                                , pendingShortcutAction = Nothing
                                }
                            }
                        )
                        resetSt
            syncDisplaySettingsToDomAndEditor env
            syncEditorShortcuts env
            unless (isPublicShareSession st) $
                syncBrowserUrl env HistoryReplace RouteHome
            ensureHealthFetchedForUnauth env
        else do
            modify $ \ s ->
                modifyWorkspaceMode (const (ModeOffline swrUser))
                    $ modifyWorkspaceWithDevice
                        (\ d w ->
                            ( d
                                { displaySettings = resetSyncedDisplayToBaseline d.guestDisplaySettings d.displaySettings
                                , routing         = d.routing
                                    { pendingDeepLinkDocId  = Nothing
                                    , pendingShortcutAction = Nothing
                                    }
                                }
                            , w { account = w.account { workspaceLoad = w.account.workspaceLoad { swrPendingSave = False } } }
                            )
                        )
                        s
            syncDisplaySettingsToDomAndEditor env
            unless (isPublicShareSession st) $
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
        if hasPendingBody stBefore
            then io (PendingBodySynced (LifecycleAct (SwrDocumentRevalidated seqNo docId eDoc)) <$> env.consumePendingBody)
            else do
                let hadPendingSave :: Bool
                    hadPendingSave = withWorkspaceOr False (\ w -> w.account.workspaceLoad.swrPendingSave) stBefore
                let clearRevalidatingMode :: WorkspaceAuthMode -> WorkspaceAuthMode
                    clearRevalidatingMode (ModeOnlineRevalidating sess _) = ModeOnline sess
                    clearRevalidatingMode other                           = other
                modify $ \ s ->
                    modifyWorkspaceMode clearRevalidatingMode
                        $ modifyWorkspace (\ w -> w { account = w.account { workspaceLoad = w.account.workspaceLoad { swrPendingSave = False } } }) s
                st <- get
                case workspaceWithMode st of
                    Just (mode, ws) | Just ed <- ws.editor.activeEditor, ed.selectedDoc.id == docId ->
                        let uid :: UserId
                            uid = authModeUserId mode

                            curDoc :: Document
                            curDoc = ed.selectedDoc

                            hasLocalPending :: Bool
                            hasLocalPending = Map.member docId ws.sync.pendingSaves

                            isDirty :: Bool
                            isDirty =
                                isCurrentDocumentDirty st
                                    || isDraftDirty curDoc ed.draft
                                    || ed.hasPendingEditorBody

                            appBase :: Text
                            appBase = toText st.device.routing.appBasePath

                            persistPwaActive :: Effect () () ClientState ClientAction
                            persistPwaActive =
                                io_ (env.offlineStore.savePwaLastOpenedDoc appBase uid docId)
                        in  case eDoc of
                                Right serverDoc
                                    | isTrashed serverDoc -> do
                                        io_ (env.offlineStore.clearPwaLastOpenedDoc appBase (Just uid) (Just docId))
                                        if not isDirty && not hasLocalPending
                                            then do
                                                modifyWorkspaceWithDeviceM $ \ d w ->
                                                    ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                                    , w { editor = w.editor { activeEditor = Just (mkCleanActiveEditor serverDoc) } }
                                                    )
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
                                        modifyWorkspaceWithDeviceM $ \ d w ->
                                            ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                            , w { editor = w.editor { activeEditor = Just (mkCleanActiveEditor serverDoc) } }
                                            )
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
                                        io_ $ do
                                            env.offlineStore.clearPwaLastOpenedDoc appBase (Just uid) (Just docId)
                                            env.offlineStore.deleteCachedDocument uid docId
                                        if hasLocalPending
                                            then schedulePostOpenIdleHydration env
                                            else if isDirty || Map.member docId ws.drafts.storedDrafts
                                                then do
                                                    let orphanDraft :: StoredDraft
                                                        orphanDraft = case Map.lookup docId ws.drafts.storedDrafts of
                                                            Just existingSd | not isDirty -> existingSd
                                                            _                             -> toStoredDraft uid curDoc ed.draft curDoc.updatedAt

                                                        wasRecording :: Bool
                                                        wasRecording = ws.tools.macroUiState.recording

                                                        wasReplaying :: Bool
                                                        wasReplaying = isJust ws.tools.macroUiState.activeReplayId
                                                    -- 未フラッシュ入力回収 → 孤立ドラフト即時永続化 → エディタリセットを単一 io_ で直列化し、
                                                    -- 非同期の CmdResetEditor による直前キー入力の破棄レースを確実に防ぐ。
                                                    io_ $ do
                                                        mPending <- env.consumePendingBody
                                                        now <- env.getCurrentUtcTime
                                                        let finalDraft :: EditorDraft
                                                            finalDraft = case mPending of
                                                                Just p
                                                                    | p.docId == Just (toText curDoc.id)
                                                                        && p.syncVersion == Just st.device.editorSyncVersion ->
                                                                        EditorDraft
                                                                            { titleInput  = ed.draft.titleInput
                                                                            , body        = DocumentBody p.body
                                                                            , format      = ed.draft.format
                                                                            , folderInput = ed.draft.folderInput
                                                                            , tagsInput   = ed.draft.tagsInput
                                                                            }
                                                                _ -> ed.draft

                                                            hasLateBody :: Bool
                                                            hasLateBody = finalDraft /= ed.draft

                                                            sdToSave :: StoredDraft
                                                            sdToSave = case Map.lookup docId ws.drafts.storedDrafts of
                                                                Just existingSd | not isDirty && not hasLateBody -> existingSd
                                                                _                                                -> toStoredDraft uid curDoc finalDraft now
                                                        env.draftStorage.saveDraftImmediately sdToSave
                                                        env.draftStorage.setActiveDraftContext Nothing
                                                        env.offlineStore.setActiveCursorContext Nothing
                                                        when wasRecording (env.sendEditorCmd CmdMacroStopRecording)
                                                        when wasReplaying (env.sendEditorCmd CmdMacroCancelReplay)
                                                        env.sendEditorCmd CmdResetEditor
                                                    modify $ \ s ->
                                                        modifyWorkspaceWithDevice
                                                            (\ d w ->
                                                                ( d { lastError = Just env.messages.errDeepLinkUnavailable }
                                                                , w
                                                                    { editor = w.editor { mobilePane = PaneList }
                                                                    , drafts = w.drafts
                                                                        { storedDrafts   = Map.insert docId orphanDraft w.drafts.storedDrafts
                                                                        , orphanedDrafts = Map.insert docId orphanDraft w.drafts.orphanedDrafts
                                                                        }
                                                                    , cache  = w.cache
                                                                        { cachedDocLru       = lruDelete docId w.cache.cachedDocLru
                                                                        , cachedDocSummaries = Map.delete docId w.cache.cachedDocSummaries
                                                                        }
                                                                    , tools  = w.tools
                                                                        { quickPalette = setRecentDocIds (removeMruItem docId w.tools.quickPalette.recentDocIds) w.tools.quickPalette
                                                                        , macroUiState = w.tools.macroUiState
                                                                        { recording      = False
                                                                        , stepCount      = 0
                                                                        , activeReplayId = Nothing
                                                                        }
                                                                        }
                                                                    }
                                                                )
                                                            )
                                                            (clearSelectedDocumentState s)
                                                    syncBrowserUrl env HistoryReplace RouteHome
                                                    ensureSidebarWorkspaceLoaded env
                                                    schedulePostOpenIdleHydration env
                                                else do
                                                    io_ (env.offlineStore.deleteSessionDocUiState appBase uid docId)
                                                    modify $ \ s ->
                                                        modifyWorkspaceWithDevice
                                                            (\ d w ->
                                                                ( d { lastError = Just env.messages.errDeepLinkUnavailable }
                                                                , w
                                                                    { editor = w.editor { mobilePane = PaneList }
                                                                    , cache  = w.cache
                                                                        { cachedDocLru       = lruDelete docId w.cache.cachedDocLru
                                                                        , cachedDocSummaries = Map.delete docId w.cache.cachedDocSummaries
                                                                        }
                                                                    , tools  = w.tools
                                                                        { quickPalette = setRecentDocIds (removeMruItem docId w.tools.quickPalette.recentDocIds) w.tools.quickPalette
                                                                        }
                                                                    }
                                                                )
                                                            )
                                                            (clearSelectedDocumentState s)
                                                    resetEditorForDocumentLeave env
                                                    syncBrowserUrl env HistoryReplace RouteHome
                                                    ensureSidebarWorkspaceLoaded env
                                                    schedulePostOpenIdleHydration env
                                    | isNetworkError err -> do
                                        persistPwaActive
                                        when hadPendingSave (triggerSaveCurrentDocument env)
                                        schedulePostOpenIdleHydration env
                                    | otherwise -> do
                                        modifyDeviceM (\ d -> d { lastError = Just (formatApiClientError env.messages err) })
                                        schedulePostOpenIdleHydration env
                    _ ->
                        schedulePostOpenIdleHydration env
                consumePendingWorkspaceShortcut env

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
