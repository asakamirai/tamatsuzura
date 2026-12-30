{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.State
    ( defaultNoticeAutoDismissMs
    , NoticePersistence(..)
    , StatusNotice(..)
    , NoticeTimerClient(..)
    , noopNoticeTimerClient
    , browserNoticeTimerClient
    , SystemDiagnosticsClient(..)
    , noopSystemDiagnosticsClient
    , browserSystemDiagnosticsClient
    , ClientEnv(..)
    , defaultClientEnv
    , defaultClientEnvWithBase
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , SettingsTab(..)
    , InspectorTab(..)
    , computeQuotaPercent
    , computeTrashRemainingDays
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , emptyVersionInfoModalState
    , compareClientAndServerVersion
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsEditorState(..)
    , WsDraftState(..)
    , WsCacheState(..)
    , WsSyncState(..)
    , WsCursorState(..)
    , WsUiState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsAccountState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserProfile
    , authModeUserId
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSwrDocId
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , authFormMaybe
    , isBootingSession
    , isUnauthenticatedSession
    , isWorkspaceSession
    , isPublicShareSession
    , toPriorSessionAuth
    , advanceResetCountersFrom
    , freshWorkspaceState
    , openSettingsModalTab
    , toggleHeaderMenuState
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , extractPendingNavImportHandle
    , FilterState(..)
    , defaultFilterState
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , mkTagFilterFromList
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , ActiveSaveOp(..)
    , mkActiveSaveOp
    , isSavingDocId
    , ActiveMenu(..)
    , isMenuOpen
    , openDocRowMenuMaybe
    , isStatsPopoverOpen
    , isOverflowMenuOpen
    , closeOverflowMenusOnly
    , closeAllMenus
    , ConfirmDialog(..)
    , pendingNavigationMaybe
    , confirmSoftDeleteMaybe
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , isConfirmEmptyTrashOpen
    , isConfirmBulkPermanentDeleteOpen
    , isConfirmRestoreRevision
    , isConfirmPendingNav
    , clearConfirmIf
    , clearConfirmForDocIds
    , clearBulkConfirmIfEmpty
    , ActiveModal(..)
    , PruneRevisionsSource(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsModalState(..)
    , settingsModalTabMaybe
    , conflictMergeMaybe
    , extParamPromptMaybe
    , pruneRevisionsModalMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , isMacroManagerModalOpen
    , isCommandPaletteOpen
    , isExportModalOpen
    , isTemplateModalOpen
    , isShareModalOpen
    , isDraftCenterOpen
    , isBlockingActiveModal
    , isSettingsModal
    , isConflictMergeModal
    , isExtParamPromptModal
    , closeModalIf
    , closeDiffBeforeSaveModal
    , closeDocumentShareModal
    , mapConflictMergeModal
    , mapExtParamPromptModal
    , mapPruneRevisionsModal
    , ActiveEditor(..)
    , mkActiveEditor
    , selectedDocumentMaybe
    , selectedDocId
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , isActiveBodyDirty
    , isActiveMetaDirty
    , hasPendingBody
    , canEditorUndo
    , canEditorRedo
    , mapActiveEditor
    , setActiveDraft
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
    , setSearchPanelOpen
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , emptyRevisionHistoryState
    , resetRevisionHistory
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , initialDiffBeforeSaveState
    , closeDiffBeforeSaveState
    , MetadataField(..)
    , MetadataChoice(..)
    , MergeViewTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , initialMergeMetadataChoices
    , initialMergeMetadataChoicesFromBase
    , resolveMergeMetadata
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , defaultEnabledExtensions
    , PendingShortcutConflict(..)
    , ShortcutEditorState(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
    , isBackupRestoreQuotaError
    , MultiImportState(..)
    , emptyMultiImportState
    , resetMultiImportState
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , BulkPanelMode(..)
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateModalState(..)
    , emptyTemplateModalState
    , BacklinksData(..)
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicPasscodeGate(..)
    , emptyPublicPasscodeGate
    , PublicSharePhase(..)
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , publicShareDocumentMaybe
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , OutlineEntry(..)
    , OutlineState(..)
    , emptyOutlineState
    , SecretText(..)
    , mkSecretText
    , emptySecretText
    , isSecretEmpty
    , AsyncData(..)
    , isAsyncLoading
    , asyncReadyMaybe
    , asyncFreshMaybe
    , asyncErrorMaybe
    , hasAsyncLoadedOnce
    , startAsyncLoad
    , failAsyncLoad
    , clearAsyncError
    , finishAsyncMutation
    , mapAsyncReady
    , LruCache(..)
    , emptyLruCache
    , lruLookup
    , lruMember
    , lruSize
    , lruNull
    , lruKeys
    , lruElems
    , lruToList
    , lruInsert
    , lruInsertWithTieBreaker
    , lruTouch
    , lruAdjust
    , lruDelete
    , lruEvictUnprotected
    , lruWithoutKeys
    , lruFilter
    , lruResize
    , lruUnionMissing
    , lruFromMap
    , isLowMemoryDevice
    , effectiveCachedDocCap
    , SyncLockState(..)
    , isSyncLockHeld
    , isSyncLockAcquiring
    , shouldRetrySyncAfterLockFail
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
    , BulkExportOnlineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOfflineJob(..)
    , ZipExportOnlineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOfflineJob(..)
    , RestoreSource(..)
    , RestoreJobState(..)
    , MultiImportJobState(..)
    , BulkTrashJobState(..)
    , ActiveBatchJob(..)
    , DraftCenterState(..)
    , emptyDraftCenterState
    , WritingStatsState(..)
    , emptyWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SessionResetCounters(..)
    , initialSessionResetCounters
    , SyncBootPendingEffects(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    , formatLocalTimestamp
    , ExportModalCache(..)
    , BackupPlanSourceKey(..)
    , BackupPlanCache(..)
    , MergePreviewCache(..)
    , PaletteCandidatesCache(..)
    , PublicShareRenderCache(..)
    , DiffRenderSlot(..)
    , DiffRenderKey(..)
    , DiffRenderedContent(..)
    , DiffRenderCache(..)
    , DocTimestampsCache(..)
    , emptyDocTimestampsCache
    , ViewCacheState(..)
    , emptyViewCacheState
    , ClientState(..)
    , initialClientState
    , initialClientStateWithBase
    ) where

import qualified Data.Char                       as Char
import qualified Data.List.NonEmpty              as NE
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (NominalDiffTime, UTCTime, addUTCTime, diffUTCTime, getCurrentTime)
import           TamaTsuzura.Client.Api
    ( ApiClient
    , ApiClientError(..)
    , AppBasePath
    , defaultAppBasePath
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupRestoreConflictPolicy(..)
    , ParsedBackupBundle(..)
    , ParsedZipArchive(..)
    , ZipExportScope(..)
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , browserDraftStorage
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorStats(..)
    , PendingEditorBody(..)
    , UiKeyContext
    , consumePendingEditorBody
    , dispatchEditorCommand
    , emptyEditorStats
    )
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , browserFileTransferClient
    , defaultExportConversionOptions
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , folderSelectionToFilter
    , selectedFolderPathFromSelection
    )
import           TamaTsuzura.Client.I18n
    ( ResolvedLocale(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , BackupRestoreTag
    , DocRefreshTag
    , DocStorageUsageTag
    , DocsListTag
    , ImportSessionTag
    , JsHandle
    , ListSearchDebounceTag
    , MergeTag
    , MultiImportTag
    , NoticeTag
    , PublicShareFetchTag
    , ReqSeq(..)
    , RestoreExistingTag
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    , RevisionPruneTag
    , SessionSeq
    , SessionsFetchTag
    , ShareFetchTag
    , SyncRetryTag
    , TemplatesFetchTag
    , VersionFetchTag
    , ZipExportTag
    , ZipStreamTag
    , initialReqSeq
    , initialSessionSeq
    , nextReqSeq
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlotId(..)
    , MacroStore(..)
    , defaultMacroStore
    , quickSlotId
    )
import           TamaTsuzura.Client.State.Primitives
    ( AsyncData(..)
    , LruCache(..)
    , SecretText(..)
    , SyncLockState(..)
    , asyncErrorMaybe
    , asyncFreshMaybe
    , asyncReadyMaybe
    , clearAsyncError
    , emptyLruCache
    , emptySecretText
    , failAsyncLoad
    , finishAsyncMutation
    , hasAsyncLoadedOnce
    , isAsyncLoading
    , isSecretEmpty
    , isSyncLockAcquiring
    , isSyncLockHeld
    , lruAdjust
    , lruDelete
    , lruElems
    , lruEvictUnprotected
    , lruFilter
    , lruFromMap
    , lruInsert
    , lruInsertWithTieBreaker
    , lruKeys
    , lruLookup
    , lruMember
    , lruNull
    , lruResize
    , lruSize
    , lruToList
    , lruTouch
    , lruUnionMissing
    , lruWithoutKeys
    , mapAsyncReady
    , mkSecretText
    , shouldRetrySyncAfterLockFail
    , startAsyncLoad
    )
import           TamaTsuzura.Client.State.SubStates
    ( ActiveBatchJob(..)
    , BridgeSyncState(..)
    , BulkExportOfflineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOnlineStage(..)
    , BulkExportState(..)
    , BulkTrashJobState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , ExtensionRuntimeState(..)
    , MultiImportJobState(..)
    , OutlineEntry(..)
    , OutlineState(..)
    , PendingSearchJump(..)
    , PrefsSyncState(..)
    , PrefsSyncStatus(..)
    , PreviewCacheState(..)
    , QuickPaletteState(..)
    , RestoreJobState(..)
    , RestoreSource(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SessionResetCounters(..)
    , SyncBootPendingEffects(..)
    , WorkspaceLoadState(..)
    , WritingStatsState(..)
    , ZipExportOfflineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOnlineStage(..)
    , defaultEnabledExtensions
    , defaultPreviewRenderLimit
    , emptyBridgeSyncState
    , emptyBulkExportState
    , emptyBulkTrashState
    , emptyDraftCenterState
    , emptyOutlineState
    , emptyPrefsSyncState
    , emptyPreviewCacheState
    , emptyQuickPaletteState
    , emptySavedSearchState
    , emptyWritingStatsState
    , initialExtensionRuntimeState
    , initialRoutingState
    , initialSessionResetCounters
    , initialWorkspaceLoadState
    , maxPrefsConflictRetries
    , resetRoutingTransientState
    , resetWorkspaceLoadForSession
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setRecentDocIds
    , setSaveHookCommands
    , setSavedSearches
    , setWritingGoals
    )
import           TamaTsuzura.Client.State.ViewCache
    ( BackupPlanCache(..)
    , BackupPlanSourceKey(..)
    , DiffRenderCache(..)
    , DiffRenderKey(..)
    , DiffRenderSlot(..)
    , DiffRenderedContent(..)
    , DocTimestampsCache(..)
    , ExportModalCache(..)
    , MergePreviewCache(..)
    , PaletteCandidatesCache(..)
    , PublicShareRenderCache(..)
    , ViewCacheState(..)
    , emptyDocTimestampsCache
    , emptyViewCacheState
    , formatLocalTimestamp
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , EditorViewMode(..)
    , InspectorTab(..)
    , LocalCacheUsage(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SessionUiSnapshot
    , SyncConflict(..)
    , browserOfflineStore
    , defaultDisplaySettings
    , maxInMemoryCachedDocs
    , maxMobileInMemoryCachedDocs
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , browserRouter
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , KeyChord
    , ShortcutPlatform(..)
    , ShortcutTarget(..)
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , CreateDocumentRequest(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , ListCursor
    , SearchQuery
    , SystemVersionInfo(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , defaultDocumentSortOrder
    , defaultTagFilterMode
    , emptyFolderListResponse
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , AuthSessionResponse(..)
    , DocumentStorageUsageListResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , ShareToken
    )
import           TamaTsuzura.Common.Diff
    ( ParsedDiff(..)
    , defaultContextLines
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , defaultDocumentFormat
    , emptyDocumentBody
    , mkTagSet
    , tagSetSize
    , tagSetToList
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Merge
    ( ConflictChoice(..)
    , MergeOutcome(..)
    )
import           TamaTsuzura.Common.Quantity     (ConflictIndex)
import           TamaTsuzura.Common.Preferences
    ( CursorPositionsResponse(..)
    , SavedSearch(..)
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsResponse(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionNote
    , RevisionSummary(..)
    , SnapshotLabel
    )
import           TamaTsuzura.Common.Template     (DocumentTemplate(..), TemplateId)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxSearchQueryLength
    , maxTagsPerDocument
    )
import           TamaTsuzura.ExtensionApi
    ( Extension(..)
    , toExtensionCommandInfo
    )

-- | 自動消去トーストの既定表示時間 (ミリ秒)。
defaultNoticeAutoDismissMs :: Int
defaultNoticeAutoDismissMs = 3500

-- | 通知トーストの持続方式。
-- 通常の正常系完了通知は一定時間で自動消去し、確認や次アクションを要する
-- 注意喚起・操作案内通知は手動で閉じるまで維持する。
data NoticePersistence
    = NoticeAutoDismiss
      -- ^ 既定の自動消去時間後に自動で消える通常の正常系通知
    | NoticeSticky
      -- ^ ユーザーが明示的に閉じるまで表示を維持する注意喚起・操作案内通知
    deriving (Eq)

-- | フローティング・トーストとして表示する通知メッセージ。
-- 'noticeSeq' と 'persistence' を通知本体に同居させることで、非表示時の一時停止状態や
-- 古いタイマー発火による新しい通知の誤消去を型・状態遷移レベルで防ぐ。
data StatusNotice = StatusNotice
    { message     :: !Text
      -- ^ ユーザーへ表示する通知文言
    , persistence :: !NoticePersistence
      -- ^ 自動消去か手動クローズまで維持するか
    , noticeSeq   :: !(ReqSeq NoticeTag)
      -- ^ 通知発行ごとに単調増加する世代トークン
    , isPaused    :: !Bool
      -- ^ ホバーまたはフォーカスにより自動消去カウントを一時停止中か
    } deriving (Eq)

-- | 自動消去トーストのタイマー制御インターフェース (テスト時はモック注入可)。
data NoticeTimerClient = NoticeTimerClient
    { startTimer  :: !(ReqSeq NoticeTag -> Int -> IO ())
      -- ^ 指定世代の自動消去タイマーを指定ミリ秒で開始 (またはリセット) する
    , pauseTimer  :: !(ReqSeq NoticeTag -> IO ())
      -- ^ 指定世代の自動消去タイマーを一時停止する
    , resumeTimer :: !(ReqSeq NoticeTag -> IO ())
      -- ^ 一時停止中の指定世代タイマーを再開する
    , cancelTimer :: !(IO ())
      -- ^ 稼働中の自動消去タイマーを破棄する
    }

-- | 何も行わないテスト用 'NoticeTimerClient'。
noopNoticeTimerClient :: NoticeTimerClient
noopNoticeTimerClient = NoticeTimerClient
    { startTimer  = \ _ _ -> pure ()
    , pauseTimer  = \ _ -> pure ()
    , resumeTimer = \ _ -> pure ()
    , cancelTimer = pure ()
    }

-- | ブラウザの JS トーストブリッジを用いる標準 'NoticeTimerClient'。
browserNoticeTimerClient :: NoticeTimerClient
browserNoticeTimerClient = NoticeTimerClient
    { startTimer  = \ seqNo ms -> Ffi.startNoticeTimer seqNo.unWrap ms
    , pauseTimer  = \ seqNo -> Ffi.pauseNoticeTimer seqNo.unWrap
    , resumeTimer = \ seqNo -> Ffi.resumeNoticeTimer seqNo.unWrap
    , cancelTimer = Ffi.cancelNoticeTimer
    }

-- | クライアントビルド情報および Service Worker 稼働状態取得・手動更新確認の抽象クライアント。
-- 'ClientEnv' 経由で注入することで、ブラウザ JSFFI 依存を切り離した決定的な単体テストを可能にする。
data SystemDiagnosticsClient = SystemDiagnosticsClient
    { readClientBuildInfo      :: !(IO Ffi.ClientBuildInfo)
      -- ^ HTML @\<meta\>@ タグからクライアントビルド・デプロイ情報を読み取る
    , readServiceWorkerStatus  :: !(IO Ffi.ServiceWorkerStatus)
      -- ^ ブラウザの Service Worker 登録・制御・キャッシュ状態を取得する
    , readRuntimeDiagnostics   :: !(IO Ffi.RuntimeDiagnostics)
      -- ^ 起動内訳・Wasm/JS メモリ水位・ページ破棄復帰・永続ストレージ診断を取得する (M83 P-PWA-05)
    , ensurePersistentStorage  :: !(IO (Maybe Bool))
      -- ^ アイドル時に静かに @navigator.storage.persist()@ を確認・要求する (M85 P-SYNC-05)
    , checkServiceWorkerUpdate :: !(IO Ffi.SwUpdateCheckResult)
      -- ^ 手動で @registration.update()@ を実行して更新有無を判定する
    , rebuildAppCache          :: !(IO Ffi.CacheRebuildResult)
      -- ^ Service Worker 解除および App Shell キャッシュ消去を実行してページを再読み込みする
    }

-- | 何も行わないテスト用 'SystemDiagnosticsClient'。
noopSystemDiagnosticsClient :: SystemDiagnosticsClient
noopSystemDiagnosticsClient = SystemDiagnosticsClient
    { readClientBuildInfo      = pure Ffi.emptyClientBuildInfo
    , readServiceWorkerStatus  = pure Ffi.emptyServiceWorkerStatus
    , readRuntimeDiagnostics   = pure Ffi.emptyRuntimeDiagnostics
    , ensurePersistentStorage  = pure Nothing
    , checkServiceWorkerUpdate =
        pure Ffi.SwUpdateCheckResult
            { outcome = Ffi.SwUpdateUnsupported
            , status  = Ffi.emptyServiceWorkerStatus
            }
    , rebuildAppCache          =
        pure Ffi.CacheRebuildResult
            { outcome           = Ffi.CacheRebuildFailed "Unsupported"
            , unregisteredCount = 0
            , deletedCaches     = []
            }
    }

-- | ブラウザ JSFFI 診断ブリッジを用いる標準 'SystemDiagnosticsClient'。
browserSystemDiagnosticsClient :: SystemDiagnosticsClient
browserSystemDiagnosticsClient = SystemDiagnosticsClient
    { readClientBuildInfo      = Ffi.readClientBuildInfo
    , readServiceWorkerStatus  = Ffi.readServiceWorkerStatus
    , readRuntimeDiagnostics   = Ffi.readRuntimeDiagnostics
    , ensurePersistentStorage  = Ffi.ensurePersistentStorage
    , checkServiceWorkerUpdate = Ffi.checkServiceWorkerUpdate
    , rebuildAppCache          = Ffi.rebuildAppCache
    }

-- | Miso コンポーネント実行時に外部から注入される不変の依存環境。
-- 関数を含む 'Extension' や 'HttpTransport'・エディタコマンド送出器・ローカルストレージ・
-- ファイル入出力クライアントを 'ClientState' (Model) から切り離すことで、
-- Model の純粋な同値比較 ('Eq') と単体テスト容易性を両立する。
data ClientEnv = ClientEnv
    { apiClient                 :: !ApiClient
      -- ^ REST API 通信クライアント
    , extensions                :: ![Extension]
      -- ^ 結線層から注入された同梱拡張一覧
    , messages                  :: !UiMessages
      -- ^ UI 表示文言カタログ
    , sendEditorCmd             :: !(EditorCommand -> IO ())
      -- ^ CodeMirror 6 ブリッジへのコマンド送出関数 (テスト時はモック注入可)
    , consumePendingBody        :: !(IO (Maybe PendingEditorBody))
      -- ^ CodeMirror 6 側でデバウンス待ちの未同期本文を同期回収する関数 (テスト時はモック注入可)
    , delayMs                   :: !(Int -> IO ())
      -- ^ 指定ミリ秒待機するタイマー関数 (分割プレビューデバウンス用、テスト時はモック注入可)
    , noticeTimer               :: !NoticeTimerClient
      -- ^ 自動消去トーストのタイマー制御クライアント (テスト時はモック注入可)
    , diagnostics               :: !SystemDiagnosticsClient
      -- ^ ビルド情報・Service Worker 稼働状態・手動更新確認クライアント (テスト時はモック注入可)
    , draftStorage              :: !DraftStorage
      -- ^ IndexedDB ドラフト自動退避クライアント (テスト時はインメモリ注入可)
    , offlineStore              :: !OfflineStore
      -- ^ IndexedDB オフライン文書キャッシュ・未同期保存キュー・競合退避ストア (テスト時はインメモリ注入可)
    , fileTransfer              :: !FileTransferClient
      -- ^ ローカルファイルのエクスポート・インポートクライアント (テスト時はモック注入可)
    , getCurrentUtcTime         :: !(IO UTCTime)
      -- ^ ドラフト退避時刻の取得関数 (テスト時は決定的クロック注入可)
    , router                    :: !BrowserRouter
      -- ^ ブラウザ URL 読み取り・History API 更新クライアント (テスト時はモック注入可)
    , setDocumentTitle          :: !(Text -> IO ())
      -- ^ ブラウザタブタイトル (@document.title@) の更新関数 (テスト時はモック注入可)
    , readLocationOrigin        :: !(IO Text)
      -- ^ ブラウザ @window.location.origin@ の取得関数 (テスト時はモック注入可、M79 RF-CLH-09)
    , scrollElementIntoViewById :: !(Text -> IO ())
      -- ^ 指定 DOM ID 要素へのスクロール関数 (テスト時はモック注入可、M79 RF-CLH-09)
    , discardBootPrefetch       :: !(IO ())
      -- ^ Wasm 起動並列プリフェッチキャッシュの破棄関数 (テスト時はモック注入可、M79 RF-CLH-09)
    , syncKeyContext            :: !(UiKeyContext -> IO ())
      -- ^ JS キーハンドラへ UI 文脈スナップショットを同期する関数 (テスト時はモック注入可、M79 RF-WEB-03)
    }

-- | 既定のオリジンルート ('defaultAppBasePath') を用いて標準のブラウザ JSFFI 'ClientEnv' を構築する。
defaultClientEnv :: ApiClient -> [Extension] -> UiMessages -> ClientEnv
defaultClientEnv = defaultClientEnvWithBase defaultAppBasePath

-- | 指定した同一オリジン 'AppBasePath' を用いて標準のブラウザ JSFFI 'ClientEnv' を構築する。
defaultClientEnvWithBase :: AppBasePath -> ApiClient -> [Extension] -> UiMessages -> ClientEnv
defaultClientEnvWithBase appBase client exts msgs = ClientEnv
    { apiClient                 = client
    , extensions                = exts
    , messages                  = msgs
    , sendEditorCmd             = dispatchEditorCommand
    , consumePendingBody        = consumePendingEditorBody
    , delayMs                   = Ffi.delayMs
    , noticeTimer               = browserNoticeTimerClient
    , diagnostics               = browserSystemDiagnosticsClient
    , draftStorage              = browserDraftStorage
    , offlineStore              = browserOfflineStore
    , fileTransfer              = browserFileTransferClient
    , getCurrentUtcTime         = getCurrentTime
    , router                    = browserRouter appBase
    , setDocumentTitle          = Ffi.setDocumentTitle
    , readLocationOrigin        = Ffi.readLocationOrigin
    , scrollElementIntoViewById = Ffi.scrollElementIntoViewById
    , discardBootPrefetch       = Ffi.discardBootPrefetch
    , syncKeyContext            = dispatchEditorCommand . CmdSyncKeyContext
    }

-- | サーバとの接続状態。
data ConnectionStatus
    = ConnChecking
      -- ^ 初回または再確認のヘルスチェック実行中
    | ConnOnline
      -- ^ サーバ疎通確認済み
    | ConnError !Text
      -- ^ 接続失敗 (ユーザー向け説明メッセージ)
    deriving (Eq)

-- | 未認証画面で表示する認証フォームのモード。
data AuthFormMode
    = AuthModeLogin
      -- ^ 既存アカウントでのログインフォーム
    | AuthModeRegister
      -- ^ 新規アカウント作成フォーム
    deriving (Eq)

-- | ログイン・新規登録フォームの入力状態。
-- 認証成功時に 'SessionWorkspace' へ置き換えることで、生パスワード文字列が
-- 認証済みワークスペースのメモリ上に残留しない構造とする。
data AuthFormState = AuthFormState
    { mode                 :: !AuthFormMode
      -- ^ 現在の表示タブ (ログイン / 新規登録)
    , usernameInput        :: !Text
      -- ^ ユーザー名入力値
    , displayNameInput     :: !Text
      -- ^ 任意の表示名入力値 (新規登録時のみ使用)
    , passwordInput        :: !SecretText
      -- ^ パスワード入力値 ('SecretText' により 'Show' 時は自動伏せ字)
    , passwordConfirmInput :: !SecretText
      -- ^ 確認用パスワード入力値 (新規登録時のみ使用)
    , showPassword         :: !Bool
      -- ^ パスワード入力欄を平文表示中か (既定 False)
    , showPasswordConfirm  :: !Bool
      -- ^ 確認用パスワード入力欄を平文表示中か (既定 False)
    , isSubmitting         :: !Bool
      -- ^ ログインまたは登録リクエスト送信中フラグ
    , formError            :: !(Maybe Text)
      -- ^ フォーム検証または認証 API 失敗時の日本語エラーメッセージ
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略し、ネイティブテスト時は 'SecretText' で自動伏せ字にする。
#ifndef WASM
deriving instance Show AuthFormState
#endif

-- | 統合設定モーダル（M78 RF-UI-01）のタブ識別子。
-- M79 の @ActiveModal@ 直和型収束を見据えた単一排他状態として設計している。
data SettingsTab
    = SettingsTabDisplay
      -- ^ 表示・執筆設定（外観・エディタ・プレビュー・執筆統計速度）
    | SettingsTabExtensions
      -- ^ 同梱拡張機能の有効化・パラメータ・保存前フック・クイックバー管理
    | SettingsTabShortcuts
      -- ^ キーボードショートカット一覧・カスタマイズ・JSON 入出力
    | SettingsTabAccount
      -- ^ アカウント設定・マルチ端末設定同期・ストレージ使用量・セッション管理・退会
    | SettingsTabAbout
      -- ^ アプリ情報・ビルドバージョン・Service Worker 診断・キャッシュ再構築
    deriving (Eq, Ord, Enum, Bounded)

-- | アカウント設定タブ (表示名変更・パスワード変更・全端末セッション失効) の状態。
-- モーダル開閉自体は 'WorkspaceState.activeModal' ('ModalSettings') が管理する (M78 RF-UI-01 / M79 RF-CLH-03)。
data AccountSettingsState = AccountSettingsState
    { accountDisplayNameInput :: !Text
      -- ^ 表示名の編集入力値
    , currentPasswordInput    :: !SecretText
      -- ^ 現在のパスワード入力値 ('SecretText' により 'Show' 時は自動伏せ字)
    , newPasswordInput        :: !SecretText
      -- ^ 新しいパスワード入力値
    , newPasswordConfirmInput :: !SecretText
      -- ^ 新しいパスワード確認入力値
    , showCurrentPassword     :: !Bool
      -- ^ 現在のパスワード入力欄を平文表示中か (既定 False)
    , showNewPassword         :: !Bool
      -- ^ 新しいパスワード入力欄を平文表示中か (既定 False)
    , showNewPasswordConfirm  :: !Bool
      -- ^ 新しいパスワード確認入力欄を平文表示中か (既定 False)
    , isSavingProfile         :: !Bool
      -- ^ @PUT /api/auth/profile@ 送信中か
    , isChangingPassword      :: !Bool
      -- ^ @PUT /api/auth/password@ 送信中か
    , isRevokingSessions      :: !Bool
      -- ^ @POST /api/auth/sessions/revoke-all@ 送信中か
    , confirmRevokeAll        :: !Bool
      -- ^ 全端末ログアウトの二段階確認表示中か
    , storageUsage               :: !(AsyncData Text StorageUsageResponse)
      -- ^ @GET /api/me/storage-usage@ の非同期取得状態 (M71 Phase 1 / M79 RF-CLH-04)
    , docStorageUsageOpen        :: !Bool
      -- ^ 文書別ストレージ使用量内訳 (過去リビジョン含む) を展開表示中か (初期 False・オンデマンド取得のみ)
    , docStorageUsageStatus      :: !DocumentStatusFilter
      -- ^ 文書別ストレージ使用量内訳のステータスフィルタ (既定: 'StatusAll')
    , docStorageUsageFetchSeq    :: !(ReqSeq DocStorageUsageTag)
      -- ^ 文書別ストレージ使用量取得要求の単調増加世代番号 (古い非同期応答の上書きを破棄)
    , docStorageUsage            :: !(AsyncData Text DocumentStorageUsageListResponse)
      -- ^ @GET /api/me/storage-usage/documents@ の非同期取得状態 (M92)
    , docStorageUsageNextOffset  :: !Int
      -- ^ 文書別ストレージ使用量の次回ページ取得オフセット (サーバ消費件数ベースで重複排除時の無限ループを防止)
    , docStorageUsageHasMore     :: !Bool
      -- ^ 文書別ストレージ使用量に次ページが存在するか (短ページ・空ページ・新規件数 0 で確実に終了)
    , docStorageUsageLoadingMore :: !Bool
      -- ^ 文書別ストレージ使用量の次ページ追加取得中か
    , localCacheUsage            :: !(AsyncData Text LocalCacheUsage)
      -- ^ IndexedDB ローカルキャッシュ使用量集計の非同期取得状態 (M79 RF-CLH-04)
    , confirmClearLocalCache     :: !Bool
      -- ^ ローカルキャッシュ手動クリアの二段階確認表示中か
    , isClearingLocalCache       :: !Bool
      -- ^ IndexedDB ローカルキャッシュクリア実行中か
    , trashRetentionDraft        :: !(Maybe Int)
      -- ^ ゴミ箱自動期限削除設定フォームで選択中の保持日数 ('Nothing' は無効)
    , isSavingTrashRetention     :: !Bool
      -- ^ @PUT /api/auth/trash-retention@ 送信中か
    , sessionsFetchSeq           :: !(ReqSeq SessionsFetchTag)
      -- ^ アクティブセッション取得要求の単調増加世代番号 (古い非同期応答のレース上書きを破棄)
    , activeSessions             :: !(AsyncData Text [ActiveSessionInfo])
      -- ^ @GET /api/auth/sessions@ の非同期取得状態 (M71 Phase 2 / M79 RF-CLH-04)
    , revokingSessionId          :: !(Maybe SessionId)
      -- ^ @DELETE /api/auth/sessions/{sessionId}@ 実行中の対象セッション ID
    , confirmRevokeOthers        :: !Bool
      -- ^ 「現在の端末以外をすべてサインアウト」の二段階確認表示中か
    , isRevokingOtherSessions    :: !Bool
      -- ^ @POST /api/auth/sessions/revoke-others@ 送信中か
    , deleteAccountPasswordInput :: !SecretText
      -- ^ アカウント削除本人確認用の現在パスワード入力値 ('SecretText' により 'Show' 時は自動伏せ字)
    , showDeleteAccountPassword  :: !Bool
      -- ^ アカウント削除用パスワード入力欄を平文表示中か (既定 False)
    , confirmDeleteAccount       :: !Bool
      -- ^ アカウント削除の二段階最終確認表示中か
    , isDeletingAccount          :: !Bool
      -- ^ @DELETE /api/auth/account@ 送信中か
    , deleteAccountError         :: !(Maybe Text)
      -- ^ アカウント削除セクション内へインライン表示するエラーメッセージ
    , panelError                 :: !(Maybe Text)
      -- ^ アカウント設定モーダル内のエラーメッセージ
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略し、ネイティブテスト時は 'SecretText' で自動伏せ字にする。
#ifndef WASM
deriving instance Show AccountSettingsState
#endif

-- | 既定の閉じたアカウント設定状態。
emptyAccountSettingsState :: AccountSettingsState
emptyAccountSettingsState = AccountSettingsState
    { accountDisplayNameInput = ""
    , currentPasswordInput    = ""
    , newPasswordInput        = ""
    , newPasswordConfirmInput = ""
    , showCurrentPassword     = False
    , showNewPassword         = False
    , showNewPasswordConfirm  = False
    , isSavingProfile         = False
    , isChangingPassword      = False
    , isRevokingSessions      = False
    , confirmRevokeAll        = False
    , storageUsage               = AsyncIdle
    , docStorageUsageOpen        = False
    , docStorageUsageStatus      = StatusAll
    , docStorageUsageFetchSeq    = initialReqSeq
    , docStorageUsage            = AsyncIdle
    , docStorageUsageNextOffset  = 0
    , docStorageUsageHasMore     = False
    , docStorageUsageLoadingMore = False
    , localCacheUsage            = AsyncIdle
    , confirmClearLocalCache     = False
    , isClearingLocalCache       = False
    , trashRetentionDraft        = Nothing
    , isSavingTrashRetention     = False
    , sessionsFetchSeq           = initialReqSeq
    , activeSessions             = AsyncIdle
    , revokingSessionId          = Nothing
    , confirmRevokeOthers        = False
    , isRevokingOtherSessions    = False
    , deleteAccountPasswordInput = ""
    , showDeleteAccountPassword  = False
    , confirmDeleteAccount       = False
    , isDeletingAccount          = False
    , deleteAccountError         = Nothing
    , panelError                 = Nothing
    }

-- | サーバ側バージョン情報 (@GET /api/system/version@) の読み込み状態。
data ServerVersionLoadState
    = ServerVersionIdle
      -- ^ 未取得 (モーダル未オープン)
    | ServerVersionLoading
      -- ^ @GET /api/system/version@ 取得中
    | ServerVersionLoaded !SystemVersionInfo
      -- ^ サーバ側メタデータ取得成功
    | ServerVersionUnauthenticated
      -- ^ 未ログインのため取得対象外
    | ServerVersionOffline
      -- ^ オフラインのため取得対象外
    | ServerVersionError !Text
      -- ^ 通信または HTTP エラー
    deriving (Eq)

-- | クライアント側とサーバ側のバージョン突合判定結果。
data VersionComparison
    = VersionNotComparable
      -- ^ 比較可能なコミットまたはデプロイ日時が双方に揃っていない (ローカル開発環境等)
    | VersionMatch
      -- ^ 比較可能なコミットおよびデプロイ日時がすべて一致している
    | VersionMismatchCommit
      -- ^ コミットハッシュが不一致
    | VersionMismatchDeploy
      -- ^ デプロイ日時が不一致
    | VersionMismatchBoth
      -- ^ コミットハッシュ・デプロイ日時の双方が不一致
    deriving (Eq)

-- | クライアント側ビルド情報とサーバ側デプロイ情報を突合し、更新ずれの有無を純粋に判定する。
-- @"unknown"@ は Git 非管理環境フォールバック値のため不一致判定の対象外とする。
compareClientAndServerVersion :: Ffi.ClientBuildInfo -> SystemVersionInfo -> VersionComparison
compareClientAndServerVersion clientInfo serverInfo =
    let validCommit :: Maybe Text -> Maybe Text
        validCommit (Just c) | not (Txt.null c) && c /= "unknown" = Just c
        validCommit _                                             = Nothing

        validDeploy :: Maybe Text -> Maybe Text
        validDeploy (Just d) | not (Txt.null d) = Just d
        validDeploy _                           = Nothing

        commitCmp :: Maybe Bool
        commitCmp = case (validCommit clientInfo.commit, validCommit serverInfo.commit) of
            (Just c1, Just c2) -> Just (c1 /= c2)
            _                  -> Nothing

        deployCmp :: Maybe Bool
        deployCmp = case (validDeploy clientInfo.deployedAt, validDeploy serverInfo.deployedAt) of
            (Just d1, Just d2) -> Just (d1 /= d2)
            _                  -> Nothing
    in  case (commitCmp, deployCmp) of
            (Nothing, Nothing)       -> VersionNotComparable
            (Just True, Just True)   -> VersionMismatchBoth
            (Just True, _)           -> VersionMismatchCommit
            (_, Just True)           -> VersionMismatchDeploy
            _                        -> VersionMatch

-- | アプリ情報・Service Worker 診断タブの状態。開閉自体は 'SessionState' / 'WorkspaceState.activeModal' ('ModalSettings') が管理する (M78 RF-UI-01 / M79 RF-CLH-03)。
data VersionInfoModalState = VersionInfoModalState
    { clientBuildInfo        :: !Ffi.ClientBuildInfo
      -- ^ HTML @\<meta\>@ タグから読み取ったクライアントビルド・デプロイ情報
    , serverState            :: !ServerVersionLoadState
      -- ^ @GET /api/system/version@ の取得状態
    , swStatus               :: !Ffi.ServiceWorkerStatus
      -- ^ ブラウザの Service Worker 登録・制御・キャッシュ状態
    , runtimeDiagnostics     :: !Ffi.RuntimeDiagnostics
      -- ^ 起動内訳・Wasm/JS メモリ水位・破棄復帰・永続ストレージ診断 (M83 P-PWA-05)
    , runtimeDiagCopyOutcome :: !(Maybe (Either Text ()))
      -- ^ 診断テキストのクリップボードコピー結果 ('Just (Right ())' で成功)
    , isCheckingSw           :: !Bool
      -- ^ 手動 @registration.update()@ を実行中か
    , swCheckOutcome         :: !(Maybe Ffi.SwUpdateOutcome)
      -- ^ 直近の手動更新確認結果
    , confirmingCacheRebuild :: !Bool
      -- ^ キャッシュ再構築のインライン確認ステップを表示中か
    , isRebuildingCache      :: !Bool
      -- ^ Service Worker 解除および App Shell キャッシュ再構築を実行中か
    , cacheRebuildOutcome    :: !(Maybe Ffi.CacheRebuildOutcome)
      -- ^ 直近のキャッシュ再構築結果
    , fetchSeq               :: !(ReqSeq VersionFetchTag)
      -- ^ 古い非同期応答を破棄するための世代トークン
    } deriving (Eq)

-- | 既定の閉じた 'VersionInfoModalState'。
emptyVersionInfoModalState :: VersionInfoModalState
emptyVersionInfoModalState = VersionInfoModalState
    { clientBuildInfo        = Ffi.emptyClientBuildInfo
    , serverState            = ServerVersionIdle
    , swStatus               = Ffi.emptyServiceWorkerStatus
    , runtimeDiagnostics     = Ffi.emptyRuntimeDiagnostics
    , runtimeDiagCopyOutcome = Nothing
    , isCheckingSw           = False
    , swCheckOutcome         = Nothing
    , confirmingCacheRebuild = False
    , isRebuildingCache      = False
    , cacheRebuildOutcome    = Nothing
    , fetchSeq               = initialReqSeq
    }

-- | アカウント設定モーダル内でいずれかの変更 API・ローカルキャッシュ消去が進行中かを返す。
isAccountSettingsBusy :: AccountSettingsState -> Bool
isAccountSettingsBusy acc =
    acc.isSavingProfile
        || acc.isChangingPassword
        || acc.isRevokingSessions
        || acc.isRevokingOtherSessions
        || isJust acc.revokingSessionId
        || acc.isClearingLocalCache
        || acc.isSavingTrashRetention
        || acc.isDeletingAccount

-- | 使用量と上限から 0〜100 の使用率 (%) を整数精度で算出する (80% 警告判定と完全一致)。
computeQuotaPercent :: Integer -> Integer -> Int
computeQuotaPercent used limit
    | limit <= 0 || used <= 0 = 0
    | used >= limit           = 100
    | otherwise               = fromInteger ((used * 100) `div` limit)

-- | ゴミ箱移動日時・保持日数・現在時刻から自動完全削除までの残り日数 (@0..max 1 retentionDays@、切り上げ) を純粋に算出する。
-- クライアント・サーバ間の軽微な時刻ずれや @StatusAll@ での論理削除直後でも保持日数を上回る値にならないよう上限をクランプする。
computeTrashRemainingDays :: UTCTime -> Int -> UTCTime -> Int
computeTrashRemainingDays deletedAt retentionDays nowUtc =
    let safeDays :: Int
        safeDays = max 1 retentionDays

        expiresAt :: UTCTime
        expiresAt = addUTCTime (fromIntegral safeDays * 86400) deletedAt

        remainingSec :: NominalDiffTime
        remainingSec = diffUTCTime expiresAt nowUtc
    in  if remainingSec <= 0
            then 0
            else min safeDays (ceiling (remainingSec / 86400))

-- | 既定の空ログインフォーム状態。
emptyAuthFormState :: AuthFormState
emptyAuthFormState = AuthFormState
    { mode                 = AuthModeLogin
    , usernameInput        = ""
    , displayNameInput     = ""
    , passwordInput        = ""
    , passwordConfirmInput = ""
    , showPassword         = False
    , showPasswordConfirm  = False
    , isSubmitting         = False
    , formError            = Nothing
    }

-- | 公開共有閲覧ルート (@/shared/<token>@) へ遷移する直前の認証状態スナップショット (M79 RF-CLH-02)。
-- 公開共有ルート表示中は 'WorkspaceState' を一切保持せず、通常画面へ戻る際の再ブートストラップ経路のみを保持する。
data PriorSessionAuth
    = PriorBooting
      -- ^ 起動時認証確認中から公開共有へ入った
    | PriorUnauthenticated !AuthFormState
      -- ^ 未ログイン状態から公開共有へ入った
    | PriorOnline !AuthSessionResponse
      -- ^ オンライン認証済み状態から公開共有へ入った
    | PriorOffline !UserProfile
      -- ^ オフラインキャッシュ認証状態から公開共有へ入った
    deriving (Eq)

-- | 認証済みワークスペースの認証・SWR 稼働モード (M79 RF-CLH-02)。
-- 従来の @AuthState@ + @SwrStatus@ + @swrRevalidateDocPending@ の 3 重分離を単一直和型へ統合し、
-- CSRF トークン有無および SWR 再検証状態のドリフトをコンパイル時に排除する。
data WorkspaceAuthMode
    = ModeOnline !AuthSessionResponse
      -- ^ オンライン認証確定済み (公開プロフィール + セッション紐づき CSRF トークン)
    | ModeOnlineRevalidating !AuthSessionResponse !DocumentId
      -- ^ SWR 先行表示から同一ユーザー昇格済み、対象文書の最新版 GET 再検証進行中
    | ModeOffline !UserProfile
      -- ^ オフラインキャッシュ認証確定済み (CSRF トークンなし; オンライン復帰時に再認証昇格)
    | ModeSwrPending !UserProfile !DocumentId
      -- ^ SWR キャッシュ先行表示中 (裏で @GET /api/auth/me@ 認証確認中; 変更系操作は保護)
    deriving (Eq)

-- | 'WorkspaceAuthMode' からオンライン認証セッション情報 (CSRF トークン付き) を取り出す。
authModeSession :: WorkspaceAuthMode -> Maybe AuthSessionResponse
authModeSession (ModeOnline s)               = Just s
authModeSession (ModeOnlineRevalidating s _) = Just s
authModeSession ModeOffline{}                = Nothing
authModeSession ModeSwrPending{}             = Nothing

-- | 'WorkspaceAuthMode' からユーザープロフィールを取り出す。
authModeUserProfile :: WorkspaceAuthMode -> UserProfile
authModeUserProfile (ModeOnline s)               = s.user
authModeUserProfile (ModeOnlineRevalidating s _) = s.user
authModeUserProfile (ModeOffline u)              = u
authModeUserProfile (ModeSwrPending u _)         = u

-- | 'WorkspaceAuthMode' からユーザー ID を取り出す。
authModeUserId :: WorkspaceAuthMode -> UserId
authModeUserId = (.id) . authModeUserProfile

-- | 'WorkspaceAuthMode' が SWR 確認中または最新版再検証中かを判定する。
authModeIsSwrPending :: WorkspaceAuthMode -> Bool
authModeIsSwrPending ModeSwrPending{}         = True
authModeIsSwrPending ModeOnlineRevalidating{} = True
authModeIsSwrPending _                        = False

-- | 'WorkspaceAuthMode' が SWR の @GET /api/auth/me@ 未確定フェーズかを判定する。
authModeIsSwrUnconfirmed :: WorkspaceAuthMode -> Bool
authModeIsSwrUnconfirmed ModeSwrPending{} = True
authModeIsSwrUnconfirmed _                = False

-- | SWR 確認中／再検証中であれば対象文書 ID を取り出す。
authModeSwrDocId :: WorkspaceAuthMode -> Maybe DocumentId
authModeSwrDocId (ModeSwrPending _ did)         = Just did
authModeSwrDocId (ModeOnlineRevalidating _ did) = Just did
authModeSwrDocId _                              = Nothing

-- | 現在のワークスペース状態を取り出す（ワークスペース外では 'Nothing'）。
workspaceMaybe :: ClientState -> Maybe WorkspaceState
workspaceMaybe st = case st.session of
    SessionWorkspace _ ws -> Just ws
    _                     -> Nothing

-- | 現在のワークスペース認証モードを取り出す（ワークスペース外では 'Nothing'）。
workspaceModeMaybe :: ClientState -> Maybe WorkspaceAuthMode
workspaceModeMaybe st = case st.session of
    SessionWorkspace m _ -> Just m
    _                    -> Nothing

-- | 現在のワークスペース認証モードとワークスペース状態の組を取り出す。
workspaceWithMode :: ClientState -> Maybe (WorkspaceAuthMode, WorkspaceState)
workspaceWithMode st = case st.session of
    SessionWorkspace m ws -> Just (m, ws)
    _                     -> Nothing

-- | ワークスペース内であれば射影関数を適用し、ワークスペース外では既定値を返す。
withWorkspaceOr :: a -> (WorkspaceState -> a) -> ClientState -> a
withWorkspaceOr def f st = case st.session of
    SessionWorkspace _ ws -> f ws
    _                     -> def

-- | 端末／タブ層 ('DeviceState') を純粋に更新する。
modifyDevice :: (DeviceState -> DeviceState) -> ClientState -> ClientState
modifyDevice f st = ClientState { device = f st.device, session = st.session }

-- | ワークスペース層 ('WorkspaceState') を純粋に更新する（ワークスペース外では無操作）。
modifyWorkspace :: (WorkspaceState -> WorkspaceState) -> ClientState -> ClientState
modifyWorkspace f st = case st.session of
    SessionWorkspace m ws -> st { session = SessionWorkspace m (f ws) }
    _                     -> st

-- | 端末層とワークスペース層を同時に純粋更新する（ワークスペース外では無操作）。
modifyWorkspaceWithDevice :: (DeviceState -> WorkspaceState -> (DeviceState, WorkspaceState)) -> ClientState -> ClientState
modifyWorkspaceWithDevice f st = case st.session of
    SessionWorkspace m ws ->
        let (nextDev, nextWs) = f st.device ws
        in  ClientState { device = nextDev, session = SessionWorkspace m nextWs }
    _ -> st

-- | ワークスペース認証モード ('WorkspaceAuthMode') を純粋に更新する（ワークスペース外では無操作）。
modifyWorkspaceMode :: (WorkspaceAuthMode -> WorkspaceAuthMode) -> ClientState -> ClientState
modifyWorkspaceMode f st = case st.session of
    SessionWorkspace m ws -> st { session = SessionWorkspace (f m) ws }
    _                     -> st

-- | 現在のクライアント状態から認証済みセッション情報 (CSRF トークン付き) を取り出す。
-- 公開共有閲覧中 ('SessionPublicShare') や未認証時は 'Nothing' を返す。
currentAuthSession :: ClientState -> Maybe AuthSessionResponse
currentAuthSession st = workspaceModeMaybe st >>= authModeSession

-- | 現在のクライアント状態からユーザープロフィールを取り出す (オンライン・オフライン・SWR 双方)。
currentUserProfile :: ClientState -> Maybe UserProfile
currentUserProfile st = fmap authModeUserProfile (workspaceModeMaybe st)

-- | 現在のクライアント状態からユーザー ID を取り出す (オンライン・オフライン・SWR 双方)。
currentUserId :: ClientState -> Maybe UserId
currentUserId st = fmap authModeUserId (workspaceModeMaybe st)

-- | 公開共有閲覧ルート表示中であれば 'PublicShareViewState' を取り出す。
publicShareViewMaybe :: ClientState -> Maybe PublicShareViewState
publicShareViewMaybe st = case st.session of
    SessionPublicShare pv _ _ -> Just pv
    _                         -> Nothing

-- | 未認証ログイン／新規登録画面表示中であれば 'AuthFormState' を取り出す。
authFormMaybe :: ClientState -> Maybe AuthFormState
authFormMaybe st = case st.session of
    SessionUnauthenticated form _ _ -> Just form
    _                               -> Nothing

-- | 起動時認証確認中 ('SessionBooting') かを判定する。
isBootingSession :: ClientState -> Bool
isBootingSession st = case st.session of
    SessionBooting -> True
    _              -> False

-- | 未認証ログイン／新規登録画面 ('SessionUnauthenticated') かを判定する。
isUnauthenticatedSession :: ClientState -> Bool
isUnauthenticatedSession st = case st.session of
    SessionUnauthenticated{} -> True
    _                        -> False

-- | 認証済みワークスペース ('SessionWorkspace') かを判定する。
isWorkspaceSession :: ClientState -> Bool
isWorkspaceSession st = case st.session of
    SessionWorkspace{} -> True
    _                  -> False

-- | 公開共有閲覧画面 ('SessionPublicShare') かを判定する。
isPublicShareSession :: ClientState -> Bool
isPublicShareSession st = case st.session of
    SessionPublicShare{} -> True
    _                    -> False

-- | 現在の 'SessionState' から公開共有離脱時の復帰先スナップショットを抽出する。
-- すでに 'SessionPublicShare' の場合は元の復帰先を保持する。
-- 未確認の SWR 先行状態 ('ModeSwrPending') は認証未確定のため 'PriorBooting' として扱い、
-- 離脱時に改めて @GET /api/auth/me@ でセッション確認をやり直す。
-- 未認証フォームはパスワード・送信中フラグ等の過渡状態を消去して保持する。
toPriorSessionAuth :: SessionState -> PriorSessionAuth
toPriorSessionAuth SessionBooting                     = PriorBooting
toPriorSessionAuth (SessionUnauthenticated form _ _)  = PriorUnauthenticated form
    { passwordInput        = emptySecretText
    , passwordConfirmInput = emptySecretText
    , showPassword         = False
    , showPasswordConfirm  = False
    , isSubmitting         = False
    }
toPriorSessionAuth (SessionPublicShare _ prior _)     = prior
toPriorSessionAuth (SessionWorkspace mode _)          = case mode of
    ModeOnline s               -> PriorOnline s
    ModeOnlineRevalidating s _ -> PriorOnline s
    ModeOffline u              -> PriorOffline u
    ModeSwrPending{}           -> PriorBooting

-- | セッション遷移前に、現在のワークスペースまたは公開共有ビューで進行していた
-- 非 @authSessionSeq@ ガード世代カウンタを進捗・退避する。
advanceResetCountersFrom :: ClientState -> SessionResetCounters
advanceResetCountersFrom st =
    let base :: SessionResetCounters
        base = st.device.resetCounters
    in  case st.session of
            SessionWorkspace _ ws -> base
                { rcPreviewDebounceSeq      = nextReqSeq ws.editor.previewCache.previewDebounceSeq
                , rcWritingStatsDebounceSeq = nextReqSeq ws.editor.writingStats.writingStatsDebounceSeq
                , rcMacroRecordSeq          = ws.tools.macroUiState.recordSeq + 1
                , rcMacroReplaySeq          = ws.tools.macroUiState.replaySeq + 1
                }
            SessionPublicShare pv _ _ -> base
                { rcPublicShareFetchSeq = nextReqSeq pv.fetchSeq
                }
            _ -> base

-- | モバイル幅表示時のアクティブペイン。
data MobilePane
    = PaneList
      -- ^ 文書一覧・整理フィルタ画面
    | PaneEditor
      -- ^ エディタ・プレビュー画面
    deriving (Eq)

-- | 未保存変更がある状態で画面遷移またはログアウトを試みた際に確認待ちとする遷移先。
data PendingNavigation
    = NavOpenDocument !DocumentId
      -- ^ 別の文書を開く
    | NavCreateDocument
      -- ^ 新規文書を作成する
    | NavCreateInFolder !FolderPath
      -- ^ 指定フォルダ配下に新規文書を作成する (M66)
    | NavDuplicateDocument !DocumentId
      -- ^ 指定文書を複製して新規作成する
    | NavForkFromRevision !DocumentId !RevisionDetail
      -- ^ 未保存確認後に選択過去リビジョンから別文書を新規作成（フォーク）する (M68 Phase 1)
    | NavSaveMergedAsNew
      -- ^ 未保存確認後に 3-way マージ解決結果を別名新規文書として保存する (M68 Phase 2)
    | NavSwitchStatus !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱タブを切り替える
    | NavReturnToList
      -- ^ モバイルで一覧画面へ戻る
    | NavImportDocument
      -- ^ ローカルファイルから新規文書をインポートする
    | NavDropImport !FilePickResult ![Text]
      -- ^ ドラッグ＆ドロップされたテキストファイルを未保存確認後に取り込む (選択結果, 未対応ファイル名一覧)
    | NavCreateFromTemplate !DocumentTemplate !Text
      -- ^ 未保存確認後に指定テンプレートと任意タイトル入力から新規文書を作成する (M66 Phase 3)
    | NavRecoverOrphanedDraft !DocumentId
      -- ^ 孤立ドラフトを新規文書として復元する
    | NavApplyConflictLocal !DocumentId
      -- ^ 競合退避されたローカル変更をエディタへ反映する
    | NavRecoverConflictAsNew !DocumentId
      -- ^ 競合退避されたローカル変更を別名の新規文書として保存する
    | NavLogout
      -- ^ 未保存変更を破棄してログアウトする
    | NavPopStateRoute !AppRoute
      -- ^ ブラウザの戻る／進む (@popstate@) によるルート遷移を確認後に続行する
    | NavPopStateInvalidShared !Text
      -- ^ ブラウザの戻る／進む (@popstate@) による不正な公開共有ルート遷移を確認後に続行する (M71 Phase 3)
    | NavLaunchQueueRoute !AppRoute
      -- ^ Web App Launch Handler (@window.launchQueue@) によるルート遷移を確認後に @HistoryPush@ で続行する (M85 P-PWA-01)
    | NavLaunchQueueInvalidShared !Text
      -- ^ Web App Launch Handler (@window.launchQueue@) による不正な公開共有ルート遷移を確認後に @HistoryPush@ で続行する (M85 P-PWA-01)
    deriving (Eq)

-- | 保留中の 'PendingNavigation' に JS 側マルチファイルインポートセッションハンドルが含まれている場合に取り出す。
extractPendingNavImportHandle :: PendingNavigation -> Maybe (JsHandle ImportSessionTag)
extractPendingNavImportHandle (NavDropImport (FilePickSession h _) _) = Just h
extractPendingNavImportHandle _                                       = Nothing

-- | 文書一覧の検索・整理フィルタ状態。
data FilterState = FilterState
    { status            :: !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱 / すべて
    , searchInput       :: !Text
      -- ^ 検索入力欄の現在値 (スペース区切り複数語 AND・@-term@ 除外・引用符フレーズ対応)
    , tagSelection      :: !TagFilter
      -- ^ タグ絞り込み条件 (すべて / タグなし / 指定タグ集合 AND・OR; M79 RF-CLH-04)
    , selectedFormat    :: !(Maybe DocumentFormat)
      -- ^ 文書フォーマット絞り込み ('Nothing' で全形式)
    , onlyPinned        :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか
    , folderSelection   :: !FolderSelection
      -- ^ フォルダ絞り込み選択 (すべて / 未分類ルート / 指定フォルダ)
    , includeSubfolders :: !Bool
      -- ^ フォルダ絞り込み時にサブフォルダを含めるか
    , sortOrder         :: !DocumentSortOrder
      -- ^ 文書一覧のソート順 (既定: 'SortUpdatedDesc')
    } deriving (Eq)

-- | 既定のフィルタ状態 (稼働中・条件なし・更新日時降順)。
defaultFilterState :: FilterState
defaultFilterState = FilterState
    { status            = StatusActive
    , searchInput       = ""
    , tagSelection      = TagFilterAll
    , selectedFormat    = Nothing
    , onlyPinned        = False
    , folderSelection   = FolderSelectAll
    , includeSubfolders = True
    , sortOrder         = defaultDocumentSortOrder
    }

-- | 'FilterState' の選択中タグ一覧を返す ('TagFilterAll' / 'TagFilterUntagged' 時は空リスト)。
filterSelectedTags :: FilterState -> [Tag]
filterSelectedTags flt = case flt.tagSelection of
    TagFilterTags ts _ -> tagSetToList ts
    _                  -> []

-- | 'FilterState' の複数タグ結合モードを返す (未指定時は 'defaultTagFilterMode')。
filterTagFilterMode :: FilterState -> TagFilterMode
filterTagFilterMode flt = case flt.tagSelection of
    TagFilterTags _ mode -> mode
    _                    -> defaultTagFilterMode

-- | 'FilterState' がタグなし文書のみ ('TagFilterUntagged') に絞り込まれているかを判定する。
filterUntaggedOnly :: FilterState -> Bool
filterUntaggedOnly flt = case flt.tagSelection of
    TagFilterUntagged -> True
    _                 -> False

-- | タグ一覧と結合モードから正規化された 'TagFilter' を構築する (空リスト時は 'TagFilterAll')。
mkTagFilterFromList :: [Tag] -> TagFilterMode -> TagFilter
mkTagFilterFromList tags mode = case mkTagSet (take maxTagsPerDocument tags) of
    Right ts | tagSetSize ts > 0 -> TagFilterTags ts mode
    _                            -> TagFilterAll

-- | 選択中タグ一覧の先頭タグを返す (単一タグセレクト表示用)。
selectedFirstTag :: FilterState -> Maybe Tag
selectedFirstTag flt = case filterSelectedTags flt of
    (t : _) -> Just t
    []      -> Nothing

-- | 'FilterState' から API / オフライン検索共通の 'TagFilter' を構築する。
filterStateToTagFilter :: FilterState -> TagFilter
filterStateToTagFilter flt = flt.tagSelection

-- | 'FilterState' からオフライン検索用の複合条件 ('OfflineDocumentFilter') を構築する。
filterStateToOfflineFilter :: FilterState -> OfflineDocumentFilter
filterStateToOfflineFilter flt = OfflineDocumentFilter
    { status       = flt.status
    , rawSearch    = flt.searchInput
    , tagFilter    = flt.tagSelection
    , folderFilter = filterStateToFolderFilter flt
    , formatFilter = flt.selectedFormat
    , pinnedOnly   = flt.onlyPinned
    , sortOrder    = flt.sortOrder
    }

-- | 'FilterState' から現在選択中の具体フォルダパスを取り出す (すべて・未分類時は 'Nothing')。
selectedFolderPath :: FilterState -> Maybe FolderPath
selectedFolderPath flt = selectedFolderPathFromSelection flt.folderSelection

-- | 'FilterState' から API / オフラインフィルタ共通の 'FolderFilter' を構築する。
filterStateToFolderFilter :: FilterState -> FolderFilter
filterStateToFolderFilter flt = folderSelectionToFilter flt.folderSelection flt.includeSubfolders

-- | 現在の 'FilterState' から保存済み検索 ('SavedSearch') スナップショットを構築する。
filterStateToSavedSearch :: Text -> Text -> FilterState -> SavedSearch
filterStateToSavedSearch sid sname flt =
    let folderFlt :: FolderFilter
        folderFlt = filterStateToFolderFilter flt

        savedSort :: Maybe DocumentSortOrder
        savedSort
            | flt.sortOrder == defaultDocumentSortOrder = Nothing
            | flt.sortOrder == SortDeletedDesc || flt.sortOrder == SortDeletedAsc = Nothing
            | otherwise = Just flt.sortOrder

        sanitizeControl :: Text -> Text
        sanitizeControl = Txt.strip . Txt.filter (not . Char.isControl)

        parsedQuery :: Maybe SearchQuery
        parsedQuery = case mkSearchQuery (Txt.take maxSearchQueryLength (sanitizeControl flt.searchInput)) of
            Right mq -> mq
            Left _   -> Nothing
    in  SavedSearch
            { id           = Txt.take maxSavedSearchIdLength (sanitizeControl sid)
            , name         = Txt.take maxSavedSearchNameLength (sanitizeControl sname)
            , query        = parsedQuery
            , tagFilter    = flt.tagSelection
            , folderFilter = folderFlt
            , format       = flt.selectedFormat
            , pinned       = flt.onlyPinned
            , sort         = savedSort
            }

-- | 保存済み検索 ('SavedSearch') を現在の 'FilterState' へ適用する。
-- タブ状態 ('status') は維持し、ゴミ箱以外では削除日時ソートを既定ソートへ丸める。
applySavedSearchToFilterState :: SavedSearch -> FilterState -> FilterState
applySavedSearchToFilterState ss curFlt =
    let (parsedFolderSel, incSub) = case ss.folderFilter of
            FolderFilterAll             -> (FolderSelectAll, True)
            FolderFilterRoot            -> (FolderSelectRoot, True)
            FolderFilterPath fp inclSub -> (FolderSelectPath fp, inclSub)

        rawNextSort :: DocumentSortOrder
        rawNextSort = fromMaybe defaultDocumentSortOrder ss.sort

        nextSort :: DocumentSortOrder
        nextSort = case (curFlt.status, rawNextSort) of
            (StatusTrashed, ord) -> ord
            (_, SortDeletedDesc) -> defaultDocumentSortOrder
            (_, SortDeletedAsc)  -> defaultDocumentSortOrder
            (_, ord)             -> ord
    in  FilterState
            { status            = curFlt.status
            , searchInput       = maybe "" toText ss.query
            , tagSelection      = ss.tagFilter
            , selectedFormat    = ss.format
            , onlyPinned        = ss.pinned
            , folderSelection   = parsedFolderSel
            , includeSubfolders = incSub
            , sortOrder         = nextSort
            }

-- | 現在の 'FilterState' が指定した 'SavedSearch' の条件と一致しているか判定する（アクティブチップ強調用）。
doesFilterMatchSavedSearch :: FilterState -> SavedSearch -> Bool
doesFilterMatchSavedSearch flt ss =
    let applied :: FilterState
        applied = applySavedSearchToFilterState ss flt

        tagFiltersMatch :: Bool
        tagFiltersMatch = case (flt.tagSelection, applied.tagSelection) of
            (TagFilterTags tsA modeA, TagFilterTags tsB modeB) ->
                tsA == tsB && (tagSetSize tsA < 2 || modeA == modeB)
            (tfA, tfB) -> tfA == tfB
    in  Txt.strip flt.searchInput == Txt.strip applied.searchInput
            && tagFiltersMatch
            && flt.selectedFormat == applied.selectedFormat
            && flt.onlyPinned == applied.onlyPinned
            && flt.folderSelection == applied.folderSelection
            && (case flt.folderSelection of FolderSelectPath{} -> flt.includeSubfolders == applied.includeSubfolders; _ -> True)
            && flt.sortOrder == applied.sortOrder

-- | 進行中の文書保存リクエスト 1 件のコンテキスト (M79 RF-CLH-04)。
-- 従来の 4 つの独立 'Maybe' フィールド (@savingDocument@, @savingBaseDocument@,
-- @savingRevisionNote@, @savingSnapshotLabel@) を 1 レコードへ統合し、
-- 保存中 ID とベース文書・リビジョンメタデータの不整合を型レベルで排除する。
data ActiveSaveOp = ActiveSaveOp
    { docId         :: !DocumentId
      -- ^ 保存送信中の文書 ID (ローカル仮 ID の場合あり)
    , sentDraft     :: !EditorDraft
      -- ^ 保存送信時点のドラフトスナップショット (保存中の追加入力マージ用)
    , baseDocument  :: !Document
      -- ^ 保存送信開始時点のベース文書スナップショット (LRU 追い出し後の失敗時退避・キュー投入用)
    , revisionNote  :: !(Maybe RevisionNote)
      -- ^ 保存送信開始時点の任意リビジョンメモ (オフラインキュー／409 競合退避へ引き継ぎ)
    , snapshotLabel :: !(Maybe SnapshotLabel)
      -- ^ 保存送信開始時点の任意スナップショット名 (オフラインキュー／409 競合退避へ引き継ぎ)
    } deriving (Eq)

-- | リビジョンメタデータなしの既定 'ActiveSaveOp' を構築する。
mkActiveSaveOp :: Document -> EditorDraft -> ActiveSaveOp
mkActiveSaveOp baseDoc draftVal = ActiveSaveOp
    { docId         = baseDoc.id
    , sentDraft     = draftVal
    , baseDocument  = baseDoc
    , revisionNote  = Nothing
    , snapshotLabel = Nothing
    }

-- | 指定文書 ID に対する保存リクエストが現在進行中かを判定する。
isSavingDocId :: DocumentId -> ClientState -> Bool
isSavingDocId targetId = withWorkspaceOr False (\ ws -> fmap (.docId) ws.editor.activeSave == Just targetId)

-- | エディタで現在編集中の未確定ドラフト状態。
-- タイトル・フォルダ・タグは入力途中の未完成文字列を壊さずに保持するため生 'Text' とし、
-- 保存時および変更検出時に 'validateEditorDraft' でドメイン型へ厳格検証する。
data EditorDraft = EditorDraft
    { titleInput  :: !Text
      -- ^ 編集中タイトル入力文字列
    , body        :: !DocumentBody
      -- ^ 編集中本文
    , format      :: !DocumentFormat
      -- ^ 編集中フォーマット種別
    , folderInput :: !Text
      -- ^ 編集中フォルダパス入力文字列 (空欄でルート)
    , tagsInput   :: !Text
      -- ^ 編集中タグ一覧入力文字列 (カンマ区切り)
    } deriving (Eq)

-- | 空の編集ドラフト。
emptyEditorDraft :: EditorDraft
emptyEditorDraft = EditorDraft
    { titleInput  = ""
    , body        = emptyDocumentBody
    , format      = defaultDocumentFormat
    , folderInput = ""
    , tagsInput   = ""
    }

-- | サーバから取得した 'Document' とローカル 'StoredDraft' の照合結果。
data DraftReconcileResult
    = NoLocalDraft
      -- ^ ローカルドラフトは存在しない
    | RedundantLocalDraft
      -- ^ ローカルドラフトの内容がサーバ版と同一のため自動削除してよい
    | RestoreLocalDraft !StoredDraft
      -- ^ 同一ベース版からの未保存変更であり安全に自動復元できる
    | PromptStaleLocalDraft !StoredDraft
      -- ^ サーバ側が更新済み、またはゴミ箱内文書のため自動上書きせずユーザー判断を促す
    deriving (Eq)

-- | エディタ内検索・置換パネルの状態。
data SearchPanelState = SearchPanelState
    { isOpen        :: !Bool
      -- ^ 検索バーを展開中か
    , showReplace   :: !Bool
      -- ^ 置換入力行を展開中か
    , query         :: !Text
      -- ^ 検索文字列または正規表現
    , replacement   :: !Text
      -- ^ 置換後文字列
    , caseSensitive :: !Bool
      -- ^ 大文字・小文字を区別するか
    , wholeWord     :: !Bool
      -- ^ 単語単位で一致させるか
    , useRegex      :: !Bool
      -- ^ 正規表現モードを有効にするか
    , matchCount    :: !Int
      -- ^ 一致件数
    , activeMatch   :: !Int
      -- ^ 現在選択中の一致番号 (1 始まり、未選択時は 0)
    , matchCapped   :: !Bool
      -- ^ 一致件数が走査上限を超過したか
    , regexError    :: !(Maybe Text)
      -- ^ 正規表現エラー詳細
    } deriving (Eq)

-- | 閉じた状態の初期検索パネル。
emptySearchPanelState :: SearchPanelState
emptySearchPanelState = SearchPanelState
    { isOpen        = False
    , showReplace   = False
    , query         = ""
    , replacement   = ""
    , caseSensitive = False
    , wholeWord     = False
    , useRegex      = False
    , matchCount    = 0
    , activeMatch   = 0
    , matchCapped   = False
    , regexError    = Nothing
    }

-- | 検索パネルの開閉フラグのみを型安全に差し替える（'RevisionHistoryState.isOpen' との同名フィールド曖昧性回避用）。
setSearchPanelOpen :: Bool -> SearchPanelState -> SearchPanelState
setSearchPanelOpen open sp = SearchPanelState
    { isOpen        = open
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | リビジョン詳細ビューの表示タブ。
data RevisionDetailTab
    = RevTabBody
      -- ^ 再構成済み本文スナップショット表示
    | RevTabDiff
      -- ^ 親リビジョンからの unified diff 表示
    | RevTabCompare
      -- ^ 任意 2 リビジョン間の差分比較表示
    | RevTabDraftDiff
      -- ^ 選択リビジョンと現在の未保存編集ドラフトの直接比較表示 (M68 Phase 1)
    deriving (Eq)

-- | 編集履歴パネル (過去リビジョン一覧・詳細閲覧・任意 2 版比較・ドラフト比較・復元・フォーク) の状態。
-- 文書切替やログアウト時に 'resetRevisionHistory' で世代番号を進めつつ初期化することで、
-- 旧文書の遅延 API 応答による履歴混入を構造的に防ぐ。
data RevisionHistoryState = RevisionHistoryState
    { isOpen              :: !Bool
      -- ^ 履歴パネルを開いているか
    , documentId          :: !(Maybe DocumentId)
      -- ^ 履歴を保持している対象文書 ID
    , listRequestSeq      :: !(ReqSeq RevisionListTag)
      -- ^ 履歴一覧取得の世代番号
    , isLoadingList       :: !Bool
      -- ^ 履歴一覧取得中フラグ
    , isLoadingMore       :: !Bool
      -- ^ 追加ページ取得中フラグ
    , revisions           :: ![RevisionSummary]
      -- ^ リビジョンサマリ一覧 (リビジョン番号降順)
    , totalRevisions      :: !Int
      -- ^ サーバ側の総リビジョン件数 (フィルタ適用後)
    , nextCursor          :: !(Maybe ListCursor)
      -- ^ 履歴一覧ページネーションの次ページ用不透明カーソル (最終ページは 'Nothing')
    , namedOnly           :: !Bool
      -- ^ 名前付きスナップショットのみへ絞り込み中か (M68 Phase 1)
    , revSearchInput      :: !Text
      -- ^ 履歴キーワード検索入力欄の現在文字列 (M68 Phase 1)
    , appliedSearchQuery  :: !Text
      -- ^ 現在一覧へ適用済みの履歴検索キーワード (M68 Phase 1)
    , selectedRevision    :: !(Maybe RevisionNumber)
      -- ^ 選択中のリビジョン番号
    , detailRequestSeq    :: !(ReqSeq RevisionDetailTag)
      -- ^ リビジョン詳細取得の世代番号
    , isLoadingDetail     :: !Bool
      -- ^ リビジョン詳細取得中フラグ
    , revisionDetail      :: !(Maybe RevisionDetail)
      -- ^ 取得済みの選択リビジョン詳細
    , detailContextLines  :: !Int
      -- ^ 単一リビジョン詳細 API (@context@) のコンテキスト行数 (既定 3 = 無再構成高速パス, M68 Phase 1)
    , activeTab           :: !RevisionDetailTab
      -- ^ 詳細ビューの表示タブ (本文 / 差分 / 2 版比較 / 編集中と比較)
    , draftDiffContext    :: !DiffBeforeSaveContext
      -- ^ 編集中ドラフト比較タブのコンテキスト行数オプション (M68 Phase 1)
    , draftDiffParsed     :: !ParsedDiff
      -- ^ 算出済みの選択リビジョン → 現在ドラフト構造化差分キャッシュ (M68 Phase 1)
    , draftDiffAdded      :: !Int
      -- ^ ドラフト比較の追加行数合計 (M68 Phase 1)
    , draftDiffRemoved    :: !Int
      -- ^ ドラフト比較の削除行数合計 (M68 Phase 1)
    , compareFromRev      :: !(Maybe RevisionNumber)
      -- ^ 任意 2 版比較の比較元リビジョン番号
    , compareToRev        :: !(Maybe RevisionNumber)
      -- ^ 任意 2 版比較の比較先リビジョン番号
    , compareContextLines :: !Int
      -- ^ 任意 2 版比較 API (@context@) のコンテキスト行数 (@minDiffContextLines .. maxDiffContextLines@)
    , compareRequestSeq   :: !(ReqSeq RevisionCompareTag)
      -- ^ 任意 2 版比較取得の世代番号
    , isLoadingCompare    :: !Bool
      -- ^ 任意 2 版比較取得中フラグ
    , compareResult       :: !(Maybe RevisionCompareResponse)
      -- ^ 取得済みの任意 2 版比較レスポンス
    , editingMetaRev      :: !(Maybe RevisionNumber)
      -- ^ インラインでメモ・スナップショットラベル編集中のリビジョン番号 (M68 Phase 1)
    , editNoteInput       :: !Text
      -- ^ メモ編集入力欄の現在値 (M68 Phase 1)
    , editLabelInput      :: !Text
      -- ^ スナップショットラベル編集入力欄の現在値 (M68 Phase 1)
    , editMetaError       :: !(Maybe Text)
      -- ^ メモ・ラベル入力の検証エラーまたは更新失敗メッセージ (M68 Phase 1)
    , isSavingMeta        :: !Bool
      -- ^ @PUT /api/documents/{id}/revisions/{rev}/metadata@ 送信中か (M68 Phase 1)
    , isForkingRev        :: !Bool
      -- ^ 過去版フォーク (@POST /api/documents@) 送信中か (M68 Phase 1)
    , bodyDisplayLimit    :: !Int
      -- ^ 大容量リビジョン本文の初期表示文字数上限 (VDOM 負荷軽減用)
    , diffLineLimit       :: !Int
      -- ^ 大容量差分の初期表示行数上限 (VDOM 負荷軽減用)
    } deriving (Eq)

-- | 大容量リビジョン本文の既定初期表示文字数上限。
defaultRevBodyDisplayLimit :: Int
defaultRevBodyDisplayLimit = 50000

-- | 大容量統一差分の既定初期表示行数上限。
defaultDiffLineLimit :: Int
defaultDiffLineLimit = 400

-- | 閉じた状態の初期リビジョン履歴状態。
emptyRevisionHistoryState :: RevisionHistoryState
emptyRevisionHistoryState = RevisionHistoryState
    { isOpen              = False
    , documentId          = Nothing
    , listRequestSeq      = initialReqSeq
    , isLoadingList       = False
    , isLoadingMore       = False
    , revisions           = []
    , totalRevisions      = 0
    , nextCursor          = Nothing
    , namedOnly           = False
    , revSearchInput      = ""
    , appliedSearchQuery  = ""
    , selectedRevision    = Nothing
    , detailRequestSeq    = initialReqSeq
    , isLoadingDetail     = False
    , revisionDetail      = Nothing
    , detailContextLines  = defaultContextLines
    , activeTab           = RevTabBody
    , draftDiffContext    = SaveDiffContextLines defaultContextLines
    , draftDiffParsed     = ParsedDiff []
    , draftDiffAdded      = 0
    , draftDiffRemoved    = 0
    , compareFromRev      = Nothing
    , compareToRev        = Nothing
    , compareContextLines = defaultContextLines
    , compareRequestSeq   = initialReqSeq
    , isLoadingCompare    = False
    , compareResult       = Nothing
    , editingMetaRev      = Nothing
    , editNoteInput       = ""
    , editLabelInput      = ""
    , editMetaError       = Nothing
    , isSavingMeta        = False
    , isForkingRev        = False
    , bodyDisplayLimit    = defaultRevBodyDisplayLimit
    , diffLineLimit       = defaultDiffLineLimit
    }

-- | 履歴パネルを閉じ、進行中の非同期応答を無効化するよう世代番号を進めて初期化する。
resetRevisionHistory :: RevisionHistoryState -> RevisionHistoryState
resetRevisionHistory rh = emptyRevisionHistoryState
    { listRequestSeq    = nextReqSeq rh.listRequestSeq
    , detailRequestSeq  = nextReqSeq rh.detailRequestSeq
    , compareRequestSeq = nextReqSeq rh.compareRequestSeq
    }

-- | 保存前差分確認モーダルで選択可能なコンテキスト行数オプション (M53)。
data DiffBeforeSaveContext
    = SaveDiffContextLines !Int
      -- ^ 変更箇所の前後指定行数 (0 / 3 / 5 / 10 / 20)
    | SaveDiffContextFull
      -- ^ 文書全文をコンテキストとして表示
    deriving (Eq)

-- | 保存前差分確認モーダル (直近保存版 vs 現在の未保存ドラフト) のキャッシュ済み状態 (M53)。
-- 通知タイマやビューポート変更ごとに大規模文書の Myers 差分を再計算しないよう、
-- モーダルを開いた時点およびコンテキスト行数変更時に 1 回だけ構造化差分を算出して保持する。
data DiffBeforeSaveState = DiffBeforeSaveState
    { saveDiffContext      :: !DiffBeforeSaveContext
      -- ^ 選択中のコンテキスト行数オプション
    , saveDiffLineLimit    :: !Int
      -- ^ 大容量差分の初期表示行数上限
    , saveDiffParsed       :: !ParsedDiff
      -- ^ 算出済みの本文構造化差分
    , saveDiffAddedCount   :: !Int
      -- ^ 算出済み差分内の追加行数合計
    , saveDiffRemovedCount :: !Int
      -- ^ 算出済み差分内の削除行数合計
    , saveDiffTitleChange  :: !(Maybe (Text, Text))
      -- ^ タイトル変更ありの場合 @(保存済みタイトル, ドラフト表示タイトル)@
    , saveDiffFmtChange    :: !(Maybe (DocumentFormat, DocumentFormat))
      -- ^ 形式変更ありの場合 @(保存済み形式, ドラフト形式)@
    , saveDiffFolderChange :: !(Maybe (Maybe FolderPath, Text))
      -- ^ フォルダ変更ありの場合 @(保存済みフォルダ, ドラフト表示フォルダ)@
    , saveDiffTagsChange   :: !(Maybe (TagSet, Text))
      -- ^ タグ変更ありの場合 @(保存済みタグ集合, ドラフト表示タグ)@
    , saveDiffValidation     :: !(Maybe ValidationError)
      -- ^ ドラフト入力またはメモ・ラベル入力に検証エラーがある場合はその先頭エラー
    , saveDiffNoteInput      :: !Text
      -- ^ 保存時に新リビジョンへ付与する任意メモ入力欄 (M68 Phase 1)
    , saveDiffLabelInput     :: !Text
      -- ^ 保存時に新リビジョンへ付与する名前付きスナップショットラベル入力欄 (M68 Phase 1)
    , saveDiffContentChanged :: !Bool
      -- ^ タイトル・形式・本文のいずれかが変化しており新リビジョンが生成されるか (M68 Phase 1)
    } deriving (Eq)

-- | 保存前差分確認モーダルの初期状態。
initialDiffBeforeSaveState :: DiffBeforeSaveState
initialDiffBeforeSaveState = DiffBeforeSaveState
    { saveDiffContext        = SaveDiffContextLines defaultContextLines
    , saveDiffLineLimit      = defaultDiffLineLimit
    , saveDiffParsed         = ParsedDiff []
    , saveDiffAddedCount     = 0
    , saveDiffRemovedCount   = 0
    , saveDiffTitleChange    = Nothing
    , saveDiffFmtChange      = Nothing
    , saveDiffFolderChange   = Nothing
    , saveDiffTagsChange     = Nothing
    , saveDiffValidation     = Nothing
    , saveDiffNoteInput      = ""
    , saveDiffLabelInput     = ""
    , saveDiffContentChanged = False
    }

-- | 保存前差分確認モーダルを閉じ、キャッシュ済み差分を解放する (コンテキスト行数設定は維持)。
closeDiffBeforeSaveState :: DiffBeforeSaveState -> DiffBeforeSaveState
closeDiffBeforeSaveState ds = initialDiffBeforeSaveState
    { saveDiffContext = ds.saveDiffContext
    }

-- | 3-way マージ解決モーダルで比較・選択するメタデータ項目。
data MetadataField
    = MetaFieldTitle
      -- ^ 文書タイトル
    | MetaFieldFormat
      -- ^ 文書フォーマット (Markdown / プレーンテキスト)
    | MetaFieldFolder
      -- ^ フォルダパス
    | MetaFieldTags
      -- ^ タグ集合
    | MetaFieldPinned
      -- ^ ピン留め状態
    deriving (Eq, Ord)

-- | メタデータ項目ごとの採用方針。
data MetadataChoice
    = MetaChooseOurs
      -- ^ ローカル側メタデータを採用
    | MetaChooseTheirs
      -- ^ サーバ側メタデータを採用
    deriving (Eq)

-- | 3-way マージ解決モーダルの表示タブ (M68 Phase 2)。
data MergeViewTab
    = MergeTabResolve
      -- ^ 競合ブロックの解決編集タブ
    | MergeTabPreview
      -- ^ マージ結果全文の事前差分プレビュータブ
    deriving (Eq)

-- | 3-way マージ競合カードの比較ハイライト基準 (M68 Phase 2)。
data MergeCompareBaseline
    = MergeCompareOursVsTheirs
      -- ^ ローカル変更とサーバ変更を直接対比する (既定)
    | MergeCompareFromBase
      -- ^ 共通祖先 (Base) からの双方変更を対比する
    deriving (Eq)

-- | 3-way マージ結果プレビュー差分の比較基準 (M68 Phase 2)。
data MergePreviewBaseline
    = MergePreviewVsServer
      -- ^ サーバ最新版との差分を表示する (既定)
    | MergePreviewVsBase
      -- ^ 共通祖先 (Base) との差分を表示する
    deriving (Eq)

-- | 3-way マージ手動解決セッションの確定状態。
data MergeSession = MergeSession
    { docId                 :: !DocumentId
      -- ^ マージ対象文書 ID
    , baseRevision          :: !RevisionNumber
      -- ^ 共通祖先リビジョン番号
    , baseTitle             :: !DocumentTitle
      -- ^ 共通祖先リビジョンのタイトル (メタデータ競合 UI の BASE 表示および一括選択時の未変更保護用)
    , baseFormat            :: !DocumentFormat
      -- ^ 共通祖先リビジョンのフォーマット種別 (メタデータ競合 UI の BASE 表示および一括選択時の未変更保護用)
    , serverDocument        :: !Document
      -- ^ サーバ側の最新文書スナップショット (@base_revision@ 基準)
    , localSave             :: !PendingSyncSave
      -- ^ 競合退避されたローカル変更
    , baseBody              :: !DocumentBody
      -- ^ 共通祖先リビジョンの再構成済み本文
    , mergeOutcome          :: !MergeOutcome
      -- ^ 純粋 3-way マージ ('mergeThreeWay') の構造化結果
    , choices               :: !(Map ConflictIndex ConflictChoice)
      -- ^ 競合ブロックインデックスごとの選択済み解決方針
    , metadataChoices       :: !(Map MetadataField MetadataChoice)
      -- ^ メタデータ項目ごとの採用方針 (未選択項目は既定でローカル側を採用)
    , isSavingMerge         :: !Bool
      -- ^ マージ結果保存 (@PUT@) 実行中フラグ
    , isSavingAsNew         :: !Bool
      -- ^ 解決結果の別文書保存 (@POST@) 実行中フラグ (M68 Phase 2)
    , expandedCleanRegions  :: !(Set Int)
      -- ^ 展開表示している無競合 ('MergeClean') 領域のインデックス集合
    , lastJumpedConflictIdx :: !(Maybe ConflictIndex)
      -- ^ 「次の未解決競合へ」で直近ジャンプした競合ブロック番号
    , activeConflictIdx     :: !(Maybe ConflictIndex)
      -- ^ キーボード操作および強調表示の対象となっている競合ブロック番号 (M68 Phase 2)
    , mergeViewTab          :: !MergeViewTab
      -- ^ 現在選択中のマージモーダルタブ (解決 / 結果プレビュー; M68 Phase 2)
    , compareBaseline       :: !MergeCompareBaseline
      -- ^ 競合カードの対比ハイライト基準 (ローカル vs サーバ / Base から対比; M68 Phase 2)
    , previewBaseline       :: !MergePreviewBaseline
      -- ^ 結果プレビュー差分の比較基準 (サーバ最新版 / Base; M68 Phase 2)
    , previewDiffLineLimit  :: !Int
      -- ^ 結果プレビュー差分の表示行数上限 (M68 Phase 2)
    } deriving (Eq)

-- | 共通祖先リビジョン ('RevisionDetail') とローカル編集開始時のメタデータスナップショットから、
-- 3-way マージ時のメタデータ既定採用方針を自動算出する。
-- ローカル側で変更せずサーバ側のみで変更された項目は 'MetaChooseTheirs' を既定とし、
-- サーバ側メタデータ変更のサイレント巻き戻りを防止する。
initialMergeMetadataChoices ::
       RevisionDetail
    -> PendingSyncSave
    -> Document
    -> Map MetadataField MetadataChoice
initialMergeMetadataChoices baseDetail =
    initialMergeMetadataChoicesFromBase baseDetail.title baseDetail.format

-- | ベース版（タイトル・フォーマット）とローカル／サーバ版の差分を比較し、3-way マージの初期メタデータ採用方針を生成する。
initialMergeMetadataChoicesFromBase ::
       DocumentTitle
    -> DocumentFormat
    -> PendingSyncSave
    -> Document
    -> Map MetadataField MetadataChoice
initialMergeMetadataChoicesFromBase baseTitleVal baseFormatVal localSave serverDoc =
    Map.fromList $
        [ (MetaFieldTitle,  choose3 baseTitleVal  localSave.title  serverDoc.title)
        , (MetaFieldFormat, choose3 baseFormatVal localSave.format serverDoc.format)
        ]
            <> case localSave.baseMetadata of
                Nothing -> []
                Just bm ->
                    [ (MetaFieldFolder, choose3 bm.folder localSave.folder serverDoc.folder)
                    , (MetaFieldTags,   choose3 bm.tags   localSave.tags   serverDoc.tags)
                    ]
            <> case localSave.isPinned of
                Nothing ->
                    [ (MetaFieldPinned, MetaChooseTheirs) ]
                Just localPin -> case localSave.baseMetadata >>= (.isPinned) of
                    Just basePin -> [ (MetaFieldPinned, choose3 basePin localPin serverDoc.isPinned) ]
                    Nothing      -> [ (MetaFieldPinned, MetaChooseOurs) ]
  where
    choose3 :: Eq a => a -> a -> a -> MetadataChoice
    choose3 baseVal oursVal theirsVal
        | oursVal == baseVal && theirsVal /= baseVal = MetaChooseTheirs
        | otherwise                                  = MetaChooseOurs

-- | 'MergeSession' のメタデータ選択方針から保存用のタイトル・形式・フォルダ・タグ・ピン留め方針を決定する。
-- ローカル側でピン留めを明示変更していない場合 (@localSave.isPinned == Nothing@) は 'Nothing' を返し、
-- サーバ側の最新ピン留め状態を保護する。
resolveMergeMetadata :: MergeSession -> (DocumentTitle, DocumentFormat, Maybe FolderPath, TagSet, Maybe Bool)
resolveMergeMetadata ms =
    let resolvedPinned :: Maybe Bool
        resolvedPinned = case ms.localSave.isPinned of
            Nothing       -> Nothing
            Just localPin -> Just (pick MetaFieldPinned localPin ms.serverDocument.isPinned)
    in  ( pick MetaFieldTitle  ms.localSave.title  ms.serverDocument.title
        , pick MetaFieldFormat ms.localSave.format ms.serverDocument.format
        , pick MetaFieldFolder ms.localSave.folder ms.serverDocument.folder
        , pick MetaFieldTags   ms.localSave.tags   ms.serverDocument.tags
        , resolvedPinned
        )
  where
    pick :: MetadataField -> a -> a -> a
    pick field ours theirs = case Map.lookup field ms.metadataChoices of
        Just MetaChooseTheirs -> theirs
        _                     -> ours

-- | 競合 3-way マージ解決モーダルのライフサイクル状態。
data ConflictMergeState
    = MergeLoading !(ReqSeq MergeTag) !DocumentId
      -- ^ 共通祖先リビジョンおよびサーバ最新文書を取得中 (リクエスト世代番号, 文書 ID)
    | MergeReady !MergeSession
      -- ^ 3-way マージ結果を表示・手動解決中
    deriving (Eq)

-- | ショートカットキー録音または個別リセット時に検出された重複競合の保留状態。
data PendingShortcutConflict = PendingShortcutConflict
    { conflictTarget     :: !ShortcutTarget
      -- ^ 新たにキーを割り当てまたは既定復元しようとしている対象操作
    , conflictChord      :: !KeyChord
      -- ^ 衝突している正規化キーコード
    , conflictingTargets :: ![ShortcutTarget]
      -- ^ 同一キーが既に割り当てられている他操作一覧
    , conflictIsReset    :: !Bool
      -- ^ 個別既定値リセット ('OpResetTarget') 由来の競合確認か ('False' なら新規録音の上書き)
    } deriving (Eq)

-- | ショートカット一覧モーダル内のカスタマイズ編集状態。
data ShortcutEditorState = ShortcutEditorState
    { isEditMode          :: !Bool
      -- ^ カスタマイズ編集モードを有効にしているか
    , recordingTarget     :: !(Maybe ShortcutTarget)
      -- ^ 現在キー録音待機中の対象操作
    , pendingConflict     :: !(Maybe PendingShortcutConflict)
      -- ^ 重複確認バナーで上書き／既定復元可否の選択待ちになっている競合情報
    , validationError     :: !(Maybe Text)
      -- ^ 禁止キー・非サポートキー等のインライン検証エラー文言
    , confirmingResetAll  :: !Bool
      -- ^ 「すべて既定に戻す」の確認バーを表示しているか
    , searchQuery         :: !Text
      -- ^ ショートカット検索入力クエリ (M69 Phase 3)
    , modifiedOnly        :: !Bool
      -- ^ 変更済み・割り当て済みのみ表示するフィルタ (M69 Phase 3)
    , reverseLookupActive :: !Bool
      -- ^ キー逆引き用のキー入力待機中か (M69 Phase 3)
    , reverseLookupChord  :: !(Maybe KeyChord)
      -- ^ キー逆引きで絞り込み中のキーコード (M69 Phase 3)
    } deriving (Eq)

-- | ショートカット編集状態の初期値 (閲覧モード・録音なし・エラーなし)。
emptyShortcutEditorState :: ShortcutEditorState
emptyShortcutEditorState = ShortcutEditorState
    { isEditMode          = False
    , recordingTarget     = Nothing
    , pendingConflict     = Nothing
    , validationError     = Nothing
    , confirmingResetAll  = False
    , searchQuery         = ""
    , modifiedOnly        = False
    , reverseLookupActive = False
    , reverseLookupChord  = Nothing
    }

-- | キーボードマクロの録画・協調リプレイ・回数指定モーダル・複数スロット管理モーダルの実行状態。
-- 巨大な 'ClientState' への直接フィールド増加を抑え、認証切替時のリセット漏れを防ぐため分離している。
data MacroUiState = MacroUiState
    { recording           :: !Bool
      -- ^ 現在マクロ録画中か
    , stepCount           :: !Int
      -- ^ 録画中の累積ステップ数
    , recordSeq           :: !Int
      -- ^ 録画セッション世代番号 (認証切替を跨いで単調増加)
    , activeRecordId      :: !(Maybe Int)
      -- ^ 現在有効な録画セッション ID (停止要求後の EvtMacroRecorded 照合にも使用)
    , recordingSlot       :: !(Maybe MacroSlotId)
      -- ^ 録画先スロット ID
    , replaySeq           :: !Int
      -- ^ 協調リプレイ世代番号 (単調増加)
    , activeReplayId      :: !(Maybe Int)
      -- ^ 現在進行中のリプレイセッション ID
    , repeatSlotId        :: !MacroSlotId
      -- ^ マクロ管理モーダル内の繰り返し再生セクションで選択中のスロット ID
    , repeatCountInput    :: !Text
      -- ^ 回数入力欄の生文字列
    , repeatUntilEnd      :: !Bool
      -- ^ 「末尾 (最終行) まで繰り返す」チェック状態
    , repeatError         :: !(Maybe Text)
      -- ^ 繰り返し再生フォーム内のバリデーションエラー
    , newSlotName         :: !Text
      -- ^ 新規名前付きスロット保存欄の入力値
    , renamingSlotId      :: !(Maybe MacroSlotId)
      -- ^ インライン名前変更中のスロット ID
    , renameInput         :: !Text
      -- ^ インライン名前変更欄の入力値
    , confirmDeleteSlotId :: !(Maybe MacroSlotId)
      -- ^ 2 段階削除確認中のスロット ID (M69 Phase 3)
    , managerError        :: !(Maybe Text)
      -- ^ マクロ管理モーダル内のエラーメッセージ
    } deriving (Eq)

-- | キーボードマクロ実行・UI 状態の初期値。
emptyMacroUiState :: MacroUiState
emptyMacroUiState = MacroUiState
    { recording           = False
    , stepCount           = 0
    , recordSeq           = 0
    , activeRecordId      = Nothing
    , recordingSlot       = Nothing
    , replaySeq           = 0
    , activeReplayId      = Nothing
    , repeatSlotId        = quickSlotId
    , repeatCountInput    = "1"
    , repeatUntilEnd      = False
    , repeatError         = Nothing
    , newSlotName         = ""
    , renamingSlotId      = Nothing
    , renameInput         = ""
    , confirmDeleteSlotId = Nothing
    , managerError        = Nothing
    }

-- | JSON バックアップ復元インポートの完了・中断・キャンセル時の実行結果サマリ (M52)。
data BackupRestoreReport = BackupRestoreReport
    { createdCount   :: !Int
      -- ^ 正常に新規作成できた文書件数
    , skippedCount   :: !Int
      -- ^ 衝突ポリシーにより重複スキップされた件数
    , failedCount    :: !Int
      -- ^ エラーにより作成失敗した件数
    , remainingCount :: !Int
      -- ^ クォータ到達・キャンセル・通信エラーで未処理となった残件数
    , stoppedByQuota :: !Bool
      -- ^ サーバ側クォータ (HTTP 403 / 413) 到達により安全中断したか
    , wasCancelled   :: !Bool
      -- ^ ユーザー操作によりキャンセルされたか
    , stoppedOffline :: !Bool
      -- ^ 通信エラーにより中断されたか
    , firstError     :: !(Maybe Text)
      -- ^ 最初に発生したエラー詳細
    } deriving (Eq)

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダルの状態 (M52)。
data BackupZipModalState = BackupZipModalState
    { zipScope           :: !ZipExportScope
      -- ^ ZIP 出力の対象範囲 (稼働中全文書 / 現在絞込条件)
    , isZipExporting     :: !Bool
      -- ^ ZIP ストリーミング出力が実行中か
    , zipExportSeq       :: !(ReqSeq ZipExportTag)
      -- ^ キャンセル・再実行・セッション切替時の古い非同期応答を棄却する世代番号
    , zipExportProgress  :: !(Maybe (Int, Int))
      -- ^ ZIP 出力の進捗 (完了件数, 総件数)
    , zipExportHandle    :: !(Maybe (JsHandle ZipStreamTag))
      -- ^ JS 側 'StreamingZipWriter' のアクティブハンドル
    , zipExportError     :: !(Maybe Text)
      -- ^ ZIP 出力で発生した直近エラー
    , selectedFileName   :: !(Maybe Text)
      -- ^ 選択されたバックアップ JSON ファイル名
    , parsedBundle       :: !(Maybe ParsedBackupBundle)
      -- ^ 解析・検証済みの JSON バックアップバンドル ('parsedZipArchive' と排他)
    , parsedZipArchive   :: !(Maybe ParsedZipArchive)
      -- ^ 事前スキャン済みの ZIP アーカイブ ('parsedBundle' と排他)
    , parseError         :: !(Maybe Text)
      -- ^ ファイル選択・JSON 解析で発生したエラー
    , conflictPolicy     :: !BackupRestoreConflictPolicy
      -- ^ 既存文書との衝突処理ポリシー
    , existingSummaries  :: !(Maybe [DocumentSummary])
      -- ^ 重複判定用に取得した全稼働中文書サマリ一覧
    , isLoadingExisting  :: !Bool
      -- ^ 重複判定用の既存文書サマリを取得中か
    , restoreExistingSeq :: !(ReqSeq RestoreExistingTag)
      -- ^ 既存文書サマリ取得の世代番号
    , isRestoring        :: !Bool
      -- ^ バックアップ復元直列ループが実行中か
    , restoreSeq         :: !(ReqSeq BackupRestoreTag)
      -- ^ 復元キャンセル・セッション切替時の世代番号
    , restoreProgress    :: !(Maybe (Int, Int))
      -- ^ バックアップ復元の進捗 (処理済み件数, 実行予定件数)
    , restoreLiveCounts  :: !(Int, Int, Int)
      -- ^ 復元実行中の (作成済み, スキップ済み, 失敗済み) カウンタ (キャンセル時の正確な集計用)
    , restoreFirstError  :: !(Maybe Text)
      -- ^ 復元実行中に発生した先頭エラー (キャンセル中断時のレポート引き継ぎ用)
    , restoreReport          :: !(Maybe BackupRestoreReport)
      -- ^ 直近の復元完了・中断レポート
    , backupIncludeTrashed     :: !Bool
      -- ^ JSON バックアップ出力へゴミ箱内文書も含めるか (オプトイン、既定 'False'; M68 Phase 2)
    , backupIncludeRevisions   :: !Bool
      -- ^ JSON バックアップ出力へリビジョン履歴も含めるか (オプトイン・オンライン専用、既定 'False'; M68 Phase 2)
    , zipBatchFetchUnsupported :: !Bool
      -- ^ 進行中の ZIP 出力で @POST /api/documents/batch-fetch@ が 404 を返したため単一取得へ固定フォールバック中か (M77 RF-API-04)
    } deriving (Eq)

-- | バックアップ復元・ZIP 一括出力モーダルの初期状態。
initialBackupZipModalState :: BackupZipModalState
initialBackupZipModalState = BackupZipModalState
    { zipScope               = ZipScopeAllActive
    , isZipExporting         = False
    , zipExportSeq           = initialReqSeq
    , zipExportProgress      = Nothing
    , zipExportHandle        = Nothing
    , zipExportError         = Nothing
    , selectedFileName       = Nothing
    , parsedBundle           = Nothing
    , parsedZipArchive       = Nothing
    , parseError             = Nothing
    , conflictPolicy         = BackupConflictCreateAll
    , existingSummaries      = Nothing
    , isLoadingExisting      = False
    , restoreExistingSeq     = initialReqSeq
    , isRestoring            = False
    , restoreSeq             = initialReqSeq
    , restoreProgress        = Nothing
    , restoreLiveCounts      = (0, 0, 0)
    , restoreFirstError      = Nothing
    , restoreReport          = Nothing
    , backupIncludeTrashed     = False
    , backupIncludeRevisions   = False
    , zipBatchFetchUnsupported = False
    }

-- | API エラーがサーバ側クォータ (文書数上限・容量上限・ペイロード上限等) 到達かどうかを判定する。
-- @ApiError.reason@ がある場合は機械判読理由で厳密判定し (CSRF 403 等を誤検知しない)、
-- @reason@ 未付与の旧サーバ／テストモックのみ従来の 403/413 判定へフォールバックする (M77 RF-API-02)。
isBackupRestoreQuotaError :: ApiClientError -> Bool
isBackupRestoreQuotaError (ClientApiError status apiErr) =
    case apiErr.reason of
        Just ReasonQuotaDocumentsExceeded   -> True
        Just ReasonQuotaStorageExceeded     -> True
        Just ReasonQuotaRevisionsExceeded   -> True
        Just ReasonQuotaTemplatesExceeded   -> True
        Just ReasonQuotaPreferencesExceeded -> True
        Just ReasonPayloadTooLarge          -> True
        Just _                              -> False
        Nothing                             ->
            status == 403
                || status == 413
                || apiErr.code == ErrForbidden
                || apiErr.code == ErrPayloadTooLarge
isBackupRestoreQuotaError (ClientHttpError status _) =
    status == 403 || status == 413
isBackupRestoreQuotaError _ = False

-- | 複数テキストファイルの逐次インポート状態 (32-bit Wasm 省メモリ・進捗・キャンセル・クォータ早期停止用, M66 Phase 2)。
data MultiImportState = MultiImportState
    { multiImportSeq        :: !(ReqSeq MultiImportTag)
      -- ^ キャンセル・再実行・セッション切替時の古い非同期応答を棄却する世代番号
    , multiImportHandle     :: !(Maybe (JsHandle ImportSessionTag))
      -- ^ JS 側 'fileImportSessions' のアクティブハンドル (完了・中断・ログアウト時に必ず解放する)
    , multiImportProgress   :: !(Maybe (Int, Int))
      -- ^ 進捗 (処理済みファイル数, 総ファイル数)
    , multiImportLiveCounts :: !(Int, Int)
      -- ^ 実行中の (作成成功数, 失敗数) カウンタ
    , multiImportLastDoc    :: !(Maybe Document)
      -- ^ 実行中に直近で作成成功した文書 (完了・中断時にエディタへ開く)
    , multiImportErrorsRev  :: ![Text]
      -- ^ 実行中に蓄積したエラーメッセージ一覧 (逆順)
    } deriving (Eq)

-- | 複数ファイル逐次インポート状態の初期値。
emptyMultiImportState :: MultiImportState
emptyMultiImportState = MultiImportState
    { multiImportSeq        = initialReqSeq
    , multiImportHandle     = Nothing
    , multiImportProgress   = Nothing
    , multiImportLiveCounts = (0, 0)
    , multiImportLastDoc    = Nothing
    , multiImportErrorsRev  = []
    }

-- | 認証切替・ログアウト時に世代番号を進めて複数ファイル逐次インポート状態を安全初期化する。
resetMultiImportState :: MultiImportState -> MultiImportState
resetMultiImportState mi = emptyMultiImportState
    { multiImportSeq = nextReqSeq mi.multiImportSeq
    }

-- | 排他的なポップオーバー／オーバーフローメニューの種類 (M79 RF-CLH-03)。
-- モバイルヘッダ・一覧下部・ツールバー・文書行メニュー・執筆統計ポップオーバーを
-- 単一直和型へ統合し、複数メニュー同時展開を型レベルで不可能にする。
data ActiveMenu
    = MenuHeader
      -- ^ モバイルヘッダのオーバーフローメニュー
    | MenuListBottom
      -- ^ モバイル文書一覧下部操作バーの上向きメニュー
    | MenuEditorToolbar
      -- ^ エディタツールバーの「その他」メニュー
    | MenuDocRow !DocumentId
      -- ^ サイドバー文書一覧の「…」行アクションメニュー (対象文書 ID)
    | MenuWritingStats
      -- ^ ステータスバーの執筆統計・目標文字数ポップオーバー
    deriving (Eq)

-- | 排他的な二段階確認ダイアログの種類 (M79 RF-CLH-03)。
-- 削除・ゴミ箱空化・一括削除・過去版復元・未保存遷移確認を単一直和型へ統合する。
data ConfirmDialog
    = DlgSoftDelete !DocumentId
      -- ^ 未保存変更付き文書のゴミ箱移動確認
    | DlgPermanentDelete !DocumentId
      -- ^ ゴミ箱内文書の完全削除確認
    | DlgEmptyTrash
      -- ^ 「ゴミ箱を空にする」一括完全削除確認
    | DlgBulkPermanentDelete
      -- ^ 複数選択文書の一括完全削除確認
    | DlgRestoreRevision !RevisionNumber
      -- ^ 過去リビジョン復元確認
    | DlgPendingNav !PendingNavigation
      -- ^ 未保存変更破棄／ログアウト確認ダイアログ待ち遷移
    deriving (Eq)

-- | 指定したメニューが現在開いているかを判定する。
isMenuOpen :: ActiveMenu -> ClientState -> Bool
isMenuOpen target st = case st.session of
    SessionWorkspace _ ws             -> ws.ui.activeMenu == Just target
    SessionUnauthenticated _ _ isOpen -> target == MenuHeader && isOpen
    _                                 -> False

-- | 現在開いている文書行メニューの対象文書 ID を取得する。
openDocRowMenuMaybe :: ClientState -> Maybe DocumentId
openDocRowMenuMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeMenu of
    Just (MenuDocRow did) -> Just did
    _                     -> Nothing

-- | 執筆統計ポップオーバーが開いているかを判定する。
isStatsPopoverOpen :: ClientState -> Bool
isStatsPopoverOpen = withWorkspaceOr False (\ ws -> ws.ui.activeMenu == Just MenuWritingStats)

-- | オーバーフローまたは文書行メニュー（執筆統計ポップオーバー以外）が開いているかを判定する。
isOverflowMenuOpen :: ClientState -> Bool
isOverflowMenuOpen st = case st.session of
    SessionWorkspace _ ws -> case ws.ui.activeMenu of
        Just MenuHeader        -> True
        Just MenuListBottom    -> True
        Just MenuEditorToolbar -> True
        Just MenuDocRow{}      -> True
        _                      -> False
    SessionUnauthenticated _ _ isOpen -> isOpen
    _                                 -> False

-- | オーバーフロー・文書行メニューのみを閉じ、執筆統計ポップオーバーは維持する。
closeOverflowMenusOnly :: ClientState -> ClientState
closeOverflowMenusOnly st = case st.session of
    SessionWorkspace m ws -> case ws.ui.activeMenu of
        Just MenuWritingStats -> st
        Nothing               -> st
        Just _                -> st { session = SessionWorkspace m ws { ui = ws.ui { activeMenu = Nothing } } }
    SessionUnauthenticated form mTab True ->
        st { session = SessionUnauthenticated form mTab False }
    _ -> st

-- | すべてのメニュー・ポップオーバーを閉じ、目標文字数入力エラーをクリアする。
closeAllMenus :: ClientState -> ClientState
closeAllMenus st = case st.session of
    SessionWorkspace m ws -> case ws.ui.activeMenu of
        Nothing               -> st
        Just MenuWritingStats -> st
            { session = SessionWorkspace m ws
                { editor = ws.editor { writingStats = ws.editor.writingStats { goalInputError = Nothing } }
                , ui     = ws.ui { activeMenu = Nothing }
                }
            }
        Just _                -> st { session = SessionWorkspace m ws { ui = ws.ui { activeMenu = Nothing } } }
    SessionUnauthenticated form mTab True ->
        st { session = SessionUnauthenticated form mTab False }
    _ -> st

-- | モバイルヘッダのオーバーフローメニュー開閉を全セッション共通で切り替える。
toggleHeaderMenuState :: ClientState -> ClientState
toggleHeaderMenuState st = case st.session of
    SessionWorkspace _ ws ->
        let nextMenu :: Maybe ActiveMenu
            nextMenu = if ws.ui.activeMenu == Just MenuHeader then Nothing else Just MenuHeader
        in  modifyWorkspace (\ curWs -> curWs { ui = curWs.ui { activeMenu = nextMenu } }) (closeAllMenus st)
    SessionUnauthenticated form mTab isOpen ->
        st { session = SessionUnauthenticated form mTab (not isOpen) }
    _ -> st

-- | 未保存遷移確認ダイアログが開いていれば遷移先を取り出す。
pendingNavigationMaybe :: ClientState -> Maybe PendingNavigation
pendingNavigationMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeConfirm of
    Just (DlgPendingNav nav) -> Just nav
    _                        -> Nothing

-- | ゴミ箱移動確認ダイアログが開いていれば対象文書 ID を取り出す。
confirmSoftDeleteMaybe :: ClientState -> Maybe DocumentId
confirmSoftDeleteMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeConfirm of
    Just (DlgSoftDelete did) -> Just did
    _                        -> Nothing

-- | 完全削除確認ダイアログが開いていれば対象文書 ID を取り出す。
confirmPermanentDeleteMaybe :: ClientState -> Maybe DocumentId
confirmPermanentDeleteMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeConfirm of
    Just (DlgPermanentDelete did) -> Just did
    _                             -> Nothing

-- | 過去リビジョン復元確認ダイアログが開いていれば対象リビジョン番号を取り出す。
confirmRestoreRevMaybe :: ClientState -> Maybe RevisionNumber
confirmRestoreRevMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeConfirm of
    Just (DlgRestoreRevision revNo) -> Just revNo
    _                               -> Nothing

-- | 「ゴミ箱を空にする」確認ダイアログが開いているかを判定する。
isConfirmEmptyTrashOpen :: ClientState -> Bool
isConfirmEmptyTrashOpen = withWorkspaceOr False (\ ws -> ws.ui.activeConfirm == Just DlgEmptyTrash)

-- | 複数選択一括完全削除確認ダイアログが開いているかを判定する。
isConfirmBulkPermanentDeleteOpen :: ClientState -> Bool
isConfirmBulkPermanentDeleteOpen = withWorkspaceOr False (\ ws -> ws.ui.activeConfirm == Just DlgBulkPermanentDelete)

-- | 確認ダイアログが過去リビジョン復元確認かを判定する。
isConfirmRestoreRevision :: ConfirmDialog -> Bool
isConfirmRestoreRevision DlgRestoreRevision{} = True
isConfirmRestoreRevision _                    = False

-- | 確認ダイアログが未保存遷移確認かを判定する。
isConfirmPendingNav :: ConfirmDialog -> Bool
isConfirmPendingNav DlgPendingNav{} = True
isConfirmPendingNav _               = False

-- | 現在の確認ダイアログが述語に一致する場合のみ閉じる（他種別の確認ダイアログを誤消去しない）。
clearConfirmIf :: (ConfirmDialog -> Bool) -> ClientState -> ClientState
clearConfirmIf p = modifyWorkspace $ \ ws -> case ws.ui.activeConfirm of
    Just dlg | p dlg -> ws { ui = ws.ui { activeConfirm = Nothing } }
    _                -> ws

-- | 指定文書 ID 集合に対するゴミ箱移動／完全削除確認ダイアログが開いていれば閉じる。
clearConfirmForDocIds :: Bool -> Set DocumentId -> ClientState -> ClientState
clearConfirmForDocIds includePermanent dropIds = clearConfirmIf matchesDropId
  where
    matchesDropId :: ConfirmDialog -> Bool
    matchesDropId (DlgSoftDelete did)      = Set.member did dropIds
    matchesDropId (DlgPermanentDelete did) = includePermanent && Set.member did dropIds
    matchesDropId _                        = False

-- | 複数選択集合が空になった場合、一括完全削除確認ダイアログを閉じる。
clearBulkConfirmIfEmpty :: Set DocumentId -> ClientState -> ClientState
clearBulkConfirmIfEmpty nextSelected st
    | Set.null nextSelected = clearConfirmIf (== DlgBulkPermanentDelete) st
    | otherwise             = st

-- | 過去リビジョン削除モーダルの起動元 (閉鎖・完了時の戻り先制御に用いる、M93)。
data PruneRevisionsSource
    = PruneFromHistory
      -- ^ リビジョン履歴パネルから起動 (閉鎖時は通常のワークスペースへ戻る)
    | PruneFromAccountSettings
      -- ^ 設定モーダル「アカウント・同期」タブの文書別ストレージ使用量内訳から起動 (閉鎖・完了後に設定タブへ戻る)
    deriving (Eq)

-- | 過去リビジョン削除モーダルで選択中の削除基準 (M93)。
data PruneRevisionsMode
    = PruneModeKeepLatest !Int
      -- ^ 直近 N 版を残してそれ以前を削除する
    | PruneModeBeforeRevision !RevisionNumber
      -- ^ 指定リビジョン番号より古い版を削除する
    deriving (Eq)

-- | 過去リビジョン削除モーダルの一時状態 (M93)。
data PruneRevisionsModalState = PruneRevisionsModalState
    { docId           :: !DocumentId
      -- ^ 対象文書 ID
    , docTitle        :: !Text
      -- ^ 表示用の対象文書タイトル
    , currentRev      :: !RevisionNumber
      -- ^ 起動時点の最新リビジョン番号 (楽観ロック @base_revision@ に使用)
    , source          :: !PruneRevisionsSource
      -- ^ 起動元 (戻り先制御用)
    , mode            :: !PruneRevisionsMode
      -- ^ 選択中の削除基準
    , customKeepInput :: !Text
      -- ^ カスタム保持件数入力欄の値
    , inputError      :: !(Maybe Text)
      -- ^ カスタム保持件数のクライアント側入力エラー
    , previewSeq      :: !(ReqSeq RevisionPruneTag)
      -- ^ 見積もり (@dry_run@) リクエスト世代番号
    , preview         :: !(AsyncData Text PruneRevisionsResponse)
      -- ^ @dry_run = true@ の削除見積もり取得状態
    , isExecuting     :: !Bool
      -- ^ 本削除リクエスト送信中フラグ
    , executeError    :: !(Maybe Text)
      -- ^ 本削除失敗時のエラーメッセージ
    } deriving (Eq)

-- | 排他的なモーダルダイアログの種類 (M79 RF-CLH-03)。
-- 12 種の排他モーダルを単一直和型へ統合し、
-- 同時オープン不整合と閉鎖時の一時ペイロード残留を構造的に防止する。
data ActiveModal
    = ModalSettings !SettingsTab
      -- ^ 統合設定モーダル（表示・執筆／拡張機能／ショートカット／アカウント・同期／アプリ情報）
    | ModalBackupZip
      -- ^ JSON / ZIP バックアップ復元およびフォルダ階層 ZIP 一括出力モーダル
    | ModalDiffBeforeSave
      -- ^ 保存前差分確認モーダル
    | ModalMacroManager
      -- ^ キーボードマクロ管理・繰返再生モーダル
    | ModalConflictMerge !ConflictMergeState
      -- ^ 競合解決用 3-way マージモーダル
    | ModalCommandPalette
      -- ^ 統合コマンドパレット／クイックスイッチャーモーダル
    | ModalExport
      -- ^ 形式変換エクスポートモーダル
    | ModalTemplate
      -- ^ 文書テンプレート選択・管理モーダル
    | ModalShare
      -- ^ 読み取り専用公開リンク共有管理モーダル
    | ModalDraftCenter
      -- ^ 未同期・退避ドラフトセンターモーダル
    | ModalExtensionParamPrompt !ExtensionParamPromptState
      -- ^ 拡張コマンド対話パラメータ入力モーダル
    | ModalPruneRevisions !PruneRevisionsModalState
      -- ^ 過去リビジョン削除モーダル (M93)
    deriving (Eq)

-- | 統合設定モーダルが開いていれば現在アクティブなタブを取り出す。
settingsModalTabMaybe :: ClientState -> Maybe SettingsTab
settingsModalTabMaybe st = case st.session of
    SessionWorkspace _ ws          -> case ws.ui.activeModal of
        Just (ModalSettings tab) -> Just tab
        _                        -> Nothing
    SessionUnauthenticated _ mTab _ -> mTab
    SessionPublicShare _ _ mTab     -> mTab
    SessionBooting                  -> Nothing

-- | 統合設定モーダルを指定タブで開く（ワークスペース・未認証・公開共有のすべてに対応）。
openSettingsModalTab :: SettingsTab -> ClientState -> ClientState
openSettingsModalTab tab st = case st.session of
    SessionWorkspace m ws -> st
        { session = SessionWorkspace m ws
            { ui = ws.ui
                { activeModal = Just (ModalSettings tab)
                , activeMenu  = Nothing
                }
            }
        }
    SessionUnauthenticated form _ _ ->
        st { session = SessionUnauthenticated form (Just tab) False }
    SessionPublicShare pv prior _ ->
        st { session = SessionPublicShare pv prior (Just tab) }
    SessionBooting -> st

-- | 3-way マージモーダルが開いていればその状態を取り出す。
conflictMergeMaybe :: ClientState -> Maybe ConflictMergeState
conflictMergeMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeModal of
    Just (ModalConflictMerge ms) -> Just ms
    _                            -> Nothing

-- | 拡張コマンド対話パラメータ入力モーダルが開いていればその状態を取り出す。
extParamPromptMaybe :: ClientState -> Maybe ExtensionParamPromptState
extParamPromptMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeModal of
    Just (ModalExtensionParamPrompt pr) -> Just pr
    _                                   -> Nothing

-- | 過去リビジョン削除モーダルが開いていればその状態を取り出す (M93)。
pruneRevisionsModalMaybe :: ClientState -> Maybe PruneRevisionsModalState
pruneRevisionsModalMaybe = withWorkspaceOr Nothing $ \ ws -> case ws.ui.activeModal of
    Just (ModalPruneRevisions ps) -> Just ps
    _                             -> Nothing

-- | バックアップ復元・ZIP 出力モーダルが開いているかを判定する。
isBackupModalOpen :: ClientState -> Bool
isBackupModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalBackupZip)

-- | 保存前差分確認モーダルが開いているかを判定する。
isDiffModalOpen :: ClientState -> Bool
isDiffModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalDiffBeforeSave)

-- | マクロ管理モーダルが開いているかを判定する。
isMacroManagerModalOpen :: ClientState -> Bool
isMacroManagerModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalMacroManager)

-- | コマンドパレット／クイックスイッチャーが開いているかを判定する。
isCommandPaletteOpen :: ClientState -> Bool
isCommandPaletteOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalCommandPalette)

-- | 形式変換エクスポートモーダルが開いているかを判定する。
isExportModalOpen :: ClientState -> Bool
isExportModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalExport)

-- | 文書テンプレートモーダルが開いているかを判定する。
isTemplateModalOpen :: ClientState -> Bool
isTemplateModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalTemplate)

-- | 公開共有管理モーダルが開いているかを判定する。
isShareModalOpen :: ClientState -> Bool
isShareModalOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalShare)

-- | ドラフトセンターモーダルが開いているかを判定する。
isDraftCenterOpen :: ClientState -> Bool
isDraftCenterOpen = withWorkspaceOr False (\ ws -> ws.ui.activeModal == Just ModalDraftCenter)

-- | 背景ショートカットを抑止すべきブロッキングモーダルかを判定する。
-- コマンドパレットおよびエクスポートモーダルは既存の 'hasBlockingModalOpen' 契約に合わせ非ブロッキングとする。
isBlockingActiveModal :: ActiveModal -> Bool
isBlockingActiveModal ModalCommandPalette = False
isBlockingActiveModal ModalExport         = False
isBlockingActiveModal _                   = True

-- | モーダルが統合設定モーダルかを判定する。
isSettingsModal :: ActiveModal -> Bool
isSettingsModal ModalSettings{} = True
isSettingsModal _               = False

-- | モーダルが 3-way マージモーダルかを判定する。
isConflictMergeModal :: ActiveModal -> Bool
isConflictMergeModal ModalConflictMerge{} = True
isConflictMergeModal _                    = False

-- | モーダルが拡張コマンド対話パラメータ入力モーダルかを判定する。
isExtParamPromptModal :: ActiveModal -> Bool
isExtParamPromptModal ModalExtensionParamPrompt{} = True
isExtParamPromptModal _                           = False

-- | 現在のモーダルが述語に一致する場合のみ閉じる（別モーダルを誤消去しない）。
closeModalIf :: (ActiveModal -> Bool) -> ClientState -> ClientState
closeModalIf p st = case st.session of
    SessionWorkspace m ws -> case ws.ui.activeModal of
        Just modal | p modal -> st { session = SessionWorkspace m ws { ui = ws.ui { activeModal = Nothing } } }
        _                    -> st
    SessionUnauthenticated form (Just tab) menuOpen
        | p (ModalSettings tab) -> st { session = SessionUnauthenticated form Nothing menuOpen }
    SessionPublicShare pv prior (Just tab)
        | p (ModalSettings tab) -> st { session = SessionPublicShare pv prior Nothing }
    _ -> st

-- | 保存前差分確認モーダルを閉じ、キャッシュ済み差分を解放する。
closeDiffBeforeSaveModal :: ClientState -> ClientState
closeDiffBeforeSaveModal = modifyWorkspace $ \ ws -> ws
    { ui       = ws.ui
        { activeModal = if ws.ui.activeModal == Just ModalDiffBeforeSave then Nothing else ws.ui.activeModal
        }
    , transfer = ws.transfer { diffBeforeSave = closeDiffBeforeSaveState ws.transfer.diffBeforeSave }
    }

-- | 公開共有管理モーダルを閉じ、世代番号を進めてモーダル内状態を初期化する。
closeDocumentShareModal :: ClientState -> ClientState
closeDocumentShareModal = modifyWorkspace $ \ ws -> ws
    { ui       = ws.ui { activeModal = if ws.ui.activeModal == Just ModalShare then Nothing else ws.ui.activeModal }
    , transfer = ws.transfer { shareModal = resetDocumentShareModalState ws.transfer.shareModal }
    }

-- | 3-way マージモーダルが開いている場合のみ内部状態を更新する。
mapConflictMergeModal :: (ConflictMergeState -> ConflictMergeState) -> ClientState -> ClientState
mapConflictMergeModal f = modifyWorkspace $ \ ws -> case ws.ui.activeModal of
    Just (ModalConflictMerge ms) -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (f ms)) } }
    _                            -> ws

-- | 拡張コマンド対話パラメータ入力モーダルが開いている場合のみ内部状態を更新する。
mapExtParamPromptModal :: (ExtensionParamPromptState -> ExtensionParamPromptState) -> ClientState -> ClientState
mapExtParamPromptModal f = modifyWorkspace $ \ ws -> case ws.ui.activeModal of
    Just (ModalExtensionParamPrompt pr) -> ws { ui = ws.ui { activeModal = Just (ModalExtensionParamPrompt (f pr)) } }
    _                                   -> ws

-- | 過去リビジョン削除モーダルが開いている場合のみ内部状態を更新する (M93)。
mapPruneRevisionsModal :: (PruneRevisionsModalState -> PruneRevisionsModalState) -> ClientState -> ClientState
mapPruneRevisionsModal f = modifyWorkspace $ \ ws -> case ws.ui.activeModal of
    Just (ModalPruneRevisions ps) -> ws { ui = ws.ui { activeModal = Just (ModalPruneRevisions (f ps)) } }
    _                             -> ws

-- | 選択中文書と編集中ドラフト・ダーティ状態・Undo/Redo・統計を一体化する状態レコード (M79 RF-CLH-04)。
-- 'WorkspaceState.activeEditor' を @Maybe ActiveEditor@ とすることで、
-- 「文書未選択なのにダーティ／Undo 可能」といった矛盾状態をコンパイル時に排除する。
data ActiveEditor = ActiveEditor
    { selectedDoc          :: !Document
      -- ^ 現在開いている保存済み文書スナップショット
    , draft                :: !EditorDraft
      -- ^ 現在編集中のドラフト内容
    , bodyDirty            :: !Bool
      -- ^ 選択文書の本文と @draft.body@ に差分があるか (増分管理キャッシュ)
    , metaDirty            :: !Bool
      -- ^ 選択文書のメタデータと @draft@ のタイトル/形式/フォルダ/タグに差分があるか (増分管理キャッシュ)
    , hasPendingEditorBody :: !Bool
      -- ^ CodeMirror 6 側でデバウンス待ちの未同期本文変更があるか
    , editorStats          :: !EditorStats
      -- ^ エディタの行数・文字数・カーソル位置
    , canUndo              :: !Bool
      -- ^ エディタで Undo 可能か
    , canRedo              :: !Bool
      -- ^ エディタで Redo 可能か
    } deriving (Eq)

-- | 指定文書・ドラフト・統計からクリーン状態（非ダーティ・Undo/Redo 不可）の 'ActiveEditor' を構築する。
mkActiveEditor :: Document -> EditorDraft -> EditorStats -> ActiveEditor
mkActiveEditor doc dr stats = ActiveEditor
    { selectedDoc          = doc
    , draft                = dr
    , bodyDirty            = False
    , metaDirty            = False
    , hasPendingEditorBody = False
    , editorStats          = stats
    , canUndo              = False
    , canRedo              = False
    }

-- | 現在開いている保存済み文書を取り出す。
selectedDocumentMaybe :: ClientState -> Maybe Document
selectedDocumentMaybe = withWorkspaceOr Nothing (\ ws -> fmap (.selectedDoc) ws.editor.activeEditor)

-- | 現在開いている保存済み文書の ID を取り出す。
selectedDocId :: ClientState -> Maybe DocumentId
selectedDocId = withWorkspaceOr Nothing (\ ws -> fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor)

-- | 現在編集中のドラフトを取り出す（文書未選択またはワークスペース外では空ドラフト）。
activeDraftOrEmpty :: ClientState -> EditorDraft
activeDraftOrEmpty = withWorkspaceOr emptyEditorDraft (\ ws -> maybe emptyEditorDraft (.draft) ws.editor.activeEditor)

-- | 現在のエディタ統計を取り出す（文書未選択またはワークスペース外では初期統計）。
activeEditorStatsOrEmpty :: ClientState -> EditorStats
activeEditorStatsOrEmpty = withWorkspaceOr emptyEditorStats (\ ws -> maybe emptyEditorStats (.editorStats) ws.editor.activeEditor)

-- | 選択中文書に本文ダーティ変更があるか判定する。
isActiveBodyDirty :: ClientState -> Bool
isActiveBodyDirty = withWorkspaceOr False (\ ws -> maybe False (.bodyDirty) ws.editor.activeEditor)

-- | 選択中文書にメタデータダーティ変更があるか判定する。
isActiveMetaDirty :: ClientState -> Bool
isActiveMetaDirty = withWorkspaceOr False (\ ws -> maybe False (.metaDirty) ws.editor.activeEditor)

-- | CodeMirror 6 側でデバウンス待ちの未同期本文変更があるか判定する。
hasPendingBody :: ClientState -> Bool
hasPendingBody = withWorkspaceOr False (\ ws -> maybe False (.hasPendingEditorBody) ws.editor.activeEditor)

-- | エディタで Undo 可能か判定する。
canEditorUndo :: ClientState -> Bool
canEditorUndo = withWorkspaceOr False (\ ws -> maybe False (.canUndo) ws.editor.activeEditor)

-- | エディタで Redo 可能か判定する。
canEditorRedo :: ClientState -> Bool
canEditorRedo = withWorkspaceOr False (\ ws -> maybe False (.canRedo) ws.editor.activeEditor)

-- | 文書選択中の場合のみ 'ActiveEditor' を更新する。
mapActiveEditor :: (ActiveEditor -> ActiveEditor) -> ClientState -> ClientState
mapActiveEditor f = modifyWorkspace (\ ws -> ws { editor = ws.editor { activeEditor = fmap f ws.editor.activeEditor } })

-- | 文書選択中の場合のみ編集中ドラフトを差し替える。
setActiveDraft :: EditorDraft -> ClientState -> ClientState
setActiveDraft dr = mapActiveEditor (\ ed -> ed { draft = dr })

-- | 端末・タブ単位で認証セッションを横断して保持する環境・診断・ルーティング状態 (M79 RF-CLH-02)。
data DeviceState = DeviceState
    { connectionStatus        :: !ConnectionStatus
      -- ^ API サーバの疎通状態
    , networkStatus           :: !NetworkStatus
      -- ^ ブラウザのネットワークオンライン / オフライン状態
    , authSessionSeq          :: !SessionSeq
      -- ^ 認証セッション世代番号 (ログアウト・401 失効・再ログイン時の古い非同期応答を完全に無視する)
    , noticeSeqCounter        :: !(ReqSeq NoticeTag)
      -- ^ 通知トースト発行ごとに単調増加する世代カウンタ (セッション横断で単調増加し旧タイマー誤消去を防ぐ)
    , tzOffsetMinutes         :: !Int
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , displaySettings         :: !DisplaySettings
      -- ^ テーマ・エディタ文字サイズの表示設定
    , guestDisplaySettings    :: !DisplaySettings
      -- ^ 未ログイン状態でのゲスト基準表示設定 (ログアウト・アカウント切替時の同期設定分離・復元用)
    , isNarrowViewport        :: !Bool
      -- ^ モバイル狭幅 (@max-width: 899px@) か (@ModeSplit@ フォールバック・手動コンパクト判定用)
    , isCompactViewport       :: !Bool
      -- ^ 小型スマートフォン幅 (@max-width: 600px@) か (拡張クイックバー自動折りたたみ判定用)
    , hasCoarsePointer        :: !Bool
      -- ^ 主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) か
    , hasExternalKeyboard     :: !Bool
      -- ^ 狭幅タッチ端末等で外付けキーボード利用が検出または明示有効化されているか (M69 Phase 3)
    , browserLocale           :: !ResolvedLocale
      -- ^ 起動時にブラウザの優先言語設定から検出したロケール ('LocaleAuto' 解決用; M70 Phase 3)
    , shortcutPlatform        :: !ShortcutPlatform
      -- ^ 実行環境のショートカット表記プラットフォーム (@PlatformStandard@ / @PlatformMac@)
    , registrationEnabled     :: !Bool
      -- ^ サーバの @GET /api/health@ が報告する新規登録可否フラグ (既定 'True')
    , routing                 :: !RoutingState
      -- ^ URL ディープリンク・History API 同期・アプリベースパスのルーティング状態
    , bridgeSync              :: !BridgeSyncState
      -- ^ ブラウザ側 JSFFI ブリッジとの重複送信抑止用直近同期スナップショット群
    , extensionCatalog        :: ![ExtensionCatalogEntry]
      -- ^ 結線層から登録された不変の同梱拡張カタログ (メタデータ＋コマンド一覧)
    , localDocSeq             :: !Int
      -- ^ オフライン新規文書作成時のローカル仮 ID 生成用単調増加連番
    , editorSyncVersion       :: !Int
      -- ^ CodeMirror 6 へ外部変更を同期するたびにインクリメントされるバージョン番号
    , lastError               :: !(Maybe Text)
      -- ^ 直近発生したユーザー向けエラーメッセージ
    , statusNotice            :: !(Maybe StatusNotice)
      -- ^ フローティング・トーストとして表示中の通知 (自動消去またはスティッキー)
    , versionInfo             :: !VersionInfoModalState
      -- ^ バージョン情報・Service Worker 稼働状態モーダルの状態
    , exportOptions           :: !ExportConversionOptions
      -- ^ 形式変換エクスポートモーダルで選択中の出力オプション (端末ローカル設定連動)
    , viewportNarrowResolved  :: !Bool
      -- ^ 初回の 'ViewportNarrowChanged' が到着済みか ('Initialize' 時のみ @False@、純粋ビューテスト互換のため既定 @True@)
    , displaySettingsResolved :: !Bool
      -- ^ 初回の 'ClientPreferencesLoaded' が到着済みか (PC サイドバー折りたたみ状態の確定待ち)
    , healthFetched           :: !Bool
      -- ^ アプリ実行中に @GET /api/health@ の成功応答を 1 回以上受信済みか (未認証遷移時の @registrationEnabled@ 取得制御用)
    , pwaStandaloneMode       :: !Bool
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) で起動しているか (M73 Phase 2)
    , wasPageDiscarded        :: !Bool
      -- ^ Page Lifecycle API の @document.wasDiscarded@ によりメモリ破棄後の復帰起動か (M83 P-SYNC-04 / P-BOOT-03)
    , storagePersistRequested :: !Bool
      -- ^ 現ページセッション内で @navigator.storage.persist()@ の静粛確認を要求済みか (M85 P-SYNC-05)
    , pwaRestoreDocId         :: !(Maybe DocumentId)
      -- ^ PWA スタンドアロンモードでルート (@/@) 起動した際に復元対象として読み取った前回閲覧文書 ID
    , bootSessionUi           :: !(Maybe SessionUiSnapshot)
      -- ^ 起動時に @sessionStorage@ から読み取った一時 UI 継続スナップショット (M85 P-STATE-03 / P-STATE-04 / P-STATE-05)
    , resetCounters           :: !SessionResetCounters
      -- ^ セッション横断で単調増加を維持する非 @authSessionSeq@ ガード世代カウンタ群
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 文書一覧・フィルタ・ページネーション・作成／取込状態 (M84 Phase 1)。
data WsListState = WsListState
    { filterState                  :: !FilterState
      -- ^ 文書一覧のフィルタ・検索状態
    , documentSummaries            :: ![DocumentSummary]
      -- ^ 取得済みの文書サマリ一覧
    , totalDocuments               :: !Int
      -- ^ サーバ側の総一致文書件数
    , documentsNextCursor          :: !(Maybe ListCursor)
      -- ^ サーバ文書一覧ページネーションの次ページ用不透明カーソル (最終ページ・オフライン時は 'Nothing')
    , listRequestSeq               :: !(ReqSeq DocsListTag)
      -- ^ 文書一覧取得リクエストの世代番号 (古い非同期応答の破棄に使用)
    , listSearchDebounceSeq        :: !(ReqSeq ListSearchDebounceTag)
      -- ^ サイドバー検索入力デバウンスの世代番号 (古い遅延タイマ発火の破棄に使用)
    , isLoadingDocuments           :: !Bool
      -- ^ 文書一覧読み込み中フラグ
    , isLoadingMoreDocuments       :: !Bool
      -- ^ 文書一覧の次ページ追加読み込み中フラグ
    , isCreatingDocument           :: !Bool
      -- ^ 新規文書作成中フラグ
    , isImportingDocument          :: !Bool
      -- ^ ローカルファイルインポート中フラグ
    , pendingListReloadAfterCreate :: !Bool
      -- ^ ゴミ箱タブからの新規作成完了後に稼働中一覧を再取得するフラグ (POST/GET レース防止)
    , pendingListReloadAfterImport :: !Bool
      -- ^ ゴミ箱タブからのインポート完了後に稼働中一覧を再取得するフラグ
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: タグ・フォルダ・ピン留め・複製・一括操作・保存済み検索状態 (M84 Phase 1)。
data WsOrganizeState = WsOrganizeState
    { availableTags               :: ![Tag]
      -- ^ サーバから取得した既存タグ一覧
    , availableTagCounts          :: !(Map Tag Int)
      -- ^ 各タグの所属文書件数マップ (M66)
    , availableFolders            :: ![FolderPath]
      -- ^ サーバから取得した既存フォルダ一覧
    , folderCountsResponse        :: !FolderListResponse
      -- ^ フォルダ階層ツリー表示用のフォルダ別件数・ルート未分類件数・合計件数
    , bulkOrganize                :: !BulkOrganizeState
      -- ^ 複数選択一括操作・フォルダ管理・タグ管理の UI 状態 (M66)
    , collapsedFolders            :: !(Set FolderPath)
      -- ^ サイドバーのフォルダ階層ツリーで折りたたまれている親フォルダパス集合
    , pinningDocIds               :: !(Set DocumentId)
      -- ^ 現在 @PUT /api/documents/{id}/pin@ またはオフラインピン読込中の文書 ID 集合 (連打防止)
    , duplicatingDocId            :: !(Maybe DocumentId)
      -- ^ 現在複製処理中の元文書 ID (二重送信防止)
    , listFiltersExpandedOverride :: !(Maybe Bool)
      -- ^ 文書一覧サイドバーの詳細フィルタ＆フォルダ階層ツリー展開状態のセッション内上書き
    , savedSearch                 :: !SavedSearchState
      -- ^ サイドバー横断検索のスニペット・ジャンプ保留および保存済み検索（スマートビュー）状態 (M65)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: アクティブ文書・表示モード・保存／読込・プレビュー／アウトライン／統計／検索状態 (M84 Phase 1)。
data WsEditorState = WsEditorState
    { mobilePane              :: !MobilePane
      -- ^ モバイル画面での現在表示ペイン
    , editorViewMode          :: !EditorViewMode
      -- ^ 編集 / 分割 / プレビューの表示モード
    , splitFallbackSuppressed :: !Bool
      -- ^ 狭幅ビューポートへの縮小・狭幅オープンにより 'ModeSplit' が一時的に 'ModeEdit' へフォールバック中か (広幅復帰時の再復元用)
    , openingDocumentId       :: !(Maybe DocumentId)
      -- ^ 現在 GET 中の文書 ID (レース時の古い応答を無視するためのガード)
    , selectedRefreshSeq      :: !(ReqSeq DocRefreshTag)
      -- ^ 選択中文書の最新化 GET リクエスト世代番号 (同一文書再オープン・手動更新時の古い応答破棄用)
    , autoOpeningDraftId      :: !(Maybe DocumentId)
      -- ^ 起動時の自動ドラフト復元で GET 中の文書 ID
    , activeSave              :: !(Maybe ActiveSaveOp)
      -- ^ 現在進行中の文書保存リクエストコンテキスト (送信ドラフト・ベース文書・リビジョンメタデータ, M79 RF-CLH-04)
    , mutatingDocumentId      :: !(Maybe DocumentId)
      -- ^ 現在ゴミ箱移動・復元・完全削除中の文書 ID
    , restoringRevisionDoc    :: !(Maybe DocumentId)
      -- ^ 現在過去リビジョン復元中の文書 ID (パネル開閉・文書切替を跨いで二重送信と競合を防止)
    , activeEditor            :: !(Maybe ActiveEditor)
      -- ^ 現在開いている文書と編集ドラフト・ダーティ状態・Undo/Redo・統計の一体状態 (M79 RF-CLH-04)
    , previewCache            :: !PreviewCacheState
      -- ^ Markdown／プレーンテキストプレビューのデバウンス・メモ化キャッシュ状態
    , outline                 :: !OutlineState
      -- ^ ライブアウトラインパネルの開閉および見出しキャッシュ状態
    , writingStats            :: !WritingStatsState
      -- ^ 執筆統計ポップオーバー・文書別目標文字数・遅延メモ化キャッシュ状態
    , searchPanel             :: !SearchPanelState
      -- ^ エディタ内検索・置換パネルの状態
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 未保存ドラフト・ドラフトセンター・バックリンク状態 (M84 Phase 1)。
data WsDraftState = WsDraftState
    { storedDrafts       :: !(Map DocumentId StoredDraft)
      -- ^ IndexedDB に退避されている現在ログイン中ユーザーの未保存ドラフト (文書 ID キー)
    , draftSyncState     :: !DraftSyncState
      -- ^ 現在編集中文書のローカルドラフト退避ステータス
    , restoredDraftDocId :: !(Maybe DocumentId)
      -- ^ 未保存ドラフト復元バナーを表示中の対象文書 ID
    , staleDraftPrompt   :: !(Maybe StoredDraft)
      -- ^ サーバ側更新済みまたはゴミ箱内文書に残存する未適用ドラフト
    , orphanedDrafts     :: !(Map DocumentId StoredDraft)
      -- ^ サーバ側で 404 だった未保存ドラフト一覧 (複数件を個別に新規文書として救出可能)
    , draftsLoading      :: !Bool
      -- ^ 起動時の IndexedDB ドラフト一覧読み込み (@DraftsLoaded@) 完了待ちか
    , draftCenter        :: !DraftCenterState
      -- ^ ドラフトセンターモーダルおよびオプトインのアイドル自動保存世代管理状態 (M68 Phase 2)
    , backlinksState     :: !BacklinksState
      -- ^ 現在選択中ドキュメントのバックリンク一覧取得・表示状態 (M67 Phase 3)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: オフライン文書キャッシュ・文書別表示モード記憶状態 (M84 Phase 1)。
data WsCacheState = WsCacheState
    { cachedDocLru          :: !(LruCache DocumentId CachedDocument)
      -- ^ メモリ上に LRU 上限付きでキャッシュされている現在ログイン中ユーザーの本文付き文書 (M79 RF-CLH-04)
    , cachedDocSummaries    :: !(Map DocumentId CachedDocumentSummary)
      -- ^ 起動時に IndexedDB から読み込んだ本文抜きの軽量キャッシュメタデータ一覧 (32-bit Wasm メモリ最適化用)
    , isServingOfflineCache :: !Bool
      -- ^ 現在の文書一覧がオフラインキャッシュから表示されているか
    , offlineStoreLoading   :: !Bool
      -- ^ 起動時の IndexedDB オフラインストア読み込み (@OfflineSummariesLoaded@) 完了待ちか
    , docViewModesLoading   :: !Bool
      -- ^ 起動時の IndexedDB 文書別表示モード一覧読み込み (@DocViewModesLoaded@) 完了待ちか
    , docViewModes          :: !(Map DocumentId EditorViewMode)
      -- ^ 現在ログイン中ユーザーの文書別 Markdown 表示モード記憶キャッシュ (端末内 IndexedDB ローカル保存・サーバ非同期)
    , viewModeTouchedDocIds :: !(Set DocumentId)
      -- ^ 現セッション内でユーザーが明示的に表示モードを切り替えた文書 ID 集合 (@DocViewModesLoaded@ 遅延到着時の上書き防止)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 未同期保存キュー・競合・バックグラウンド同期・オフライン書込保護状態 (M84 Phase 1)。
data WsSyncState = WsSyncState
    { pendingSaves             :: !(Map DocumentId PendingSyncSave)
      -- ^ オフライン中に保存された現在ログイン中ユーザーの未同期保存キュー (文書 ID キー)
    , syncConflicts            :: !(Map DocumentId SyncConflict)
      -- ^ 409 競合等でサーバを上書きせず安全退避されたローカル変更 (文書 ID キー)
    , syncingDocId             :: !(Maybe DocumentId)
      -- ^ 現在バックグラウンド同期 PUT/POST 実行中の文書 ID
    , syncingItem              :: !(Maybe PendingSyncSave)
      -- ^ 現在バックグラウンド同期中のスナップショット (同期完了時に後続保存を誤削除しないため保持)
    , syncSkippedDocIds        :: !(Set DocumentId)
      -- ^ 現在の同期パス内で一時エラー (5xx 等) となった文書 ID (Head-of-line blocking 回避用)
    , syncRetryAttempt         :: !Int
      -- ^ 一時通信エラー／5xx／429 に対する指数バックオフ自動再試行の現在回数 (0 = 未予約)
    , syncRetrySeq             :: !(ReqSeq SyncRetryTag)
      -- ^ 自動再試行タイマーおよび再接続プローブの世代番号 (古い遅延応答の破棄用)
    , syncLockState            :: !SyncLockState
      -- ^ クロス・タブ排他同期ロック (@navigator.locks@ / リース) の排他状態機械 (M79 RF-CLH-04)
    , pendingOfflineWrites     :: !Int
      -- ^ 完了待ちの重要 IndexedDB 書き込み件数 (@beforeunload@ 早期解除防止用)
    , failedOfflineWriteDocIds :: !(Set DocumentId)
      -- ^ 重要 IndexedDB 書き込み失敗が未解消の文書 ID 集合 (文書単位で離脱保護を維持)
    , pendingSaveRollbacks     :: !(Map DocumentId (Document, Maybe PendingSyncSave))
      -- ^ オフライン保存の IndexedDB 書き込み失敗時に保存前状態へロールバックするためのスナップショット
    , conflictWriteRollbacks   :: !(Map DocumentId (Maybe PendingSyncSave, Maybe SyncConflict))
      -- ^ 競合退避の IndexedDB 書き込み失敗時に保存前状態へロールバックするためのスナップショット
    , mergeRequestSeq          :: !(ReqSeq MergeTag)
      -- ^ 3-way マージ読み込みリクエストの世代番号
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 文書別カーソル・スクロール位置キャッシュおよび同期状態 (M84 Phase 1)。
data WsCursorState = WsCursorState
    { cursorPositionsLoading  :: !Bool
      -- ^ 起動時の IndexedDB カーソル・スクロール位置一覧読み込み (@CursorPositionsLoaded@) 完了待ちか
    , cursorPositions         :: !(Map DocumentId DocumentCursorPosition)
      -- ^ 現在ログイン中ユーザーの文書別カーソル・スクロール位置キャッシュ (文書 ID キー)
    , dirtyCursorDocIds       :: !(Set DocumentId)
      -- ^ サーバ未送信のカーソル・スクロール位置変更がある文書 ID 集合 (バッチ同期用)
    , cursorPushInFlight      :: !Bool
      -- ^ @PUT /api/auth/preferences/cursors@ バッチ送信実行中フラグ (二重送信抑止)
    , cursorTouchedInSession  :: !(Set DocumentId)
      -- ^ 現セッション内でユーザーが明示的にカーソル移動した文書 ID (遅延サーバ応答による巻き戻し防止)
    , cursorNeedsStamp        :: !(Set DocumentId)
      -- ^ 移動日時未添付イベントにより 'CursorPositionTimestamped' 待機中の文書 ID 集合
    , cursorPendingServerResp :: !(Maybe CursorPositionsResponse)
      -- ^ 'CursorPositionsLoaded' 完了前に先行到着した 'ServerCursorPositionsLoaded' の保留応答 (IndexedDB 上書きレース防止)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 認証補助フラグ・排他モーダル／確認／メニュー・インスペクタ・Zen 状態 (M84 Phase 1)。
data WsUiState = WsUiState
    { isLoggingOut              :: !Bool
      -- ^ ログアウト API 実行中フラグ
    , isRevalidatingAuth        :: !Bool
      -- ^ オフラインキャッシュ認証からの @GET /api/auth/me@ 再認証実行中フラグ (二重送信防止)
    , isCheckingVisibilityAuth  :: !Bool
      -- ^ タブフォアグラウンド復帰時 (@visibilitychange: visible@) の認証整合チェック実行中フラグ (二重送信防止)
    , lastHiddenAt              :: !(Maybe UTCTime)
      -- ^ 直近のタブ非表示 (@TabBecameHidden@) 時刻 (短時間離脱クールダウン判定用, M85 P-SYNC-02)
    , pendingHiddenTimestamp    :: !Bool
      -- ^ @TabBecameHidden@ 発生から非同期時刻記録完了までの同一ティック内離脱フラグ (M85 P-SYNC-02)
    , activeModal               :: !(Maybe ActiveModal)
      -- ^ 現在表示中の排他モーダルダイアログ (M79 RF-CLH-03)
    , activeConfirm             :: !(Maybe ConfirmDialog)
      -- ^ 現在表示中の排他二段階確認ダイアログ (M79 RF-CLH-03)
    , activeMenu                :: !(Maybe ActiveMenu)
      -- ^ 現在展開中の排他メニュー／ポップオーバー (M79 RF-CLH-03)
    , inspectorTab              :: !(Maybe InspectorTab)
      -- ^ 共通文書インスペクタ（アウトライン／整理・バックリンク／校正診断）の現在アクティブタブ ('Nothing' で閉鎖、M78 RF-UI-03)
    , lastInspectorTab          :: !InspectorTab
      -- ^ インスペクタ再オープン時に復元する直近タブ
    , zenModeActive             :: !Bool
      -- ^ 集中（Zen）モード（ヘッダ・サイドバー・ツールバー・ステータスバー非表示）が有効か
    , pendingNavAfterSave       :: !(Maybe (DocumentId, PendingNavigation))
      -- ^ 「保存して移動」選択後、対象文書の保存完了時に実行する遷移先
    , pendingImportDiscardDocId :: !(Maybe DocumentId)
      -- ^ 未保存確認モーダルでインポート続行を選んだ際に、実際のインポート成功時のみ破棄する旧文書 ID
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: リビジョン履歴・拡張・パレット・ショートカット・マクロ・テンプレート状態 (M84 Phase 1)。
data WsToolsState = WsToolsState
    { revisionHistory        :: !RevisionHistoryState
      -- ^ 過去リビジョン履歴閲覧・復元パネルの状態
    , extRuntime             :: !ExtensionRuntimeState
      -- ^ 拡張機能有効化／クイックバー設定・保存前フック・校正診断ランタイム状態 (M5 / M69)
    , quickPalette           :: !QuickPaletteState
      -- ^ 統合コマンドパレット・文書クイックスイッチャーおよび MRU 履歴状態 (M50 / M65)
    , customShortcuts        :: !CustomShortcutMap
      -- ^ ユーザー別のカスタムショートカット設定マップ (標準 38 操作 + 拡張コマンド)
    , macroStore             :: !MacroStore
      -- ^ ユーザー別のキーボードマクロ複数スロット・直前再生設定
    , macroUiState           :: !MacroUiState
      -- ^ キーボードマクロ録画・再生・モーダルの実行時状態
    , shortcutEditor         :: !ShortcutEditorState
      -- ^ ショートカット一覧モーダル内のカスタマイズ編集・キー録音状態
    , shortcutsTransferError :: !(Maybe Text)
      -- ^ ショートカット定義 JSON エクスポート／インポート時のエラー文言 (モバイルタッチ端末でも表示維持)
    , templates              :: ![DocumentTemplate]
      -- ^ ユーザーの文書テンプレート一覧 (サーバ正本＋IndexedDB オフラインキャッシュ, M66 Phase 3)
    , templateModal          :: !TemplateModalState
      -- ^ 文書テンプレート選択・作成・編集モーダルの UI 状態 (M66 Phase 3)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: 一括エクスポート／ゴミ箱・バックアップ／ZIP・複数取込・差分・共有モーダル状態 (M84 Phase 1)。
data WsTransferState = WsTransferState
    { bulkExport             :: !BulkExportState
      -- ^ 全文書 JSON 一括エクスポートの進捗・ストリーミングハンドル・オプション状態
    , bulkTrash              :: !BulkTrashState
      -- ^ ゴミ箱一括操作および削除確認モーダルの状態
    , activeBatchJob         :: !(Maybe ActiveBatchJob)
      -- ^ 進行中の排他非同期バッチジョブ継続状態 (一括出力・ZIP 出力・復元・複数取込・ゴミ箱一括操作, M79 RF-CLH-05)
    , backupZip              :: !BackupZipModalState
      -- ^ JSON / ZIP バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダルの状態
    , importParseFrontmatter :: !Bool
      -- ^ 通常 @.md@ インポート時に先頭 YAML Frontmatter をメタデータ復元するオプトイン設定 (既定 'False')
    , multiImport            :: !MultiImportState
      -- ^ 複数ファイル逐次インポートの進捗・セッションハンドル・中断管理状態
    , diffViewMode           :: !DiffDisplayMode
      -- ^ 差分表示の希望レイアウトモード (Unified / Side-by-Side)
    , diffBeforeSave         :: !DiffBeforeSaveState
      -- ^ 保存前差分確認モーダルの状態
    , shareModal             :: !DocumentShareModalState
      -- ^ 読み取り専用公開リンク共有管理モーダルの UI 状態 (M71 Phase 3)
    } deriving (Eq)

-- | 'WorkspaceState' サブレコード: マルチ端末設定同期・アカウント設定・ゴミ箱保持・遅延ロード・View キャッシュ状態 (M84 Phase 1)。
data WsAccountState = WsAccountState
    { prefsSync          :: !PrefsSyncState
      -- ^ マルチ端末ユーザー設定同期 (M54) の状態機械および 3-way マージ用ベースライン保持状態
    , accountSettings    :: !AccountSettingsState
      -- ^ アカウント設定モーダル (表示名・パスワード・ストレージ使用量・ゴミ箱保持期間・全端末セッション管理) の状態
    , trashRetentionDays :: !(Maybe Int)
      -- ^ 認証済みユーザーのゴミ箱自動期限削除保持日数 (サイドバーの残り日数バッジ表示用、M71 Phase 1)
    , trashNowUtc        :: !(Maybe UTCTime)
      -- ^ ゴミ箱残り日数表示の基準 UTC 時刻 (ストレージ使用量取得またはゴミ箱タブ遷移時に更新)
    , workspaceLoad      :: !WorkspaceLoadState
      -- ^ 文書ダイレクト起動時のオンデマンド遅延ロードおよびセッション固有初期化状態 (M73 Phase 1)
    , viewCache          :: !ViewCacheState
      -- ^ View 層ホットパスの統合メモ化キャッシュ状態 (M75 Phase 3 / RF-CLH-07)
    } deriving (Eq)

-- | 認証済みワークスペース固有のユーザーデータ・編集中状態・モーダル・オフラインキャッシュ群 (M79 RF-CLH-02)。
-- 'SessionWorkspace' の内側にのみ封じ込めることで、ログアウト／401 失効／別ユーザー切替／公開共有遷移時の
-- 旧ユーザーデータ残留を型レベルで不可能にする。
-- M84 Phase 1: 107 フィールドを 11 ドメインサブレコードへ分割し、単一フィールド更新時の 107 ワード全コピーを廃して
-- GHC Wasm バイナリサイズと GC 割当圧力を削減する。
data WorkspaceState = WorkspaceState
    { list        :: !WsListState
      -- ^ 文書一覧・フィルタ・ページネーション・作成／取込状態
    , organize    :: !WsOrganizeState
      -- ^ タグ・フォルダ・ピン留め・複製・一括操作・保存済み検索状態
    , editor      :: !WsEditorState
      -- ^ アクティブ文書・表示モード・保存／読込・プレビュー／アウトライン／統計／検索状態
    , drafts      :: !WsDraftState
      -- ^ 未保存ドラフト・ドラフトセンター・バックリンク状態
    , cache       :: !WsCacheState
      -- ^ オフライン文書キャッシュ・文書別表示モード記憶状態
    , sync        :: !WsSyncState
      -- ^ 未同期保存キュー・競合・バックグラウンド同期・オフライン書込保護状態
    , cursorState :: !WsCursorState
      -- ^ 文書別カーソル・スクロール位置キャッシュおよび同期状態
    , ui          :: !WsUiState
      -- ^ 認証補助フラグ・排他モーダル／確認／メニュー・インスペクタ・Zen 状態
    , tools       :: !WsToolsState
      -- ^ リビジョン履歴・拡張・パレット・ショートカット・マクロ・テンプレート状態
    , transfer    :: !WsTransferState
      -- ^ 一括エクスポート／ゴミ箱・バックアップ／ZIP・複数取込・差分・共有モーダル状態
    , account     :: !WsAccountState
      -- ^ マルチ端末設定同期・アカウント設定・ゴミ箱保持・遅延ロード・View キャッシュ状態
    } deriving (Eq)

-- | 画面・認証ライフサイクルの排他直和型 (M79 RF-CLH-02)。
data SessionState
    = SessionBooting
      -- ^ 起動時の認証確認 (@GET /api/auth/me@ / SWR プローブ) 待機中
    | SessionUnauthenticated !AuthFormState !(Maybe SettingsTab) !Bool
      -- ^ 未認証ログイン・新規登録画面 (フォーム状態, 任意の設定モーダルタブ, モバイルヘッダメニュー開閉)
    | SessionPublicShare !PublicShareViewState !PriorSessionAuth !(Maybe SettingsTab)
      -- ^ @/shared/<token>@ 公開共有閲覧画面 (公開共有状態, 遷移前認証スナップショット, 任意の設定モーダルタブ)
    | SessionWorkspace !WorkspaceAuthMode !WorkspaceState
      -- ^ 認証済みワークスペース画面 (オンライン／再検証中／オフライン／SWR 先行, ユーザー固有ワークスペース状態)
    deriving (Eq)

-- | クライアントコアの状態モデル (Miso Model, M79 RF-CLH-02)。
-- 端末・タブ横断の 'DeviceState' と、認証・公開共有・ワークスペースを排他分離する 'SessionState' の
-- 2 階層構成により、ログアウト・401 失効・アカウント切替時のユーザーデータ残留を型レベルで根絶する。
data ClientState = ClientState
    { device  :: !DeviceState
      -- ^ 端末設定・ビューポート・ルーティング・ロケール・ネットワーク・診断・トースト状態
    , session :: !SessionState
      -- ^ 認証確認中／未認証／公開共有／認証済みワークスペースの排他セッション状態
    } deriving (Eq)

-- | モバイル狭幅または粗ポインタ（タッチ主入力）環境など、メモリ破棄耐性を優先すべき端末かを判定する (M84 P-MEM-03)。
isLowMemoryDevice :: DeviceState -> Bool
isLowMemoryDevice d = d.isNarrowViewport || d.hasCoarsePointer

-- | 端末プロファイルに応じた本文付き 'CachedDocument' LRU キャッシュ上限件数を返す (M84 P-MEM-03)。
effectiveCachedDocCap :: DeviceState -> Int
effectiveCachedDocCap d
    | isLowMemoryDevice d = maxMobileInMemoryCachedDocs
    | otherwise           = maxInMemoryCachedDocs

-- | 指定した拡張カタログ・リセットカウンタ・ディープリンク有無・オフラインフラグ・
-- 文書 LRU キャッシュ上限件数（モバイル時は 'effectiveCachedDocCap'）からクリーンな新規 'WorkspaceState' を構築する。
freshWorkspaceState ::
       [ExtensionCatalogEntry]
    -> SessionResetCounters
    -> Bool
    -> Bool
    -> Int
    -> WorkspaceState
freshWorkspaceState catalog counters hasPendingDeepLink isOfflineCache docCacheCap = WorkspaceState
    { list        = WsListState
        { filterState                  = defaultFilterState
        , documentSummaries            = []
        , totalDocuments               = 0
        , documentsNextCursor          = Nothing
        , listRequestSeq               = initialReqSeq
        , listSearchDebounceSeq        = initialReqSeq
        , isLoadingDocuments           = False
        , isLoadingMoreDocuments       = False
        , isCreatingDocument           = False
        , isImportingDocument          = False
        , pendingListReloadAfterCreate = False
        , pendingListReloadAfterImport = False
        }
    , organize    = WsOrganizeState
        { availableTags               = []
        , availableTagCounts          = Map.empty
        , availableFolders            = []
        , folderCountsResponse        = emptyFolderListResponse
        , bulkOrganize                = emptyBulkOrganizeState
        , collapsedFolders            = Set.empty
        , pinningDocIds               = Set.empty
        , duplicatingDocId            = Nothing
        , listFiltersExpandedOverride = Nothing
        , savedSearch                 = emptySavedSearchState
        }
    , editor      = WsEditorState
        { mobilePane              = if hasPendingDeepLink then PaneEditor else PaneList
        , editorViewMode          = ModeEdit
        , splitFallbackSuppressed = False
        , openingDocumentId       = Nothing
        , selectedRefreshSeq      = initialReqSeq
        , autoOpeningDraftId      = Nothing
        , activeSave              = Nothing
        , mutatingDocumentId      = Nothing
        , restoringRevisionDoc    = Nothing
        , activeEditor            = Nothing
        , previewCache            = emptyPreviewCacheState { previewDebounceSeq = counters.rcPreviewDebounceSeq }
        , outline                 = emptyOutlineState
        , writingStats            = emptyWritingStatsState { writingStatsDebounceSeq = counters.rcWritingStatsDebounceSeq }
        , searchPanel             = emptySearchPanelState
        }
    , drafts      = WsDraftState
        { storedDrafts       = Map.empty
        , draftSyncState     = DraftSyncIdle
        , restoredDraftDocId = Nothing
        , staleDraftPrompt   = Nothing
        , orphanedDrafts     = Map.empty
        , draftsLoading      = False
        , draftCenter        = emptyDraftCenterState
        , backlinksState     = emptyBacklinksState
        }
    , cache       = WsCacheState
        { cachedDocLru          = emptyLruCache docCacheCap
        , cachedDocSummaries    = Map.empty
        , isServingOfflineCache = isOfflineCache
        , offlineStoreLoading   = False
        , docViewModesLoading   = False
        , docViewModes          = Map.empty
        , viewModeTouchedDocIds = Set.empty
        }
    , sync        = WsSyncState
        { pendingSaves             = Map.empty
        , syncConflicts            = Map.empty
        , syncingDocId             = Nothing
        , syncingItem              = Nothing
        , syncSkippedDocIds        = Set.empty
        , syncRetryAttempt         = 0
        , syncRetrySeq             = initialReqSeq
        , syncLockState            = SyncLockFree
        , pendingOfflineWrites     = 0
        , failedOfflineWriteDocIds = Set.empty
        , pendingSaveRollbacks     = Map.empty
        , conflictWriteRollbacks   = Map.empty
        , mergeRequestSeq          = initialReqSeq
        }
    , cursorState = WsCursorState
        { cursorPositionsLoading  = False
        , cursorPositions         = Map.empty
        , dirtyCursorDocIds       = Set.empty
        , cursorPushInFlight      = False
        , cursorTouchedInSession  = Set.empty
        , cursorNeedsStamp        = Set.empty
        , cursorPendingServerResp = Nothing
        }
    , ui          = WsUiState
        { isLoggingOut              = False
        , isRevalidatingAuth        = False
        , isCheckingVisibilityAuth  = False
        , lastHiddenAt              = Nothing
        , pendingHiddenTimestamp    = False
        , activeModal               = Nothing
        , activeConfirm             = Nothing
        , activeMenu                = Nothing
        , inspectorTab              = Nothing
        , lastInspectorTab          = InspectorOutline
        , zenModeActive             = False
        , pendingNavAfterSave       = Nothing
        , pendingImportDiscardDocId = Nothing
        }
    , tools       = WsToolsState
        { revisionHistory        = emptyRevisionHistoryState
        , extRuntime             = initialExtensionRuntimeState catalog
        , quickPalette           = emptyQuickPaletteState
        , customShortcuts        = Map.empty
        , macroStore             = defaultMacroStore
        , macroUiState           = emptyMacroUiState
            { recordSeq = counters.rcMacroRecordSeq
            , replaySeq = counters.rcMacroReplaySeq
            }
        , shortcutEditor         = emptyShortcutEditorState
        , shortcutsTransferError = Nothing
        , templates              = []
        , templateModal          = emptyTemplateModalState
        }
    , transfer    = WsTransferState
        { bulkExport             = emptyBulkExportState
        , bulkTrash              = emptyBulkTrashState
        , activeBatchJob         = Nothing
        , backupZip              = initialBackupZipModalState
        , importParseFrontmatter = False
        , multiImport            = emptyMultiImportState
        , diffViewMode           = DiffModeUnified
        , diffBeforeSave         = initialDiffBeforeSaveState
        , shareModal             = emptyDocumentShareModalState
        }
    , account     = WsAccountState
        { prefsSync          = emptyPrefsSyncState
        , accountSettings    = emptyAccountSettingsState
        , trashRetentionDays = Nothing
        , trashNowUtc        = Nothing
        , workspaceLoad      = initialWorkspaceLoadState
        , viewCache          = emptyViewCacheState
        }
    }

-- | 拡張一覧のメタデータ・コマンド情報を取り込んで初期クライアント状態を構築する。
-- アプリベースパスは既定値 ('defaultAppBasePath') を用いる。
initialClientState :: [Extension] -> ClientState
initialClientState = initialClientStateWithBase defaultAppBasePath

-- | 指定されたアプリベースパスと拡張一覧のメタデータ・コマンド情報から初期クライアント状態を構築する。
initialClientStateWithBase :: AppBasePath -> [Extension] -> ClientState
initialClientStateWithBase initBasePath exts =
    let catalog :: [ExtensionCatalogEntry]
        catalog = map toCatalogEntry exts
    in  ClientState
            { device = DeviceState
                { connectionStatus        = ConnChecking
                , networkStatus           = NetworkOnline
                , authSessionSeq          = initialSessionSeq
                , noticeSeqCounter        = initialReqSeq
                , tzOffsetMinutes         = 0
                , displaySettings         = defaultDisplaySettings
                , guestDisplaySettings    = defaultDisplaySettings
                , isNarrowViewport        = False
                , isCompactViewport       = False
                , hasCoarsePointer        = False
                , hasExternalKeyboard     = False
                , browserLocale           = ResolvedLocaleJa
                , shortcutPlatform        = PlatformStandard
                , registrationEnabled     = True
                , routing                 = initialRoutingState initBasePath
                , bridgeSync              = emptyBridgeSyncState
                , extensionCatalog        = catalog
                , localDocSeq             = 0
                , editorSyncVersion       = 0
                , lastError               = Nothing
                , statusNotice            = Nothing
                , versionInfo             = emptyVersionInfoModalState
                , exportOptions           = defaultExportConversionOptions
                , viewportNarrowResolved  = True
                , displaySettingsResolved = True
                , healthFetched           = False
                , pwaStandaloneMode       = False
                , wasPageDiscarded        = False
                , storagePersistRequested = False
                , pwaRestoreDocId         = Nothing
                , bootSessionUi           = Nothing
                , resetCounters           = initialSessionResetCounters
                }
            , session = SessionBooting
            }
  where
    toCatalogEntry :: Extension -> ExtensionCatalogEntry
    toCatalogEntry ext = ExtensionCatalogEntry
        { metadata = ext.metadata
        , commands = map toExtensionCommandInfo (NE.toList ext.commands)
        }

-- | 複数選択一括操作バー内で展開するインライン入力パネル種別 (M66)。
data BulkPanelMode
    = BulkPanelNone
      -- ^ インライン入力パネル未展開
    | BulkPanelMoveFolder
      -- ^ 一括フォルダ移動先入力パネル展開中
    | BulkPanelAddTags
      -- ^ 一括タグ追加入力パネル展開中
    | BulkPanelRemoveTags
      -- ^ 一括タグ削除入力パネル展開中
    deriving (Eq, Ord, Enum, Bounded)

-- | 複数選択一括操作・フォルダ管理・タグ管理の独立 UI 状態 (M66)。
data BulkOrganizeState = BulkOrganizeState
    { bulkSelectMode           :: !Bool
      -- ^ サイドバーで複数選択モードが有効か
    , selectedDocIds           :: !(Set DocumentId)
      -- ^ 選択中の文書 ID 集合 (上限 'maxBatchDocumentIds')
    , activePanel              :: !BulkPanelMode
      -- ^ 一括操作バー内で展開中のインライン入力パネル
    , bulkFolderInput            :: !Text
      -- ^ 一括フォルダ移動先入力値
    , bulkTagsInput              :: !Text
      -- ^ 一括タグ追加／削除入力値 (カンマ区切り)
    , isMutating               :: !Bool
      -- ^ 一括操作・フォルダ管理・タグ管理 API 通信中フラグ (二重送信防止)
    , managingFolder           :: !(Maybe FolderPath)
      -- ^ 現在管理パネルを開いているフォルダパス
    , folderRenameInput        :: !Text
      -- ^ フォルダリネーム先パス入力値
    , confirmingFolderTrashDel :: !Bool
      -- ^ フォルダ削除 (配下ゴミ箱移動) の確認ボタン表示中か
    , isTagManagerOpen         :: !Bool
      -- ^ タグ一括管理パネルを展開中か
    , managingTag              :: !(Maybe Tag)
      -- ^ 現在リネーム／削除対象として選択中のタグ
    , tagRenameInput           :: !Text
      -- ^ タグリネーム／統合先入力値
    , confirmingTagDelete      :: !Bool
      -- ^ タグ一括削除の確認ボタン表示中か
    , pendingCreateFolder      :: !(Maybe FolderPath)
      -- ^ フォルダ指定新規作成のネットワーク切断時オフラインフォールバック用フォルダ保持
    } deriving (Eq)

-- | 初期状態の 'BulkOrganizeState'。
emptyBulkOrganizeState :: BulkOrganizeState
emptyBulkOrganizeState = BulkOrganizeState
    { bulkSelectMode           = False
    , selectedDocIds           = Set.empty
    , activePanel              = BulkPanelNone
    , bulkFolderInput            = ""
    , bulkTagsInput              = ""
    , isMutating               = False
    , managingFolder           = Nothing
    , folderRenameInput        = ""
    , confirmingFolderTrashDel = False
    , isTagManagerOpen         = False
    , managingTag              = Nothing
    , tagRenameInput           = ""
    , confirmingTagDelete      = False
    , pendingCreateFolder      = Nothing
    }

-- | 整理パネルのフォルダ候補 1 件の表示情報。
data FolderSuggestionItem = FolderSuggestionItem
    { folder   :: !FolderPath
      -- ^ 候補となる既存フォルダパス
    , isActive :: !Bool
      -- ^ 現在の入力値と正規化一致し選択中であるか
    } deriving (Eq)

-- | 整理パネルのタグ候補 1 件の表示情報。
data TagSuggestionItem = TagSuggestionItem
    { tag      :: !Tag
      -- ^ 候補となる既存タグ
    , isActive :: !Bool
      -- ^ 現在の入力値に既に含まれているか
    } deriving (Eq)

-- | 文書テンプレートモーダルの UI 状態 (M66 Phase 3)。
data TemplateModalState = TemplateModalState
    { serverLoaded     :: !Bool
      -- ^ 現認証セッションで @GET /api/templates@ を 1 回以上正常取得済みか (IndexedDB 遅延到着による上書き防止)
    , loading          :: !Bool
      -- ^ テンプレート一覧取得中か
    , saving           :: !Bool
      -- ^ テンプレート登録・更新 API 送信中か
    , deletingId       :: !(Maybe TemplateId)
      -- ^ 削除 API 送信中のテンプレート ID
    , confirmDeleteId  :: !(Maybe TemplateId)
      -- ^ 削除 2 段階確認中のテンプレート ID
    , editingId        :: !(Maybe TemplateId)
      -- ^ 編集中のテンプレート ID ('Nothing' で新規登録モード)
    , previewId        :: !(Maybe TemplateId)
      -- ^ 変数展開プレビューを開いているテンプレート ID
    , previewNow       :: !(Maybe UTCTime)
      -- ^ プレビュー描画用の基準 UTC 時刻
    , createTitleInput :: !Text
      -- ^ 新規作成時の任意タイトル入力値 (@{{title}}@ 変数へ展開)
    , nameInput        :: !Text
      -- ^ フォーム: テンプレート名
    , titleInput       :: !Text
      -- ^ フォーム: タイトル雛形
    , bodyInput        :: !Text
      -- ^ フォーム: 本文雛形
    , formatInput      :: !DocumentFormat
      -- ^ フォーム: 記法フォーマット
    , folderInput      :: !Text
      -- ^ フォーム: 既定フォルダパス
    , tagsInput        :: !Text
      -- ^ フォーム: 既定タグ (カンマ区切り)
    , formError        :: !(Maybe Text)
      -- ^ フォーム検証または API 失敗エラー文言
    , requestSeq       :: !(ReqSeq TemplatesFetchTag)
      -- ^ テンプレート一覧取得の世代番号
    , pendingCreateReq :: !(Maybe CreateDocumentRequest)
      -- ^ テンプレートからのオンライン作成失敗時オフラインフォールバック用リクエスト保持
    } deriving (Eq)

-- | 初期状態の 'TemplateModalState'。
emptyTemplateModalState :: TemplateModalState
emptyTemplateModalState = TemplateModalState
    { serverLoaded     = False
    , loading          = False
    , saving           = False
    , deletingId       = Nothing
    , confirmDeleteId  = Nothing
    , editingId        = Nothing
    , previewId        = Nothing
    , previewNow       = Nothing
    , createTitleInput = ""
    , nameInput        = ""
    , titleInput       = ""
    , bodyInput        = ""
    , formatInput      = defaultDocumentFormat
    , folderInput      = ""
    , tagsInput        = ""
    , formError        = Nothing
    , requestSeq       = initialReqSeq
    , pendingCreateReq = Nothing
    }

-- | 取得完了済みバックリンク一覧ペイロード (M79 RF-CLH-04 / M80 RF-API-06)。
data BacklinksData = BacklinksData
    { items         :: ![BacklinkItem]
      -- ^ 取得またはオフラインキャッシュ算出したバックリンク一覧
    , returnedCount :: !Int
      -- ^ 返却されたバックリンク件数 (@length items@)
    , truncated     :: !Bool
      -- ^ 上限件数超過によりバックリンク一覧が切り詰められているか
    , fromCache     :: !Bool
      -- ^ オフラインキャッシュからローカル算出した結果か
    } deriving (Eq)

-- | 現在選択中ドキュメントを参照している他文書（バックリンク）の取得・表示状態 (M67 Phase 3 / M79 RF-CLH-04)。
data BacklinksState = BacklinksState
    { backlinksDocId :: !(Maybe DocumentId)
      -- ^ 現在のバックリンク一覧が対応している対象文書 ID
    , backlinksData  :: !(AsyncData () BacklinksData)
      -- ^ バックリンク一覧の非同期取得状態
    , backlinksSeq   :: !(ReqSeq BacklinksTag)
      -- ^ バックリンク取得リクエスト世代番号 (古い非同期応答の破棄用)
    } deriving (Eq)

-- | 初期状態の 'BacklinksState'。
emptyBacklinksState :: BacklinksState
emptyBacklinksState = BacklinksState
    { backlinksDocId = Nothing
    , backlinksData  = AsyncIdle
    , backlinksSeq   = initialReqSeq
    }

-- | 文書切替・認証切替時に世代番号を進めて 'BacklinksState' を安全初期化する。
resetBacklinksState :: BacklinksState -> BacklinksState
resetBacklinksState bs = emptyBacklinksState
    { backlinksSeq = nextReqSeq bs.backlinksSeq
    }

-- | 公開共有リンク管理モーダルで選択可能な有効期限プリセット (M71 Phase 3)。
data ShareExpiryPreset
    = ShareExpiryKeep
      -- ^ 既存の有効期限をそのまま維持する (既存共有のパスコード変更・再発行時)
    | ShareExpiryNever
      -- ^ 有効期限なし (無期限)
    | ShareExpiry24h
      -- ^ 現在時刻から 24 時間後
    | ShareExpiry7d
      -- ^ 現在時刻から 7 日後
    | ShareExpiry30d
      -- ^ 現在時刻から 30 日後
    deriving (Eq, Ord, Enum, Bounded)

-- | 文書オーナー向けの公開共有リンク管理モーダル UI 状態 (M71 Phase 3)。
-- パスコード入力値は 'Show' 出力時に伏せ字 (@\"<redacted>\"@) として保護する。
data DocumentShareModalState = DocumentShareModalState
    { docId         :: !(Maybe DocumentId)
      -- ^ 対象文書 ID
    , docTitle      :: !Text
      -- ^ 対象文書タイトル (モーダルヘッダ表示用)
    , fetchSeq      :: !(ReqSeq ShareFetchTag)
      -- ^ 非同期応答レース防止用の単調増加世代番号
    , loading       :: !Bool
      -- ^ @GET /api/documents/{id}/share@ 読み込み中か
    , submitting    :: !Bool
      -- ^ 作成・更新・再発行・停止 API 実行中か
    , status        :: !(Maybe DocumentShareStatusResponse)
      -- ^ サーバから取得済みの最新共有ステータス
    , originUrl     :: !Text
      -- ^ ブラウザの @window.location.origin@ (空文字時は同一オリジン相対パス表示)
    , expiryPreset  :: !ShareExpiryPreset
      -- ^ フォームで選択中の有効期限プリセット
    , passcodeInput :: !SecretText
      -- ^ 任意パスコードの入力値 (空文字は未変更またはパスコードなし、'SecretText' により自動伏せ字)
    , showPasscode  :: !Bool
      -- ^ パスコード入力欄を平文表示しているか
    , clearPasscode :: !Bool
      -- ^ 既存パスコード保護を解除するチェックボックス状態
    , confirmRotate :: !Bool
      -- ^ トークン再発行（旧リンク失効）2 段階確認パネル表示中か
    , confirmStop   :: !Bool
      -- ^ 公開停止 2 段階確認パネル表示中か
    , modalError    :: !(Maybe Text)
      -- ^ モーダル内インラインエラーメッセージ
    , copiedNotice  :: !Bool
      -- ^ 直近の URL コピー成功インジケータ
    } deriving (Eq)

-- | 初期状態の 'DocumentShareModalState'。
emptyDocumentShareModalState :: DocumentShareModalState
emptyDocumentShareModalState = DocumentShareModalState
    { docId         = Nothing
    , docTitle      = ""
    , fetchSeq      = initialReqSeq
    , loading       = False
    , submitting    = False
    , status        = Nothing
    , originUrl     = ""
    , expiryPreset  = ShareExpiryNever
    , passcodeInput = ""
    , showPasscode  = False
    , clearPasscode = False
    , confirmRotate = False
    , confirmStop   = False
    , modalError    = Nothing
    , copiedNotice  = False
    }

-- | モーダル閉鎖・文書切替・認証切替時に世代番号を進めて 'DocumentShareModalState' を安全初期化する。
resetDocumentShareModalState :: DocumentShareModalState -> DocumentShareModalState
resetDocumentShareModalState sm = DocumentShareModalState
    { docId         = Nothing
    , docTitle      = ""
    , fetchSeq      = nextReqSeq sm.fetchSeq
    , loading       = False
    , submitting    = False
    , status        = Nothing
    , originUrl     = ""
    , expiryPreset  = ShareExpiryNever
    , passcodeInput = ""
    , showPasscode  = False
    , clearPasscode = False
    , confirmRotate = False
    , confirmStop   = False
    , modalError    = Nothing
    , copiedNotice  = False
    }

-- | 公開共有リンクのパスコード解除フォーム状態 (M79 RF-CLH-04)。
data PublicPasscodeGate = PublicPasscodeGate
    { expiresAt     :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC)
    , passcodeInput :: !SecretText
      -- ^ 閲覧者が入力中のパスコード ('SecretText' により自動伏せ字)
    , showPasscode  :: !Bool
      -- ^ パスコード入力欄を平文表示しているか
    , isUnlocking   :: !Bool
      -- ^ @POST /api/public/shared/{token}/unlock@ 送信中か
    , unlockError   :: !(Maybe Text)
      -- ^ パスコード照合失敗・レート制限等のフォーム内インラインエラー
    } deriving (Eq)

-- | 初期状態のパスコード解除フォームを構築する。
emptyPublicPasscodeGate :: Maybe UTCTime -> PublicPasscodeGate
emptyPublicPasscodeGate mExp = PublicPasscodeGate
    { expiresAt     = mExp
    , passcodeInput = ""
    , showPasscode  = False
    , isUnlocking   = False
    , unlockError   = Nothing
    }

-- | 公開共有閲覧ページの排他状態機械 (M79 RF-CLH-04)。
-- 読み込み中・404・エラー・パスコード待ち・閲覧許可済みの矛盾状態を型で排除する。
data PublicSharePhase
    = PublicShareLoading
      -- ^ @GET /api/public/shared/{token}@ 読み込み中
    | PublicShareNotFound
      -- ^ トークン無効・停止済み・期限切れ (HTTP 404 または不正 URL)
    | PublicShareError !Text
      -- ^ ネットワーク障害・通信エラー等の表示文言
    | PublicSharePasscodeLocked !PublicPasscodeGate
      -- ^ パスコード入力待ち状態
    | PublicShareReady !PublicSharedDocument
      -- ^ 閲覧許可済みの読み取り専用文書本体
    deriving (Eq)

-- | 未認証公開閲覧ルート (@/shared/<token>@) のスタンドアロン読み取り専用ビュー状態 (M71 Phase 3 / M79 RF-CLH-04)。
data PublicShareViewState = PublicShareViewState
    { token            :: !(Maybe ShareToken)
      -- ^ URL から解決した公開共有トークン (不正 URL 時は 'Nothing')
    , fetchSeq         :: !(ReqSeq PublicShareFetchTag)
      -- ^ 非同期取得・解除レース防止用の世代番号
    , writingDirection :: !PreviewWritingDirection
      -- ^ 公開閲覧ページの横書き／縦書き表示方向
    , phase            :: !PublicSharePhase
      -- ^ 公開共有閲覧ページの排他フェーズ
    , renderCache      :: !(Maybe PublicShareRenderCache)
      -- ^ 公開共有文書のパース済み AST・見出し・コードハイライトメモ化キャッシュ (M79 RF-CLH-02)
    } deriving (Eq)

-- | 有効な 'ShareToken' で公開閲覧ルートへ遷移した直後の読み込み状態を生成する。
initialPublicShareViewState :: ReqSeq PublicShareFetchTag -> PreviewWritingDirection -> ShareToken -> PublicShareViewState
initialPublicShareViewState seqNo initDir tok = PublicShareViewState
    { token            = Just tok
    , fetchSeq         = seqNo
    , writingDirection = initDir
    , phase            = PublicShareLoading
    , renderCache      = Nothing
    }

-- | 不正な @/shared/...@ URL で公開閲覧ルートへ遷移した際の 404 表示状態を生成する。
notFoundPublicShareViewState :: ReqSeq PublicShareFetchTag -> PreviewWritingDirection -> PublicShareViewState
notFoundPublicShareViewState seqNo initDir = PublicShareViewState
    { token            = Nothing
    , fetchSeq         = seqNo
    , writingDirection = initDir
    , phase            = PublicShareNotFound
    , renderCache      = Nothing
    }

-- | 公開共有ビューが閲覧許可済みであれば対象文書を取り出す。
publicShareDocumentMaybe :: PublicShareViewState -> Maybe PublicSharedDocument
publicShareDocumentMaybe pv = case pv.phase of
    PublicShareReady doc -> Just doc
    _                    -> Nothing

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show NoticePersistence
deriving instance Show StatusNotice
deriving instance Show ConnectionStatus
deriving instance Show AuthFormMode
deriving instance Show SettingsTab
deriving instance Show ServerVersionLoadState
deriving instance Show VersionComparison
deriving instance Show VersionInfoModalState
deriving instance Show PriorSessionAuth
deriving instance Show WorkspaceAuthMode
deriving instance Show DeviceState
deriving instance Show WsListState
deriving instance Show WsOrganizeState
deriving instance Show WsEditorState
deriving instance Show WsDraftState
deriving instance Show WsCacheState
deriving instance Show WsSyncState
deriving instance Show WsCursorState
deriving instance Show WsUiState
deriving instance Show WsToolsState
deriving instance Show WsTransferState
deriving instance Show WsAccountState
deriving instance Show WorkspaceState
deriving instance Show SessionState
deriving instance Show MobilePane
deriving instance Show PendingNavigation
deriving instance Show FilterState
deriving instance Show ActiveSaveOp
deriving instance Show ActiveMenu
deriving instance Show ConfirmDialog
deriving instance Show ActiveModal
deriving instance Show PruneRevisionsSource
deriving instance Show PruneRevisionsMode
deriving instance Show PruneRevisionsModalState
deriving instance Show ActiveEditor
deriving instance Show EditorDraft
deriving instance Show DraftReconcileResult
deriving instance Show SearchPanelState
deriving instance Show RevisionDetailTab
deriving instance Show RevisionHistoryState
deriving instance Show DiffBeforeSaveContext
deriving instance Show DiffBeforeSaveState
deriving instance Show MetadataField
deriving instance Show MetadataChoice
deriving instance Show MergeViewTab
deriving instance Show MergeCompareBaseline
deriving instance Show MergePreviewBaseline
deriving instance Show MergeSession
deriving instance Show ConflictMergeState
deriving instance Show PendingShortcutConflict
deriving instance Show ShortcutEditorState
deriving instance Show MacroUiState
deriving instance Show BackupRestoreReport
deriving instance Show BackupZipModalState
deriving instance Show MultiImportState
deriving instance Show ClientState
deriving instance Show FolderSuggestionItem
deriving instance Show TagSuggestionItem
deriving instance Show BulkPanelMode
deriving instance Show BulkOrganizeState
deriving instance Show TemplateModalState
deriving instance Show BacklinksData
deriving instance Show BacklinksState
deriving instance Show ShareExpiryPreset
deriving instance Show DocumentShareModalState
deriving instance Show PublicPasscodeGate
deriving instance Show PublicSharePhase
deriving instance Show PublicShareViewState
#endif

