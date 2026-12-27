{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 'TamaTsuzura.Client.Update.Core' の基盤 Effect コンビネータ、ルーティング・転送中断、
-- アイドルモーダル／バージョン情報／インスペクタ補助、およびエディタ・表示・ローカルキャッシュ同期ユーティリティ。
module TamaTsuzura.Client.Update.Core.Monad
    ( withWorkspaceM
    , withWorkspaceWithModeM
    , modifyDeviceM
    , modifyWorkspaceM
    , modifyWorkspaceWithDeviceM
    , syncBrowserUrl
    , isShowingDocumentUrl
    , currentAppRoute
    , abortPendingNavHandle
    , abortAllTransferHandles
    , closeVersionInfoState
    , closeVersionInfoIfIdle
    , determineServerVersionState
    , closeBackupZipModalIfIdle
    , closeInspectorState
    , closeSettingsModalIfIdle
    , formatPrefsPickError
    , releaseSyncLockIfHeld
    , resetEditorForDocumentLeave
    , syncDisplaySettingsToDomAndEditor
    , syncMemoryLimitsForDevice
    , releaseBackgroundMemory
    , knownExtensionCommandKeys
    , syncEditorShortcuts
    , refreshOfflineSummariesInState
    , cacheDocumentLocally
    , syncLocalDraftForCurrentState
    , syncLocalDraftMetaForCurrentState
    , syncEditorFromCurrentState
    , applyPendingSearchJumpIfMatched
    , syncEditorWithSelection
    , persistExplicitDocViewMode
    ) where

import           Control.Monad                    (when)
import           Control.Monad.State.Class        (get)
import           Data.Foldable                    (for_)
import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isJust, isNothing)
import           Data.Set                         (Set)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso                             (Effect, io, io_, modify)
#ifdef WASM
import           System.Mem                       (performMajorGC)
#endif
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , OfflineSyncAction(..)
    )
import           TamaTsuzura.Client.Api
    ( EtagCacheLimits
    , desktopEtagCacheLimits
    , mobileEtagCacheLimits
    , releaseApiClientEtagCacheBodies
    , setApiClientEtagCacheLimits
    )
import           TamaTsuzura.Client.BackupZip     (ParsedZipArchive(..))
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorSearchParams(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileImportError(..)
    , FileTransferClient(..)
    )
import           TamaTsuzura.Client.FolderTree    (collectFolderListFromSummaries)
import           TamaTsuzura.Client.I18n
    ( PrefsSyncUiMessages(..)
    , UiMessages(..)
    , formatFileImportError
    )
import           TamaTsuzura.Client.Ids           (nextReqSeq)
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentViewMode(..)
    , EditorViewMode(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , SyncedDisplaySettings(..)
    , TabSyncEvent(..)
    , collectCachedTagsByStatus
    )
import qualified TamaTsuzura.Client.OfflineSync   as OS
    ( DocumentCursorPosition(..)
    , LocalCursorContinuity(..)
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode
    , formatAppRoute
    )
import           TamaTsuzura.Client.State
    ( ActiveBatchJob(..)
    , ActiveEditor(..)
    , ActiveModal(..)
    , BackupZipModalState(..)
    , BulkExportOfflineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOnlineStage(..)
    , BulkExportState(..)
    , ClientEnv(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , ExtensionCatalogEntry(..)
    , FilterState(..)
    , MacroUiState(..)
    , MobilePane(..)
    , MultiImportJobState(..)
    , MultiImportState(..)
    , OutlineState(..)
    , PendingNavigation
    , PendingSearchJump(..)
    , PublicShareViewState(..)
    , RestoreJobState(..)
    , RestoreSource(..)
    , SavedSearchState(..)
    , SearchPanelState(..)
    , ServerVersionLoadState(..)
    , SessionState(..)
    , SyncLockState(..)
    , VersionInfoModalState(..)
    , WorkspaceAuthMode
    , WsCacheState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WsTransferState(..)
    , WorkspaceState(..)
    , ZipExportOfflineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOnlineStage(..)
    , authModeSession
    , authModeUserId
    , closeModalIf
    , currentUserId
    , extractPendingNavImportHandle
    , isSyncLockAcquiring
    , isSyncLockHeld
    , isLowMemoryDevice
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , pendingNavigationMaybe
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildEditorSyncPayloadWithSelection
    , buildShortcutSyncPayload
    , closeSettingsModalStateIfIdle
    , filterOfflineSummariesForState
    , insertCachedDocWithLru
    , releaseWorkspaceBackgroundMemory
    , resizeCachedDocLruForDevice
    , syncPreviewSearchStatus
    , toStoredDraft
    )
import           TamaTsuzura.Common.Api           (FolderListResponse(..))
import           TamaTsuzura.Common.Auth          (UserId)
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentId
    , DocumentSummary
    , Tag
    , isTrashed
    )
import           TamaTsuzura.Common.Quantity      (positiveIntValue)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , computeSearchMatchInfo
    , mkSearchTerm
    )
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

-- | 認証済みワークスペース表示中の場合のみ処理を実行する（ワークスペース外では無操作）。
withWorkspaceM ::
       (WorkspaceState -> Effect () () ClientState ClientAction)
    -> Effect () () ClientState ClientAction
withWorkspaceM action = do
    st <- get
    for_ (workspaceMaybe st) action

-- | 認証モードとワークスペース状態の組を取り出して処理を実行する（ワークスペース外では無操作）。
withWorkspaceWithModeM ::
       (WorkspaceAuthMode -> WorkspaceState -> Effect () () ClientState ClientAction)
    -> Effect () () ClientState ClientAction
withWorkspaceWithModeM action = do
    st <- get
    for_ (workspaceWithMode st) (uncurry action)

-- | 端末／タブ層 ('DeviceState') を 'Effect' 内で純粋更新する。
modifyDeviceM :: (DeviceState -> DeviceState) -> Effect () () ClientState ClientAction
modifyDeviceM = modify . modifyDevice

-- | ワークスペース層 ('WorkspaceState') を 'Effect' 内で純粋更新する（ワークスペース外では無操作）。
modifyWorkspaceM :: (WorkspaceState -> WorkspaceState) -> Effect () () ClientState ClientAction
modifyWorkspaceM = modify . modifyWorkspace

-- | 端末層とワークスペース層を同時に 'Effect' 内で純粋更新する（ワークスペース外では無操作）。
modifyWorkspaceWithDeviceM ::
       (DeviceState -> WorkspaceState -> (DeviceState, WorkspaceState))
    -> Effect () () ClientState ClientAction
modifyWorkspaceWithDeviceM = modify . modifyWorkspaceWithDevice

-- | 現在のルート状態（認証画面・一覧・文書詳細・ゴミ箱）に応じてブラウザの履歴 URL を同期する。
syncBrowserUrl :: ClientEnv -> HistoryMode -> AppRoute -> Effect () () ClientState ClientAction
syncBrowserUrl env mode route =
    io_ (env.router.updateBrowserPath mode (formatAppRoute env.router.appBasePath route))

-- | ブラウザの現在 URL が個別文書詳細パスを指しているかを判定する。
isShowingDocumentUrl :: ClientState -> Bool
isShowingDocumentUrl st = withWorkspaceOr False (\ ws -> isJust ws.editor.activeEditor && (ws.editor.mobilePane == PaneEditor || not st.device.isNarrowViewport)) st

-- | 現在のクライアント状態から対応する 'AppRoute' を導出する。
currentAppRoute :: ClientState -> AppRoute
currentAppRoute st = case st.session of
    SessionPublicShare pv _ _ -> maybe RouteHome RouteShared pv.token
    SessionWorkspace _ ws -> case ws.editor.activeEditor of
        Just ed | ws.editor.mobilePane == PaneEditor || not st.device.isNarrowViewport -> RouteDocument ed.selectedDoc.id
        _                                                                       -> RouteHome
    _ -> RouteHome

-- | 保留中の 'PendingNavigation' に含まれる JS マルチファイルインポートセッションハンドルがあれば解放する。
abortPendingNavHandle :: ClientEnv -> Maybe PendingNavigation -> Effect () () ClientState ClientAction
abortPendingNavHandle env mNav =
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (mNav >>= extractPendingNavImportHandle)

-- | JS 側に保持中のすべてのストリーミング／インポートセッションハンドルを安全に解放する。
abortAllTransferHandles :: ClientEnv -> ClientState -> Effect () () ClientState ClientAction
abortAllTransferHandles env st = for_ (workspaceMaybe st) $ \ ws -> do
    maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) ws.transfer.bulkExport.bulkExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) ws.transfer.backupZip.zipExportHandle
    maybe (pure ()) (io_ . env.fileTransfer.abortZipImport . (.zipHandle)) ws.transfer.backupZip.parsedZipArchive
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) ws.transfer.multiImport.multiImportHandle
    case ws.transfer.activeBatchJob of
        Just (JobBulkExportOnline job) -> case job.beoStage of
            BulkOnlineStreaming h _ _               | Just h /= ws.transfer.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineBatchFetching h _ _ _         | Just h /= ws.transfer.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevs h _ _ _ _         | Just h /= ws.transfer.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            BulkOnlineLoadingRevDetails h _ _ _ _ _ | Just h /= ws.transfer.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobBulkExportOffline job) -> case job.befStage of
            BulkOfflineStreaming h _ _ _ | Just h /= ws.transfer.bulkExport.bulkExportHandle -> io_ (env.fileTransfer.abortBulkExport h)
            _ -> pure ()
        Just (JobZipExportOnline job) -> case job.zeoStage of
            ZipOnlineStreaming h _ _ _       | Just h /= ws.transfer.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            ZipOnlineBatchFetching h _ _ _ _ | Just h /= ws.transfer.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobZipExportOffline job) -> case job.zefStage of
            ZipOfflineStreaming h _ _ _ _ | Just h /= ws.transfer.backupZip.zipExportHandle -> io_ (env.fileTransfer.abortZipExport h)
            _ -> pure ()
        Just (JobRestore job) -> case job.rjSource of
            RestoreSourceZip h _ _ | Just h /= fmap (.zipHandle) ws.transfer.backupZip.parsedZipArchive -> io_ (env.fileTransfer.abortZipImport h)
            _ -> pure ()
        Just (JobMultiImport job)
            | Just job.handle /= ws.transfer.multiImport.multiImportHandle ->
                io_ (env.fileTransfer.abortImportSession job.handle)
        _ -> pure ()
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (pendingNavigationMaybe st >>= extractPendingNavImportHandle)
    maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) (ws.ui.pendingNavAfterSave >>= extractPendingNavImportHandle . snd)

-- | バージョン情報タブの表示状態と一時メッセージを閉鎖状態へリセットする。
closeVersionInfoState :: VersionInfoModalState -> VersionInfoModalState
closeVersionInfoState vi = vi
    { runtimeDiagCopyOutcome = Nothing
    , isCheckingSw           = False
    , confirmingCacheRebuild = False
    , isRebuildingCache      = False
    , fetchSeq               = nextReqSeq vi.fetchSeq
    }

-- | キャッシュ再構築処理が進行中でない場合のみバージョン情報タブ状態をリセットする。
closeVersionInfoIfIdle :: VersionInfoModalState -> VersionInfoModalState
closeVersionInfoIfIdle vi
    | vi.isRebuildingCache = vi
    | otherwise            = closeVersionInfoState vi

-- | 現在の認証・ネットワーク状態からサーバ側バージョン情報の初期読込状態を判定する。
determineServerVersionState :: ClientState -> ServerVersionLoadState
determineServerVersionState st
    | st.device.networkStatus == NetworkOffline = ServerVersionOffline
    | otherwise = case st.session of
        SessionWorkspace mode _
            | isJust (authModeSession mode) -> ServerVersionLoading
            | otherwise                     -> ServerVersionOffline
        _ -> ServerVersionUnauthenticated

-- | バックアップ復元・一括エクスポート・ZIP 出力がいずれも進行中でない場合のみバックアップ／ZIP モーダルを閉じる。
closeBackupZipModalIfIdle :: ClientState -> ClientState
closeBackupZipModalIfIdle s = case workspaceMaybe s of
    Just ws | ws.transfer.backupZip.isZipExporting || ws.transfer.backupZip.isRestoring || ws.transfer.bulkExport.isBulkExporting -> s
    _                                                                                                   -> closeModalIf (== ModalBackupZip) s

-- | 共通文書インスペクタドロワーを閉じた状態へ純粋遷移する（アウトラインキャッシュも解放）。
closeInspectorState :: ClientState -> ClientState
closeInspectorState = modifyWorkspace $ \ ws -> ws
    { editor = ws.editor
        { outline = ws.editor.outline
        { hasCachedOutline     = False
        , cachedOutlineSource  = ""
        , cachedOutlineEntries = []
        }
        }
    , ui     = ws.ui { inspectorTab = Nothing }
    }

-- | 進行中のアカウント変更・キャッシュ再構築がない場合のみ統合設定モーダルを閉じて一時状態を初期化する。
closeSettingsModalIfIdle :: Effect () () ClientState ClientAction
closeSettingsModalIfIdle = modify closeSettingsModalStateIfIdle

-- | マクロ／ショートカット設定 JSON ファイル選択エラーを UI 表示用メッセージへ整形する。
formatPrefsPickError :: UiMessages -> FileImportError -> Text
formatPrefsPickError msgs importErr = case importErr of
    ImportFileErrorWithName fn ImportFileTooLarge{}
        | not (Txt.null (Txt.strip fn)) ->
            Txt.strip fn <> ": " <> msgs.prefsSyncUi.errTransferFileTooLarge
    ImportFileTooLarge{} -> msgs.prefsSyncUi.errTransferFileTooLarge
    other                -> formatFileImportError msgs other

-- | タブ間排他同期ロックを保持中であれば解放し、他タブの同期を阻害しないようにする。
releaseSyncLockIfHeld :: ClientEnv -> Effect () () ClientState ClientAction
releaseSyncLockIfHeld env = do
    st <- get
    for_ (workspaceWithMode st) $ \ (mode, ws) ->
        when (isSyncLockHeld ws.sync.syncLockState || isSyncLockAcquiring ws.sync.syncLockState) $ do
            modifyWorkspaceM (\ w -> w { sync = w.sync { syncLockState = SyncLockFree } })
            io_ $ do
                env.offlineStore.releaseSyncLock
                env.offlineStore.broadcastTabEvent (TabSyncLockReleased (authModeUserId mode))

-- | 文書を閉じる／一覧へ戻る際に CodeMirror エディタ表示と検索・アウトライン状態をリセットする。
resetEditorForDocumentLeave :: ClientEnv -> Effect () () ClientState ClientAction
resetEditorForDocumentLeave env = do
    stNow <- get
    for_ (workspaceMaybe stNow) $ \ ws -> do
        when ws.tools.macroUiState.recording $ do
            modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { recording = False, stepCount = 0 } } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)
        when (isJust ws.tools.macroUiState.activeReplayId) $ do
            modifyWorkspaceM (\ w -> w { tools = w.tools { macroUiState = w.tools.macroUiState { activeReplayId = Nothing } } })
            io_ (env.sendEditorCmd CmdMacroCancelReplay)
    io_ (env.sendEditorCmd CmdResetEditor)

-- | 現在の表示設定（テーマ・文字サイズ・行間・幅・折り返し・不可視文字等）を DOM と CodeMirror へ即時反映する。
syncDisplaySettingsToDomAndEditor :: ClientEnv -> Effect () () ClientState ClientAction
syncDisplaySettingsToDomAndEditor env = do
    stNow <- get
    let ds :: DisplaySettings
        ds = stNow.device.displaySettings
    io_ $ do
        env.offlineStore.saveDisplaySettings ds
        env.sendEditorCmd (CmdSetShowInvisibles ds.synced.showInvisibles)
        env.sendEditorCmd (CmdSetEditorOptions ds.synced.showLineNumbers ds.synced.lineWrapping ds.synced.typewriterScroll)

-- | 現在の端末プロファイル（デスクトップ／モバイル）に応じて 'cachedDocLru' および 'EtagCache' の
-- 上限設定を同期し、超過している非保護エントリを即座に追い出す (M84 P-MEM-03)。
syncMemoryLimitsForDevice :: ClientEnv -> Effect () () ClientState ClientAction
syncMemoryLimitsForDevice env = do
    modify resizeCachedDocLruForDevice
    stNow <- get
    let nextLim :: EtagCacheLimits
        nextLim = if isLowMemoryDevice stNow.device then mobileEtagCacheLimits else desktopEtagCacheLimits
    io_ (setApiClientEtagCacheLimits env.apiClient nextLim)

-- | バックグラウンド退避 (@visibilitychange: hidden@ / @freeze@) 時に再構築可能な Haskell キャッシュと
-- 'EtagCache' の生レスポンス本文を解放し、Wasm 環境ではメジャー GC を促して JSVal ファイナライゼーションを早める (M84 P-MEM-05 / M85 P-SYNC-03)。
releaseBackgroundMemory :: ClientEnv -> Effect () () ClientState ClientAction
releaseBackgroundMemory env = do
    modify releaseWorkspaceBackgroundMemory
    io_ (releaseApiClientEtagCacheBodies env.apiClient >> performBackgroundGc)
  where
    performBackgroundGc :: IO ()
#ifdef WASM
    performBackgroundGc = performMajorGC
#else
    performBackgroundGc = pure ()
#endif

-- | 登録済み拡張カタログから有効な拡張コマンドキー集合を生成する。
knownExtensionCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
knownExtensionCommandKeys stNow = Set.fromList
    [ (entry.metadata.extensionId, cmd.commandId)
    | entry <- stNow.device.extensionCatalog
    , cmd <- entry.commands
    ]

-- | 現在のカスタムショートカット設定を CodeMirror キーマップブリッジへ同期する。
syncEditorShortcuts :: ClientEnv -> Effect () () ClientState ClientAction
syncEditorShortcuts env = do
    stNow <- get
    io_ (env.sendEditorCmd (CmdSyncShortcuts (buildShortcutSyncPayload env.messages stNow)))

-- | オフラインキャッシュ表示中の場合、キャッシュ済みサマリ一覧を現在フィルタで再構築して状態へ反映する。
refreshOfflineSummariesInState :: ClientState -> ClientState
refreshOfflineSummariesInState base = case base.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            useOfflineView :: Bool
            useOfflineView = ws.cache.isServingOfflineCache || base.device.networkStatus == NetworkOffline || isNothing (authModeSession mode)

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.list.filterState.status ws.cache.cachedDocSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.list.filterState.status ws.cache.cachedDocSummaries

            activeSummaries :: [DocumentSummary]
            activeSummaries = filterOfflineSummariesForState uid base
        in  if useOfflineView
                then base
                    { session = SessionWorkspace mode ws
                        { list     = ws.list
                            { documentSummaries   = activeSummaries
                            , totalDocuments      = length activeSummaries
                            , documentsNextCursor = Nothing
                            }
                        , organize = ws.organize
                            { availableTags        = cachedTags
                            , availableFolders     = cachedFolderRes.folders
                            , folderCountsResponse = cachedFolderRes
                            }
                        , cache    = ws.cache { isServingOfflineCache = True }
                        }
                    }
                else base
    _ -> base

-- | 取得・保存済み文書を IndexedDB のオフラインキャッシュへ格納し、メモリ内 LRU キャッシュも更新する。
cacheDocumentLocally :: ClientEnv -> Document -> Effect () () ClientState ClientAction
cacheDocumentLocally env doc = do
    st <- get
    for_ (currentUserId st) $ \ uid -> do
        let provisional :: CachedDocument
            provisional = CachedDocument
                { ownerId  = uid
                , document = doc
                , cachedAt = doc.updatedAt
                }
        modify (insertCachedDocWithLru provisional)
        io $ do
            now <- env.getCurrentUtcTime
            OfflineSyncAct . CachedDocWriteChecked st.device.authSessionSeq <$> env.offlineStore.putCachedDocument CachedDocument
                { ownerId  = provisional.ownerId
                , document = provisional.document
                , cachedAt = now
                }

-- | 現在選択中文書の編集中ドラフト（本文＋メタデータ）を IndexedDB のローカルドラフト領域へ同期保存する。
syncLocalDraftForCurrentState :: ClientEnv -> Effect () () ClientState ClientAction
syncLocalDraftForCurrentState env = syncLocalDraftWith env False

-- | タイトル・形式・フォルダ・タグ等のメタデータ入力時は、5 MiB 本文の毎打鍵 JSON 化を避けて
-- 軽量メタデータパッチ ('scheduleSaveDraftMeta') のみを JS ドラフトブリッジへ送る。
syncLocalDraftMetaForCurrentState :: ClientEnv -> Effect () () ClientState ClientAction
syncLocalDraftMetaForCurrentState env = syncLocalDraftWith env True

syncLocalDraftWith :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncLocalDraftWith env isMetaOnly = do
    st <- get
    case st.session of
        SessionWorkspace mode ws | Just ed <- ws.editor.activeEditor, not (isTrashed ed.selectedDoc) ->
            let uid :: UserId
                uid = authModeUserId mode

                doc :: Document
                doc = ed.selectedDoc
            in  if ed.bodyDirty || ed.metaDirty
                    then do
                        let provisional :: StoredDraft
                            provisional = toStoredDraft uid doc ed.draft doc.updatedAt
                        modifyWorkspaceM $ \ w -> w
                            { drafts = w.drafts
                                { storedDrafts     = Map.insert doc.id provisional w.drafts.storedDrafts
                                , draftSyncState   = DraftSyncPending
                                , staleDraftPrompt = Nothing
                                }
                            }
                        io_ $ do
                            now <- env.getCurrentUtcTime
                            let sd :: StoredDraft
                                sd = toStoredDraft uid doc ed.draft now
                            if isMetaOnly
                                then env.draftStorage.scheduleSaveDraftMeta sd
                                else env.draftStorage.scheduleSaveDraft sd
                    else do
                        modifyWorkspaceM $ \ w -> w
                            { drafts = w.drafts
                                { storedDrafts       = Map.delete doc.id w.drafts.storedDrafts
                                , draftSyncState     = DraftSyncIdle
                                , restoredDraftDocId = Nothing
                                }
                            }
                        io_ (env.draftStorage.deleteStoredDraft uid doc.id)
        _ -> pure ()

-- | 現在の選択文書・編集ドラフト・設定内容で CodeMirror エディタ表示を同期する。
syncEditorFromCurrentState :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
syncEditorFromCurrentState env shouldResetHistory =
    syncEditorWithSelection env shouldResetHistory Nothing

-- | 保留中の検索結果ジャンプ ('pendingSearchJump') が現在選択中の文書と一致する場合、
-- エディタ内検索パネルへ検索語を自動投入してハイライトし、本文先頭一致行へジャンプする。
applyPendingSearchJumpIfMatched :: ClientEnv -> Effect () () ClientState ClientAction
applyPendingSearchJumpIfMatched env = do
    st <- get
    for_ (workspaceMaybe st) $ \ ws ->
        case (ws.organize.savedSearch.pendingSearchJump, ws.editor.activeEditor) of
            (Just psj, Just ed) | psj.docId == ed.selectedDoc.id -> do
                let doc :: Document
                    doc = ed.selectedDoc

                    resolvedLine :: Maybe Int
                    resolvedLine = case psj.targetLine of
                        Just ln | ln >= 1 -> Just ln
                        _ -> do
                            term <- mkSearchTerm psj.searchTerm
                            let pq :: ParsedSearchQuery
                                pq = ParsedSearchQuery
                                    { includeTerms = [term]
                                    , excludeTerms = []
                                    }
                            hitLine <- computeSearchMatchInfo pq (toText doc.title) (toText ed.draft.body) doc.folder doc.tags >>= (.firstHitLine)
                            pure (positiveIntValue hitLine)
                modify $ \ s ->
                    let withSearch :: ClientState
                        withSearch = modifyWorkspace
                            (\ w -> w
                                { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } }
                                , editor   = w.editor
                                    { searchPanel = w.editor.searchPanel
                                    { isOpen        = True
                                    , showReplace   = False
                                    , query         = psj.searchTerm
                                    , caseSensitive = False
                                    , wholeWord     = False
                                    , useRegex      = False
                                    , regexError    = Nothing
                                    }
                                    }
                                }
                            )
                            s
                    in  if withWorkspaceOr False (\ w -> w.editor.editorViewMode == ModePreview) withSearch
                            then syncPreviewSearchStatus resolvedLine withSearch
                            else withSearch
                stAfter <- get
                for_ (workspaceMaybe stAfter) $ \ wsAfter ->
                    if wsAfter.editor.editorViewMode == ModePreview
                        then io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                        else do
                            io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                                { query         = psj.searchTerm
                                , replacement   = wsAfter.editor.searchPanel.replacement
                                , caseSensitive = False
                                , wholeWord     = False
                                , useRegex      = False
                                }
                            for_ resolvedLine (\ ln -> io_ (env.sendEditorCmd (CmdScrollToLine ln False)))
            (Just _, Just _) -> do
                modifyWorkspaceM (\ w -> w { organize = w.organize { savedSearch = w.organize.savedSearch { pendingSearchJump = Nothing } } })
                syncSearchAfterPlainOpen
            _ ->
                syncSearchAfterPlainOpen
  where
    syncSearchAfterPlainOpen :: Effect () () ClientState ClientAction
    syncSearchAfterPlainOpen =
        withWorkspaceWithModeM $ \ mode wsNow ->
            if wsNow.editor.editorViewMode == ModePreview
                then do
                    let uid :: UserId
                        uid = authModeUserId mode

                        hasSavedPreviewScroll :: Bool
                        hasSavedPreviewScroll = case wsNow.editor.activeEditor of
                            Just ed -> case Map.lookup ed.selectedDoc.id wsNow.cursorState.cursorPositions of
                                Just cp | cp.ownerId == uid ->
                                    isJust cp.continuity.previewScrollTop
                                        || isJust cp.continuity.previewScrollLeft
                                        || isJust cp.continuity.previewSourceLine
                                _ -> False
                            Nothing -> False
                    when (wsNow.editor.searchPanel.isOpen && not (Txt.null wsNow.editor.searchPanel.query) && not hasSavedPreviewScroll) $
                        io_ (env.sendEditorCmd CmdScrollActivePreviewMatch)
                else when wsNow.editor.searchPanel.isOpen $
                    let sp :: SearchPanelState
                        sp = wsNow.editor.searchPanel
                    in  io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                            { query         = sp.query
                            , replacement   = sp.replacement
                            , caseSensitive = sp.caseSensitive
                            , wholeWord     = sp.wholeWord
                            , useRegex      = sp.useRegex
                            }

-- | 指定した選択範囲・スクロール位置を伴って CodeMirror エディタ表示を同期する。
syncEditorWithSelection :: ClientEnv -> Bool -> Maybe (Int, Int) -> Effect () () ClientState ClientAction
syncEditorWithSelection env shouldResetHistory mSel = do
    st <- get
    case buildEditorSyncPayloadWithSelection env.messages shouldResetHistory mSel st of
        Nothing      -> pure ()
        Just payload -> io_ (env.sendEditorCmd (CmdSyncDocument payload))

-- | ユーザーが Markdown 文書に対して明示的に表示モードを切り替えた際、
-- 端末ローカル設定 (@rememberDocViewMode@) が有効であれば当該文書の記憶マップおよび
-- IndexedDB (@doc_view_modes@) へ永続化し、同一ブラウザの他タブへ通知する。
-- 設定 OFF 時は既存記憶レコードを破壊せず新規記録も行わない。
persistExplicitDocViewMode ::
       ClientEnv
    -> DocumentId
    -> EditorViewMode
    -> Effect () () ClientState ClientAction
persistExplicitDocViewMode env docId mode = do
    st <- get
    when st.device.displaySettings.device.rememberDocViewMode $ do
        modifyWorkspaceM $ \ w -> w
            { cache = w.cache
                { docViewModes          = Map.insert docId mode w.cache.docViewModes
                , viewModeTouchedDocIds = Set.insert docId w.cache.viewModeTouchedDocIds
                }
            }
        for_ (currentUserId st) $ \ uid ->
            io_ $ do
                now <- env.getCurrentUtcTime
                env.offlineStore.putDocViewMode DocumentViewMode
                    { ownerId   = uid
                    , docId     = docId
                    , viewMode  = mode
                    , updatedAt = now
                    }
                env.offlineStore.broadcastTabEvent (TabDocViewModeUpdated uid docId mode)
