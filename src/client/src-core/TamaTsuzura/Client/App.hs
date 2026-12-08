{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.App
    ( -- * ランタイム環境・認証・状態・アクション型
      ClientEnv(..)
    , NoticeTimerClient(..)
    , noopNoticeTimerClient
    , browserNoticeTimerClient
    , SystemDiagnosticsClient(..)
    , noopSystemDiagnosticsClient
    , browserSystemDiagnosticsClient
    , defaultNoticeAutoDismissMs
    , defaultClientEnv
    , defaultClientEnvWithBase
    , NoticePersistence(..)
    , StatusNotice(..)
    , ServerVersionLoadState(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , emptyVersionInfoModalState
    , compareClientAndServerVersion
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , selectedFolderPath
    , filterStateToFolderFilter
    , EditorDraft(..)
    , emptyEditorDraft
    , draftFromDocument
    , editorDraftFromStored
    , toStoredDraft
    , DraftReconcileResult(..)
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , emptyRevisionHistoryState
    , resetRevisionHistory
    , MetadataField(..)
    , MetadataChoice(..)
    , MergeSession(..)
    , defaultPreviewRenderLimit
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , applyPendingSavesToBulkDocs
    , initialMergeMetadataChoices
    , resolveMergeMetadata
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , defaultEnabledExtensions
    , PendingShortcutConflict(..)
    , ShortcutEditorState(..)
    , ShortcutEditorOp(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
    , resetBackupZipModalState
    , isBackupRestoreQuotaError
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , initialDiffBeforeSaveState
    , closeDiffBeforeSaveState
    , buildDiffBeforeSaveState
    , diffBeforeSaveHasChanges
    , canUseSideBySideDiff
    , effectiveDiffDisplayMode
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , ClientState(..)
    , ClientAction(..)
      -- * 純粋な変換・検証・判定関数
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , parseFolderInput
    , parseTagsInput
    , formatTagsInput
    , buildFolderSuggestionItems
    , applyFolderSuggestion
    , buildTagSuggestionItems
    , applyTagSuggestion
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , isCurrentDocumentDirty
    , shouldGuardUnload
    , isNarrowCompactActive
    , isExtQuickBarExpanded
    , isListFiltersExpanded
    , activeDetailFilterCount
    , isMobileBottomToolbarActive
    , isEditorEditableForMacro
    , shouldAutoFocusEditorOnOpen
    , lookupClampedCursorPosition
    , currentDocWritingGoal
    , syncWritingStatsCache
    , buildListQueryFromFilter
    , hasActiveFilters
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildShortcutSyncPayload
    , buildQuickDocCandidates
    , buildPaletteCommands
      -- * 純粋な状態初期化・遷移関数
    , initialClientState
    , resetWorkspaceForUnauthenticated
    , resetWorkspaceForOfflineCached
    , applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , applyExtensionCommand
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    , applyHealthResult
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    , applyEditorEvent
    , dismissError
    , dismissNotice
    , setStatusNotice
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , expireNoticeIfMatches
    , setNoticePaused
    , statusNoticeMessage
    , nextEditorViewModeForToggle
      -- * Miso MVU 更新ロジック
    , updateClient
    , mkClientComponent
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Either                     (fromRight, isRight)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.List                       (find, sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing, mapMaybe)
import           Data.Ord                        (Down(..))
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime, getCurrentTime)
import           Miso                            (App, Component(..), Effect, View, component, io, io_, modify)
import           Text.Read                       (readMaybe)
import           TamaTsuzura.Client.Api
    ( ApiClient
    , ApiClientError(..)
    , AppBasePath
    , changeUserPassword
    , compareDocumentRevisionsWithContext
    , createDocument
    , createDocumentWithIdempotencyKey
    , defaultAppBasePath
    , fetchHealth
    , fetchSystemVersion
    , fetchUserCursorPositions
    , fetchUserPreferences
    , getCurrentUser
    , getDocument
    , getDocumentRevision
    , isAuthMismatchError
    , isUnauthorizedError
    , listDocumentRevisions
    , listDocuments
    , listFoldersWithStatus
    , listTags
    , loginUser
    , logoutUser
    , permanentDeleteDocument
    , registerUser
    , restoreDocument
    , restoreDocumentRevision
    , revokeAllSessions
    , setDocumentPinned
    , softDeleteDocument
    , updateDocument
    , updateUserPreferences
    , updateUserProfile
    , upsertUserCursorPositions
    , withExpectedUserId
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupRestoreConflictPolicy(..)
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ZipExportScope(..)
    , backupEntryToCreateRequest
    , collectZipDirectoryPaths
    , parseBackupBundleJson
    , planBackupRestore
    , prepareZipEntry
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    , DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , browserDraftStorage
    , draftStorageEventsSub
    , latestStoredDraft
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , PendingEditorBody(..)
    , ShortcutSyncPayload(..)
    , WritingStats(..)
    , computeTextStats
    , computeWritingStats
    , consumePendingEditorBody
    , countCodePointsInUtf16Range
    , dispatchEditorCommand
    , editorEventsSub
    , emptyEditorStats
    , emptyWritingStats
    , parseWritingGoalInput
    , sanitizeWritingGoal
    )
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSpec(..)
    , ExportTarget(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , browserFileTransferClient
    , buildConvertedExportSpec
    , buildExportSpec
    , defaultExportConversionOptions
    , prepareImportedDocumentRequest
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , buildDuplicateDocumentRequest
    , collectFolderListFromSummaries
    , folderSelectionToFilter
    , selectedFolderPathFromSelection
    , toggleCollapsedFolder
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , WritingStatsMessages(..)
    , formatApiClientError
    , formatBackupParseError
    , formatExtensionError
    , formatFileImportError
    , formatLoginApiError
    , formatRegisterApiError
    , formatValidationError
    , localizeCommandDescription
    , localizeCommandLabel
    , localizeExtensionName
    , localizeExtensionSummary
    )
import           TamaTsuzura.Client.Macro
    ( MacroPlayMode(..)
    , MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroReplayRequest(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStopReason(..)
    , MacroStore(..)
    , defaultMacroStore
    , deleteMacroSlot
    , findMacroSlot
    , getActiveMacroSlot
    , maxMacroRepeatCount
    , quickSlotId
    , renameMacroSlot
    , sanitizeMacroStore
    , saveMacroAsNewSlot
    , setActiveMacroSlot
    , summarizeMacroStep
    , updateLastRepeatPrefs
    , upsertRecordedMacro
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , LocatedMarkdownBlock(..)
    , MarkdownBlock
    , OutlineHeading(..)
    , extractOutlineHeadings
    , hasHeadingAnchorInBlocks
    , parseMarkdownLocated
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , browserOfflineStore
    , buildConflictRecoveryRequest
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , clampCursorOffsetToBody
    , clampSplitRatioPercent
    , coarsePointerSub
    , collectCachedTagsAndFolders
    , defaultDisplaySettings
    , defaultSplitRatioPercent
    , enqueuePendingSave
    , extractSyncedDisplaySettings
    , filterCachedDocumentsWithFilter
    , filterCachedSummariesWithFilter
    , filterCursorPositionsForUser
    , hasPendingSavePayloadDiff
    , insertCachedDocumentLru
    , isCachedAuthProfileExpired
    , isConflictError
    , isDocumentInTrashError
    , isLocalDocumentId
    , isMergeableConflict
    , isNetworkError
    , isNotFoundError
    , isPermanentSyncError
    , maxInMemoryCachedDocs
    , mergeBaseMetadata
    , mergeLoadedPendingSaves
    , mergeServerCursorPositions
    , mkLocalDocumentId
    , networkStatusSub
    , nextPendingSyncSaveExcluding
    , normalizeScrollTop
    , renameCursorPositionInMap
    , renameWritingGoalInMap
    , resetSyncedDisplayToBaseline
    , sanitizeWritingGoalsMap
    , serverPayloadToUserExtensionPrefs
    , sortDocumentSummaries
    , tabHiddenSub
    , tabSyncEventsSub
    , tabVisibleSub
    , toCachedDocumentSummary
    , toSyncedCursorPosition
    , upsertWritingGoal
    , userExtensionPrefsToServerPayload
    , viewportCompactSub
    , viewportNarrowSub
    )
import           TamaTsuzura.Client.PrefsTransfer
    ( MacroImportResult(..)
    , ShortcutImportResult(..)
    , buildMacrosExportSpec
    , buildShortcutsExportSpec
    , formatPrefsTransferError
    , mergeImportedMacroStoreWithCount
    , parseMacrosImportJson
    , parseShortcutsImportJson
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandCategory(..)
    , AppCommandId(..)
    , MacroBasicCommand(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , clampActiveIndex
    , macroBasicCommandKey
    , maxRecentCommands
    , maxRecentDocuments
    , mergeQuickDocSummaries
    , moveActiveIndex
    , rankQuickCommandCandidates
    , rankQuickDocCandidates
    , recordMruItem
    , removeMruItem
    , renameMruItem
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , BrowserRouter(..)
    , HistoryMode(..)
    , RouteParseResult(..)
    , browserRouter
    , formatAppRoute
    , parseAppRoute
    , popStateSub
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , KeyChord
    , ShortcutId(..)
    , ShortcutOverride(..)
    , ShortcutPlatform(..)
    , ShortcutTarget(..)
    , applyShortcutOverride
    , buildShortcutSyncEntries
    , findConflictingTargets
    , formatEditorPlaceholderWithCustom
    , formatShortcutValidationError
    , parseKeyChord
    , resetShortcutTarget
    , sanitizeCustomShortcuts
    , shortcutPlatformFromBool
    , validateKeyChord
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , ListOffset
    , SystemVersionInfo(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , defaultListLimitValue
    , defaultListOffsetValue
    , emptyFolderListResponse
    , matchesDocumentStatus
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , CsrfToken
    , DisplayName
    , LoginRequest(..)
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , UpdateProfileRequest(..)
    , UserId
    , UserProfile(..)
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateNewPassword
    , validateRegisterRequest
    )
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , defaultContextLines
    , generateDiffWithContext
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
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , isSummaryTrashed
    , isTrashed
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTagSetFromTexts
    , tagSetToList
    , toDocumentSummary
    , validateDocumentBody
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , mergeThreeWay
    , resolveMergeOutcome
    )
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
import           TamaTsuzura.Common.Revision
    ( RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDiffContextLines
    , minDiffContextLines
    )
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , Extension(..)
    , ExtensionCommandInfo(..)
    , ExtensionContext(..)
    , ExtensionError(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , runExtensionCommand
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
    , noticeSeq   :: !Int
      -- ^ 通知発行ごとに単調増加する世代トークン
    , isPaused    :: !Bool
      -- ^ ホバーまたはフォーカスにより自動消去カウントを一時停止中か
    } deriving (Eq)

-- | 自動消去トーストのタイマー制御インターフェース (テスト時はモック注入可)。
data NoticeTimerClient = NoticeTimerClient
    { startTimer  :: !(Int -> Int -> IO ())
      -- ^ 指定世代の自動消去タイマーを指定ミリ秒で開始 (またはリセット) する
    , pauseTimer  :: !(Int -> IO ())
      -- ^ 指定世代の自動消去タイマーを一時停止する
    , resumeTimer :: !(Int -> IO ())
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
    { startTimer  = Ffi.startNoticeTimer
    , pauseTimer  = Ffi.pauseNoticeTimer
    , resumeTimer = Ffi.resumeNoticeTimer
    , cancelTimer = Ffi.cancelNoticeTimer
    }

-- | クライアントビルド情報および Service Worker 稼働状態取得・手動更新確認の抽象クライアント。
-- 'ClientEnv' 経由で注入することで、ブラウザ JSFFI 依存を切り離した決定的な単体テストを可能にする。
data SystemDiagnosticsClient = SystemDiagnosticsClient
    { readClientBuildInfo      :: !(IO Ffi.ClientBuildInfo)
      -- ^ HTML @\<meta\>@ タグからクライアントビルド・デプロイ情報を読み取る
    , readServiceWorkerStatus  :: !(IO Ffi.ServiceWorkerStatus)
      -- ^ ブラウザの Service Worker 登録・制御・キャッシュ状態を取得する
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
    , checkServiceWorkerUpdate = Ffi.checkServiceWorkerUpdate
    , rebuildAppCache          = Ffi.rebuildAppCache
    }

-- | Miso コンポーネント実行時に外部から注入される不変の依存環境。
-- 関数を含む 'Extension' や 'HttpTransport'・エディタコマンド送出器・ローカルストレージ・
-- ファイル入出力クライアントを 'ClientState' (Model) から切り離すことで、
-- Model の純粋な同値比較 ('Eq') と単体テスト容易性を両立する。
data ClientEnv = ClientEnv
    { apiClient          :: !ApiClient
      -- ^ REST API 通信クライアント
    , extensions         :: ![Extension]
      -- ^ 結線層から注入された同梱拡張一覧
    , messages           :: !UiMessages
      -- ^ UI 表示文言カタログ
    , sendEditorCmd      :: !(EditorCommand -> IO ())
      -- ^ CodeMirror 6 ブリッジへのコマンド送出関数 (テスト時はモック注入可)
    , consumePendingBody :: !(IO (Maybe PendingEditorBody))
      -- ^ CodeMirror 6 側でデバウンス待ちの未同期本文を同期回収する関数 (テスト時はモック注入可)
    , delayMs            :: !(Int -> IO ())
      -- ^ 指定ミリ秒待機するタイマー関数 (分割プレビューデバウンス用、テスト時はモック注入可)
    , noticeTimer        :: !NoticeTimerClient
      -- ^ 自動消去トーストのタイマー制御クライアント (テスト時はモック注入可)
    , diagnostics        :: !SystemDiagnosticsClient
      -- ^ ビルド情報・Service Worker 稼働状態・手動更新確認クライアント (テスト時はモック注入可)
    , draftStorage       :: !DraftStorage
      -- ^ IndexedDB ドラフト自動退避クライアント (テスト時はインメモリ注入可)
    , offlineStore       :: !OfflineStore
      -- ^ IndexedDB オフライン文書キャッシュ・未同期保存キュー・競合退避ストア (テスト時はインメモリ注入可)
    , fileTransfer       :: !FileTransferClient
      -- ^ ローカルファイルのエクスポート・インポートクライアント (テスト時はモック注入可)
    , getCurrentUtcTime  :: !(IO UTCTime)
      -- ^ ドラフト退避時刻の取得関数 (テスト時は決定的クロック注入可)
    , router             :: !BrowserRouter
      -- ^ ブラウザ URL 読み取り・History API 更新クライアント (テスト時はモック注入可)
    }

-- | 既定のオリジンルート ('defaultAppBasePath') を用いて標準のブラウザ JSFFI 'ClientEnv' を構築する。
defaultClientEnv :: ApiClient -> [Extension] -> UiMessages -> ClientEnv
defaultClientEnv = defaultClientEnvWithBase defaultAppBasePath

-- | 指定した同一オリジン 'AppBasePath' を用いて標準のブラウザ JSFFI 'ClientEnv' を構築する。
defaultClientEnvWithBase :: AppBasePath -> ApiClient -> [Extension] -> UiMessages -> ClientEnv
defaultClientEnvWithBase appBase client exts msgs = ClientEnv
    { apiClient          = client
    , extensions         = exts
    , messages           = msgs
    , sendEditorCmd      = dispatchEditorCommand
    , consumePendingBody = consumePendingEditorBody
    , delayMs            = Ffi.delayMs
    , noticeTimer        = browserNoticeTimerClient
    , diagnostics        = browserSystemDiagnosticsClient
    , draftStorage       = browserDraftStorage
    , offlineStore       = browserOfflineStore
    , fileTransfer       = browserFileTransferClient
    , getCurrentUtcTime  = getCurrentTime
    , router             = browserRouter appBase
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
-- 認証成功時に 'AuthAuthenticated' へ置き換えることで、生パスワード文字列が
-- 認証済みワークスペースのメモリ上に残留しない構造とする。
data AuthFormState = AuthFormState
    { mode                 :: !AuthFormMode
      -- ^ 現在の表示タブ (ログイン / 新規登録)
    , usernameInput        :: !Text
      -- ^ ユーザー名入力値
    , displayNameInput     :: !Text
      -- ^ 任意の表示名入力値 (新規登録時のみ使用)
    , passwordInput        :: !Text
      -- ^ パスワード入力値
    , passwordConfirmInput :: !Text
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

-- Wasm ビルド時は不要な Show 辞書生成を省略し、ネイティブテスト時のパスワードマスク表示のみ維持する。
#ifndef WASM
instance Show AuthFormState where
    show form =
        "AuthFormState {mode = "
            <> show form.mode
            <> ", usernameInput = "
            <> show form.usernameInput
            <> ", displayNameInput = "
            <> show form.displayNameInput
            <> ", passwordInput = \"<redacted>\", passwordConfirmInput = \"<redacted>\""
            <> ", showPassword = "
            <> show form.showPassword
            <> ", showPasswordConfirm = "
            <> show form.showPasswordConfirm
            <> ", isSubmitting = "
            <> show form.isSubmitting
            <> ", formError = "
            <> show form.formError
            <> "}"
#endif

-- | アカウント設定モーダル (表示名変更・パスワード変更・全端末セッション失効) の状態。
data AccountSettingsState = AccountSettingsState
    { accountModalOpen        :: !Bool
      -- ^ アカウント設定モーダルを表示中か
    , accountDisplayNameInput :: !Text
      -- ^ 表示名の編集入力値
    , currentPasswordInput    :: !Text
      -- ^ 現在のパスワード入力値
    , newPasswordInput        :: !Text
      -- ^ 新しいパスワード入力値
    , newPasswordConfirmInput :: !Text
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
    , panelError              :: !(Maybe Text)
      -- ^ アカウント設定モーダル内のエラーメッセージ
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略し、ネイティブテスト時のパスワードマスク表示のみ維持する。
#ifndef WASM
instance Show AccountSettingsState where
    show acc =
        "AccountSettingsState {accountModalOpen = "
            <> show acc.accountModalOpen
            <> ", accountDisplayNameInput = "
            <> show acc.accountDisplayNameInput
            <> ", currentPasswordInput = \"<redacted>\", newPasswordInput = \"<redacted>\", newPasswordConfirmInput = \"<redacted>\""
            <> ", showCurrentPassword = "
            <> show acc.showCurrentPassword
            <> ", showNewPassword = "
            <> show acc.showNewPassword
            <> ", showNewPasswordConfirm = "
            <> show acc.showNewPasswordConfirm
            <> ", isSavingProfile = "
            <> show acc.isSavingProfile
            <> ", isChangingPassword = "
            <> show acc.isChangingPassword
            <> ", isRevokingSessions = "
            <> show acc.isRevokingSessions
            <> ", confirmRevokeAll = "
            <> show acc.confirmRevokeAll
            <> ", panelError = "
            <> show acc.panelError
            <> "}"
#endif

-- | 既定の閉じたアカウント設定状態。
emptyAccountSettingsState :: AccountSettingsState
emptyAccountSettingsState = AccountSettingsState
    { accountModalOpen        = False
    , accountDisplayNameInput = ""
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
    , panelError              = Nothing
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

-- | 「バージョン情報」モーダルの状態。
data VersionInfoModalState = VersionInfoModalState
    { modalOpen              :: !Bool
      -- ^ モーダルを表示中か
    , clientBuildInfo        :: !Ffi.ClientBuildInfo
      -- ^ HTML @\<meta\>@ タグから読み取ったクライアントビルド・デプロイ情報
    , serverState            :: !ServerVersionLoadState
      -- ^ @GET /api/system/version@ の取得状態
    , swStatus               :: !Ffi.ServiceWorkerStatus
      -- ^ ブラウザの Service Worker 登録・制御・キャッシュ状態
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
    , fetchSeq               :: !Int
      -- ^ 古い非同期応答を破棄するための世代トークン
    } deriving (Eq)

-- | 既定の閉じた 'VersionInfoModalState'。
emptyVersionInfoModalState :: VersionInfoModalState
emptyVersionInfoModalState = VersionInfoModalState
    { modalOpen              = False
    , clientBuildInfo        = Ffi.emptyClientBuildInfo
    , serverState            = ServerVersionIdle
    , swStatus               = Ffi.emptyServiceWorkerStatus
    , isCheckingSw           = False
    , swCheckOutcome         = Nothing
    , confirmingCacheRebuild = False
    , isRebuildingCache      = False
    , cacheRebuildOutcome    = Nothing
    , fetchSeq               = 0
    }

-- | アカウント設定モーダル内でいずれかの変更 API リクエストが進行中かを返す。
isAccountSettingsBusy :: AccountSettingsState -> Bool
isAccountSettingsBusy acc =
    acc.isSavingProfile || acc.isChangingPassword || acc.isRevokingSessions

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

-- | クライアント全体の認証ライフサイクル状態。
-- 'AuthAuthenticated' にのみ 'AuthSessionResponse' ('UserProfile' + 'CsrfToken') を保持させることで、
-- 未認証状態で CSRF トークンやユーザー情報を誤参照できないことを型レベルで保証する。
data AuthState
    = AuthChecking
      -- ^ 起動時または手動再確認時の @GET /api/auth/me@ 実行中
    | AuthUnauthenticated !AuthFormState
      -- ^ 未認証状態 (ログイン・新規登録画面を表示)
    | AuthAuthenticated !AuthSessionResponse
      -- ^ 認証済み状態 (公開プロフィールとセッション紐づき CSRF トークンを保持)
    | AuthOfflineCached !UserProfile
      -- ^ オフライン起動時にキャッシュ済みプロフィールから復元したローカルセッション。
      -- CSRF トークンを持たないため、オンライン復帰時に @GET /api/auth/me@ で再認証して昇格する。
    deriving (Eq)

-- | 現在のクライアント状態から認証済みセッション情報 (CSRF トークン付き) を取り出す。
currentAuthSession :: ClientState -> Maybe AuthSessionResponse
currentAuthSession state = case state.authState of
    AuthAuthenticated session -> Just session
    _                         -> Nothing

-- | 現在のクライアント状態からユーザープロフィールを取り出す (オンライン認証・オフラインキャッシュ復元双方)。
currentUserProfile :: ClientState -> Maybe UserProfile
currentUserProfile state = case state.authState of
    AuthAuthenticated session -> Just session.user
    AuthOfflineCached profile -> Just profile
    _                         -> Nothing

-- | 現在のクライアント状態からユーザー ID を取り出す (オンライン認証・オフラインキャッシュ復元双方)。
currentUserId :: ClientState -> Maybe UserId
currentUserId state = fmap (.id) (currentUserProfile state)

-- | モバイル幅表示時のアクティブペイン。
data MobilePane
    = PaneList
      -- ^ 文書一覧・整理フィルタ画面
    | PaneEditor
      -- ^ エディタ・プレビュー画面
    deriving (Eq)

-- | エディタ領域の表示モード。
data EditorViewMode
    = ModeEdit
      -- ^ エディタ単体表示 (既定値)
    | ModeSplit
      -- ^ エディタ + Markdown プレビューの左右分割表示 (広幅画面向け)
    | ModePreview
      -- ^ Markdown プレビュー単体表示
    deriving (Eq)

-- | 未保存変更がある状態で画面遷移またはログアウトを試みた際に確認待ちとする遷移先。
data PendingNavigation
    = NavOpenDocument !DocumentId
      -- ^ 別の文書を開く
    | NavCreateDocument
      -- ^ 新規文書を作成する
    | NavDuplicateDocument !DocumentId
      -- ^ 指定文書を複製して新規作成する
    | NavSwitchStatus !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱タブを切り替える
    | NavReturnToList
      -- ^ モバイルで一覧画面へ戻る
    | NavImportDocument
      -- ^ ローカルファイルから新規文書をインポートする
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
    deriving (Eq)

-- | 文書一覧の検索・整理フィルタ状態。
data FilterState = FilterState
    { status            :: !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱 / すべて
    , searchInput       :: !Text
      -- ^ 検索入力欄の現在値
    , selectedTag       :: !(Maybe Tag)
      -- ^ 絞り込み対象タグ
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
    , selectedTag       = Nothing
    , folderSelection   = FolderSelectAll
    , includeSubfolders = True
    , sortOrder         = defaultDocumentSortOrder
    }

-- | 'FilterState' から現在選択中の具体フォルダパスを取り出す (すべて・未分類時は 'Nothing')。
selectedFolderPath :: FilterState -> Maybe FolderPath
selectedFolderPath flt = selectedFolderPathFromSelection flt.folderSelection

-- | 'FilterState' から API / オフラインフィルタ共通の 'FolderFilter' を構築する。
filterStateToFolderFilter :: FilterState -> FolderFilter
filterStateToFolderFilter flt = folderSelectionToFilter flt.folderSelection flt.includeSubfolders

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

-- | サーバから取得した 'Document' から編集ドラフトを初期化する。
draftFromDocument :: Document -> EditorDraft
draftFromDocument doc = EditorDraft
    { titleInput  = toText doc.title
    , body        = doc.body
    , format      = doc.format
    , folderInput = maybe "" toText doc.folder
    , tagsInput   = formatTagsInput doc.tags
    }

-- | IndexedDB に退避された 'StoredDraft' をエディタ上の 'EditorDraft' へ復元変換する。
editorDraftFromStored :: StoredDraft -> EditorDraft
editorDraftFromStored sd = EditorDraft
    { titleInput  = sd.titleInput
    , body        = sd.body
    , format      = sd.format
    , folderInput = sd.folderInput
    , tagsInput   = sd.tagsInput
    }

-- | 現在の認証済みユーザー ID・保存済み 'Document'・編集中 'EditorDraft' から
-- IndexedDB 退避用 'StoredDraft' を構築する。
-- 所有者 ID を常に記録することで、同一ブラウザで別ユーザーへ切り替えた際のドラフト誤露出を防ぐ。
toStoredDraft :: UserId -> Document -> EditorDraft -> UTCTime -> StoredDraft
toStoredDraft ownerUid doc currentDraft now = StoredDraft
    { docId         = doc.id
    , ownerId       = Just ownerUid
    , titleInput    = currentDraft.titleInput
    , body          = currentDraft.body
    , format        = currentDraft.format
    , folderInput   = currentDraft.folderInput
    , tagsInput     = currentDraft.tagsInput
    , baseUpdatedAt = doc.updatedAt
    , savedAt       = now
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

-- | サーバ文書とローカルドラフトを照合し、自動復元・自動掃除・警告提示のいずれを取るか判定する。
reconcileDocumentWithDraft :: Document -> Maybe StoredDraft -> DraftReconcileResult
reconcileDocumentWithDraft _ Nothing = NoLocalDraft
reconcileDocumentWithDraft doc (Just sd)
    | isTrashed doc = PromptStaleLocalDraft sd
    | not (isDraftDirty doc (editorDraftFromStored sd)) = RedundantLocalDraft
    | sd.baseUpdatedAt == doc.updatedAt = RestoreLocalDraft sd
    | otherwise = PromptStaleLocalDraft sd

-- | サーバ上で削除済み (404) となった孤立ドラフトから新規作成リクエストを安全に構築する。
-- タイトル・フォルダ・タグに編集途中の不正値が含まれていた場合でも本文救出を優先して既定値へフォールバックする。
buildRecoveryRequestFromStoredDraft :: StoredDraft -> Either ValidationError CreateDocumentRequest
buildRecoveryRequestFromStoredDraft sd = do
    validBody <- validateDocumentBody sd.body
    let validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle sd.titleInput)

        validFolder :: Maybe FolderPath
        validFolder = fromRight Nothing (parseFolderInput sd.folderInput)

        validTags :: TagSet
        validTags = fromRight emptyTagSet (parseTagsInput sd.tagsInput)
    Right CreateDocumentRequest
        { title    = validTitle
        , body     = validBody
        , format   = sd.format
        , folder   = validFolder
        , tags     = validTags
        , isPinned = False
        }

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

-- | リビジョン詳細ビューの表示タブ。
data RevisionDetailTab
    = RevTabBody
      -- ^ 再構成済み本文スナップショット表示
    | RevTabDiff
      -- ^ 親リビジョンからの unified diff 表示
    | RevTabCompare
      -- ^ 任意 2 リビジョン間の差分比較表示
    deriving (Eq)

-- | 編集履歴パネル (過去リビジョン一覧・詳細閲覧・任意 2 版比較・復元) の状態。
-- 文書切替やログアウト時に 'resetRevisionHistory' で世代番号を進めつつ初期化することで、
-- 旧文書の遅延 API 応答による履歴混入を構造的に防ぐ。
data RevisionHistoryState = RevisionHistoryState
    { isHistoryOpen       :: !Bool
      -- ^ 履歴パネルを開いているか
    , documentId          :: !(Maybe DocumentId)
      -- ^ 履歴を保持している対象文書 ID
    , listRequestSeq      :: !Int
      -- ^ 履歴一覧取得の世代番号
    , isLoadingList       :: !Bool
      -- ^ 履歴一覧取得中フラグ
    , isLoadingMore       :: !Bool
      -- ^ 追加ページ取得中フラグ
    , revisions           :: ![RevisionSummary]
      -- ^ リビジョンサマリ一覧 (リビジョン番号降順)
    , totalRevisions      :: !Int
      -- ^ サーバ側の総リビジョン件数
    , selectedRevision    :: !(Maybe RevisionNumber)
      -- ^ 選択中のリビジョン番号
    , detailRequestSeq    :: !Int
      -- ^ リビジョン詳細取得の世代番号
    , isLoadingDetail     :: !Bool
      -- ^ リビジョン詳細取得中フラグ
    , revisionDetail      :: !(Maybe RevisionDetail)
      -- ^ 取得済みの選択リビジョン詳細
    , activeTab           :: !RevisionDetailTab
      -- ^ 詳細ビューの表示タブ (本文 / 差分 / 2 版比較)
    , compareFromRev      :: !(Maybe RevisionNumber)
      -- ^ 任意 2 版比較の比較元リビジョン番号
    , compareToRev        :: !(Maybe RevisionNumber)
      -- ^ 任意 2 版比較の比較先リビジョン番号
    , compareContextLines :: !Int
      -- ^ 任意 2 版比較 API (@context@) のコンテキスト行数 (@minDiffContextLines .. maxDiffContextLines@)
    , compareRequestSeq   :: !Int
      -- ^ 任意 2 版比較取得の世代番号
    , isLoadingCompare    :: !Bool
      -- ^ 任意 2 版比較取得中フラグ
    , compareResult       :: !(Maybe RevisionCompareResponse)
      -- ^ 取得済みの任意 2 版比較レスポンス
    , confirmRestoreRev   :: !(Maybe RevisionNumber)
      -- ^ 復元確認モーダル表示中の対象リビジョン番号
    , bodyDisplayLimit    :: !Int
      -- ^ 大容量リビジョン本文の初期表示文字数上限 (VDOM 負荷軽減用)
    , diffLineLimit       :: !Int
      -- ^ 大容量差分の初期表示行数上限 (VDOM 負荷軽減用)
    } deriving (Eq)

-- | 大容量 Markdown プレビューの既定初期描画ブロック数上限。
defaultPreviewRenderLimit :: Int
defaultPreviewRenderLimit = 250

-- | 大容量リビジョン本文の既定初期表示文字数上限。
defaultRevBodyDisplayLimit :: Int
defaultRevBodyDisplayLimit = 50000

-- | 大容量統一差分の既定初期表示行数上限。
defaultDiffLineLimit :: Int
defaultDiffLineLimit = 400

-- | 閉じた状態の初期リビジョン履歴状態。
emptyRevisionHistoryState :: RevisionHistoryState
emptyRevisionHistoryState = RevisionHistoryState
    { isHistoryOpen       = False
    , documentId          = Nothing
    , listRequestSeq      = 0
    , isLoadingList       = False
    , isLoadingMore       = False
    , revisions           = []
    , totalRevisions      = 0
    , selectedRevision    = Nothing
    , detailRequestSeq    = 0
    , isLoadingDetail     = False
    , revisionDetail      = Nothing
    , activeTab           = RevTabBody
    , compareFromRev      = Nothing
    , compareToRev        = Nothing
    , compareContextLines = defaultContextLines
    , compareRequestSeq   = 0
    , isLoadingCompare    = False
    , compareResult       = Nothing
    , confirmRestoreRev   = Nothing
    , bodyDisplayLimit    = defaultRevBodyDisplayLimit
    , diffLineLimit       = defaultDiffLineLimit
    }

-- | 履歴パネルを閉じ、進行中の非同期応答を無効化するよう世代番号を進めて初期化する。
resetRevisionHistory :: RevisionHistoryState -> RevisionHistoryState
resetRevisionHistory rh = emptyRevisionHistoryState
    { listRequestSeq    = rh.listRequestSeq + 1
    , detailRequestSeq  = rh.detailRequestSeq + 1
    , compareRequestSeq = rh.compareRequestSeq + 1
    }

-- | ユーザー設定マルチ端末同期の現在ステータス (M54)。
data PrefsSyncStatus
    = PrefsSyncIdle
      -- ^ 未ログインまたは同期未開始
    | PrefsSyncSyncing
      -- ^ サーバと設定を送受信中
    | PrefsSyncSynced !Int !(Maybe UTCTime)
      -- ^ 同期済み (サーババージョン, 最終同期日時)
    | PrefsSyncPending
      -- ^ オフライン等で未送信のローカル設定変更が待機中
    | PrefsSyncError !Text
      -- ^ 同期エラー (競合リトライ上限到達・サイズ上限超過・通信障害等)
    deriving (Eq)

-- | ユーザー設定 @PUT@ の 409 競合時に自動プル→3-way マージ→再送信を行う最大回数。
maxPrefsConflictRetries :: Int
maxPrefsConflictRetries = 2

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
    { diffModalOpen        :: !Bool
      -- ^ 保存前差分確認モーダルを開いているか
    , saveDiffContext      :: !DiffBeforeSaveContext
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
    , saveDiffValidation   :: !(Maybe ValidationError)
      -- ^ ドラフト入力に検証エラーがある場合はその先頭エラー
    } deriving (Eq)

-- | 保存前差分確認モーダルの初期状態。
initialDiffBeforeSaveState :: DiffBeforeSaveState
initialDiffBeforeSaveState = DiffBeforeSaveState
    { diffModalOpen        = False
    , saveDiffContext      = SaveDiffContextLines defaultContextLines
    , saveDiffLineLimit    = defaultDiffLineLimit
    , saveDiffParsed       = ParsedDiff []
    , saveDiffAddedCount   = 0
    , saveDiffRemovedCount = 0
    , saveDiffTitleChange  = Nothing
    , saveDiffFmtChange    = Nothing
    , saveDiffFolderChange = Nothing
    , saveDiffTagsChange   = Nothing
    , saveDiffValidation   = Nothing
    }

-- | 保存前差分確認モーダルを閉じ、キャッシュ済み差分を解放する (コンテキスト行数設定は維持)。
closeDiffBeforeSaveState :: DiffBeforeSaveState -> DiffBeforeSaveState
closeDiffBeforeSaveState ds = initialDiffBeforeSaveState
    { saveDiffContext = ds.saveDiffContext
    }

-- | 保存前差分確認モーダルに本文またはメタデータの変更が含まれるか判定する。
diffBeforeSaveHasChanges :: DiffBeforeSaveState -> Bool
diffBeforeSaveHasChanges ds =
    not (null ds.saveDiffParsed.hunks)
        || isJust ds.saveDiffTitleChange
        || isJust ds.saveDiffFmtChange
        || isJust ds.saveDiffFolderChange
        || isJust ds.saveDiffTagsChange

-- | 直近保存済み 'Document' と現在の 'EditorDraft' から保存前差分モーダル状態を純粋に構築する。
buildDiffBeforeSaveState :: DiffBeforeSaveContext -> Document -> EditorDraft -> DiffBeforeSaveState
buildDiffBeforeSaveState ctxOpt doc currentDraft =
    let ctxInt :: Int
        ctxInt = case ctxOpt of
            SaveDiffContextLines n -> max minDiffContextLines n
            SaveDiffContextFull    -> maxBound

        parsed :: ParsedDiff
        parsed = generateDiffWithContext ctxInt (toText doc.body) (toText currentDraft.body)

        (addCnt, remCnt) = countParsedDiffChanges parsed

        mTitleChange :: Maybe (Text, Text)
        mTitleChange =
            if mkDocumentTitle currentDraft.titleInput /= Right doc.title
                then Just (toText doc.title, either (const currentDraft.titleInput) toText (mkDocumentTitle currentDraft.titleInput))
                else Nothing

        mFmtChange :: Maybe (DocumentFormat, DocumentFormat)
        mFmtChange =
            if currentDraft.format /= doc.format
                then Just (doc.format, currentDraft.format)
                else Nothing

        mFolderChange :: Maybe (Maybe FolderPath, Text)
        mFolderChange =
            if parseFolderInput currentDraft.folderInput /= Right doc.folder
                then Just (doc.folder, either (const currentDraft.folderInput) (maybe "" toText) (parseFolderInput currentDraft.folderInput))
                else Nothing

        mTagsChange :: Maybe (TagSet, Text)
        mTagsChange =
            if parseTagsInput currentDraft.tagsInput /= Right doc.tags
                then Just (doc.tags, either (const currentDraft.tagsInput) formatTagsInput (parseTagsInput currentDraft.tagsInput))
                else Nothing

        mValErr :: Maybe ValidationError
        mValErr = either Just (const Nothing) (validateEditorDraft currentDraft)
    in  DiffBeforeSaveState
            { diffModalOpen        = True
            , saveDiffContext      = ctxOpt
            , saveDiffLineLimit    = defaultDiffLineLimit
            , saveDiffParsed       = parsed
            , saveDiffAddedCount   = addCnt
            , saveDiffRemovedCount = remCnt
            , saveDiffTitleChange  = mTitleChange
            , saveDiffFmtChange    = mFmtChange
            , saveDiffFolderChange = mFolderChange
            , saveDiffTagsChange   = mTagsChange
            , saveDiffValidation   = mValErr
            }
  where
    countParsedDiffChanges :: ParsedDiff -> (Int, Int)
    countParsedDiffChanges pd = foldl' stepHunk (0, 0) pd.hunks

    stepHunk :: (Int, Int) -> DiffHunk -> (Int, Int)
    stepHunk acc h = foldl' stepLine acc h.lines

    stepLine :: (Int, Int) -> DiffLine -> (Int, Int)
    stepLine (!adds, !rems) dl = case dl.kind of
        AddedLine   -> (adds + 1, rems)
        RemovedLine -> (adds, rems + 1)
        ContextLine -> (adds, rems)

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
    , choices               :: !(Map Int ConflictChoice)
      -- ^ 競合ブロックインデックスごとの選択済み解決方針
    , metadataChoices       :: !(Map MetadataField MetadataChoice)
      -- ^ メタデータ項目ごとの採用方針 (未選択項目は既定でローカル側を採用)
    , isSavingMerge         :: !Bool
      -- ^ マージ結果保存 (@PUT@) 実行中フラグ
    , expandedCleanRegions  :: !(Set Int)
      -- ^ 展開表示している無競合 ('MergeClean') 領域のインデックス集合
    , lastJumpedConflictIdx :: !(Maybe Int)
      -- ^ 「次の未解決競合へ」で直近ジャンプした競合ブロック番号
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
    = MergeLoading !Int !DocumentId
      -- ^ 共通祖先リビジョンおよびサーバ最新文書を取得中 (リクエスト世代番号, 文書 ID)
    | MergeReady !MergeSession
      -- ^ 3-way マージ結果を表示・手動解決中
    deriving (Eq)

-- | Miso Model 内で保持する拡張機能の純粋カタログエントリ (メタデータ＋コマンドメタデータ)。
-- 実行関数を含めないことで 'ClientState' の 'Eq' / 'Show' 導出を維持する。
data ExtensionCatalogEntry = ExtensionCatalogEntry
    { metadata :: !ExtensionMetadata
      -- ^ 拡張機能の基本メタデータ
    , commands :: ![ExtensionCommandInfo]
      -- ^ 拡張機能が提供するコマンドメタデータ一覧
    } deriving (Eq)

-- | カタログから既定有効 (@defaultEnabled == True@) な拡張 ID 集合を算出する。
defaultEnabledExtensions :: [ExtensionCatalogEntry] -> Set ExtensionId
defaultEnabledExtensions entries =
    Set.fromList
        [ entry.metadata.extensionId
        | entry <- entries
        , entry.metadata.defaultEnabled
        ]

-- | ショートカットキー録音時に検出された重複競合の保留状態。
data PendingShortcutConflict = PendingShortcutConflict
    { conflictTarget     :: !ShortcutTarget
      -- ^ 新たにキーを割り当てようとしている対象操作
    , conflictChord      :: !KeyChord
      -- ^ 割り当て候補の正規化キーコード
    , conflictingTargets :: ![ShortcutTarget]
      -- ^ 同一キーが既に割り当てられている他操作一覧
    } deriving (Eq)

-- | ショートカット一覧モーダル内のカスタマイズ編集操作種別。
-- 'ClientAction' のコンストラクタ数増加による Wasm コードサイズ肥大化を抑えるため 1 型へ集約する。
data ShortcutEditorOp
    = OpToggleEditMode
      -- ^ 閲覧モード / カスタマイズ編集モードを切り替える
    | OpStartRecording !ShortcutTarget
      -- ^ 指定操作に対するキー録音を開始する
    | OpCancelRecording
      -- ^ 進行中のキー録音をキャンセルする
    | OpConfirmConflict
      -- ^ 保留中の重複競合について上書き適用を確定する
    | OpCancelConflict
      -- ^ 保留中の重複競合確認をキャンセルする
    | OpDisableTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを無効化 (拡張コマンドは割り当て解除) する
    | OpResetTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを既定値へ戻す
    | OpResetAll
      -- ^ すべてのカスタムショートカットを既定値へ一括リセットする
    | OpExportShortcutsJson
      -- ^ カスタムショートカット定義を JSON ファイルへエクスポートする
    | OpImportShortcutsJson
      -- ^ JSON ファイルからカスタムショートカット定義をインポートする
    deriving (Eq)

-- | ショートカット一覧モーダル内のカスタマイズ編集状態。
data ShortcutEditorState = ShortcutEditorState
    { isEditMode      :: !Bool
      -- ^ カスタマイズ編集モードを有効にしているか
    , recordingTarget :: !(Maybe ShortcutTarget)
      -- ^ 現在キー録音待機中の対象操作
    , pendingConflict :: !(Maybe PendingShortcutConflict)
      -- ^ 重複確認バナーで上書き可否の選択待ちになっている競合情報
    , validationError :: !(Maybe Text)
      -- ^ 禁止キー・非サポートキー等のインライン検証エラー文言
    } deriving (Eq)

-- | ショートカット編集状態の初期値 (閲覧モード・録音なし・エラーなし)。
emptyShortcutEditorState :: ShortcutEditorState
emptyShortcutEditorState = ShortcutEditorState
    { isEditMode      = False
    , recordingTarget = Nothing
    , pendingConflict = Nothing
    , validationError = Nothing
    }

-- | キーボードマクロの録画・協調リプレイ・回数指定モーダル・複数スロット管理モーダルの実行状態。
-- 巨大な 'ClientState' への直接フィールド増加を抑え、認証切替時のリセット漏れを防ぐため分離している。
data MacroUiState = MacroUiState
    { macroRecording        :: !Bool
      -- ^ 現在マクロ録画中か
    , macroStepCount        :: !Int
      -- ^ 録画中の累積ステップ数
    , macroRecordSeq        :: !Int
      -- ^ 録画セッション世代番号 (認証切替を跨いで単調増加)
    , macroActiveRecordId   :: !(Maybe Int)
      -- ^ 現在有効な録画セッション ID (停止要求後の EvtMacroRecorded 照合にも使用)
    , macroRecordingSlot    :: !(Maybe MacroSlotId)
      -- ^ 録画先スロット ID
    , macroReplaySeq        :: !Int
      -- ^ 協調リプレイ世代番号 (単調増加)
    , macroActiveReplayId   :: !(Maybe Int)
      -- ^ 現在進行中のリプレイセッション ID
    , macroRepeatModalOpen  :: !Bool
      -- ^ 回数指定 / 末尾まで再生モーダルを開いているか
    , macroRepeatSlotId     :: !MacroSlotId
      -- ^ 回数指定モーダルで選択中のスロット ID
    , macroRepeatCountInput :: !Text
      -- ^ 回数入力欄の生文字列
    , macroRepeatUntilEnd   :: !Bool
      -- ^ 「末尾 (最終行) まで繰り返す」チェック状態
    , macroRepeatError      :: !(Maybe Text)
      -- ^ 回数指定モーダル内のバリデーションエラー
    , macroManagerModalOpen :: !Bool
      -- ^ マクロ管理・スロット切替モーダルを開いているか
    , macroNewSlotName      :: !Text
      -- ^ 新規名前付きスロット保存欄の入力値
    , macroRenamingSlotId   :: !(Maybe MacroSlotId)
      -- ^ インライン名前変更中のスロット ID
    , macroRenameInput      :: !Text
      -- ^ インライン名前変更欄の入力値
    , macroManagerError     :: !(Maybe Text)
      -- ^ マクロ管理モーダル内のエラーメッセージ
    } deriving (Eq)

-- | キーボードマクロ実行・UI 状態の初期値。
emptyMacroUiState :: MacroUiState
emptyMacroUiState = MacroUiState
    { macroRecording        = False
    , macroStepCount        = 0
    , macroRecordSeq        = 0
    , macroActiveRecordId   = Nothing
    , macroRecordingSlot    = Nothing
    , macroReplaySeq        = 0
    , macroActiveReplayId   = Nothing
    , macroRepeatModalOpen  = False
    , macroRepeatSlotId     = quickSlotId
    , macroRepeatCountInput = "1"
    , macroRepeatUntilEnd   = False
    , macroRepeatError      = Nothing
    , macroManagerModalOpen = False
    , macroNewSlotName      = ""
    , macroRenamingSlotId   = Nothing
    , macroRenameInput      = ""
    , macroManagerError     = Nothing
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
    { backupModalOpen    :: !Bool
      -- ^ モーダルが開いているか
    , zipScope           :: !ZipExportScope
      -- ^ ZIP 出力の対象範囲 (稼働中全文書 / 現在絞込条件)
    , isZipExporting     :: !Bool
      -- ^ ZIP ストリーミング出力が実行中か
    , zipExportSeq       :: !Int
      -- ^ キャンセル・再実行・セッション切替時の古い非同期応答を棄却する世代番号
    , zipExportProgress  :: !(Maybe (Int, Int))
      -- ^ ZIP 出力の進捗 (完了件数, 総件数)
    , zipExportHandle    :: !(Maybe Int)
      -- ^ JS 側 'StreamingZipWriter' のアクティブハンドル
    , zipExportError     :: !(Maybe Text)
      -- ^ ZIP 出力で発生した直近エラー
    , selectedFileName   :: !(Maybe Text)
      -- ^ 選択されたバックアップ JSON ファイル名
    , parsedBundle       :: !(Maybe ParsedBackupBundle)
      -- ^ 解析・検証済みのバックアップバンドル
    , parseError         :: !(Maybe Text)
      -- ^ ファイル選択・JSON 解析で発生したエラー
    , conflictPolicy     :: !BackupRestoreConflictPolicy
      -- ^ 既存文書との衝突処理ポリシー
    , existingSummaries  :: !(Maybe [DocumentSummary])
      -- ^ 重複判定用に取得した全稼働中文書サマリ一覧
    , isLoadingExisting  :: !Bool
      -- ^ 重複判定用の既存文書サマリを取得中か
    , restoreExistingSeq :: !Int
      -- ^ 既存文書サマリ取得の世代番号
    , isRestoring        :: !Bool
      -- ^ バックアップ復元直列ループが実行中か
    , restoreSeq         :: !Int
      -- ^ 復元キャンセル・セッション切替時の世代番号
    , restoreProgress    :: !(Maybe (Int, Int))
      -- ^ バックアップ復元の進捗 (処理済み件数, 実行予定件数)
    , restoreLiveCounts  :: !(Int, Int, Int)
      -- ^ 復元実行中の (作成済み, スキップ済み, 失敗済み) カウンタ (キャンセル時の正確な集計用)
    , restoreFirstError  :: !(Maybe Text)
      -- ^ 復元実行中に発生した先頭エラー (キャンセル中断時のレポート引き継ぎ用)
    , restoreReport      :: !(Maybe BackupRestoreReport)
      -- ^ 直近の復元完了・中断レポート
    } deriving (Eq)

-- | バックアップ復元・ZIP 一括出力モーダルの初期状態。
initialBackupZipModalState :: BackupZipModalState
initialBackupZipModalState = BackupZipModalState
    { backupModalOpen    = False
    , zipScope           = ZipScopeAllActive
    , isZipExporting     = False
    , zipExportSeq       = 0
    , zipExportProgress  = Nothing
    , zipExportHandle    = Nothing
    , zipExportError     = Nothing
    , selectedFileName   = Nothing
    , parsedBundle       = Nothing
    , parseError         = Nothing
    , conflictPolicy     = BackupConflictCreateAll
    , existingSummaries  = Nothing
    , isLoadingExisting  = False
    , restoreExistingSeq = 0
    , isRestoring        = False
    , restoreSeq         = 0
    , restoreProgress    = Nothing
    , restoreLiveCounts  = (0, 0, 0)
    , restoreFirstError  = Nothing
    , restoreReport      = Nothing
    }

-- | 認証状態切替・ログアウト時に進行中の世代番号をインクリメントして状態を安全初期化する。
resetBackupZipModalState :: BackupZipModalState -> BackupZipModalState
resetBackupZipModalState bz = initialBackupZipModalState
    { zipExportSeq       = bz.zipExportSeq + 1
    , restoreExistingSeq = bz.restoreExistingSeq + 1
    , restoreSeq         = bz.restoreSeq + 1
    }

-- | API エラーがサーバ側クォータ (文書数上限・容量上限: HTTP 403 / 413) 到達かどうかを判定する。
isBackupRestoreQuotaError :: ApiClientError -> Bool
isBackupRestoreQuotaError (ClientApiError status apiErr) =
    status == 403 || status == 413 || apiErr.code == ErrForbidden || apiErr.code == ErrPayloadTooLarge
isBackupRestoreQuotaError (ClientHttpError status _) =
    status == 403 || status == 413
isBackupRestoreQuotaError _ = False

-- | クライアントコアの状態モデル (Miso Model)。
-- 本モジュールは 'tamatsuzura-common' と 'tamatsuzura-extension-api' のみに依存し、
-- 同梱拡張の具体実装には依存しない。
data ClientState = ClientState
    { connectionStatus             :: !ConnectionStatus
      -- ^ API サーバの疎通状態
    , networkStatus                :: !NetworkStatus
      -- ^ ブラウザのネットワークオンライン / オフライン状態
    , authState                    :: !AuthState
      -- ^ 認証セッション状態 (確認中 / 未認証フォーム / 認証済み)
    , authSessionSeq               :: !Int
      -- ^ 認証セッション世代番号 (ログアウト・401 失効・再ログイン時の古い非同期応答を完全に無視する)
    , isLoggingOut                 :: !Bool
      -- ^ ログアウト API 実行中フラグ
    , isRevalidatingAuth           :: !Bool
      -- ^ オフラインキャッシュ認証からの @GET /api/auth/me@ 再認証実行中フラグ (二重送信防止)
    , isCheckingVisibilityAuth     :: !Bool
      -- ^ タブフォアグラウンド復帰時 (@visibilitychange: visible@) の認証整合チェック実行中フラグ (二重送信防止)
    , mobilePane                   :: !MobilePane
      -- ^ モバイル画面での現在表示ペイン
    , editorViewMode               :: !EditorViewMode
      -- ^ 編集 / 分割 / プレビューの表示モード
    , filterState                  :: !FilterState
      -- ^ 文書一覧のフィルタ・検索状態
    , availableTags                :: ![Tag]
      -- ^ サーバから取得した既存タグ一覧
    , availableFolders             :: ![FolderPath]
      -- ^ サーバから取得した既存フォルダ一覧
    , folderCountsResponse         :: !FolderListResponse
      -- ^ フォルダ階層ツリー表示用のフォルダ別件数・ルート未分類件数・合計件数
    , collapsedFolders             :: !(Set FolderPath)
      -- ^ サイドバーのフォルダ階層ツリーで折りたたまれている親フォルダパス集合
    , pinningDocIds                :: !(Set DocumentId)
      -- ^ 現在 @PUT /api/documents/{id}/pin@ またはオフラインピン読込中の文書 ID 集合 (連打防止)
    , duplicatingDocId             :: !(Maybe DocumentId)
      -- ^ 現在複製処理中の元文書 ID (二重送信防止)
    , documentSummaries            :: ![DocumentSummary]
      -- ^ 取得済みの文書サマリ一覧
    , totalDocuments               :: !Int
      -- ^ サーバ側の総一致文書件数
    , serverListOffset             :: !Int
      -- ^ サーバ一覧ページネーションの現在取得済みオフセット (重複・削除ずれによる無限取得防止用)
    , listRequestSeq               :: !Int
      -- ^ 文書一覧取得リクエストの世代番号 (古い非同期応答の破棄に使用)
    , isLoadingDocuments           :: !Bool
      -- ^ 文書一覧読み込み中フラグ
    , isLoadingMoreDocuments       :: !Bool
      -- ^ 文書一覧の次ページ追加読み込み中フラグ
    , isCreatingDocument           :: !Bool
      -- ^ 新規文書作成中フラグ
    , isImportingDocument          :: !Bool
      -- ^ ローカルファイルインポート中フラグ
    , isBulkExporting              :: !Bool
      -- ^ 全文書一括エクスポート実行中フラグ
    , bulkExportSeq                :: !Int
      -- ^ 一括エクスポートのキャンセル・世代管理用単調増加番号
    , bulkExportProgress           :: !(Maybe (Int, Int))
      -- ^ 一括エクスポートの進捗 (完了件数, 総件数)
    , bulkExportHandle             :: !(Maybe Int)
      -- ^ 進行中のストリーミング一括エクスポート JS ハンドル (キャンセル・異常終了時の解放用)
    , isBulkTrashMutating          :: !Bool
      -- ^ ゴミ箱一括復元・一括完全削除実行中フラグ
    , bulkTrashSeq                 :: !Int
      -- ^ ゴミ箱一括操作のキャンセル・世代管理番号
    , bulkTrashProgress            :: !(Maybe (Int, Int))
      -- ^ ゴミ箱一括操作の進捗 (完了件数, 総件数)
    , confirmEmptyTrash            :: !Bool
      -- ^ 「ゴミ箱を空にする」二段階確認ダイアログ表示中か
    , confirmSoftDelete            :: !(Maybe DocumentId)
      -- ^ 未保存変更付き文書のゴミ箱移動確認ダイアログ対象文書 ID
    , pendingListReloadAfterCreate :: !Bool
      -- ^ ゴミ箱タブからの新規作成完了後に稼働中一覧を再取得するフラグ (POST/GET レース防止)
    , pendingListReloadAfterImport :: !Bool
      -- ^ ゴミ箱タブからのインポート完了後に稼働中一覧を再取得するフラグ
    , openingDocumentId            :: !(Maybe DocumentId)
      -- ^ 現在 GET 中の文書 ID (レース時の古い応答を無視するためのガード)
    , selectedRefreshSeq           :: !Int
      -- ^ 選択中文書の最新化 GET リクエスト世代番号 (同一文書再オープン・手動更新時の古い応答破棄用)
    , autoOpeningDraftId           :: !(Maybe DocumentId)
      -- ^ 起動時の自動ドラフト復元で GET 中の文書 ID
    , savingDocument               :: !(Maybe (DocumentId, EditorDraft))
      -- ^ 現在 PUT 保存中の (文書 ID, 送信時点のドラフト) (二重送信防止および保存中追加入力の保持)
    , savingBaseDocument           :: !(Maybe Document)
      -- ^ 保存送信開始時点のベース文書スナップショット (LRU 追い出し後の保存失敗時でも退避・キュー投入を保証)
    , mutatingDocumentId           :: !(Maybe DocumentId)
      -- ^ 現在ゴミ箱移動・復元・完全削除中の文書 ID
    , restoringRevisionDoc         :: !(Maybe DocumentId)
      -- ^ 現在過去リビジョン復元中の文書 ID (パネル開閉・文書切替を跨いで二重送信と競合を防止)
    , selectedDocument             :: !(Maybe Document)
      -- ^ 現在開いている保存済み文書スナップショット
    , draft                        :: !EditorDraft
      -- ^ 現在編集中のドラフト内容
    , draftBodyDirty               :: !Bool
      -- ^ 選択文書の本文と @draft.body@ に差分があるか (増分管理キャッシュ)
    , draftMetaDirty               :: !Bool
      -- ^ 選択文書のメタデータと @draft@ のタイトル/形式/フォルダ/タグに差分があるか (増分管理キャッシュ)
    , hasPendingEditorBody         :: !Bool
      -- ^ CodeMirror 6 側でデバウンス待ちの未同期本文変更があるか
    , lastBeforeUnloadGuard        :: !Bool
      -- ^ 直近ブラウザ側へ同期した @beforeunload@ 離脱確認ガード値
    , lastSyncedDraftContextKey    :: !(Maybe (DocumentId, UserId, Text, DocumentFormat, Text, Text, UTCTime))
      -- ^ 直近ブラウザ側ドラフトブリッジへ同期した軽量ドラフト文脈キー (本文コピーなしで離脱時 180ms 未送信分を同期フラッシュするため)
    , lastSyncedCursorContextKey   :: !(Maybe (UserId, DocumentId))
      -- ^ 直近ブラウザ側オフラインブリッジへ同期したカーソル回収文脈 @(ownerId, docId)@ (@pagehide@ / @visibilitychange@ 同期回収用)
    , previewDebounceSeq           :: !Int
      -- ^ 分割プレビュー更新デバウンスの世代番号 (古いタイマー応答を無視する)
    , hasCachedPreview             :: !Bool
      -- ^ プレビュー AST キャッシュが現在文書で 1 回以上同期済みか (空文書での不要フォールバック防止)
    , cachedPreviewSource          :: !Text
      -- ^ メモ化済み Markdown プレビューの元本文テキスト
    , cachedPreviewBlocks          :: ![LocatedMarkdownBlock]
      -- ^ メモ化済みソース行範囲付き Markdown プレビュー AST (プレビュー表示中かつ本文変更時のみ再パース)
    , previewRenderLimit           :: !Int
      -- ^ 大容量 Markdown プレビューの描画ブロック上限数 (VDOM 再描画負荷軽減用)
    , outlinePanelOpen             :: !Bool
      -- ^ ライブアウトラインパネルを開いているか
    , hasCachedOutline             :: !Bool
      -- ^ ライブアウトライン見出しキャッシュが現在文書で 1 回以上同期済みか
    , cachedOutlineSource          :: !Text
      -- ^ メモ化済みライブアウトラインの元本文テキスト
    , cachedOutlineHeadings        :: ![OutlineHeading]
      -- ^ メモ化済みライブアウトライン見出し一覧 (アウトライン表示中かつ本文変更時のみ再抽出)
    , storedDrafts                 :: !(Map DocumentId StoredDraft)
      -- ^ IndexedDB に退避されている現在ログイン中ユーザーの未保存ドラフト (文書 ID キー)
    , draftSyncState               :: !DraftSyncState
      -- ^ 現在編集中文書のローカルドラフト退避ステータス
    , restoredDraftDocId           :: !(Maybe DocumentId)
      -- ^ 未保存ドラフト復元バナーを表示中の対象文書 ID
    , staleDraftPrompt             :: !(Maybe StoredDraft)
      -- ^ サーバ側更新済みまたはゴミ箱内文書に残存する未適用ドラフト
    , orphanedDrafts               :: !(Map DocumentId StoredDraft)
      -- ^ サーバ側で 404 だった未保存ドラフト一覧 (複数件を個別に新規文書として救出可能)
    , cachedDocuments              :: !(Map DocumentId CachedDocument)
      -- ^ メモリ上に LRU 制限付きでキャッシュされている現在ログイン中ユーザーの本文付き文書 (文書 ID キー)
    , cachedDocSummaries           :: !(Map DocumentId CachedDocumentSummary)
      -- ^ 起動時に IndexedDB から読み込んだ本文抜きの軽量キャッシュメタデータ一覧 (32-bit Wasm メモリ最適化用)
    , cacheAccessSeq               :: !Int
      -- ^ メモリ上本文キャッシュの LRU アクセス順位用単調増加カウンタ
    , cacheAccessOrder             :: !(Map DocumentId Int)
      -- ^ メモリ上本文キャッシュの各文書 ID に対する直近アクセス順位
    , pendingSaves                 :: !(Map DocumentId PendingSyncSave)
      -- ^ オフライン中に保存された現在ログイン中ユーザーの未同期保存キュー (文書 ID キー)
    , syncConflicts                :: !(Map DocumentId SyncConflict)
      -- ^ 409 競合等でサーバを上書きせず安全退避されたローカル変更 (文書 ID キー)
    , syncingDocId                 :: !(Maybe DocumentId)
      -- ^ 現在バックグラウンド同期 PUT/POST 実行中の文書 ID
    , syncingItem                  :: !(Maybe PendingSyncSave)
      -- ^ 現在バックグラウンド同期中のスナップショット (同期完了時に後続保存を誤削除しないため保持)
    , syncSkippedDocIds            :: !(Set DocumentId)
      -- ^ 現在の同期パス内で一時エラー (5xx 等) となった文書 ID (Head-of-line blocking 回避用)
    , syncLockHeld                 :: !Bool
      -- ^ 本タブがクロス・タブ排他同期ロック (@navigator.locks@ / リース) を保持しているか
    , syncLockRequesting           :: !Bool
      -- ^ クロス・タブ排他同期ロック取得を非同期実行中か
    , retrySyncAfterLockFail       :: !Bool
      -- ^ ロック取得中に他タブの @TabSyncLockReleased@ を受信した場合の再試行フラグ
    , isServingOfflineCache        :: !Bool
      -- ^ 現在の文書一覧がオフラインキャッシュから表示されているか
    , offlineStoreLoading          :: !Bool
      -- ^ 起動時の IndexedDB オフラインストア読み込み (@OfflineSummariesLoaded@) 完了待ちか
    , draftsLoading                :: !Bool
      -- ^ 起動時の IndexedDB ドラフト一覧読み込み (@DraftsLoaded@) 完了待ちか
    , cursorPositionsLoading       :: !Bool
      -- ^ 起動時の IndexedDB カーソル・スクロール位置一覧読み込み (@CursorPositionsLoaded@) 完了待ちか
    , cursorPositions              :: !(Map DocumentId DocumentCursorPosition)
      -- ^ 現在ログイン中ユーザーの文書別カーソル・スクロール位置キャッシュ (文書 ID キー)
    , dirtyCursorDocIds            :: !(Set DocumentId)
      -- ^ サーバ未送信のカーソル・スクロール位置変更がある文書 ID 集合 (バッチ同期用)
    , cursorPushInFlight           :: !Bool
      -- ^ @PUT /api/auth/preferences/cursors@ バッチ送信実行中フラグ (二重送信抑止)
    , cursorTouchedInSession       :: !(Set DocumentId)
      -- ^ 現セッション内でユーザーが明示的にカーソル移動した文書 ID (遅延サーバ応答による巻き戻し防止)
    , cursorNeedsStamp             :: !(Set DocumentId)
      -- ^ 移動日時未添付イベントにより 'CursorPositionTimestamped' 待機中の文書 ID 集合
    , cursorPendingServerResp      :: !(Maybe CursorPositionsResponse)
      -- ^ 'CursorPositionsLoaded' 完了前に先行到着した 'ServerCursorPositionsLoaded' の保留応答 (IndexedDB 上書きレース防止)
    , pendingOfflineWrites         :: !Int
      -- ^ 完了待ちの重要 IndexedDB 書き込み件数 (@beforeunload@ 早期解除防止用)
    , failedOfflineWriteDocIds     :: !(Set DocumentId)
      -- ^ 重要 IndexedDB 書き込み失敗が未解消の文書 ID 集合 (文書単位で離脱保護を維持)
    , pendingSaveRollbacks         :: !(Map DocumentId (Document, Maybe PendingSyncSave))
      -- ^ オフライン保存の IndexedDB 書き込み失敗時に保存前状態へロールバックするためのスナップショット
    , conflictWriteRollbacks       :: !(Map DocumentId (Maybe PendingSyncSave, Maybe SyncConflict))
      -- ^ 競合退避の IndexedDB 書き込み失敗時に保存前状態へロールバックするためのスナップショット
    , localDocSeq                  :: !Int
      -- ^ オフライン新規文書作成時のローカル仮 ID 生成用単調増加連番
    , conflictMerge                :: !(Maybe ConflictMergeState)
      -- ^ 競合解決用 3-way マージモーダルの現在状態
    , mergeRequestSeq              :: !Int
      -- ^ 3-way マージ読み込みリクエストの世代番号
    , editorSyncVersion            :: !Int
      -- ^ CodeMirror 6 へ外部変更を同期するたびにインクリメントされるバージョン番号
    , editorStats                  :: !EditorStats
      -- ^ エディタの行数・文字数・カーソル位置
    , writingGoals                 :: !(Map DocumentId Int)
      -- ^ 文書別の目標文字数マップ (IndexedDB @user_ext_prefs@ へユーザー別永続化)
    , statsPopoverOpen             :: !Bool
      -- ^ ステータスバーの執筆統計詳細ポップオーバーが開いているか
    , goalInput                    :: !Text
      -- ^ 執筆統計ポップオーバー内の目標文字数入力欄の文字列
    , goalInputError               :: !(Maybe Text)
      -- ^ 目標文字数入力の検証エラー文言
    , cachedWritingStatsSource     :: !Text
      -- ^ 'cachedWritingStats' の算出元となった本文スナップショット (同一本文での再計算を回避)
    , cachedWritingStats           :: !WritingStats
      -- ^ 遅延メモ化された詳細執筆統計 (ポップオーバー展開時または目標文字数設定時のみ更新)
    , canUndo                      :: !Bool
      -- ^ エディタで Undo 可能か
    , canRedo                      :: !Bool
      -- ^ エディタで Redo 可能か
    , metadataPanelOpen            :: !Bool
      -- ^ フォルダ・タグ・形式の整理パネルを開いているか
    , searchPanel                  :: !SearchPanelState
      -- ^ エディタ内検索・置換パネルの状態
    , revisionHistory              :: !RevisionHistoryState
      -- ^ 過去リビジョン履歴閲覧・復元パネルの状態
    , extensionsPanelOpen          :: !Bool
      -- ^ 拡張機能管理・コマンド実行パネルを開いているか
    , enabledExtensions            :: !(Set ExtensionId)
      -- ^ 現在有効化されている拡張機能 ID の集合
    , extensionParams              :: !(Map (ExtensionId, CommandId) (Map Text Text))
      -- ^ 拡張コマンドごとのユーザー設定パラメータ値
    , commandPaletteOpen           :: !Bool
      -- ^ 統合コマンドパレット／文書クイックスイッチャーモーダルを開いているか
    , commandPaletteQuery          :: !Text
      -- ^ パレットの絞り込みクエリ
    , paletteMode                  :: !PaletteMode
      -- ^ パレットの表示モード (コマンドパレット / 文書クイックスイッチャー)
    , paletteActiveIndex           :: !Int
      -- ^ パレット内のキーボード選択中候補インデックス (0 始まり)
    , recentDocIds                 :: ![DocumentId]
      -- ^ 最近開いた文書 ID の MRU リスト (先頭が最新、最大 'maxRecentDocuments' 件)
    , recentCmdKeys                :: ![PaletteCommandKey]
      -- ^ 最近実行したコマンドキーの MRU リスト (先頭が最新、最大 'maxRecentCommands' 件)
    , pendingNavigation            :: !(Maybe PendingNavigation)
      -- ^ 未保存変更破棄の確認ダイアログ待ち遷移
    , pendingNavAfterSave          :: !(Maybe (DocumentId, PendingNavigation))
      -- ^ 「保存して移動」選択後、対象文書の保存完了時に実行する遷移先
    , pendingImportDiscardDocId    :: !(Maybe DocumentId)
      -- ^ 未保存確認モーダルでインポート続行を選んだ際に、実際のインポート成功時のみ破棄する旧文書 ID
    , confirmPermanentDelete       :: !(Maybe DocumentId)
      -- ^ 完全削除の二段階確認対象文書 ID
    , lastError                    :: !(Maybe Text)
      -- ^ 直近発生したユーザー向けエラーメッセージ
    , statusNotice                 :: !(Maybe StatusNotice)
      -- ^ フローティング・トーストとして表示中の通知 (自動消去またはスティッキー)
    , noticeSeqCounter             :: !Int
      -- ^ 通知トースト発行ごとに単調増加する世代カウンタ (セッション横断で単調増加し旧タイマー誤消去を防ぐ)
    , extensionCatalog             :: ![ExtensionCatalogEntry]
      -- ^ 結線層から登録された拡張機能のカタログ (メタデータ＋コマンド一覧)
    , tzOffsetMinutes              :: !Int
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , displaySettings              :: !DisplaySettings
      -- ^ テーマ・エディタ文字サイズの表示設定
    , guestDisplaySettings         :: !DisplaySettings
      -- ^ 未ログイン状態でのゲスト基準表示設定 (ログアウト・アカウント切替時の同期設定分離・復元用)
    , displaySettingsOpen          :: !Bool
      -- ^ 表示設定バーを展開中か
    , displayAdvancedOpen          :: !Bool
      -- ^ 表示設定バー内の詳細執筆設定（書体・行間・本文幅・行番号・折り返し・タイプライター）を展開中か
    , zenModeActive                :: !Bool
      -- ^ 集中（Zen）モード（ヘッダ・サイドバー・ツールバー・ステータスバー非表示）が有効か
    , headerMenuOpen               :: !Bool
      -- ^ モバイルヘッダのオーバーフローメニューを展開中か
    , toolbarMenuOpen              :: !Bool
      -- ^ モバイルエディタツールバーの「その他」メニューを展開中か
    , listFiltersExpandedOverride  :: !(Maybe Bool)
      -- ^ 狭幅コンパクト時の文書一覧詳細フィルタ展開状態の手動上書き (セッション内のみ、未指定時は自動折りたたみ)
    , isNarrowViewport             :: !Bool
      -- ^ モバイル狭幅 (@max-width: 899px@) か (@ModeSplit@ フォールバック・手動コンパクト判定用)
    , isCompactViewport            :: !Bool
      -- ^ 小型スマートフォン幅 (@max-width: 600px@) か (拡張クイックバー自動折りたたみ判定用)
    , hasCoarsePointer             :: !Bool
      -- ^ 主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) か (文書オープン時の自動フォーカス抑止判定用)
    , shortcutPlatform             :: !ShortcutPlatform
      -- ^ 実行環境のショートカット表記プラットフォーム (@PlatformStandard@ / @PlatformMac@)
    , customShortcuts              :: !CustomShortcutMap
      -- ^ ユーザー別のカスタムショートカット設定マップ (標準 37 操作 + 拡張コマンド)
    , macroStore                   :: !MacroStore
      -- ^ ユーザー別のキーボードマクロ複数スロット・直前再生設定
    , macroUiState                 :: !MacroUiState
      -- ^ キーボードマクロ録画・再生・モーダルの実行時状態
    , userPrefsMutationSeq         :: !Int
      -- ^ 拡張設定・カスタムショートカット・同期表示設定のローカル更新世代番号 (非同期読込の遅延到着による巻き戻し防止用)
    , prefsVersion                 :: !Int
      -- ^ サーバ側ユーザー設定同期の最終確定バージョン (0 は未保存)
    , prefsDirty                   :: !Bool
      -- ^ サーバ未送信のローカル設定変更があるか
    , prefsLastSyncedPayload       :: !(Maybe UserPreferencesPayload)
      -- ^ 直近同期確定時の共通祖先ペイロード (409 競合・オフライン復帰時の 3-way マージ用)
    , prefsLocalLoaded             :: !Bool
      -- ^ 現認証セッションで IndexedDB @user_ext_prefs@ 読込が完了したか
    , prefsLocalLoading            :: !Bool
      -- ^ 起動時の IndexedDB @user_ext_prefs@ 読込が現在進行中か (未完了中の上書き破壊を防止)
    , prefsLocalBasePayload        :: !(Maybe UserPreferencesPayload)
      -- ^ 初回サーバ同期前の 3-way マージ基準となるローカル初期スナップショット
    , prefsPreEditDisplay          :: !(Maybe SyncedDisplaySettings)
      -- ^ セッション内で初回表示設定編集を行う直前の 11 項目スナップショット (未編集項目のサーバ値保護用)
    , prefsUserDisplayLoadedOrEdited :: !Bool
      -- ^ 現認証セッションでユーザー固有表示設定が読込または明示編集済みか (ゲスト設定の誤同期防止)
    , prefsServerLoaded            :: !Bool
      -- ^ 現認証セッションで @GET /api/auth/preferences@ 読込が完了したか
    , prefsPendingServerResp       :: !(Maybe UserPreferencesResponse)
      -- ^ IndexedDB 読込完了前に到着したサーバ設定応答の保留バッファ
    , prefsPushInFlight            :: !Bool
      -- ^ @PUT /api/auth/preferences@ 実行中フラグ (単一直列化・連打集約ゲート)
    , prefsNeedPullAfterPush       :: !Bool
      -- ^ 進行中の設定 @PUT@ 完了後にサーバ設定再取得を行うべきか (表示設定同期の再有効化時)
    , prefsConflictRetries         :: !Int
      -- ^ 連続 409 競合に対する自動マージ再試行カウンタ (上限 'maxPrefsConflictRetries')
    , prefsSyncStatus              :: !PrefsSyncStatus
      -- ^ マルチ端末ユーザー設定同期の現在ステータス
    , registrationEnabled          :: !Bool
      -- ^ サーバの @GET /api/health@ が報告する新規登録可否フラグ (既定 'True')
    , accountSettings              :: !AccountSettingsState
      -- ^ アカウント設定モーダル (表示名・パスワード・全端末セッション管理) の状態
    , exportModalOpen              :: !Bool
      -- ^ 形式変換エクスポートモーダルを開いているか
    , shortcutsModalOpen           :: !Bool
      -- ^ キーボードショートカット一覧ヘルプモーダルを開いているか
    , shortcutEditor               :: !ShortcutEditorState
      -- ^ ショートカット一覧モーダル内のカスタマイズ編集・キー録音状態
    , shortcutsTransferError       :: !(Maybe Text)
      -- ^ ショートカット定義 JSON エクスポート／インポート時のエラー文言 (モバイルタッチ端末でも表示維持)
    , exportOptions                :: !ExportConversionOptions
      -- ^ 形式変換エクスポートモーダルで選択中の出力オプション
    , initialRoutePending          :: !Bool
      -- ^ 'Initialize' で発行した初期 URL パス読み取り ('InitialRouteLoaded') の到着待ちか
    , pendingDeepLinkDocId         :: !(Maybe DocumentId)
      -- ^ 起動時 URL (@/documents/<docId>@) から指定された保留中のディープリンク文書 ID
    , pendingRouteError            :: !(Maybe Text)
      -- ^ 起動時 URL 解析で検出したエラー文言 (認証ブートストラップ完了直後のリセットで消えないよう保持)
    , suppressInitialDraftAutoOpen :: !Bool
      -- ^ 起動時の不正 URL 復帰直後に既存ドラフト自動復元がエラーを打ち消して別文書へ遷移するのを抑止するフラグ
    , openingHistoryMode           :: !(Maybe HistoryMode)
      -- ^ 現在読み込み中 ('openingDocumentId') の文書オープン成功時に適用する History API 更新モード
    , openingFromDeepLink          :: !Bool
      -- ^ 現在読み込み中の文書オープンがディープリンクまたは @popstate@ 由来か (失敗時にルート URL へ復帰)
    , appBasePath                  :: !AppBasePath
      -- ^ 同一オリジンのアプリベースパス (文書一覧リンクの @href@ 生成に利用)
    , versionInfo                  :: !VersionInfoModalState
      -- ^ バージョン情報・Service Worker 稼働状態モーダルの状態
    , backupZip                    :: !BackupZipModalState
      -- ^ JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダルの状態
    , diffViewMode                 :: !DiffDisplayMode
      -- ^ 差分表示の希望レイアウトモード (Unified / Side-by-Side。狭幅・コンパクト時は実効 Unified へフォールバック)
    , diffBeforeSave               :: !DiffBeforeSaveState
      -- ^ 保存前差分確認モーダルの状態
    } deriving (Eq)

-- | クライアント MVU ループで処理するアクション。
data ClientAction
    = Initialize
      -- ^ マウント時の初回ヘルスチェック・認証セッション確認 (@GET /api/auth/me@) トリガ
    | InitialRouteLoaded !Text
      -- ^ 起動時に読み取ったブラウザ初期パス (@window.location.pathname@)
    | BrowserPopState !Text
      -- ^ ブラウザの戻る／進む (@popstate@) イベントで通知された遷移先パス
    | ClientPreferencesLoaded !Int !DisplaySettings
      -- ^ 起動時のローカルタイムゾーンオフセットと表示設定の読み込み完了
    | GuestDisplaySettingsLoaded !DisplaySettings
      -- ^ 起動時の未ログイン用ゲスト基準表示設定の読み込み完了
    | SetSyncDisplaySettings !Bool
      -- ^ 端末共通表示設定 (11 項目) のマルチ端末サーバ同期 ON/OFF を切り替える (端末固有設定)
    | ToggleDisplaySettings
      -- ^ 表示設定バー (ダークモード・文字サイズ) の開閉
    | ToggleDisplayAdvancedSettings
      -- ^ 表示設定バー内の詳細執筆設定セクションの開閉
    | ToggleHeaderMenu
      -- ^ モバイルヘッダのオーバーフローメニュー開閉
    | ToggleToolbarMenu
      -- ^ モバイルエディタツールバーの「その他」メニュー開閉
    | CloseOverflowMenus
      -- ^ ヘッダ・ツールバーのオーバーフローメニューを閉じる
    | ViewportNarrowChanged !Bool
      -- ^ ビューポート幅のモバイル狭幅 (@max-width: 899px@) 変化通知
    | ViewportCompactChanged !Bool
      -- ^ ビューポート幅の小型スマートフォン幅 (@max-width: 600px@) 変化通知
    | CoarsePointerChanged !Bool
      -- ^ 主入力装置の粗ポインタ (@pointer: coarse@) 変化通知
    | PlatformDetected !ShortcutPlatform
      -- ^ 起動時のショートカット表記プラットフォーム判定結果通知
    | SetThemeMode !ThemeMode
      -- ^ 配色テーマの変更
    | SetEditorFontSize !EditorFontSize
      -- ^ エディタ文字サイズの変更
    | SetLayoutDensity !LayoutDensity
      -- ^ UI レイアウト密度 (自動・標準・コンパクト) の変更
    | SetMobileToolbarPosition !MobileToolbarPosition
      -- ^ スマートフォン狭幅向けエディタ操作バー配置 (上部・下部右手・下部左手) の変更
    | SetShowInvisibles !Bool
      -- ^ エディタ内の不可視文字（全角・半角スペース・タブ・行末空白・改行）可視化の切替
    | SetEditorFontFamily !EditorFontFamily
      -- ^ エディタ・プレビュー書体 (等幅 / ゴシック / 明朝) の変更
    | SetEditorLineHeight !EditorLineHeight
      -- ^ エディタ・プレビュー行間 (狭め / 標準 / 広め) の変更
    | SetEditorContentWidth !EditorContentWidth
      -- ^ エディタ・プレビュー本文最大幅 (全幅 / 読書幅) の変更
    | SetShowLineNumbers !Bool
      -- ^ エディタ行番号ガター表示の切替
    | SetLineWrapping !Bool
      -- ^ エディタ長行折り返しの切替
    | SetTypewriterScroll !Bool
      -- ^ タイプライタースクロール (カーソル行の中央追従) の切替
    | ToggleDesktopSidebar
      -- ^ デスクトップ広幅 (@>= 900px@) での文書一覧サイドバー折りたたみ／展開の切替
    | SetSplitRatioPercent !Int
      -- ^ 分割ペイン幅比率 (%) の設定 (20〜80 へクランプしてローカル永続化)
    | ResetSplitRatio
      -- ^ 分割ペイン幅比率を既定 50:50 へリセットする
    | SetScrollSyncEnabled !Bool
      -- ^ 分割表示時のエディタ↔プレビュー双方向スクロール同期の ON/OFF 切替
    | SetPreviewWritingDirection !PreviewWritingDirection
      -- ^ Markdown プレビューの書字方向 (横書き / 縦書き) の変更
    | ToggleZenMode
      -- ^ 集中（Zen）モードの切替
    | ExitZenMode
      -- ^ 集中（Zen）モードの解除
    | FoldAllEditor
      -- ^ Markdown 見出しセクションおよびフェンスドコードブロックをすべて折りたたむ
    | UnfoldAllEditor
      -- ^ エディタ内の折りたたみをすべて展開する
    | ToggleOutlinePanel
      -- ^ ライブアウトラインパネルの開閉を切り替える
    | CloseOutlinePanel
      -- ^ ライブアウトラインパネルを閉じる
    | JumpToOutlineHeading !Int !Text
      -- ^ ライブアウトラインの指定見出し（1 始まりソース行番号, プレビューアンカー ID）へジャンプする
    | ToggleMdHelperBar
      -- ^ Markdown 入力補助バーの展開・折りたたみ切替
    | ToggleExtQuickBar
      -- ^ エディタ下段の拡張クイックバーの展開・折りたたみ切替
    | ToggleListFilters
      -- ^ 文書一覧サイドバーの詳細フィルタ・並び順領域の展開・折りたたみ切替
    | ApplyMarkdownSnippet !Text !Text !Bool
      -- ^ Markdown 入力補助バーからスニペット挿入を実行 (前置, 後置, 行頭前置か)
    | ToggleInlineFormat !InlineFormatKind
      -- ^ Markdown インライン装飾 (太字・斜体・取り消し線・コード・傍点) をトグル適用する
    | SetHeadingLevel !HeadingLevel
      -- ^ 選択行の見出しレベル (0..6) を設定・切替・解除する
    | ToggleListFormat !ListFormatKind
      -- ^ 選択行のリスト書式 (箇条書き・番号付き・チェックリスト) を切替・トグル解除する
    | ToggleBlockquote
      -- ^ 選択行の引用 (@> @) をトグル適用・解除する
    | InsertLinkSnippet
      -- ^ 選択テキスト (URL 判定付き) へ Markdown リンクをスマート挿入する
    | ToggleShortcutsModal
      -- ^ キーボードショートカット一覧ヘルプモーダルの開閉を切り替える
    | CloseShortcutsModal
      -- ^ キーボードショートカット一覧ヘルプモーダルを閉じる
    | ShortcutEditorAct !ShortcutEditorOp
      -- ^ ショートカット一覧モーダル内のカスタマイズ編集・録音・リセット操作
    | ApplyRubySnippet !Text !Text !Text
      -- ^ Markdown 入力補助バーからルビスニペット挿入を実行 (親文字開始記号, 読み開始記号, 読み終了記号)
    | EditorIndentMore
      -- ^ 選択行のインデントを 1 段深くする
    | EditorIndentLess
      -- ^ 選択行のインデントを 1 段浅くする
    | RefreshAll
      -- ^ 認証済み時は一覧・タグ・フォルダ再取得、未認証時は接続・セッション再確認
    | HealthChecked !(Either ApiClientError HealthStatus)
      -- ^ @GET /api/health@ の結果受信
    | AuthSessionChecked !Int !(Either ApiClientError AuthSessionResponse)
      -- ^ @GET /api/auth/me@ の結果受信 (認証セッション世代番号, 結果)
    | OfflineAuthProfileLoaded !Int !UTCTime !(Either Text (Maybe CachedAuthProfile))
      -- ^ オフライン起動時の IndexedDB キャッシュ済み認証プロフィール読み込み結果 (世代番号, 検証時刻, 結果)
    | AuthSessionRevalidated !Int !Bool !(Either ApiClientError AuthSessionResponse)
      -- ^ オフラインキャッシュ認証状態からのオンライン復帰時 @GET /api/auth/me@ 再認証結果 (世代番号, 手動再読込由来か, 結果)
    | SwitchAuthMode !AuthFormMode
      -- ^ ログイン / 新規登録タブの切替
    | UpdateAuthUsername !Text
      -- ^ 認証フォームのユーザー名入力変更
    | UpdateAuthDisplayName !Text
      -- ^ 認証フォームの表示名入力変更
    | UpdateAuthPassword !Text
      -- ^ 認証フォームのパスワード入力変更
    | UpdateAuthPasswordConfirm !Text
      -- ^ 認証フォームの確認用パスワード入力変更
    | ToggleAuthPasswordVisibility
      -- ^ 認証フォームのパスワード表示/非表示切替
    | ToggleAuthPasswordConfirmVisibility
      -- ^ 認証フォームの確認用パスワード表示/非表示切替
    | SubmitAuthForm
      -- ^ ログインまたは新規登録フォームの送信
    | AuthSubmitted !Int !AuthFormMode !(Either ApiClientError AuthSessionResponse)
      -- ^ @POST /api/auth/login@ または @POST /api/auth/register@ の結果受信
    | RequestLogout
      -- ^ ログアウト要求 (未保存変更があれば確認ダイアログ)
    | LoggedOut !Int !(Either ApiClientError ())
      -- ^ @POST /api/auth/logout@ の結果受信 (認証セッション世代番号, 結果)
    | DocumentsLoaded !Int !Int !(Either ApiClientError DocumentListResponse)
      -- ^ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
    | LoadMoreDocuments
      -- ^ 文書一覧・ゴミ箱の次ページを追加読み込みする (@offset = length documentSummaries@)
    | MoreDocumentsLoaded !Int !Int !Int !(Either ApiClientError DocumentListResponse)
      -- ^ 次ページ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
    | SelectSortOrder !DocumentSortOrder
      -- ^ 文書一覧のソート順を切り替える
    | TagsLoaded !Int !(Either ApiClientError TagListResponse)
      -- ^ @GET /api/tags@ の結果受信 (認証セッション世代番号, 結果)
    | FoldersLoaded !Int !DocumentStatusFilter !(Either ApiClientError FolderListResponse)
      -- ^ @GET /api/folders?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
    | RequestStatusFilter !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱タブの切替要求 (未保存変更があれば確認ダイアログ)
    | UpdateListSearchInput !Text
      -- ^ 文書一覧の検索入力欄の変更
    | SubmitListSearch
      -- ^ 文書一覧の検索実行
    | SelectFilterTag !(Maybe Tag)
      -- ^ タグフィルタの変更
    | SelectFilterFolder !FolderSelection
      -- ^ フォルダフィルタの変更 (すべて / 未分類ルート / 指定フォルダ)
    | ToggleFolderTreeExpand !FolderPath
      -- ^ フォルダ階層ツリーの指定親フォルダの折りたたみ／展開を切り替える
    | ToggleIncludeSubfolders !Bool
      -- ^ サブフォルダ含むオプションの変更
    | ClearFilters
      -- ^ 検索・タグ・フォルダフィルタの一括解除
    | TogglePinDocument !DocumentId
      -- ^ 指定稼働中文書のピン留め状態を切り替える (オンライン軽量 API / オフラインキュー両対応)
    | DocumentPinToggled !Int !DocumentId !Bool !(Either ApiClientError DocumentSummary)
      -- ^ @PUT /api/documents/{id}/pin@ の結果受信 (認証セッション世代番号, 文書 ID, 目標状態, 結果)
    | OfflinePinSourceLoaded !Int !DocumentId !Bool !(Either Text (Maybe CachedDocument))
      -- ^ オフラインピン切替時の IndexedDB 本文キャッシュ取得結果
    | DuplicateDocument !DocumentId
      -- ^ 指定稼働中文書を複製して新規文書として作成する (未保存変更があれば確認ダイアログ)
    | DuplicateSourceLoaded !Int !DocumentId !(Either ApiClientError Document)
      -- ^ オンライン複製時の元文書 @GET /api/documents/{id}@ 取得結果
    | DocumentDuplicated !Int !(Either ApiClientError Document)
      -- ^ オンライン複製 @POST /api/documents@ の結果受信
    | OfflineDuplicateSourceLoaded !Int !DocumentId !(Either Text (Maybe CachedDocument))
      -- ^ オフライン複製時の IndexedDB 本文キャッシュ取得結果
    | LocalDocumentDuplicated !Int !Document !PendingSyncSave
      -- ^ オフライン複製ローカル文書の確定結果
    | RequestOpenDocument !DocumentId
      -- ^ 文書を開く要求 (未保存変更があれば確認ダイアログ)
    | DocumentLoaded !Int !DocumentId !(Either ApiClientError Document)
      -- ^ @GET /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | SelectedDocumentRefreshed !Int !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 同一文書再オープン・手動更新時の選択中文書再取得結果受信 (認証セッション世代番号, リフレッシュ世代番号, 文書 ID, 結果)
    | RequestCreateDocument
      -- ^ 新規文書作成要求 (未保存変更があれば確認ダイアログ)
    | DocumentCreated !Int !(Either ApiClientError Document)
      -- ^ @POST /api/documents@ の結果受信 (認証セッション世代番号, 結果)
    | LocalDocumentCreated !Int !Document !PendingSyncSave
      -- ^ オフライン新規文書作成の確定結果 (認証セッション世代番号, 仮文書, 未同期作成キュー項目)
    | ReturnToList
      -- ^ モバイルで一覧画面へ戻る要求 (未保存変更があれば確認ダイアログ)
    | ConfirmDiscardNavigation
      -- ^ 未保存変更破棄を確認して保留中の遷移を実行する
    | ConfirmSaveAndNavigate
      -- ^ 未保存変更を保存してから保留中の遷移を実行する
    | CancelPendingNavigation
      -- ^ 未保存変更破棄の確認ダイアログを閉じる
    | UpdateDraftTitle !Text
      -- ^ タイトル入力変更
    | UpdateDraftFormat !DocumentFormat
      -- ^ 文書フォーマット切替
    | UpdateDraftFolder !Text
      -- ^ フォルダ入力変更
    | SelectDraftFolderSuggestion !FolderPath
      -- ^ 整理パネルの既存フォルダ候補タップによる選択・解除 (選択中再タップでルート未設定へ解除)
    | UpdateDraftTags !Text
      -- ^ タグ入力変更
    | ToggleDraftTagSuggestion !Tag
      -- ^ 整理パネルの既存タグ候補タップによる追加・解除・末尾トークン補完
    | ToggleMetadataPanel
      -- ^ 整理メタデータパネルの開閉
    | SetEditorViewMode !EditorViewMode
      -- ^ 編集 / 分割 / プレビューモードの切替
    | SaveCurrentDocument
      -- ^ 現在文書の明示的保存 (@PUT /api/documents/{id}@)
    | DocumentSaved !Int !DocumentId !(Either ApiClientError Document)
      -- ^ @PUT /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | EditorUndoClicked
      -- ^ Undo ボタン押下
    | EditorRedoClicked
      -- ^ Redo ボタン押下
    | EditorEventReceived !EditorEvent
      -- ^ CodeMirror 6 ブリッジからのイベント受信
    | PendingBodySynced !ClientAction !(Maybe PendingEditorBody)
      -- ^ 保存・切替・拡張等の直前に CodeMirror 6 のデバウンス待ち本文を回収した結果と継続アクション
    | FlushSplitPreview !Int
      -- ^ 分割プレビューのデバウンス完了通知 (世代番号)
    | ToggleSearchPanel !Bool
      -- ^ 検索/置換パネルの開閉 (置換欄同時展開フラグ)
    | ToggleReplaceRow
      -- ^ 検索パネル内の置換入力行の開閉
    | CloseSearchPanel
      -- ^ 検索/置換パネルを閉じてハイライトを解除する
    | UpdateSearchQuery !Text
      -- ^ エディタ内検索語の入力変更
    | UpdateReplaceText !Text
      -- ^ エディタ内置換語の入力変更
    | ToggleSearchCaseSensitive
      -- ^ 大文字・小文字区別トグル
    | ToggleSearchWholeWord
      -- ^ 単語単位一致トグル
    | ToggleSearchRegex
      -- ^ 正規表現モードトグル
    | FindNextMatch
      -- ^ 次の一致へ移動
    | FindPrevMatch
      -- ^ 前の一致へ移動
    | ReplaceCurrentMatch
      -- ^ 現在一致を置換
    | ReplaceAllMatches
      -- ^ すべて置換
    | SoftDeleteDocument !DocumentId
      -- ^ 文書をゴミ箱へ移動 (@DELETE /api/documents/{id}@; 未保存ドラフトがある場合は確認モーダル経由)
    | ConfirmSoftDeleteDocument !DocumentId
      -- ^ 未保存ドラフト破棄を承認して指定文書をゴミ箱へ移動する
    | CancelSoftDeleteDocument
      -- ^ 未保存ドラフト付き文書のゴミ箱移動確認モーダルを閉じる
    | DocumentSoftDeleted !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 論理削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | RestoreDocument !DocumentId
      -- ^ ゴミ箱内の文書を復元 (@POST /api/documents/{id}/restore@)
    | DocumentRestored !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 復元の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | RequestPermanentDelete !DocumentId
      -- ^ 完全削除の確認ダイアログを表示する
    | CancelPermanentDelete
      -- ^ 完全削除の確認ダイアログを閉じる
    | ConfirmPermanentDelete !DocumentId
      -- ^ 完全削除を確定実行する (@DELETE /api/documents/{id}/permanent@)
    | DocumentPermanentlyDeleted !Int !DocumentId !(Either ApiClientError ())
      -- ^ 完全削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | ToggleExtensionsPanel
      -- ^ 拡張機能管理パネルの開閉
    | ToggleExtensionEnabled !ExtensionId
      -- ^ 指定した拡張機能の有効・無効を切り替える
    | UpdateExtensionParam !ExtensionId !CommandId !Text !Text
      -- ^ 拡張コマンドの設定パラメータを更新する (拡張 ID, コマンド ID, キー, 値)
    | ToggleCommandPalette
      -- ^ 拡張コマンドパレットモーダルの開閉
    | OpenQuickSwitcher
      -- ^ 文書クイックスイッチャーモーダルの開閉
    | SetPaletteMode !PaletteMode
      -- ^ パレットモード (文書切替 / コマンド) の切替
    | CloseCommandPalette
      -- ^ 拡張コマンドパレット／文書クイックスイッチャーモーダルを閉じる
    | UpdateCommandPaletteQuery !Text
      -- ^ パレットの検索クエリを更新し選択インデックスを先頭へリセットする
    | PaletteMoveSelection !Int
      -- ^ パレット内のキーボード選択インデックスを循環移動する
    | PaletteConfirmSelection
      -- ^ パレット内で現在ハイライト中の候補を確定実行する
    | SelectQuickSwitcherDocument !DocumentId
      -- ^ 文書クイックスイッチャーから指定文書へ切り替える
    | ExecutePaletteAppCommand !AppCommandId
      -- ^ コマンドパレットからアプリ主要操作を実行する
    | ExecutePaletteExtensionCommand !ExtensionId !CommandId
      -- ^ コマンドパレットから同梱拡張コマンドを実行し MRU へ記録する
    | ExecutePaletteMacroBasic !MacroBasicCommand
      -- ^ コマンドパレットからマクロ基本操作を実行し MRU へ記録する
    | ExecutePaletteMacroSlot !MacroSlotId
      -- ^ コマンドパレットから個別マクロスロットを直接 1 回再生し MRU へ記録する
    | UserExtensionPrefsLoaded !Int !Int !UserId !(Either Text (Maybe UserExtensionPrefs))
      -- ^ IndexedDB からユーザー別の拡張機能・ショートカット設定を読み込んだ結果 (認証世代, ローカル変更世代, 所有者, 結果)
    | RequestBulkExport
      -- ^ 稼働中文書を JSON バックアップとして一括エクスポートする
    | CancelBulkExport
      -- ^ 実行中の一括エクスポートをキャンセルする
    | BulkExportPageLoaded !Int !Int ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ 一括エクスポート用の文書一覧ページ取得結果 (認証世代, 出力世代, 収集済みサマリ, 結果)
    | BulkExportDocLoaded !Int !Int !Int !Int !Int ![DocumentSummary] ![PendingSyncSave] !(Either ApiClientError Document)
      -- ^ 一括エクスポート用の単一文書本文取得結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 残サマリ, 未同期ローカル専用文書, 結果)
    | BulkExportDocAppended !Int !Int !Int !Int !Int ![DocumentSummary] ![PendingSyncSave] !(Either Text ())
      -- ^ 一括エクスポート用の単一文書ストリーム追記結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 残サマリ, 未同期ローカル専用文書, 結果)
    | BulkExportStreamStarted !Int !Int ![DocumentSummary] ![PendingSyncSave] !(Either Text Int)
      -- ^ ストリーミング一括エクスポート開始結果 (認証世代, 出力世代, サーバサマリ, 未同期ローカル専用文書, ハンドル結果)
    | OfflineBulkExportLoaded !Int !Int !(Either Text [CachedDocumentSummary])
      -- ^ オフライン一括エクスポート用のキャッシュサマリ一覧読込結果 (認証世代, 出力世代, 結果)
    | OfflineBulkExportStreamStarted !Int !Int ![DocumentId] ![PendingSyncSave] !(Either Text Int)
      -- ^ オフラインストリーミング一括エクスポート開始結果 (認証世代, 出力世代, 対象ID一覧, ローカル専用未同期, ハンドル結果)
    | OfflineBulkExportDocLoaded !Int !Int !Int !Int !Int !DocumentId ![DocumentId] ![PendingSyncSave] !(Either Text (Maybe CachedDocument))
      -- ^ オフライン一括エクスポート用の単一キャッシュ文書読込結果
    | OfflineBulkExportDocAppended !Int !Int !Int !Int !Int ![DocumentId] ![PendingSyncSave] !(Either Text ())
      -- ^ オフライン一括エクスポート用の単一文書ストリーム追記結果
    | BulkExportFinished !Int !(Either ApiClientError (Either Text Int))
      -- ^ 全文書一括エクスポートの完了結果 (セッション世代番号, 認証エラー / 実行結果件数)
    | OpenBackupZipModal
      -- ^ バックアップ復元・フォルダ階層 ZIP 一括出力モーダルを開く
    | CloseBackupZipModal
      -- ^ バックアップ復元・フォルダ階層 ZIP 一括出力モーダルを閉じる
    | SetZipExportScope !ZipExportScope
      -- ^ ZIP 一括出力の対象範囲を切り替える (稼働中全文書 / 現在絞込条件)
    | RequestZipExport
      -- ^ フォルダ階層＋YAML Frontmatter 付き ZIP 一括エクスポートを開始する
    | CancelZipExport
      -- ^ 進行中の ZIP 一括エクスポートをキャンセルする
    | ZipExportPageLoaded !Int !Int !ZipExportScope ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ ZIP 出力用の文書一覧ページ取得結果 (認証世代, ZIP世代, 対象範囲, 蓄積サマリ, 結果)
    | ZipExportStreamStarted !Int !Int ![DocumentSummary] ![PendingSyncSave] !(Set Text) !(Either Text Int)
      -- ^ ZIP ストリーミング出力の開始結果 (認証世代, ZIP世代, 対象サマリ, ローカル専用未同期, 予約パス集合, ハンドル)
    | ZipExportDocLoaded !Int !Int !Int !Int !Int !(Set Text) ![DocumentSummary] ![PendingSyncSave] !(Either ApiClientError Document)
      -- ^ ZIP 出力用の単一文書本文取得結果
    | ZipExportDocAppended !Int !Int !Int !Int !Int !(Set Text) ![DocumentSummary] ![PendingSyncSave] !(Either Text ())
      -- ^ ZIP 出力用の単一エントリ追記結果
    | OfflineZipExportLoaded !Int !Int !ZipExportScope !(Maybe (Set DocumentId)) !(Either Text [CachedDocumentSummary])
      -- ^ オフライン ZIP 出力用のキャッシュサマリ一覧および本文検索一致 ID 取得結果
    | OfflineZipExportStreamStarted !Int !Int ![DocumentId] ![PendingSyncSave] !(Set Text) !(Either Text Int)
      -- ^ オフライン ZIP ストリーミング開始結果
    | OfflineZipExportDocLoaded !Int !Int !Int !Int !Int !(Set Text) !DocumentId ![DocumentId] ![PendingSyncSave] !(Either Text (Maybe CachedDocument))
      -- ^ オフライン ZIP 出力用の単一キャッシュ文書読込結果
    | OfflineZipExportDocAppended !Int !Int !Int !Int !Int !(Set Text) ![DocumentId] ![PendingSyncSave] !(Either Text ())
      -- ^ オフライン ZIP 出力用の単一エントリ追記結果
    | ZipExportFinished !Int !Int !(Either ApiClientError (Either Text Int))
      -- ^ フォルダ階層 ZIP 一括エクスポートの完了結果 (認証世代, ZIP世代, 結果件数)
    | RequestPickBackupJsonFile
      -- ^ 復元対象の JSON バックアップファイル選択ダイアログを開く
    | BackupJsonFilePicked !Int !FilePickResult
      -- ^ バックアップ JSON ファイル選択結果 (認証世代, 選択結果)
    | ClearBackupRestoreFile
      -- ^ 選択済みのバックアップファイルとプレビューをクリアする
    | SetBackupRestoreConflictPolicy !BackupRestoreConflictPolicy
      -- ^ バックアップ復元時の重複衝突ポリシーを切り替える
    | BackupRestoreExistingPageLoaded !Int !Int ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ 重複スキップ判定用の稼働中文書サマリ一覧取得結果 (オンライン)
    | BackupRestoreExistingOfflineLoaded !Int !Int !(Either Text [CachedDocumentSummary])
      -- ^ 重複スキップ判定用のキャッシュサマリ一覧取得結果 (オフライン)
    | StartBackupRestore
      -- ^ 検証済みバックアップからの直列復元インポートを開始する
    | CancelBackupRestore
      -- ^ 進行中のバックアップ復元インポートを中断する
    | BackupRestoreItemCompleted !Int !Int !Int !Int !Int !Int !(Maybe Text) ![BackupDocumentEntry] !(Either ApiClientError Document)
      -- ^ オンライン復元 1 件完了応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, API結果)
    | BackupRestoreOfflineItemSaved !Int !Int !Int !Int !Int !Int !(Maybe Text) ![BackupDocumentEntry] !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン復元 1 件永続化応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, 永続化結果)
    | MultiImportFinished !Int !(Either ApiClientError ([Document], Int, Maybe Text))
      -- ^ 複数ファイル一括インポートの完了結果 (セッション世代番号, 認証エラー / (作成文書一覧, 失敗件数, 先頭エラー))
    | RequestRestoreAllTrash
      -- ^ ゴミ箱内の文書をすべて復元する
    | CancelBulkTrash
      -- ^ 実行中のゴミ箱一括操作を中断する
    | BulkTrashTargetsLoaded !Int !Int !Bool !(Either ApiClientError [DocumentId])
      -- ^ ゴミ箱一括操作の対象 ID 一覧取得結果 (認証世代, 操作世代, isEmptyTrash, 結果)
    | BulkTrashStepCompleted !Int !Int !Bool !Int ![DocumentId] ![DocumentId] !Int !(Either ApiClientError DocumentId)
      -- ^ ゴミ箱一括操作の 1 件完了応答 (認証世代, 操作世代, isEmptyTrash, 総件数, 残 ID, 成功 ID, 失敗数, 結果)
    | BulkRestoreAllTrashFinished !Int !(Either ApiClientError ([DocumentId], Int))
      -- ^ ゴミ箱一括復元の完了結果 (セッション世代番号, 認証エラー / (復元済み ID 一覧, 失敗件数))
    | RequestEmptyTrash
      -- ^ 「ゴミ箱を空にする」確認ダイアログを表示する
    | CancelEmptyTrash
      -- ^ 「ゴミ箱を空にする」確認ダイアログを閉じる
    | ConfirmEmptyTrash
      -- ^ ゴミ箱内のすべての文書を完全削除する
    | BulkEmptyTrashFinished !Int !(Either ApiClientError ([DocumentId], Int))
      -- ^ ゴミ箱一括完全削除の完了結果 (セッション世代番号, 認証エラー / (削除済み ID 一覧, 失敗件数))
    | RunExtensionCommand !ExtensionId !CommandId
      -- ^ 有効化済み拡張の指定コマンドを現在文書へ実行する
    | DraftsLoaded !Int !(Either Text [StoredDraft])
      -- ^ IndexedDB 未保存ドラフト一覧の読み込み結果 (認証セッション世代番号, 結果)
    | DraftStorageEventReceived !DraftStorageEvent
      -- ^ IndexedDB ドラフト自動退避の完了/失敗通知
    | ApplyStaleDraft
      -- ^ サーバ側更新済み文書に対して残存ローカルドラフトを手動適用する
    | DiscardCurrentDraft
      -- ^ 現在文書に紐づくローカル未保存ドラフトを破棄してサーバ版へ戻す
    | RecoverOrphanedDraft !DocumentId
      -- ^ サーバ削除済み文書の孤立ドラフトを新規文書として復元する
    | OrphanDraftRecovered !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 孤立ドラフトからの新規文書作成応答 (認証セッション世代番号, 元文書 ID, 結果)
    | DiscardOrphanedDraft !DocumentId
      -- ^ 孤立ドラフトをローカルから破棄する
    | ExportCurrentDocument
      -- ^ 現在編集中の文書を Markdown またはプレーンテキストとしてダウンロードする
    | CopyPreviewCode !Text
      -- ^ Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
    | PreviewCodeCopied !(Either Text ())
      -- ^ プレビューコードブロックのクリップボードコピー結果
    | OpenExportModal
      -- ^ 形式変換エクスポートモーダルを開く
    | CloseExportModal
      -- ^ 形式変換エクスポートモーダルを閉じる
    | SetExportTarget !ExportTarget
      -- ^ 形式変換エクスポートの出力形式ターゲットを変更する
    | SetExportBoutenOption !ExportBoutenOption
      -- ^ 外部小説サイト向けテキスト出力時の傍点変換オプションを変更する
    | SetExportHtmlBoutenStyle !HtmlBoutenStyle
      -- ^ HTML 出力時の傍点表現スタイルを変更する
    | SetExportHtmlWritingDirection !HtmlWritingDirection
      -- ^ スタンドアロン HTML 出力時の書字方向 (横書き / 縦書き) を変更する
    | ToggleExportStripMarkdown
      -- ^ 外部テキスト出力時の Markdown 装飾除去チェックを切り替える
    | ExecuteConvertedExport
      -- ^ 形式変換エクスポートモーダルで選択した設定でファイルをダウンロードする
    | CopyConvertedExport
      -- ^ 形式変換エクスポートモーダルで選択した設定の変換結果をクリップボードへコピーする
    | ConvertedExportCopied !Int !(Either Text ())
      -- ^ 形式変換結果のクリップボードコピー完了結果受信 (認証世代番号, 成否)
    | ExportFinished !Text !(Either Text ())
      -- ^ エクスポート処理の結果受信 (ファイル名, 成否)
    | RequestImportDocument
      -- ^ ローカルファイルからのインポート開始要求 (未保存変更があれば確認ダイアログ)
    | ImportFilePicked !FilePickResult
      -- ^ ファイル選択ダイアログからの読み込み結果受信
    | DocumentImported !Int !Text !(Either ApiClientError Document)
      -- ^ インポートに伴う @POST /api/documents@ の結果受信 (認証セッション世代番号, 元ファイル名, 結果)
    | ToggleRevisionHistory
      -- ^ リビジョン履歴パネルの開閉
    | RefreshRevisionHistory
      -- ^ 現在開いている文書のリビジョン履歴一覧を再取得する
    | LoadMoreRevisions
      -- ^ 現在開いている文書のリビジョン履歴の次ページを追加取得する
    | RevisionListLoaded !Int !Int !DocumentId !Bool !(Either ApiClientError RevisionListResponse)
      -- ^ @GET /api/documents/{id}/revisions@ の結果受信 (認証世代, 一覧世代, 文書 ID, 追加読み込みフラグ, 結果)
    | SelectRevision !RevisionNumber
      -- ^ 履歴一覧から特定リビジョンを選択し詳細を取得する
    | RevisionDetailLoaded !Int !Int !DocumentId !RevisionNumber !(Either ApiClientError RevisionDetail)
      -- ^ @GET /api/documents/{id}/revisions/{revision}@ の結果受信 (認証世代, 詳細世代, 文書 ID, リビジョン番号, 結果)
    | SetRevisionDetailTab !RevisionDetailTab
      -- ^ リビジョン詳細ビューの本文 / 差分 / 2 版比較タブ切替
    | SetCompareFromRevision !RevisionNumber
      -- ^ 任意 2 版比較の比較元リビジョン番号を選択する
    | SetCompareToRevision !RevisionNumber
      -- ^ 任意 2 版比較の比較先リビジョン番号を選択する
    | SetCompareContextLines !Int
      -- ^ 任意 2 版比較 API (@context@) のコンテキスト行数を変更する
    | SetDiffDisplayMode !DiffDisplayMode
      -- ^ 差分表示レイアウトモード (Unified / Side-by-Side) を切り替える
    | OpenDiffBeforeSaveModal
      -- ^ 保存前差分確認モーダルを開き、直近保存版と未保存ドラフトの差分を表示する
    | CloseDiffBeforeSaveModal
      -- ^ 保存前差分確認モーダルを閉じる
    | SetDiffBeforeSaveContext !DiffBeforeSaveContext
      -- ^ 保存前差分確認モーダルのコンテキスト行数オプションを変更して差分を再計算する
    | ExpandDiffBeforeSave !Bool
      -- ^ 保存前差分確認モーダルの表示行数上限を拡張する ('True' で全表示)
    | SaveFromDiffBeforeSave
      -- ^ 保存前差分確認モーダルを閉じてそのまま現在のドラフトを保存する
    | CompareRevisions
      -- ^ 現在選択中の比較元・比較先リビジョンで比較 API を実行する
    | RevisionsCompared !Int !Int !DocumentId !(Either ApiClientError RevisionCompareResponse)
      -- ^ @GET /api/documents/{id}/revisions/compare@ の結果受信 (認証世代, 比較世代, 文書 ID, 結果)
    | RequestRestoreRevision !RevisionNumber
      -- ^ 選択リビジョンへの復元確認ダイアログを表示する
    | CancelRestoreRevision
      -- ^ 過去リビジョン復元の確認ダイアログを閉じる
    | ConfirmRestoreRevision !RevisionNumber
      -- ^ 過去リビジョンへの復元を確定実行する (@POST /api/documents/{id}/revisions/{revision}/restore@)
    | RevisionRestored !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 過去リビジョン復元の結果受信 (認証世代, 文書 ID, 結果)
    | NetworkStatusChanged !NetworkStatus
      -- ^ ブラウザのオンライン / オフライン状態変化通知
    | OfflineStoreLoaded !Int !(Either Text [CachedDocument]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ IndexedDB オフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | OfflineSummariesLoaded !Int !(Either Text [CachedDocumentSummary]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | CursorPositionsLoaded !Int !UserId !(Either Text [DocumentCursorPosition])
      -- ^ 起動時のユーザー別カーソル・スクロール位置一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
    | CachedDocumentLoaded !Int !DocumentId !Bool !(Maybe ApiClientError) !(Either Text (Maybe CachedDocument))
      -- ^ IndexedDB からの単一文書オンデマンド読み込み結果 (認証世代, 文書 ID, 自動復元か, 元ネットワークエラー, 結果)
    | OfflineWriteChecked !Int !(Maybe DocumentId) !(Either Text ())
      -- ^ IndexedDB への重要データ (pending_saves / sync_conflicts) 書き込み完了・失敗通知 (認証世代, 対象文書 ID, 結果)
    | PendingSavePersisted !Int !DocumentId !UTCTime !(Either Text ()) !(Either Text ())
      -- ^ オフライン保存キュー項目の IndexedDB 書き込み完了と @queuedAt@ 基準時刻同期 (認証世代, 文書 ID, 確定 queuedAt, pending_saves 結果, cached_docs 結果)
    | CachedDocWriteChecked !Int !(Either Text ())
      -- ^ @cached_docs@ へのキャッシュ書き込み成否通知 (認証世代, 結果)
    | TriggerSyncQueue
      -- ^ 未同期保存キューの同期を手動または自動で開始する
    | SyncLockAcquired !Int !Bool
      -- ^ タブ間排他同期ロックの取得結果 (認証世代, 取得成功か)
    | TabEventReceived !TabSyncEvent
      -- ^ 他タブからの @BroadcastChannel@ 同期イベント受信
    | TabDocReloaded !Int !DocumentId !Bool !(Either ApiClientError Document)
      -- ^ 他タブ通知に伴うクリーン状態文書のバックグラウンド再読込結果 (認証世代, 文書 ID, 削除通知由来か, 結果)
    | TabPendingReloaded !Int !(Either Text [CachedDocumentSummary]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ 他タブ通知に伴うキャッシュサマリ・未同期キュー・競合退避の再読込結果 (認証世代, 各結果)
    | OfflineBodySearchFinished !Int !Int !(Either Text [DocumentId])
      -- ^ オフライン検索時に IndexedDB カーソル走査で見つかった本文一致文書 ID 一覧 (認証世代, 一覧世代, 結果)
    | StoredDraftProbed !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 起動時の複数孤立ドラフト検出用バックグラウンド GET 応答 (認証世代, 文書 ID, 結果)
    | SyncConflictPersisted !Int !DocumentId !(Either Text ())
      -- ^ 競合退避レコードの IndexedDB 書き込み完了応答 (失敗時ロールバック用)
    | OfflineImportCreated !Int ![(Document, PendingSyncSave, CachedDocument)] !Int !(Maybe Text)
      -- ^ オフラインインポート (@local-*@) の作成・永続化完了応答 (認証世代, 作成レコード群, 失敗件数, 先頭エラー)
    | SyncItemCompleted !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 未同期保存キュー 1 件分の @PUT /api/documents/{id}@ 結果受信 (認証世代, 文書 ID, 結果)
    | ApplyConflictLocalCopy !DocumentId
      -- ^ 競合退避されたローカル変更をエディタへ反映して確認・編集する
    | ConflictLocalApplyLoaded !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 競合退避反映前の最新サーバ文書取得応答 (認証世代, 文書 ID, 結果)
    | RecoverConflictAsNewDocument !DocumentId
      -- ^ 競合退避されたローカル変更を別名の新規文書としてサーバへ保存する
    | ConflictRecoveredAsNew !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 競合退避からの別文書作成応答 (認証世代, 元文書 ID, 結果)
    | DismissSyncConflict !DocumentId
      -- ^ 競合退避レコードをローカルから破棄する
    | OpenConflictMerge !DocumentId
      -- ^ 競合退避レコードに対して 3-way マージ解決モーダルを開く
    | ConflictMergeLoaded !Int !Int !DocumentId !(Either ApiClientError Document) !(Either ApiClientError RevisionDetail)
      -- ^ 3-way マージ用のサーバ最新版・共通祖先リビジョン取得応答
    | SelectMergeChoice !Int !ConflictChoice
      -- ^ 3-way マージ内の特定競合ブロックの解決方針を選択する
    | SelectMergeMetadataChoice !MetadataField !MetadataChoice
      -- ^ 3-way マージ内の特定メタデータ項目 (タイトル・形式・フォルダ・タグ) の採用方針を選択する
    | SelectAllMergeChoices !ConflictChoice
      -- ^ 3-way マージ内の全競合ブロックへ一括で解決方針を設定する
    | ToggleMergeCleanRegion !Int
      -- ^ 3-way マージ内の折りたたまれた無競合 ('MergeClean') ブロックを開閉する
    | JumpToNextUnresolvedConflict
      -- ^ 3-way マージ内の次の未解決競合カードへスクロール移動する
    | ExpandPreviewBlocks !Bool
      -- ^ 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
    | ExpandRevisionBody !Bool
      -- ^ 大容量リビジョン本文の表示文字数上限を拡張する ('True' で全表示)
    | ExpandRevisionDiff !Bool
      -- ^ 大容量リビジョン差分の表示行数上限を拡張する ('True' で全表示)
    | SaveResolvedMerge
      -- ^ 3-way マージ結果をサーバへ保存 (@PUT /api/documents/{id}@ with @base_revision@) する
    | ConflictMergeSaved !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ保存の応答受信 (認証世代, 文書 ID, 結果)
    | ConflictMergeReloaded !Int !Int !DocumentId !PendingSyncSave !(Either ApiClientError Document)
      -- ^ 連続 409 時の最新サーバ版再取得応答 (認証世代, マージ世代, 文書 ID, 編集維持済みローカル案, 最新サーバ文書)
    | CloseConflictMerge
      -- ^ 3-way マージ解決モーダルを閉じる
    | ToggleAccountSettings
      -- ^ アカウント設定モーダルの開閉
    | InputAccountDisplayName !Text
      -- ^ アカウント設定の表示名入力変更
    | SubmitAccountProfile
      -- ^ @PUT /api/auth/profile@ の送信
    | AccountProfileUpdated !Int !(Either ApiClientError UserProfile)
      -- ^ @PUT /api/auth/profile@ の応答受信 (認証世代, 結果)
    | InputCurrentPassword !Text
      -- ^ 現在のパスワード入力変更
    | InputNewPassword !Text
      -- ^ 新しいパスワード入力変更
    | InputNewPasswordConfirm !Text
      -- ^ 新しいパスワード確認入力変更
    | ToggleCurrentPasswordVisibility
      -- ^ 現在のパスワード表示/非表示切替
    | ToggleNewPasswordVisibility
      -- ^ 新しいパスワード表示/非表示切替
    | ToggleNewPasswordConfirmVisibility
      -- ^ 新しいパスワード確認表示/非表示切替
    | SubmitChangePassword
      -- ^ @PUT /api/auth/password@ の送信
    | PasswordChanged !Int !(Either ApiClientError AuthSessionResponse)
      -- ^ @PUT /api/auth/password@ の応答受信 (認証世代, 結果)
    | RequestRevokeAllSessions
      -- ^ 全端末セッション失効の確認ステップを開く
    | CancelRevokeAllSessions
      -- ^ 全端末セッション失効の確認ステップを閉じる
    | ConfirmRevokeAllSessions
      -- ^ @POST /api/auth/sessions/revoke-all@ を実行する
    | AllSessionsRevoked !Int !(Either ApiClientError RevokeSessionsResponse)
      -- ^ @POST /api/auth/sessions/revoke-all@ の応答受信 (認証世代, 結果)
    | TabBecameVisible
      -- ^ ブラウザタブがフォアグラウンドへ復帰した (@visibilitychange: visible@)
    | TabBecameHidden
      -- ^ ブラウザタブが非表示または離脱 (@visibilitychange: hidden@ / @pagehide@) になった (カーソルバッチ同期トリガ)
    | ServerUserPreferencesLoaded !Int !UserId !(Either ApiClientError UserPreferencesResponse)
      -- ^ @GET /api/auth/preferences@ の応答受信 (認証世代, ユーザー ID, 結果)
    | ServerUserPreferencesSaved !Int !Int !UserId !(Either ApiClientError UserPreferencesResponse)
      -- ^ @PUT /api/auth/preferences@ の応答受信 (認証世代, 送信時変更世代, ユーザー ID, 結果)
    | ServerCursorPositionsLoaded !Int !UserId !(Either ApiClientError CursorPositionsResponse)
      -- ^ @GET /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 結果)
    | ServerCursorPositionsSaved !Int !UserId !(Map DocumentId (Int, Int, UTCTime)) !(Either ApiClientError BatchUpsertCursorsResponse)
      -- ^ @PUT /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 送信スナップショット, 結果)
    | TriggerSyncPreferencesNow
      -- ^ ユーザー設定・カーソル位置のサーバ同期を手動トリガする
    | BootCachedAuthScrubChecked !Int !(Maybe UserId)
      -- ^ 起動時 401 または別ユーザー認証時にキャッシュ済み前回ユーザーを検知し、残留表示設定をゲスト基準へ戻す (認証世代, 前回キャッシュ所有者)
    | CursorPositionTimestamped !Int !UserId !DocumentId !Int !Int !UTCTime
      -- ^ タイムスタンプ未添付の 'EvtCursorPositionChanged' に対する移動時刻確定通知 (認証世代, 所有者, 文書 ID, オフセット, スクロール, 移動 UTC 日時)
    | VisibilityAuthChecked !Int !(Either ApiClientError AuthSessionResponse)
      -- ^ タブ復帰時の軽量 @GET /api/auth/me@ 認証整合チェック結果 (認証世代, 結果)
    | DismissError
      -- ^ 表示中のエラーバナーを閉じる
    | DismissNotice
      -- ^ 表示中の通知トーストを手動で閉じる
    | NoticeAutoDismissExpired !Int
      -- ^ 自動消去トーストのタイマーが満了した (通知世代番号)
    | PauseNoticeAutoDismiss
      -- ^ 自動消去トーストのタイマーを一時停止する (ブラウザ実行時は JS 側で直接一時停止し、本アクションは純粋 MVU 整合・テスト用)
    | ResumeNoticeAutoDismiss
      -- ^ 自動消去トーストのタイマーを再開する (ブラウザ実行時は JS 側で直接再開し、本アクションは純粋 MVU 整合・テスト用)
    | OpenVersionInfoModal
      -- ^ ヘッダ「表示」設定パネル末尾から「バージョン情報」モーダルを開き、クライアント・SW・サーバ情報を取得する
    | CloseVersionInfoModal
      -- ^ 「バージョン情報」モーダルを閉じる
    | RefreshVersionInfo
      -- ^ 「バージョン情報」モーダル内でクライアント・SW・サーバ情報を再取得する
    | VersionDiagnosticsLoaded !Int !Ffi.ClientBuildInfo !Ffi.ServiceWorkerStatus
      -- ^ クライアントメタデータおよび Service Worker 稼働状態の取得完了 (取得世代, ビルド情報, SW 状態)
    | ServerVersionLoadedResult !Int !Int !(Either ApiClientError SystemVersionInfo)
      -- ^ @GET /api/system/version@ の結果受信 (認証セッション世代, 取得世代, 結果)
    | TriggerSwUpdateCheck
      -- ^ 「バージョン情報」モーダル内から手動で @registration.update()@ を実行する
    | SwUpdateCheckCompleted !Int !Ffi.SwUpdateCheckResult
      -- ^ 手動 Service Worker 更新確認の完了通知 (取得世代, 判定結果と最新 SW 状態)
    | RequestRebuildAppCache
      -- ^ 「バージョン情報」モーダル内でキャッシュ再構築の確認ステップを開く
    | CancelRebuildAppCache
      -- ^ キャッシュ再構築の確認ステップをキャンセルする
    | ConfirmRebuildAppCache
      -- ^ キャッシュ再構築を確定し、SW 解除・キャッシュ消去・ページ再読み込みを実行する
    | AppCacheRebuildCompleted !Int !Ffi.CacheRebuildResult
      -- ^ キャッシュ再構築処理の完了通知 (取得世代, 実行結果)
    | ToggleStatsPopover
      -- ^ ステータスバーの執筆統計詳細ポップオーバーを開閉する
    | CloseStatsPopover
      -- ^ 執筆統計詳細ポップオーバーを閉じる
    | UpdateWritingGoalInput !Text
      -- ^ 目標文字数入力欄のテキストを更新する
    | ApplyWritingGoal
      -- ^ 目標文字数入力欄の値を検証して現在文書へ保存または解除する
    | SetWritingGoalPreset !Int
      -- ^ プリセット目標文字数を現在文書へ即時設定する
    | ClearWritingGoal
      -- ^ 現在文書の目標文字数設定を解除する
    | ToggleMacroRecording
      -- ^ キーボードマクロ録画の開始 / 停止を切り替える
    | StopMacroRecording
      -- ^ 進行中のキーボードマクロ録画を明示的に停止する
    | PlayActiveMacroOnce
      -- ^ 現在アクティブなマクロスロットを 1 回再生する
    | PlayMacroSlotOnce !MacroSlotId
      -- ^ 指定マクロスロットを 1 回再生する
    | OpenMacroRepeatModal !(Maybe MacroSlotId)
      -- ^ 回数指定 / 末尾まで再生モーダルを開く (省略時はアクティブスロット)
    | CloseMacroRepeatModal
      -- ^ 回数指定 / 末尾まで再生モーダルを閉じる
    | UpdateMacroRepeatSlot !MacroSlotId
      -- ^ 回数指定モーダル内の対象スロットを切り替える
    | UpdateMacroRepeatCountInput !Text
      -- ^ 回数指定モーダル内の繰り返し回数入力欄を更新する
    | ToggleMacroRepeatUntilEnd
      -- ^ 回数指定モーダル内の「末尾まで繰り返す」チェックを切り替える
    | ExecuteMacroRepeat
      -- ^ 回数指定モーダルの条件でマクロ繰り返し再生を開始する
    | OpenMacroManagerModal
      -- ^ マクロ管理・スロット切替モーダルを開く
    | CloseMacroManagerModal
      -- ^ マクロ管理・スロット切替モーダルを閉じる
    | SelectMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットをアクティブ化する
    | UpdateMacroNewSlotName !Text
      -- ^ 新規名前付きスロット名入力欄を更新する
    | SaveActiveMacroAsNewSlot
      -- ^ 現在アクティブなマクロ手順を新しい名前付きスロットへ保存する
    | StartRenameMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットの名前変更を開始する
    | UpdateMacroRenameInput !Text
      -- ^ マクロスロット名前変更入力欄を更新する
    | ConfirmRenameMacroSlot
      -- ^ マクロスロット名前変更を確定保存する
    | CancelRenameMacroSlot
      -- ^ マクロスロット名前変更をキャンセルする
    | DeleteMacroSlotAct !MacroSlotId
      -- ^ 指定マクロスロットを削除する
    | ExportMacrosJson
      -- ^ 登録済みキーボードマクロ定義を JSON ファイルへエクスポートする
    | MacrosJsonExported !Int !(Either Text ())
      -- ^ マクロ定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
    | RequestImportMacrosJson
      -- ^ キーボードマクロ定義 JSON ファイルの選択ダイアログを開く
    | MacrosJsonFilePicked !Int !FilePickResult
      -- ^ マクロ定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
    | ShortcutsJsonExported !Int !(Either Text ())
      -- ^ ショートカット定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
    | ShortcutsJsonFilePicked !Int !FilePickResult
      -- ^ ショートカット定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
    deriving (Eq)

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
            { connectionStatus             = ConnChecking
            , networkStatus                = NetworkOnline
            , authState                    = AuthChecking
            , authSessionSeq               = 0
            , isLoggingOut                 = False
            , isRevalidatingAuth           = False
            , isCheckingVisibilityAuth     = False
            , mobilePane                   = PaneList
            , editorViewMode               = ModeEdit
            , filterState                  = defaultFilterState
            , availableTags                = []
            , availableFolders             = []
            , folderCountsResponse         = emptyFolderListResponse
            , collapsedFolders             = Set.empty
            , pinningDocIds                = Set.empty
            , duplicatingDocId             = Nothing
            , documentSummaries            = []
            , totalDocuments               = 0
            , serverListOffset             = 0
            , listRequestSeq               = 0
            , isLoadingDocuments           = False
            , isLoadingMoreDocuments       = False
            , isCreatingDocument           = False
            , isImportingDocument          = False
            , isBulkExporting              = False
            , bulkExportSeq                = 0
            , bulkExportProgress           = Nothing
            , bulkExportHandle             = Nothing
            , isBulkTrashMutating          = False
            , bulkTrashSeq                 = 0
            , bulkTrashProgress            = Nothing
            , confirmEmptyTrash            = False
            , confirmSoftDelete            = Nothing
            , pendingListReloadAfterCreate = False
            , pendingListReloadAfterImport = False
            , openingDocumentId            = Nothing
            , selectedRefreshSeq           = 0
            , autoOpeningDraftId           = Nothing
            , savingDocument               = Nothing
            , savingBaseDocument           = Nothing
            , mutatingDocumentId           = Nothing
            , restoringRevisionDoc         = Nothing
            , selectedDocument             = Nothing
            , draft                        = emptyEditorDraft
            , draftBodyDirty               = False
            , draftMetaDirty               = False
            , hasPendingEditorBody         = False
            , lastBeforeUnloadGuard        = False
            , lastSyncedDraftContextKey    = Nothing
            , lastSyncedCursorContextKey   = Nothing
            , previewDebounceSeq           = 0
            , hasCachedPreview             = False
            , cachedPreviewSource          = ""
            , cachedPreviewBlocks          = []
            , previewRenderLimit           = defaultPreviewRenderLimit
            , outlinePanelOpen             = False
            , hasCachedOutline             = False
            , cachedOutlineSource          = ""
            , cachedOutlineHeadings        = []
            , storedDrafts                 = Map.empty
            , draftSyncState               = DraftSyncIdle
            , restoredDraftDocId           = Nothing
            , staleDraftPrompt             = Nothing
            , orphanedDrafts               = Map.empty
            , cachedDocuments              = Map.empty
            , cachedDocSummaries           = Map.empty
            , cacheAccessSeq               = 0
            , cacheAccessOrder             = Map.empty
            , pendingSaves                 = Map.empty
            , syncConflicts                = Map.empty
            , syncingDocId                 = Nothing
            , syncingItem                  = Nothing
            , syncSkippedDocIds            = Set.empty
            , syncLockHeld                 = False
            , syncLockRequesting           = False
            , retrySyncAfterLockFail       = False
            , isServingOfflineCache        = False
            , offlineStoreLoading          = False
            , draftsLoading                = False
            , cursorPositionsLoading       = False
            , cursorPositions              = Map.empty
            , dirtyCursorDocIds            = Set.empty
            , cursorPushInFlight           = False
            , cursorTouchedInSession       = Set.empty
            , cursorNeedsStamp             = Set.empty
            , cursorPendingServerResp      = Nothing
            , pendingOfflineWrites         = 0
            , failedOfflineWriteDocIds     = Set.empty
            , pendingSaveRollbacks         = Map.empty
            , conflictWriteRollbacks       = Map.empty
            , localDocSeq                  = 0
            , conflictMerge                = Nothing
            , mergeRequestSeq              = 0
            , editorSyncVersion            = 0
            , editorStats                  = emptyEditorStats
            , writingGoals                 = Map.empty
            , statsPopoverOpen             = False
            , goalInput                    = ""
            , goalInputError               = Nothing
            , cachedWritingStatsSource     = ""
            , cachedWritingStats           = emptyWritingStats
            , canUndo                      = False
            , canRedo                      = False
            , metadataPanelOpen            = False
            , searchPanel                  = emptySearchPanelState
            , revisionHistory              = emptyRevisionHistoryState
            , extensionsPanelOpen          = False
            , enabledExtensions            = defaultEnabledExtensions catalog
            , extensionParams              = Map.empty
            , commandPaletteOpen           = False
            , commandPaletteQuery          = ""
            , paletteMode                  = PaletteModeCommands
            , paletteActiveIndex           = 0
            , recentDocIds                 = []
            , recentCmdKeys                = []
            , pendingNavigation            = Nothing
            , pendingNavAfterSave          = Nothing
            , pendingImportDiscardDocId    = Nothing
            , confirmPermanentDelete       = Nothing
            , lastError                    = Nothing
            , statusNotice                 = Nothing
            , noticeSeqCounter             = 0
            , extensionCatalog             = catalog
            , tzOffsetMinutes              = 0
            , displaySettings              = defaultDisplaySettings
            , guestDisplaySettings         = defaultDisplaySettings
            , displaySettingsOpen          = False
            , displayAdvancedOpen          = False
            , zenModeActive                = False
            , headerMenuOpen               = False
            , toolbarMenuOpen              = False
            , listFiltersExpandedOverride  = Nothing
            , isNarrowViewport             = False
            , isCompactViewport            = False
            , hasCoarsePointer             = False
            , shortcutPlatform             = PlatformStandard
            , customShortcuts              = Map.empty
            , macroStore                   = defaultMacroStore
            , macroUiState                 = emptyMacroUiState
            , userPrefsMutationSeq         = 0
            , prefsVersion                 = 0
            , prefsDirty                   = False
            , prefsLastSyncedPayload       = Nothing
            , prefsLocalLoaded             = False
            , prefsLocalLoading            = False
            , prefsLocalBasePayload        = Nothing
            , prefsPreEditDisplay          = Nothing
            , prefsUserDisplayLoadedOrEdited = False
            , prefsServerLoaded            = False
            , prefsPendingServerResp       = Nothing
            , prefsPushInFlight            = False
            , prefsNeedPullAfterPush       = False
            , prefsConflictRetries         = 0
            , prefsSyncStatus              = PrefsSyncIdle
            , registrationEnabled          = True
            , accountSettings              = emptyAccountSettingsState
            , exportModalOpen              = False
            , shortcutsModalOpen           = False
            , shortcutEditor               = emptyShortcutEditorState
            , shortcutsTransferError       = Nothing
            , exportOptions                = defaultExportConversionOptions
            , initialRoutePending          = False
            , pendingDeepLinkDocId         = Nothing
            , pendingRouteError            = Nothing
            , suppressInitialDraftAutoOpen = False
            , openingHistoryMode           = Nothing
            , openingFromDeepLink          = False
            , appBasePath                  = initBasePath
            , versionInfo                  = emptyVersionInfoModalState
            , backupZip                    = initialBackupZipModalState
            , diffViewMode                 = DiffModeUnified
            , diffBeforeSave               = initialDiffBeforeSaveState
            }
  where
    toCatalogEntry :: Extension -> ExtensionCatalogEntry
    toCatalogEntry ext = ExtensionCatalogEntry
        { metadata = ext.metadata
        , commands = map toExtensionCommandInfo ext.commands
        }

-- | ワークスペース上の全ユーザーデータを破棄し、未認証状態へ戻すための純粋リセット関数。
-- 接続状態および拡張メタデータは保持しつつ、文書一覧・選択文書・編集ドラフト・フィルタ・
-- 進行中リクエストフラグをすべて初期化し、@listRequestSeq@ と @authSessionSeq@ を進めて
-- 旧セッションの遅延応答による状態汚染を構造的に遮断する。
resetWorkspaceForUnauthenticated ::
       AuthFormState
    -> Maybe Text
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForUnauthenticated nextForm mErr mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthUnauthenticated nextForm
    , authSessionSeq               = state.authSessionSeq + 1
    , displaySettings              =
        if isJust (currentUserId state)
            then resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            else state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , mobilePane                   = PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = state.listRequestSeq + 1
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , isBulkExporting              = False
    , bulkExportSeq                = state.bulkExportSeq + 1
    , bulkExportProgress           = Nothing
    , bulkExportHandle             = Nothing
    , isBulkTrashMutating          = False
    , bulkTrashSeq                 = state.bulkTrashSeq + 1
    , bulkTrashProgress            = Nothing
    , confirmEmptyTrash            = False
    , confirmSoftDelete            = Nothing
    , accountSettings              = emptyAccountSettingsState
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = state.selectedRefreshSeq + 1
    , autoOpeningDraftId           = Nothing
    , openingHistoryMode           = Nothing
    , openingFromDeepLink          = False
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewDebounceSeq           = state.previewDebounceSeq + 1
    , hasCachedPreview             = False
    , cachedPreviewSource          = ""
    , cachedPreviewBlocks          = []
    , previewRenderLimit           = defaultPreviewRenderLimit
    , outlinePanelOpen             = False
    , hasCachedOutline             = False
    , cachedOutlineSource          = ""
    , cachedOutlineHeadings        = []
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = False
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = state.mergeRequestSeq + 1
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingGoals                 = Map.empty
    , statsPopoverOpen             = False
    , goalInput                    = ""
    , goalInputError               = Nothing
    , cachedWritingStatsSource     = ""
    , cachedWritingStats           = emptyWritingStats
    , canUndo                      = False
    , canRedo                      = False
    , metadataPanelOpen            = False
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extensionsPanelOpen          = False
    , headerMenuOpen               = False
    , toolbarMenuOpen              = False
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , enabledExtensions            = defaultEnabledExtensions state.extensionCatalog
    , extensionParams              = Map.empty
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , userPrefsMutationSeq         = state.userPrefsMutationSeq + 1
    , prefsVersion                 = 0
    , prefsDirty                   = False
    , prefsLastSyncedPayload       = Nothing
    , prefsLocalLoaded             = False
    , prefsLocalLoading            = False
    , prefsLocalBasePayload        = Nothing
    , prefsPreEditDisplay          = Nothing
    , prefsUserDisplayLoadedOrEdited = False
    , prefsServerLoaded            = False
    , prefsPendingServerResp       = Nothing
    , prefsPushInFlight            = False
    , prefsNeedPullAfterPush       = False
    , prefsConflictRetries         = 0
    , prefsSyncStatus              = PrefsSyncIdle
    , commandPaletteOpen           = False
    , commandPaletteQuery          = ""
    , paletteMode                  = PaletteModeCommands
    , paletteActiveIndex           = 0
    , recentDocIds                 = []
    , recentCmdKeys                = []
    , exportModalOpen              = False
    , shortcutsModalOpen           = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = mErr <|> state.pendingRouteError
    , pendingRouteError            = Nothing
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = state.versionInfo.fetchSeq + 1 }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    }

-- | 任意の表示名入力欄の生文字列を検証する。空白のみの入力は未設定 ('Nothing') とみなす。
parseDisplayNameInput :: Text -> Either ValidationError (Maybe DisplayName)
parseDisplayNameInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkDisplayName trimmed

-- | ログインフォームの入力値を検証して 'LoginRequest' を構築する。
validateLoginForm :: UiMessages -> AuthFormState -> Either Text LoginRequest
validateLoginForm msgs form = do
    validUser <- mapValErr (mkUsername form.usernameInput)
    validPass <- mapValErr (mkPassword form.passwordInput)
    Right LoginRequest
        { username = validUser
        , password = validPass
        }
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | 新規ユーザー登録フォームの入力値を検証して 'RegisterRequest' を構築する。
-- パスワード確認欄の一致確認と 'validateRegisterRequest' の最小文字数検証を送信前に完了させる。
validateRegisterForm :: UiMessages -> AuthFormState -> Either Text RegisterRequest
validateRegisterForm msgs form = do
    validUser    <- mapValErr (mkUsername form.usernameInput)
    validDisplay <- mapValErr (parseDisplayNameInput form.displayNameInput)
    rawPass      <- mapValErr (mkPassword form.passwordInput)
    validPass    <- mapValErr (validateNewPassword rawPass)
    when (form.passwordInput /= form.passwordConfirmInput) $
        Left (msgs.errValidationPrefix <> " (" <> msgs.valPasswordMismatch <> ")")
    let req :: RegisterRequest
        req = RegisterRequest
            { username    = validUser
            , displayName = validDisplay
            , password    = validPass
            }
    mapValErr (validateRegisterRequest req)
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | 起動時・再読込時の @GET /api/auth/me@ 応答を状態へ純粋に反映する。
-- 通常の未ログイン状態 (HTTP 401) ではエラーバナーを出さずにログイン画面へ遷移する。
applyAuthSessionChecked ::
       UiMessages
    -> Int
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSessionChecked msgs seqNo result state
    | seqNo /= state.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            (resetWorkspaceForAuthenticated session Nothing state)
                { connectionStatus = ConnOnline
                , networkStatus    = NetworkOnline
                }
        Left err
            | isUnauthorizedError err ->
                resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing state
            | otherwise ->
                resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    (Just (formatApiClientError msgs err))
                    Nothing
                    state

-- | ログインまたは新規登録 API 応答を状態へ純粋に反映する。
applyAuthSubmitted ::
       UiMessages
    -> Int
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSubmitted msgs seqNo submittedMode result state
    | seqNo /= state.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            let noticeText :: Text
                noticeText = case submittedMode of
                    AuthModeLogin    -> msgs.noticeLoggedIn
                    AuthModeRegister -> msgs.noticeRegistered
            in  (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, noticeText)) state)
                    { connectionStatus = ConnOnline
                    , networkStatus    = NetworkOnline
                    }
        Left err ->
            let errText :: Text
                errText = case submittedMode of
                    AuthModeLogin    -> formatLoginApiError msgs err
                    AuthModeRegister -> formatRegisterApiError msgs err

                nextForm :: AuthFormState
                nextForm = case state.authState of
                    AuthUnauthenticated form ->
                        let forceLogin :: Bool
                            forceLogin = not state.registrationEnabled && form.mode == AuthModeRegister
                        in  form
                                { mode                 = if forceLogin then AuthModeLogin else form.mode
                                , passwordConfirmInput = if forceLogin then "" else form.passwordConfirmInput
                                , showPassword         = False
                                , showPasswordConfirm  = False
                                , isSubmitting         = False
                                , formError            = Just errText
                                }
                    _ -> emptyAuthFormState
                        { mode      = submittedMode
                        , formError = Just errText
                        }
            in  state
                    { authState = AuthUnauthenticated nextForm
                    }

-- | 認証済みセッションの失効 (HTTP 401) を状態へ純粋に反映する。
-- すでに未認証状態へ遷移済みの場合はログインフォームの入力内容を保護するため何もしない。
applySessionExpired :: UiMessages -> ClientState -> ClientState
applySessionExpired msgs state = case state.authState of
    AuthAuthenticated{} ->
        resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just msgs.errSessionExpired)
            Nothing
            state
    AuthOfflineCached{} ->
        resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just msgs.errSessionExpired)
            Nothing
            state
    _ -> state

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

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show NoticePersistence
deriving instance Show StatusNotice
deriving instance Show ConnectionStatus
deriving instance Show AuthFormMode
deriving instance Show ServerVersionLoadState
deriving instance Show VersionComparison
deriving instance Show VersionInfoModalState
deriving instance Show AuthState
deriving instance Show MobilePane
deriving instance Show EditorViewMode
deriving instance Show PendingNavigation
deriving instance Show FilterState
deriving instance Show EditorDraft
deriving instance Show DraftReconcileResult
deriving instance Show SearchPanelState
deriving instance Show RevisionDetailTab
deriving instance Show RevisionHistoryState
deriving instance Show PrefsSyncStatus
deriving instance Show DiffBeforeSaveContext
deriving instance Show DiffBeforeSaveState
deriving instance Show MetadataField
deriving instance Show MetadataChoice
deriving instance Show MergeSession
deriving instance Show ConflictMergeState
deriving instance Show ExtensionCatalogEntry
deriving instance Show PendingShortcutConflict
deriving instance Show ShortcutEditorOp
deriving instance Show ShortcutEditorState
deriving instance Show MacroUiState
deriving instance Show BackupRestoreReport
deriving instance Show BackupZipModalState
deriving instance Show ClientState
deriving instance Show ClientAction
deriving instance Show FolderSuggestionItem
deriving instance Show TagSuggestionItem
#endif

-- | フォルダ入力欄の生文字列を検証する。空白のみの入力はルート ('Nothing') とみなす。
parseFolderInput :: Text -> Either ValidationError (Maybe FolderPath)
parseFolderInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkFolderPath trimmed

-- | タグ入力欄の区切り文字 (半角カンマ・全角読点・全角カンマ) を判定する。
isTagInputDelimiter :: Char -> Bool
isTagInputDelimiter ch = ch == ',' || ch == '、' || ch == '，'

-- | カンマ区切り (全角読点・全角カンマ含む) のタグ入力文字列を検証して 'TagSet' へ変換する。
-- 空入力および区切り文字のみによる空要素は除去する。
parseTagsInput :: Text -> Either ValidationError TagSet
parseTagsInput raw =
    let parts :: [Text]
        parts = filter (not . Txt.null) (map Txt.strip (Txt.split isTagInputDelimiter raw))
    in  if null parts
            then Right emptyTagSet
            else mkTagSetFromTexts parts

-- | 'TagSet' を編集フォーム用のカンマ区切りテキストへ整形する。
formatTagsInput :: TagSet -> Text
formatTagsInput tags = Txt.intercalate ", " (map toText (tagSetToList tags))

-- | 整理パネルのフォルダ候補リストを生成する。
-- 入力が空、または正規化後に既存フォルダと完全一致している場合は全既存フォルダを表示して
-- 現在選択中をハイライトする（他フォルダへの切替や再タップ解除を容易にするため）。
-- 途中入力中（既存フォルダと不一致の非空文字列）の場合は大文字・小文字を区別しない部分一致で絞り込む。
buildFolderSuggestionItems :: Text -> [FolderPath] -> [FolderSuggestionItem]
buildFolderSuggestionItems rawInput folders =
    let trimmed :: Text
        trimmed = Txt.strip rawInput

        mCurrent :: Maybe FolderPath
        mCurrent = case parseFolderInput rawInput of
            Right (Just fp) -> Just fp
            _               -> Nothing

        isExactExisting :: Bool
        isExactExisting = case mCurrent of
            Just fp -> fp `elem` folders
            Nothing -> False

        queryFold :: Text
        queryFold = Txt.toCaseFold trimmed
    in  if Txt.null trimmed || isExactExisting
            then map (\ fp -> FolderSuggestionItem { folder = fp, isActive = mCurrent == Just fp }) folders
            else
                [ FolderSuggestionItem { folder = fp, isActive = False }
                | fp <- folders
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText fp)
                ]

-- | フォルダ候補タップ後の入力文字列を計算する。
-- 現在すでに同じフォルダが設定されていれば解除（空欄＝ルート）し、それ以外は選択フォルダパスを設定する。
applyFolderSuggestion :: Text -> FolderPath -> Text
applyFolderSuggestion rawInput target =
    case parseFolderInput rawInput of
        Right (Just current) | current == target -> ""
        _                                        -> toText target

-- | カンマ区切りタグ入力文字列を「確定済み非空パート列」と「末尾のトリム済みトークン」へ分解する。
splitTagsInputParts :: Text -> ([Text], Text)
splitTagsInputParts rawInput =
    let rawParts :: [Text]
        rawParts = map Txt.strip (Txt.split isTagInputDelimiter rawInput)
    in  case reverse rawParts of
            []              -> ([], "")
            trailing : rest -> (reverse (filter (not . Txt.null) rest), trailing)

-- | 順序を保ったままテキスト列から重複を除去する。
dedupTextsPreserveOrder :: [Text] -> [Text]
dedupTextsPreserveOrder = go Set.empty
  where
    go :: Set Text -> [Text] -> [Text]
    go _    []       = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

-- | 整理パネルのタグ候補リストを生成する。
-- 末尾トークンが空、または既存タグと完全一致している場合は全既存タグを表示し、
-- 設定済みタグをアクティブとして返す（複数タグの連続ワンタップ追加・解除を可能にするため）。
-- 末尾トークンが既存タグと不一致の非空文字列（入力途中）の場合は、未選択既存タグを部分一致で絞り込む。
buildTagSuggestionItems :: Text -> [Tag] -> [TagSuggestionItem]
buildTagSuggestionItems rawInput tags =
    let availableSet :: Set Text
        availableSet = Set.fromList (map toText tags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        selectedSet :: Set Text
        selectedSet =
            if isTrailingFiltering || Txt.null trailingToken
                then Set.fromList precedingParts
                else Set.fromList (trailingToken : precedingParts)

        queryFold :: Text
        queryFold = Txt.toCaseFold trailingToken
    in  if not isTrailingFiltering
            then map (\ tg -> TagSuggestionItem { tag = tg, isActive = Set.member (toText tg) selectedSet }) tags
            else
                [ TagSuggestionItem { tag = tg, isActive = False }
                | tg <- tags
                , not (Set.member (toText tg) selectedSet)
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText tg)
                ]

-- | タグ候補タップ後の入力文字列を計算する。
-- 既に入力済みのタグなら除去（トグル解除）し、末尾トークンが未確定の絞り込み入力中なら
-- その末尾トークンを候補タグで置換、それ以外は末尾へ重複なく追加する。
applyTagSuggestion :: [Tag] -> Text -> Tag -> Text
applyTagSuggestion knownTags rawInput targetTag =
    let target :: Text
        target = toText targetTag

        availableSet :: Set Text
        availableSet = Set.fromList (map toText knownTags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        allEnteredParts :: [Text]
        allEnteredParts =
            if Txt.null trailingToken
                then precedingParts
                else precedingParts <> [trailingToken]

        nextParts :: [Text]
        nextParts
            | not isTrailingFiltering && target `elem` allEnteredParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering && target `elem` precedingParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering =
                dedupTextsPreserveOrder (precedingParts <> [target])
            | otherwise =
                dedupTextsPreserveOrder (allEnteredParts <> [target])
    in  Txt.intercalate ", " nextParts

-- | 現在の 'EditorDraft' を厳格検証し、@PUT /api/documents/{id}@ 用 'UpdateDocumentRequest' を生成する。
validateEditorDraft :: EditorDraft -> Either ValidationError UpdateDocumentRequest
validateEditorDraft currentDraft = do
    validTitle  <- mkDocumentTitle currentDraft.titleInput
    validBody   <- validateDocumentBody currentDraft.body
    validFolder <- parseFolderInput currentDraft.folderInput
    validTags   <- parseTagsInput currentDraft.tagsInput
    Right UpdateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = currentDraft.format
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = Nothing
        , baseRevision  = Nothing
        , baseUpdatedAt = Nothing
        }

-- | 保存送信時点のドラフト (@sentDraft@)、サーバ正規化済みドラフト (@savedDraft@)、
-- および応答到着時点の現在ドラフト (@currentDraft@) をフィールド単位で合成する。
-- 保存通信中にユーザーが追記したフィールドは保持し、未変更フィールドのみサーバ正規化値へ揃えることで
-- Model と CodeMirror 6 の乖離や追加入力の無言消失を防ぐ。
mergeDraftAfterSave :: EditorDraft -> EditorDraft -> EditorDraft -> EditorDraft
mergeDraftAfterSave sentDraft savedDraft currentDraft = EditorDraft
    { titleInput  =
        if currentDraft.titleInput == sentDraft.titleInput
            then savedDraft.titleInput
            else currentDraft.titleInput
    , body        =
        if currentDraft.body == sentDraft.body
            then savedDraft.body
            else currentDraft.body
    , format      =
        if currentDraft.format == sentDraft.format
            then savedDraft.format
            else currentDraft.format
    , folderInput =
        if currentDraft.folderInput == sentDraft.folderInput
            then savedDraft.folderInput
            else currentDraft.folderInput
    , tagsInput   =
        if currentDraft.tagsInput == sentDraft.tagsInput
            then savedDraft.tagsInput
            else currentDraft.tagsInput
    }

-- | 保存済み 'Document' の本文と現在の 'EditorDraft' 本文に差分があるか判定する。
isDraftBodyDirty :: Document -> EditorDraft -> Bool
isDraftBodyDirty doc currentDraft =
    not (isTrashed doc) && currentDraft.body /= doc.body

-- | 保存済み 'Document' のメタデータと現在の 'EditorDraft' メタデータに差分があるか判定する。
-- 本文比較を行わないため、数 MB の文書編集中にタイトル・フォルダ・タグを入力しても O(1) で判定できる。
isDraftMetaDirty :: Document -> EditorDraft -> Bool
isDraftMetaDirty doc currentDraft
    | isTrashed doc = False
    | otherwise =
        currentDraft.format /= doc.format
            || mkDocumentTitle currentDraft.titleInput /= Right doc.title
            || parseFolderInput currentDraft.folderInput /= Right doc.folder
            || parseTagsInput currentDraft.tagsInput /= Right doc.tags

-- | 保存済み 'Document' と現在の 'EditorDraft' を比較し、未保存変更があるか判定する。
-- ゴミ箱内の文書は読み取り専用のため常に 'False' を返す。
-- タイトル・フォルダ・タグに未検証/不正な入力がある場合も変更あり ('True') とみなす。
isDraftDirty :: Document -> EditorDraft -> Bool
isDraftDirty doc currentDraft
    | isTrashed doc = False
    | otherwise     = isDraftBodyDirty doc currentDraft || isDraftMetaDirty doc currentDraft

-- | サーバまたはキャッシュの 'Document' へ未同期保存キュー ('PendingSyncSave') の最新内容を上書き適用する。
-- 未同期のオフライン保存がある文書をオンラインで開いた際、サーバ旧版でローカル変更が巻き戻るのを防ぐ。
applyPendingSaveToDocument :: PendingSyncSave -> Document -> Document
applyPendingSaveToDocument ps doc = Document
    { id        = doc.id
    , title     = ps.title
    , body      = ps.body
    , format    = ps.format
    , folder    = ps.folder
    , tags      = ps.tags
    , isPinned  = fromMaybe doc.isPinned ps.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

-- | キャッシュから LRU 退避された場合でも未同期保存キュー ('PendingSyncSave') 単体から閲覧・編集用の 'Document' を復元する。
documentFromPendingSave :: PendingSyncSave -> Document
documentFromPendingSave ps = Document
    { id        = ps.docId
    , title     = ps.title
    , body      = ps.body
    , format    = ps.format
    , folder    = ps.folder
    , tags      = ps.tags
    , isPinned  = fromMaybe False ps.isPinned
    , revision  = ps.baseRevision
    , createdAt = ps.queuedAt
    , updatedAt = ps.queuedAt
    , deletedAt = Nothing
    }

-- | メモリ上のキャッシュマップへ LRU 上限付きで文書を追加し、軽量メタデータマップおよびアクセス順位も同時更新する。
insertCachedDocWithLru :: CachedDocument -> ClientState -> ClientState
insertCachedDocWithLru cd state =
    let baseProtected :: Set DocumentId
        baseProtected = maybe
            (Map.keysSet state.pendingSaves)
            (\ sel -> Set.insert sel.id (Map.keysSet state.pendingSaves))
            state.selectedDocument

        protected :: Set DocumentId
        protected = maybe
            baseProtected
            (\ (savingId, _) -> Set.insert savingId baseProtected)
            state.savingDocument

        nextTick :: Int
        nextTick = state.cacheAccessSeq + 1

        (nextCached, nextOrder) =
            insertCachedDocumentLru maxInMemoryCachedDocs protected state.cacheAccessOrder nextTick cd state.cachedDocuments
    in  state
            { cachedDocuments    = nextCached
            , cachedDocSummaries = Map.insert cd.document.id (toCachedDocumentSummary cd) state.cachedDocSummaries
            , cacheAccessSeq     = nextTick
            , cacheAccessOrder   = nextOrder
            }

-- | メモリ上本文キャッシュにヒットした文書の LRU アクセス順位を最新へ更新する。
touchCachedDoc :: DocumentId -> ClientState -> ClientState
touchCachedDoc docId state =
    let nextTick :: Int
        nextTick = state.cacheAccessSeq + 1
    in  state
            { cacheAccessSeq   = nextTick
            , cacheAccessOrder = Map.insert docId nextTick state.cacheAccessOrder
            }

-- | 軽量メタデータキャッシュとメモリ上本文キャッシュを統合し、現在のフィルタ・ソート順でオフライン一覧を構築する。
-- 本文がメモリ上に存在する文書については本文検索も行い、それ以外はメタデータ (タイトル等) 検索で補完する。
filterOfflineSummariesForState :: UserId -> ClientState -> [DocumentSummary]
filterOfflineSummariesForState uid state =
    let folderFlt :: FolderFilter
        folderFlt = filterStateToFolderFilter state.filterState

        bodyMatched :: [DocumentSummary]
        bodyMatched = filterCachedDocumentsWithFilter
            uid
            state.filterState.status
            state.filterState.searchInput
            state.filterState.selectedTag
            folderFlt
            state.filterState.sortOrder
            (Map.elems state.cachedDocuments)

        summaryOnly :: [CachedDocumentSummary]
        summaryOnly = Map.elems (Map.difference state.cachedDocSummaries state.cachedDocuments)

        metaMatched :: [DocumentSummary]
        metaMatched = filterCachedSummariesWithFilter
            uid
            state.filterState.status
            state.filterState.searchInput
            state.filterState.selectedTag
            folderFlt
            state.filterState.sortOrder
            summaryOnly

        combined :: Map DocumentId DocumentSummary
        combined = Map.fromList [ (s.id, s) | s <- metaMatched <> bodyMatched ]
    in  sortDocumentSummaries state.filterState.sortOrder (Map.elems combined)

-- | 現在選択中の文書に未保存変更があるかどうかを増分管理キャッシュから O(1) で返す。
isCurrentDocumentDirty :: ClientState -> Bool
isCurrentDocumentDirty state =
    state.hasPendingEditorBody || state.draftBodyDirty || state.draftMetaDirty

-- | 本文・メタデータ双方のダーティキャッシュを再計算しつつ、CodeMirror 側の未同期本文フラグは維持する。
-- エディタをリセットしない保存・バックグラウンド同期完了時に、通信中の追加入力による未保存状態を保護する。
syncDirtyFlagsKeepPending :: ClientState -> ClientState
syncDirtyFlagsKeepPending state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty = isDraftBodyDirty doc state.draft
        , draftMetaDirty = isDraftMetaDirty doc state.draft
        }

-- | 本文・メタデータ双方のダーティキャッシュを選択中ドキュメントとドラフトから再計算する。
syncAllDirtyFlags :: ClientState -> ClientState
syncAllDirtyFlags state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty       = isDraftBodyDirty doc state.draft
        , draftMetaDirty       = isDraftMetaDirty doc state.draft
        , hasPendingEditorBody = False
        }

-- | 本文ダーティキャッシュのみを再計算し、メタデータ側の再検証を避ける。
syncBodyDirtyFlag :: ClientState -> ClientState
syncBodyDirtyFlag state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty       = isDraftBodyDirty doc state.draft
        , hasPendingEditorBody = False
        }

-- | メタデータダーティキャッシュのみを再計算し、数 MB 本文の比較を回避する。
syncMetaDirtyFlag :: ClientState -> ClientState
syncMetaDirtyFlag state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftMetaDirty = isDraftMetaDirty doc state.draft
        }

-- | ダーティキャッシュおよび未同期本文フラグをすべてクリアする。
clearDirtyFlags :: ClientState -> ClientState
clearDirtyFlags state = state
    { draftBodyDirty       = False
    , draftMetaDirty       = False
    , hasPendingEditorBody = False
    }

-- | 未保存変更または保存・同期・削除・復元通信中のためブラウザ離脱確認 (@beforeunload@) を
-- 有効にすべき状態か判定する。
shouldGuardUnload :: ClientState -> Bool
shouldGuardUnload state =
    isCurrentDocumentDirty state
        || state.pendingOfflineWrites > 0
        || not (Set.null state.failedOfflineWriteDocIds)
        || isJust state.savingDocument
        || isJust state.syncingDocId
        || isJust state.mutatingDocumentId
        || not (Set.null state.pinningDocIds)
        || isJust state.duplicatingDocId
        || isJust state.restoringRevisionDoc
        || state.isBulkTrashMutating
        || state.isImportingDocument
        || state.backupZip.isRestoring
        || case state.conflictMerge of
            Just (MergeReady ms) -> ms.isSavingMerge
            _                    -> False

-- | 現在のレイアウト密度設定とビューポート幅において、狭幅コンパクト表示が有効かを判定する。
-- @styles.css@ の 3 段階ルール（@compact@ は @<= 899px@、@auto@ は @<= 600px@）と同期させる。
isNarrowCompactActive :: ClientState -> Bool
isNarrowCompactActive state = case state.displaySettings.layoutDensity of
    DensityStandard -> False
    DensityCompact  -> state.isNarrowViewport || state.isCompactViewport
    DensityAuto     -> state.isCompactViewport

-- | 現在の画面幅およびレイアウト密度で Side-by-Side (並べて比較) 表示が利用可能かを判定する。
-- 狭幅モバイル (@< 900px@) およびコンパクト表示では横溢れを防ぐため @False@ を返す。
canUseSideBySideDiff :: ClientState -> Bool
canUseSideBySideDiff state =
    not state.isNarrowViewport
        && state.displaySettings.layoutDensity /= DensityCompact

-- | 現在の画面幅・密度設定と希望モードから実効的な差分表示モードを決定する。
effectiveDiffDisplayMode :: ClientState -> DiffDisplayMode
effectiveDiffDisplayMode state
    | canUseSideBySideDiff state = state.diffViewMode
    | otherwise                  = DiffModeUnified

-- | エディタ下段の拡張クイックバーを現在展開表示すべきかを判定する。
isExtQuickBarExpanded :: ClientState -> Bool
isExtQuickBarExpanded state = case state.displaySettings.extQuickBarMode of
    ExtQuickBarExpanded  -> True
    ExtQuickBarCollapsed -> False
    ExtQuickBarAuto      -> not (isNarrowCompactActive state)

-- | 文書一覧サイドバーの詳細フィルタ（フォルダ・タグ・並び順）を展開表示すべきかを判定する。
-- 標準モードおよび PC 広幅では常に展開し、狭幅コンパクト時は既定で折りたたむ（手動トグルで切替可能）。
isListFiltersExpanded :: ClientState -> Bool
isListFiltersExpanded state
    | not (isNarrowCompactActive state) = True
    | otherwise                         = fromMaybe False state.listFiltersExpandedOverride

-- | 詳細フィルタ領域内に隠れる非既定条件（フォルダ・タグ・並び順）の適用件数を数える。
-- 折りたたみ時の可視インジケータ表示に用いる。
activeDetailFilterCount :: FilterState -> Int
activeDetailFilterCount flt =
    folderCount + tagCount + sortCount
  where
    folderCount :: Int
    folderCount = if flt.folderSelection /= FolderSelectAll then 1 else 0

    tagCount :: Int
    tagCount = if isJust flt.selectedTag then 1 else 0

    sortCount :: Int
    sortCount = if flt.sortOrder /= defaultDocumentSortOrder then 1 else 0

-- | 現在のビューポート幅と表示設定から、スマートフォン向け下部固定操作バーを適用するか判定する。
-- PC 広幅 (@>= 900px@) では設定値にかかわらず常に @False@ を返し、従来レイアウトを維持する。
isMobileBottomToolbarActive :: ClientState -> Bool
isMobileBottomToolbarActive state =
    (state.isNarrowViewport || state.isCompactViewport)
        && state.displaySettings.mobileToolbarPosition /= ToolbarTop

-- | 現在のフィルタ状態から @GET /api/documents@ 用の検証済み 'DocumentListQuery' を構築する。
buildListQueryFromFilter :: FilterState -> Either ValidationError DocumentListQuery
buildListQueryFromFilter flt = do
    mSearch <- mkSearchQuery flt.searchInput
    Right defaultDocumentListQuery
        { status       = flt.status
        , tag          = flt.selectedTag
        , folderFilter = filterStateToFolderFilter flt
        , search       = mSearch
        , sort         = flt.sortOrder
        }

-- | 検索語・タグ・フォルダのいずれかのフィルタが適用されているか判定する。
hasActiveFilters :: FilterState -> Bool
hasActiveFilters flt =
    not (Txt.null (Txt.strip flt.searchInput))
        || isJust flt.selectedTag
        || flt.folderSelection /= FolderSelectAll

-- | 文書オープン時に CodeMirror 6 エディタへ自動フォーカスしてよいかを純粋に判定する。
-- PC 広幅・非粗ポインタかつ編集可能な通常執筆状態のみ 'True' とし、
-- モバイル狭幅・タッチ環境（ソフトキーボードの誤展開防止）や、
-- ゴミ箱の読み取り専用文書・プレビューモード・モーダル／補助パネル展開中は 'False' を返す。
shouldAutoFocusEditorOnOpen :: ClientState -> Bool
shouldAutoFocusEditorOnOpen state = case state.selectedDocument of
    Nothing  -> False
    Just doc ->
        not (isTrashed doc)
            && not state.isNarrowViewport
            && not state.hasCoarsePointer
            && state.editorViewMode /= ModePreview
            && not state.revisionHistory.isHistoryOpen
            && not state.extensionsPanelOpen
            && not state.searchPanel.isOpen
            && not state.commandPaletteOpen
            && not state.exportModalOpen
            && not state.shortcutsModalOpen
            && not state.accountSettings.accountModalOpen
            && not state.versionInfo.modalOpen
            && not state.backupZip.backupModalOpen
            && not state.diffBeforeSave.diffModalOpen
            && not state.confirmEmptyTrash
            && isNothing state.confirmSoftDelete
            && isNothing state.confirmPermanentDelete
            && isNothing state.pendingNavigation
            && isNothing state.conflictMerge

-- | 指定文書の記憶済みカーソル・スクロール位置を現在ユーザー所有分で参照し、
-- 現在の本文長へ安全にクランプした @(cursorOffset, scrollTop)@ を返す。
lookupClampedCursorPosition :: DocumentId -> Text -> ClientState -> Maybe (Int, Int)
lookupClampedCursorPosition docId bodyText state = do
    uid <- currentUserId state
    pos <- Map.lookup docId state.cursorPositions
    if pos.ownerId == uid
        then Just (clampCursorOffsetToBody bodyText pos.cursorOffset, normalizeScrollTop pos.scrollTop)
        else Nothing

-- | 現在のクライアント状態から CodeMirror 6 同期ペイロードを構築する (非オープン更新向け、自動フォーカスなし)。
buildEditorSyncPayload :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayload msgs shouldResetHistory =
    buildEditorSyncPayloadWithSelection msgs shouldResetHistory Nothing

-- | 文書オープン／再オープン向けに、記憶済みカーソル・スクロール位置の復元および
-- 環境別の自動フォーカス判定を組み込んだ CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadForOpen :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayloadForOpen msgs shouldResetHistory state = case state.selectedDocument of
    Nothing  -> Nothing
    Just doc ->
        let bodyText :: Text
            bodyText = toText state.draft.body

            mRestored :: Maybe (Int, Int)
            mRestored = lookupClampedCursorPosition doc.id bodyText state
        in  Just EditorSyncPayload
                { docId               = toText doc.id
                , version             = state.editorSyncVersion
                , body                = bodyText
                , format              = state.draft.format
                , readOnly            = isTrashed doc
                , placeholder         = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
                , resetHistory        = shouldResetHistory
                , selection           = Nothing
                , initialCursorOffset = fmap fst mRestored
                , initialScrollTop    = fmap snd mRestored
                , autoFocus           = shouldAutoFocusEditorOnOpen state
                }

-- | 任意の選択範囲指定付きで CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadWithSelection ::
       UiMessages
    -> Bool
    -> Maybe (Int, Int)
    -> ClientState
    -> Maybe EditorSyncPayload
buildEditorSyncPayloadWithSelection msgs shouldResetHistory mSel state = case state.selectedDocument of
    Nothing  -> Nothing
    Just doc -> Just EditorSyncPayload
        { docId               = toText doc.id
        , version             = state.editorSyncVersion
        , body                = toText state.draft.body
        , format              = state.draft.format
        , readOnly            = isTrashed doc
        , placeholder         = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
        , resetHistory        = shouldResetHistory
        , selection           = mSel
        , initialCursorOffset = Nothing
        , initialScrollTop    = Nothing
        , autoFocus           = False
        }

-- | 現在のプラットフォーム・有効拡張・カスタムショートカットから JS 側ディスパッチ同期ペイロードを構築する。
buildShortcutSyncPayload :: UiMessages -> ClientState -> ShortcutSyncPayload
buildShortcutSyncPayload msgs state =
    let enabledExtCmds :: [(ExtensionId, CommandId, Bool)]
        enabledExtCmds =
            [ (entry.metadata.extensionId, cmd.commandId, cmd.markdownOnly)
            | entry <- state.extensionCatalog
            , Set.member entry.metadata.extensionId state.enabledExtensions
            , cmd <- entry.commands
            ]

        (bs, gks) = buildShortcutSyncEntries state.shortcutPlatform state.customShortcuts enabledExtCmds
    in  ShortcutSyncPayload
            { bindings    = bs
            , guardKeys   = gks
            , placeholder = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
            }

-- | 範囲外でも例外を投げない安全なリスト添字参照。
safeIndexList :: Int -> [a] -> Maybe a
safeIndexList idx xs
    | idx < 0   = Nothing
    | otherwise = case drop idx xs of
        (y : _) -> Just y
        []      -> Nothing

-- | 文書クイックスイッチャー向けのランキング済み文書候補一覧を純粋に構築する。
-- 一覧読み込み済み文書・現在ユーザー所有のオフラインキャッシュ文書・現在選択中文書を統合し、
-- ゴミ箱文書を除外した上で複数語／ファジー検索および MRU 優先順位を適用する。
buildQuickDocCandidates :: UiMessages -> ClientState -> [QuickDocCandidate]
buildQuickDocCandidates msgs state =
    let mUid :: Maybe UserId
        mUid = currentUserId state

        ownerCachedSummaries :: [CachedDocumentSummary]
        ownerCachedSummaries =
            [ cd
            | cd <- Map.elems state.cachedDocSummaries
            , mUid == Just cd.ownerId
            ]

        cachedDocIdSet :: Set DocumentId
        cachedDocIdSet = Set.fromList (map (\ cd -> cd.summary.id) ownerCachedSummaries)

        mergedActiveDocs :: [DocumentSummary]
        mergedActiveDocs =
            mergeQuickDocSummaries
                state.documentSummaries
                (map (.summary) ownerCachedSummaries)
                (toDocumentSummary <$> state.selectedDocument)

        mCurrentId :: Maybe DocumentId
        mCurrentId = fmap (.id) state.selectedDocument
    in  rankQuickDocCandidates
            state.commandPaletteQuery
            msgs.untitledDocument
            state.recentDocIds
            mCurrentId
            cachedDocIdSet
            mergedActiveDocs

-- | マクロ録画／再生を実行不可とする編集コンテキストか判定する共通ガード。
cannotRunMacroInPalette :: ClientState -> Bool
cannotRunMacroInPalette state =
    let hasDoc :: Bool
        hasDoc = isJust state.selectedDocument
        readOnly :: Bool
        readOnly = maybe True isTrashed state.selectedDocument
        isBusy :: Bool
        isBusy =
            isJust state.savingDocument
                || isJust state.mutatingDocumentId
                || isJust state.restoringRevisionDoc
    in  not hasDoc
            || readOnly
            || isBusy
            || state.editorViewMode == ModePreview
            || state.revisionHistory.isHistoryOpen
            || state.extensionsPanelOpen

-- | 指定したアプリ標準コマンドが現在のクライアント状態で実行不可か判定する。
-- 'buildPaletteCommands' の表示制御と 'ExecutePaletteAppCommand' の実行ガードの単一ソースとして共有する。
isAppCommandDisabled :: ClientState -> AppCommandId -> Bool
isAppCommandDisabled state appCmdId =
    let isAuthed :: Bool
        isAuthed = isJust (currentUserProfile state)
        hasDoc :: Bool
        hasDoc = isJust state.selectedDocument
        readOnly :: Bool
        readOnly = maybe True isTrashed state.selectedDocument
        isMarkdown :: Bool
        isMarkdown = hasDoc && state.draft.format == FormatMarkdown
        isBusy :: Bool
        isBusy =
            isJust state.savingDocument
                || isJust state.mutatingDocumentId
                || isJust state.restoringRevisionDoc
        isCreatingOrImporting :: Bool
        isCreatingOrImporting =
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
        isOffline :: Bool
        isOffline = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)
        isLocalDoc :: Bool
        isLocalDoc = maybe False (isLocalDocumentId . (.id)) state.selectedDocument
        isPinningSelected :: Bool
        isPinningSelected = maybe False (\ d -> Set.member d.id state.pinningDocIds) state.selectedDocument
        isSyncingSelected :: Bool
        isSyncingSelected = maybe False (\ d -> state.syncingDocId == Just d.id) state.selectedDocument
        sidePanelOpen :: Bool
        sidePanelOpen = state.revisionHistory.isHistoryOpen || state.extensionsPanelOpen
    in  case appCmdId of
            AppCmdOpenQuickSwitcher     -> not isAuthed || hasBlockingModalOpen state
            AppCmdNewDocument           -> not isAuthed || isCreatingOrImporting
            AppCmdSaveDocument          -> not hasDoc || readOnly || isBusy
            AppCmdOpenDiffBeforeSave    -> not hasDoc || readOnly || isBusy || (hasBlockingModalOpen state && not state.diffBeforeSave.diffModalOpen)
            AppCmdTogglePinDocument     -> not hasDoc || readOnly || isBusy || isPinningSelected || state.isBulkTrashMutating || isSyncingSelected
            AppCmdDuplicateDocument     -> not hasDoc || readOnly || isBusy || isCreatingOrImporting || state.isBulkTrashMutating
            AppCmdMoveToTrash           -> not hasDoc || readOnly || isBusy || (isOffline && not isLocalDoc)
            AppCmdExportOriginal        -> not hasDoc
            AppCmdOpenExportModal       -> not hasDoc
            AppCmdImportDocument        -> not isAuthed || isCreatingOrImporting
            AppCmdOpenBackupZipModal    -> not isAuthed || state.isLoggingOut || (hasBlockingModalOpen state && not state.backupZip.backupModalOpen)
            AppCmdPrintDocument         -> not hasDoc
            AppCmdToggleSearch          -> not hasDoc || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdToggleReplace         -> not hasDoc || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdToggleMetadata        -> not hasDoc
            AppCmdToggleHistory         -> not hasDoc || isOffline || isLocalDoc
            AppCmdToggleExtensions      -> not isAuthed
            AppCmdToggleOutline         -> not isMarkdown || sidePanelOpen
            AppCmdFoldAll               -> not isMarkdown || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdUnfoldAll             -> not isMarkdown || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdModeEdit              -> not isMarkdown || sidePanelOpen
            AppCmdModeSplit             -> not isMarkdown || state.isNarrowViewport || sidePanelOpen
            AppCmdModePreview           -> not isMarkdown || sidePanelOpen
            AppCmdToggleVerticalPreview -> not isMarkdown || sidePanelOpen
            AppCmdToggleZenMode         -> not hasDoc || sidePanelOpen
            AppCmdToggleDesktopSidebar  -> not isAuthed || state.isNarrowViewport
            AppCmdCycleTheme            -> not isAuthed
            AppCmdCycleLayoutDensity    -> not isAuthed
            AppCmdToggleDisplaySettings -> not isAuthed
            AppCmdSyncNow               -> not isAuthed || isJust state.savingDocument || isJust state.syncingDocId
            AppCmdOpenShortcutsHelp     -> not isAuthed
            AppCmdOpenAccountSettings   -> isOffline
            AppCmdOpenVersionInfo       -> not isAuthed

-- | 指定した同梱拡張コマンドが現在のクライアント状態で実行不可か判定する。
isExtensionCommandDisabled :: ClientState -> ExtensionId -> CommandId -> Bool
isExtensionCommandDisabled state extId cmdId =
    let hasDoc :: Bool
        hasDoc = isJust state.selectedDocument
        readOnly :: Bool
        readOnly = maybe True isTrashed state.selectedDocument
        isBusy :: Bool
        isBusy =
            isJust state.savingDocument
                || isJust state.mutatingDocumentId
                || isJust state.restoringRevisionDoc
        cmdEligible :: Bool
        cmdEligible =
            Set.member extId state.enabledExtensions
                && any
                    (\ entry ->
                        entry.metadata.extensionId == extId
                            && any
                                (\ cmd ->
                                    cmd.commandId == cmdId
                                        && (not cmd.markdownOnly || state.draft.format == FormatMarkdown)
                                )
                                entry.commands
                    )
                    state.extensionCatalog
    in  not hasDoc
            || readOnly
            || isBusy
            || state.revisionHistory.isHistoryOpen
            || state.extensionsPanelOpen
            || not cmdEligible

-- | 指定したマクロ基本操作が現在のクライアント状態で実行不可か判定する。
isMacroBasicCommandDisabled :: ClientState -> MacroBasicCommand -> Bool
isMacroBasicCommandDisabled state macroCmd =
    let isAuthed :: Bool
        isAuthed = isJust (currentUserProfile state)
        cannotRun :: Bool
        cannotRun = cannotRunMacroInPalette state
        activeEmpty :: Bool
        activeEmpty = maybe True (null . (.steps)) (getActiveMacroSlot state.macroStore)
    in  case macroCmd of
            MacroBasicToggleRecord -> not isAuthed || (not state.macroUiState.macroRecording && cannotRun)
            MacroBasicPlayActive   -> cannotRun || activeEmpty
            MacroBasicPlayRepeat   -> cannotRun
            MacroBasicOpenManager  -> not isAuthed

-- | 指定した個別マクロスロット実行コマンドが現在のクライアント状態で実行不可か判定する。
isMacroSlotCommandDisabled :: ClientState -> MacroSlotId -> Bool
isMacroSlotCommandDisabled state targetSlotId =
    cannotRunMacroInPalette state
        || maybe True (null . (.steps)) (findMacroSlot targetSlotId state.macroStore)

-- | 拡張コマンドパレット向けのランキング済み全コマンド候補一覧を純粋に構築する。
-- アプリ主要操作全般・同梱拡張コマンド・マクロ基本操作・および操作記録済みの個別マクロスロットを統合し、
-- 現在コンテキストでの実行可否判定・複数語／ファジー検索・MRU 優先順位を適用する。
buildPaletteCommands :: UiMessages -> ClientState -> [QuickCommandCandidate ClientAction]
buildPaletteCommands msgs state =
    let pUi :: PaletteUiMessages
        pUi = msgs.paletteUi

        mUi :: MacroUiMessages
        mUi = msgs.macroUi

        isRecording :: Bool
        isRecording = state.macroUiState.macroRecording

        mkApp ::
               AppCommandId
            -> AppCommandCategory
            -> Text
            -> Text
            -> Text
            -> [Text]
            -> Maybe ShortcutId
            -> QuickCommandCandidate ClientAction
        mkApp cmdId cat catTxt lbl desc kws mSc =
            QuickCommandCandidate
                { key          = PalKeyApp cmdId
                , category     = cat
                , categoryName = catTxt
                , label        = lbl
                , description  = desc
                , keywords     = kws
                , shortcutId   = mSc
                , isDisabled   = isAppCommandDisabled state cmdId
                , isRecent     = False
                , action       = ExecutePaletteAppCommand cmdId
                }

        appEntries :: [QuickCommandCandidate ClientAction]
        appEntries =
            [ mkApp AppCmdOpenQuickSwitcher PalCatDocument pUi.catDocument pUi.cmdOpenQuickSwitcher pUi.cmdOpenQuickSwitcherDesc
                ["quick", "switch", "open", "doc", "file", "クイック", "切替"] (Just ScQuickSwitcher)
            , mkApp AppCmdNewDocument PalCatDocument pUi.catDocument pUi.cmdNewDocument pUi.cmdNewDocumentDesc
                ["new", "create", "doc", "新規", "作成"] Nothing
            , mkApp AppCmdSaveDocument PalCatDocument pUi.catDocument pUi.cmdSaveDocument pUi.cmdSaveDocumentDesc
                ["save", "保存"] (Just ScSave)
            , mkApp AppCmdOpenDiffBeforeSave PalCatDocument pUi.catDocument msgs.diffUi.cmdOpenDiffBeforeSave msgs.diffUi.cmdOpenDiffBeforeSaveDesc
                ["diff", "save", "changes", "compare", "preview", "差分", "保存前", "変更"] Nothing
            , mkApp AppCmdTogglePinDocument PalCatDocument pUi.catDocument pUi.cmdTogglePinDocument pUi.cmdTogglePinDocumentDesc
                ["pin", "unpin", "favorite", "star", "ピン", "ピン留め", "固定", "お気に入り"] Nothing
            , mkApp AppCmdDuplicateDocument PalCatDocument pUi.catDocument pUi.cmdDuplicateDocument pUi.cmdDuplicateDocumentDesc
                ["duplicate", "copy", "clone", "複製", "コピー"] Nothing
            , mkApp AppCmdMoveToTrash PalCatDocument pUi.catDocument pUi.cmdMoveToTrash pUi.cmdMoveToTrashDesc
                ["trash", "delete", "remove", "ゴミ箱", "削除"] Nothing
            , mkApp AppCmdExportOriginal PalCatDocument pUi.catDocument pUi.cmdExportOriginal pUi.cmdExportOriginalDesc
                ["export", "download", "markdown", "出力", "原本"] Nothing
            , mkApp AppCmdOpenExportModal PalCatDocument pUi.catDocument pUi.cmdOpenExportModal pUi.cmdOpenExportModalDesc
                ["export", "html", "narou", "kakuyomu", "aozora", "copy", "変換", "縦書き", "なろう", "カクヨム", "青空"] Nothing
            , mkApp AppCmdImportDocument PalCatDocument pUi.catDocument pUi.cmdImportDocument pUi.cmdImportDocumentDesc
                ["import", "load", "upload", "取込", "インポート"] Nothing
            , mkApp AppCmdOpenBackupZipModal PalCatDocument pUi.catDocument msgs.backupZipUi.cmdOpenBackupZipModal msgs.backupZipUi.cmdOpenBackupZipModalDesc
                ["backup", "restore", "zip", "archive", "frontmatter", "export", "import", "バックアップ", "復元", "一括"] Nothing
            , mkApp AppCmdPrintDocument PalCatDocument pUi.catDocument pUi.cmdPrintDocument pUi.cmdPrintDocumentDesc
                ["print", "pdf", "印刷"] Nothing
            , mkApp AppCmdToggleSearch PalCatEditor pUi.catEditor pUi.cmdToggleSearch pUi.cmdToggleSearchDesc
                ["find", "search", "検索"] (Just ScFind)
            , mkApp AppCmdToggleReplace PalCatEditor pUi.catEditor pUi.cmdToggleReplace pUi.cmdToggleReplaceDesc
                ["replace", "find", "置換", "検索"] (Just ScReplace)
            , mkApp AppCmdToggleMetadata PalCatEditor pUi.catEditor pUi.cmdToggleMetadata pUi.cmdToggleMetadataDesc
                ["metadata", "folder", "tag", "整理", "フォルダ", "タグ"] Nothing
            , mkApp AppCmdToggleHistory PalCatEditor pUi.catEditor pUi.cmdToggleHistory pUi.cmdToggleHistoryDesc
                ["history", "revision", "diff", "履歴", "差分"] Nothing
            , mkApp AppCmdToggleExtensions PalCatEditor pUi.catEditor pUi.cmdToggleExtensions pUi.cmdToggleExtensionsDesc
                ["extensions", "plugin", "拡張"] Nothing
            , mkApp AppCmdFoldAll PalCatEditor pUi.catEditor pUi.cmdFoldAll pUi.cmdFoldAllDesc
                ["fold", "collapse", "折畳", "折りたたむ"] Nothing
            , mkApp AppCmdUnfoldAll PalCatEditor pUi.catEditor pUi.cmdUnfoldAll pUi.cmdUnfoldAllDesc
                ["unfold", "expand", "展開"] Nothing
            , mkApp AppCmdModeEdit PalCatView pUi.catView pUi.cmdModeEdit pUi.cmdModeEditDesc
                ["edit", "mode", "編集"] Nothing
            , mkApp AppCmdModeSplit PalCatView pUi.catView pUi.cmdModeSplit pUi.cmdModeSplitDesc
                ["split", "mode", "分割"] Nothing
            , mkApp AppCmdModePreview PalCatView pUi.catView pUi.cmdModePreview pUi.cmdModePreviewDesc
                ["preview", "mode", "プレビュー", "閲覧"] (Just ScTogglePreview)
            , mkApp AppCmdToggleOutline PalCatView pUi.catView pUi.cmdToggleOutline pUi.cmdToggleOutlineDesc
                ["outline", "headings", "toc", "アウトライン", "見出し"] (Just ScToggleOutline)
            , mkApp AppCmdToggleVerticalPreview PalCatView pUi.catView pUi.cmdToggleVerticalPreview pUi.cmdToggleVerticalPreviewDesc
                ["vertical", "tategaki", "writing", "縦書き", "横書き", "組版"] Nothing
            , mkApp AppCmdToggleZenMode PalCatView pUi.catView pUi.cmdToggleZenMode pUi.cmdToggleZenModeDesc
                ["zen", "focus", "集中"] (Just ScToggleZenMode)
            , mkApp AppCmdToggleDesktopSidebar PalCatView pUi.catView pUi.cmdToggleDesktopSidebar pUi.cmdToggleDesktopSidebarDesc
                ["sidebar", "list", "サイドバー", "一覧"] Nothing
            , mkApp AppCmdCycleTheme PalCatView pUi.catView pUi.cmdCycleTheme pUi.cmdCycleThemeDesc
                ["theme", "dark", "light", "テーマ", "ダーク", "ライト"] Nothing
            , mkApp AppCmdCycleLayoutDensity PalCatView pUi.catView pUi.cmdCycleLayoutDensity pUi.cmdCycleLayoutDensityDesc
                ["density", "compact", "standard", "密度", "コンパクト"] Nothing
            , mkApp AppCmdToggleDisplaySettings PalCatView pUi.catView pUi.cmdToggleDisplaySettings pUi.cmdToggleDisplaySettingsDesc
                ["display", "settings", "font", "表示設定", "フォント"] Nothing
            , mkApp AppCmdSyncNow PalCatSyncAccount pUi.catSyncAccount pUi.cmdSyncNow pUi.cmdSyncNowDesc
                ["sync", "offline", "同期"] Nothing
            , mkApp AppCmdOpenShortcutsHelp PalCatSyncAccount pUi.catSyncAccount pUi.cmdOpenShortcutsHelp pUi.cmdOpenShortcutsHelpDesc
                ["shortcuts", "keymap", "help", "ショートカット", "キー"] (Just ScShortcutsHelp)
            , mkApp AppCmdOpenAccountSettings PalCatSyncAccount pUi.catSyncAccount pUi.cmdOpenAccountSettings pUi.cmdOpenAccountSettingsDesc
                ["account", "profile", "password", "アカウント", "パスワード"] Nothing
            , mkApp AppCmdOpenVersionInfo PalCatSyncAccount pUi.catSyncAccount pUi.cmdOpenVersionInfo pUi.cmdOpenVersionInfoDesc
                ["version", "about", "sw", "バージョン"] Nothing
            ]

        extEntries :: [QuickCommandCandidate ClientAction]
        extEntries =
            [ QuickCommandCandidate
                { key          = PalKeyExt extId cmdId
                , category     = PalCatExtension
                , categoryName = pUi.catExtension
                , label        = localizeCommandLabel msgs extId cmd
                , description  = extName <> " — " <> localizeCommandDescription msgs extId cmd
                , keywords     = [extName, toText extId, toText cmdId]
                , shortcutId   = Nothing
                , isDisabled   = isExtensionCommandDisabled state extId cmdId
                , isRecent     = False
                , action       = ExecutePaletteExtensionCommand extId cmdId
                }
            | entry <- state.extensionCatalog
            , let extId = entry.metadata.extensionId
            , Set.member extId state.enabledExtensions
            , let extName = localizeExtensionName msgs entry.metadata
            , cmd <- entry.commands
            , let cmdId = cmd.commandId
            ]

        macroBasicEntries :: [QuickCommandCandidate ClientAction]
        macroBasicEntries =
            [ QuickCommandCandidate
                { key          = macroBasicCommandKey MacroBasicToggleRecord
                , category     = PalCatMacro
                , categoryName = pUi.catMacro
                , label        = if isRecording then mUi.actionStopRecord else mUi.actionStartRecord
                , description  = mUi.shortcutsCatMacro
                , keywords     = ["macro", "record", "マクロ", "録画"]
                , shortcutId   = Just ScMacroToggleRecord
                , isDisabled   = isMacroBasicCommandDisabled state MacroBasicToggleRecord
                , isRecent     = False
                , action       = ExecutePaletteMacroBasic MacroBasicToggleRecord
                }
            , QuickCommandCandidate
                { key          = macroBasicCommandKey MacroBasicPlayActive
                , category     = PalCatMacro
                , categoryName = pUi.catMacro
                , label        = mUi.actionPlayOnce
                , description  = mUi.shortcutsCatMacro
                , keywords     = ["macro", "play", "マクロ", "再生"]
                , shortcutId   = Just ScMacroPlayOnce
                , isDisabled   = isMacroBasicCommandDisabled state MacroBasicPlayActive
                , isRecent     = False
                , action       = ExecutePaletteMacroBasic MacroBasicPlayActive
                }
            , QuickCommandCandidate
                { key          = macroBasicCommandKey MacroBasicPlayRepeat
                , category     = PalCatMacro
                , categoryName = pUi.catMacro
                , label        = mUi.actionPlayRepeat
                , description  = mUi.shortcutsCatMacro
                , keywords     = ["macro", "repeat", "マクロ", "繰り返し"]
                , shortcutId   = Just ScMacroPlayRepeat
                , isDisabled   = isMacroBasicCommandDisabled state MacroBasicPlayRepeat
                , isRecent     = False
                , action       = ExecutePaletteMacroBasic MacroBasicPlayRepeat
                }
            , QuickCommandCandidate
                { key          = macroBasicCommandKey MacroBasicOpenManager
                , category     = PalCatMacro
                , categoryName = pUi.catMacro
                , label        = mUi.actionOpenManager
                , description  = mUi.shortcutsCatMacro
                , keywords     = ["macro", "manager", "slot", "マクロ", "管理"]
                , shortcutId   = Just ScMacroManager
                , isDisabled   = isMacroBasicCommandDisabled state MacroBasicOpenManager
                , isRecent     = False
                , action       = ExecutePaletteMacroBasic MacroBasicOpenManager
                }
            ]

        macroSlotDisplayTitle :: MacroSlot -> Text
        macroSlotDisplayTitle slot
            | not (Txt.null (Txt.strip slot.name)) = slot.name
            | slot.slotId == quickSlotId           = mUi.quickSlotDefaultName
            | otherwise                            = toText slot.slotId

        macroSlotEntries :: [QuickCommandCandidate ClientAction]
        macroSlotEntries =
            [ let slotTitle :: Text
                  slotTitle = macroSlotDisplayTitle slot
                  stepSummary :: Text
                  stepSummary = Txt.intercalate " → " (map summarizeMacroStep (take 3 slot.steps))
                  stepCountTxt :: Text
                  stepCountTxt = Txt.pack (show (length slot.steps)) <> mUi.recStepsSuffix
              in  QuickCommandCandidate
                      { key          = PalKeyMacroRunSlot slot.slotId
                      , category     = PalCatMacro
                      , categoryName = pUi.catMacro
                      , label        = pUi.cmdRunMacroSlotPrefix <> slotTitle
                      , description  = pUi.cmdRunMacroSlotDescPrefix <> stepCountTxt
                          <> if Txt.null stepSummary then "" else " (" <> stepSummary <> ")"
                      , keywords     = ["macro", "slot", "run", "play", "マクロ", "スロット", slotTitle]
                      , shortcutId   = Nothing
                      , isDisabled   = isMacroSlotCommandDisabled state slot.slotId
                      , isRecent     = False
                      , action       = ExecutePaletteMacroSlot slot.slotId
                      }
            | slot <- state.macroStore.slots
            , not (null slot.steps)
            ]
    in  rankQuickCommandCandidates
            state.commandPaletteQuery
            state.recentCmdKeys
            (appEntries <> extEntries <> macroBasicEntries <> macroSlotEntries)

-- | 拡張レジストリ内の該当コマンドを検索し、フォーマット制約を検証した上で現在の本文へ純粋に適用する。
-- 有効化状態 ('enabledExtensions') および選択文書・ゴミ箱・通信中ガードの判定は
-- 'updateClient' の 'RunExtensionCommand' 側で実施する。
-- コマンド不在・フォーマット不一致・コマンド固有失敗は 'Left' で返し、
-- 正常時は更新後 'ClientState'・任意の実行サマリ文言・任意の適用後選択範囲を返す。
applyExtensionCommand ::
       [Extension]
    -> ExtensionId
    -> CommandId
    -> ClientState
    -> Either ExtensionError (ClientState, Maybe Text, Maybe TextSelection)
applyExtensionCommand exts targetExtId targetCmdId state =
    case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
        Nothing ->
            Left (ExtensionCommandNotFound targetExtId targetCmdId)
        Just ext ->
            let currentSel :: TextSelection
                currentSel = TextSelection
                    { anchor  = state.editorStats.selectionStart
                    , headPos = state.editorStats.selectionEnd
                    }

                cmdParams :: Map Text Text
                cmdParams = Map.findWithDefault Map.empty (targetExtId, targetCmdId) state.extensionParams

                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = state.draft.body
                    , format    = state.draft.format
                    , selection = Just currentSel
                    , params    = cmdParams
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err -> Left err
                    Right res ->
                        let bodyUnchanged :: Bool
                            bodyUnchanged = res.nextBody == state.draft.body

                            nextBodyText :: Text
                            nextBodyText = toText res.nextBody

                            baseStats :: EditorStats
                            baseStats = computeTextStats nextBodyText

                            -- CodeMirror 6 および拡張 API の選択範囲は UTF-16 コード単位であり、
                            -- computeTextStats が LF 正規化後の UTF-16 長を charCount に算出しているため再利用する。
                            maxUtf16 :: Int
                            maxUtf16 = baseStats.charCount

                            nextStats :: EditorStats
                            nextStats = case res.nextSelection of
                                Just sel ->
                                    let anchorU16 :: Int
                                        anchorU16 = max 0 (min maxUtf16 sel.anchor)
                                        headU16 :: Int
                                        headU16 = max 0 (min maxUtf16 sel.headPos)
                                        template :: EditorStats
                                        template = if bodyUnchanged then state.editorStats else baseStats
                                    in  template
                                            { selectionStart     = anchorU16
                                            , selectionEnd       = headU16
                                            , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                            }
                                Nothing
                                    | bodyUnchanged -> state.editorStats
                                    | otherwise ->
                                        let anchorU16 :: Int
                                            anchorU16 = max 0 (min maxUtf16 state.editorStats.selectionStart)
                                            headU16 :: Int
                                            headU16 = max 0 (min maxUtf16 state.editorStats.selectionEnd)
                                        in  baseStats
                                                { selectionStart     = anchorU16
                                                , selectionEnd       = headU16
                                                , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                                }

                            shouldSyncEditor :: Bool
                            shouldSyncEditor = not bodyUnchanged || isJust res.nextSelection

                            nextState :: ClientState
                            nextState = syncBodyDirtyFlag state
                                { draft             = setDraftBody res.nextBody state.draft
                                , editorSyncVersion = if shouldSyncEditor then state.editorSyncVersion + 1 else state.editorSyncVersion
                                , editorStats       = nextStats
                                }
                        in  Right (nextState, res.summary, res.nextSelection)

-- | 協調マクロリプレイ中の 1 拡張ステップを純粋に実行し、JS 側へ返す結果ペイロードを生成する。
-- 有効化状態・コマンド存在・フォーマット制約 (@markdownOnly@)・コマンドパラメータを検証する。
runExtensionCommandForMacroReplay ::
       UiMessages
    -> [Extension]
    -> Int
    -> ExtensionId
    -> CommandId
    -> Text
    -> Int
    -> Int
    -> ClientState
    -> MacroReplayExtResult
runExtensionCommandForMacroReplay msgs exts rid targetExtId targetCmdId currentBody anc hd state
    | not (Set.member targetExtId state.enabledExtensions) =
        MacroReplayExtResult
            { replayId  = rid
            , ok        = False
            , nextBody  = Nothing
            , selection = Nothing
            , errDetail = Just msgs.errExtensionNotEnabled
            }
    | otherwise = case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
        Nothing ->
            MacroReplayExtResult
                { replayId  = rid
                , ok        = False
                , nextBody  = Nothing
                , selection = Nothing
                , errDetail = Just (formatExtensionError msgs (ExtensionCommandNotFound targetExtId targetCmdId))
                }
        Just ext ->
            let ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = DocumentBody currentBody
                    , format    = state.draft.format
                    , selection = Just TextSelection { anchor = max 0 anc, headPos = max 0 hd }
                    , params    = Map.findWithDefault Map.empty (targetExtId, targetCmdId) state.extensionParams
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err ->
                        MacroReplayExtResult
                            { replayId  = rid
                            , ok        = False
                            , nextBody  = Nothing
                            , selection = Nothing
                            , errDetail = Just (formatExtensionError msgs err)
                            }
                    Right res ->
                        MacroReplayExtResult
                            { replayId  = rid
                            , ok        = True
                            , nextBody  = Just (toText res.nextBody)
                            , selection = fmap (\ sel -> (sel.anchor, sel.headPos)) res.nextSelection
                            , errDetail = Nothing
                            }

-- | マクロ再生完了・安全停止ペイロードからユーザー通知の持続種別と文言を生成する。
-- キャンセル時は 'Nothing' (無通知) を返す。
formatMacroReplayFinishNotice ::
       UiMessages
    -> MacroReplayFinishedPayload
    -> Maybe (NoticePersistence, Text)
formatMacroReplayFinishNotice msgs payload =
    let ui :: MacroUiMessages
        ui = msgs.macroUi
        cntTxt :: Text
        cntTxt = Txt.pack (show payload.completedIterations)
    in  case payload.stopReason of
            MacroStopCompleted ->
                Just (NoticeAutoDismiss, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayCompletedSuffix)
            MacroStopReachedEnd ->
                Just (NoticeAutoDismiss, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayReachedEndSuffix)
            MacroStopStalled ->
                Just (NoticeSticky, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayStalledSuffix)
            MacroStopSearchWrapped ->
                Just (NoticeAutoDismiss, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySearchWrapped)
            MacroStopMaxIterations ->
                Just (NoticeSticky, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayMaxIterSuffix)
            MacroStopSizeLimit ->
                Just (NoticeSticky, ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySizeLimitSuffix)
            MacroStopExtensionError detail ->
                Just (NoticeSticky, ui.noticeReplayExtErrorPrefix <> detail)
            MacroStopEmpty ->
                Just (NoticeAutoDismiss, ui.noticeReplayEmpty)
            MacroStopReadOnly ->
                Just (NoticeAutoDismiss, ui.noticeCannotRecordReadOnly)
            MacroStopCancelled ->
                Nothing

-- | ヘルスチェック応答をクライアント状態へ純粋に反映する。
applyHealthResult ::
       UiMessages
    -> Either ApiClientError HealthStatus
    -> ClientState
    -> ClientState
applyHealthResult _ (Right health) state =
    let nextAuthState :: AuthState
        nextAuthState = case state.authState of
            AuthUnauthenticated form
                | not form.isSubmitting
                    && not health.registrationEnabled
                    && form.mode == AuthModeRegister ->
                    AuthUnauthenticated form
                        { mode                 = AuthModeLogin
                        , passwordConfirmInput = ""
                        , showPassword         = False
                        , showPasswordConfirm  = False
                        , formError            = Nothing
                        }
            other -> other
    in  state
            { connectionStatus    = ConnOnline
            , networkStatus       = NetworkOnline
            , registrationEnabled = health.registrationEnabled
            , authState           = nextAuthState
            }
applyHealthResult msgs (Left err) state =
    let formatted :: Text
        formatted = formatApiClientError msgs err

        suppressErrorBanner :: Bool
        suppressErrorBanner = case state.authState of
            AuthOfflineCached{} -> True
            _                   -> state.networkStatus == NetworkOffline && isNetworkError err
    in  state
            { connectionStatus = ConnError formatted
            , lastError        = if suppressErrorBanner then state.lastError else Just formatted
            }

-- | 文書一覧応答をクライアント状態へ純粋に反映する。
-- リクエスト世代番号が最新と一致しない古い応答は無視し、素早いタブ/フィルタ切替での上書きを防ぐ。
applyDocumentsResult ::
       UiMessages
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyDocumentsResult msgs reqSeq result state
    | reqSeq /= state.listRequestSeq = state
    | otherwise = case result of
        Right res ->
            let nextError :: Maybe Text
                nextError = case state.connectionStatus of
                    ConnError{}                                    -> state.lastError
                    _ | isStickyRouteError msgs state.lastError    -> state.lastError
                    _                                              -> Nothing

                -- オンライン復帰直後や同期スキップ/待機中に未同期の local-* 文書が一覧から消えないよう、
                -- 稼働中タブ表示時は現在のフィルタ条件に一致する未同期 local-* サマリを合成維持する。
                localPendingSummaries :: [DocumentSummary]
                localPendingSummaries = case (state.filterState.status, currentUserId state) of
                    (StatusTrashed, _) -> []
                    (_, Just uid) ->
                        let localPendingIds :: Set DocumentId
                            localPendingIds = Set.filter isLocalDocumentId (Map.keysSet state.pendingSaves)

                            localCachedDocs :: [CachedDocument]
                            localCachedDocs =
                                [ cd
                                | (docId, cd) <- Map.toList state.cachedDocuments
                                , Set.member docId localPendingIds
                                ]

                            folderFlt :: FolderFilter
                            folderFlt = filterStateToFolderFilter state.filterState

                            localBodyMatched :: [DocumentSummary]
                            localBodyMatched = filterCachedDocumentsWithFilter
                                uid
                                state.filterState.status
                                state.filterState.searchInput
                                state.filterState.selectedTag
                                folderFlt
                                state.filterState.sortOrder
                                localCachedDocs

                            localSummaryOnly :: [CachedDocumentSummary]
                            localSummaryOnly =
                                [ cs
                                | (docId, cs) <- Map.toList (Map.difference state.cachedDocSummaries state.cachedDocuments)
                                , Set.member docId localPendingIds
                                ]

                            localMetaMatched :: [DocumentSummary]
                            localMetaMatched = filterCachedSummariesWithFilter
                                uid
                                state.filterState.status
                                state.filterState.searchInput
                                state.filterState.selectedTag
                                folderFlt
                                state.filterState.sortOrder
                                localSummaryOnly

                            serverIds :: Set DocumentId
                            serverIds = Set.fromList (map (.id) res.documents)

                            mergedLocal :: Map DocumentId DocumentSummary
                            mergedLocal = Map.fromList
                                [ (s.id, s)
                                | s <- localMetaMatched <> localBodyMatched
                                , not (Set.member s.id serverIds)
                                ]
                        in  Map.elems mergedLocal
                    _ -> []

                mergedSummaries :: [DocumentSummary]
                mergedSummaries =
                    if null localPendingSummaries
                        then res.documents
                        else sortDocumentSummaries state.filterState.sortOrder (localPendingSummaries <> res.documents)
            in  state
                    { documentSummaries      = mergedSummaries
                    , totalDocuments         = res.total + length localPendingSummaries
                    , serverListOffset       = length res.documents
                    , isLoadingDocuments     = False
                    , isLoadingMoreDocuments = False
                    , isServingOfflineCache  = False
                    , networkStatus          = NetworkOnline
                    , lastError              = nextError
                    }
        Left err
            | isNetworkError err, Just uid <- currentUserId state ->
                let cachedSummaries :: [DocumentSummary]
                    cachedSummaries = filterOfflineSummariesForState uid state

                    (cachedTags, _) = collectCachedTagsAndFolders uid state.cachedDocSummaries
                    cachedFolderRes :: FolderListResponse
                    cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status state.cachedDocSummaries

                    nextError :: Maybe Text
                    nextError = case state.connectionStatus of
                        ConnError{} -> state.lastError
                        _
                            | state.networkStatus == NetworkOffline -> Nothing
                            | otherwise                             -> Just (formatApiClientError msgs err)
                in  state
                        { documentSummaries      = cachedSummaries
                        , totalDocuments         = length cachedSummaries
                        , serverListOffset       = 0
                        , availableTags          = if null state.availableTags then cachedTags else state.availableTags
                        , availableFolders       = if null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                        , folderCountsResponse   = if state.folderCountsResponse.totalCount == 0 && cachedFolderRes.totalCount > 0 then cachedFolderRes else state.folderCountsResponse
                        , isLoadingDocuments     = False
                        , isLoadingMoreDocuments = False
                        , isServingOfflineCache  = True
                        , lastError              = nextError
                        }
            | otherwise ->
                state
                    { isLoadingDocuments     = False
                    , isLoadingMoreDocuments = False
                    , lastError              = Just (formatApiClientError msgs err)
                    }

-- | 文書一覧の次ページ追加取得応答 (@MoreDocumentsLoaded@) を純粋に反映する。
-- 重複 ID を除外しつつ既存一覧の末尾へ追記し、総件数を最新値へ更新する。
applyMoreDocumentsResult ::
       UiMessages
    -> Int
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyMoreDocumentsResult msgs reqSeq sentOffset result state
    | reqSeq /= state.listRequestSeq = state
    | otherwise = case result of
        Right res ->
            let existingIds :: Set DocumentId
                existingIds = Set.fromList (map (.id) state.documentSummaries)

                appended :: [DocumentSummary]
                appended = filter (\ item -> not (Set.member item.id existingIds)) res.documents

                nextError :: Maybe Text
                nextError = case state.connectionStatus of
                    ConnError{} -> state.lastError
                    _           -> Nothing
                localCount :: Int
                localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

                nextServerOffset :: Int
                nextServerOffset =
                    if null res.documents
                        then res.total
                        else sentOffset + length res.documents
            in  state
                    { documentSummaries      = sortDocumentSummaries state.filterState.sortOrder (state.documentSummaries <> appended)
                    , totalDocuments         = res.total + localCount
                    , serverListOffset       = nextServerOffset
                    , isLoadingMoreDocuments = False
                    , isServingOfflineCache  = False
                    , networkStatus          = NetworkOnline
                    , lastError              = nextError
                    }
        Left err ->
            state
                { isLoadingMoreDocuments = False
                , lastError              = Just (formatApiClientError msgs err)
                }

-- | タグ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存タグを維持する。
applyTagsResult :: Either ApiClientError TagListResponse -> ClientState -> ClientState
applyTagsResult (Right res) state = state { availableTags = res.tags }
applyTagsResult (Left _)    state = state

-- | フォルダ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存フォルダおよび件数を維持する。
applyFoldersResult :: Either ApiClientError FolderListResponse -> ClientState -> ClientState
applyFoldersResult (Right res) state = state
    { availableFolders     = res.folders
    , folderCountsResponse = res
    }
applyFoldersResult (Left _) state = state

-- | IndexedDB ドラフト一覧読み込み結果をクライアント状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザー ('currentUserId') と 'ownerId' が
-- 一致するドラフトのみを採用し、他ユーザーおよび所有者未記録のレガシードラフトは無視する。
applyDraftsLoaded :: UiMessages -> Either Text [StoredDraft] -> ClientState -> ClientState
applyDraftsLoaded _ (Left errMsg) state =
    state { draftSyncState = DraftSyncFailed errMsg }
applyDraftsLoaded msgs (Right drafts) state = case currentUserId state of
    Nothing -> state
    Just uid ->
        let ownedDrafts :: [StoredDraft]
            ownedDrafts = filterDraftsForOwner uid drafts

            loadedMap :: Map DocumentId StoredDraft
            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]

            mergedMap :: Map DocumentId StoredDraft
            mergedMap = Map.union state.storedDrafts loadedMap

            baseState :: ClientState
            baseState = state { storedDrafts = mergedMap }
        in  case state.selectedDocument of
                Just doc | not (isCurrentDocumentDirty state || isDraftDirty doc state.draft) ->
                    case reconcileDocumentWithDraft doc (Map.lookup doc.id mergedMap) of
                        NoLocalDraft -> baseState
                        RedundantLocalDraft ->
                            baseState { storedDrafts = Map.delete doc.id mergedMap }
                        RestoreLocalDraft sd ->
                            setAutoDismissNotice msgs.noticeDraftRestored $ syncAllDirtyFlags baseState
                                { draft              = editorDraftFromStored sd
                                , editorSyncVersion  = baseState.editorSyncVersion + 1
                                , editorStats        = computeTextStats (toText sd.body)
                                , editorViewMode     = normalizeViewMode sd.format baseState.editorViewMode
                                , draftSyncState     = DraftSyncSaved sd.savedAt
                                , restoredDraftDocId = Just doc.id
                                , staleDraftPrompt   = Nothing
                                }
                        PromptStaleLocalDraft sd ->
                            baseState { staleDraftPrompt = Just sd }
                _ -> baseState

-- | IndexedDB ブリッジからの非同期退避イベントをクライアント状態へ反映する。
applyDraftStorageEvent :: DraftStorageEvent -> ClientState -> ClientState
applyDraftStorageEvent evt state = case currentUserProfile state of
    Just _ -> case evt of
        DraftEvtSaved docId ts ->
            let nextStored :: Map DocumentId StoredDraft
                nextStored = Map.adjust (\ sd -> sd { savedAt = ts }) docId state.storedDrafts

                isSelectedDirty :: Bool
                isSelectedDirty =
                    fmap (.id) state.selectedDocument == Just docId
                        && isCurrentDocumentDirty state
                        && state.draftSyncState /= DraftSyncIdle
            in  state
                    { storedDrafts   = nextStored
                    , draftSyncState = if isSelectedDirty then DraftSyncSaved ts else state.draftSyncState
                    }
        DraftEvtSaveFailed mDocId errMsg ->
            let matchesSelected :: Bool
                matchesSelected = case mDocId of
                    Nothing    -> isJust state.selectedDocument
                    Just docId -> fmap (.id) state.selectedDocument == Just docId
            in  if matchesSelected
                    then state { draftSyncState = DraftSyncFailed errMsg }
                    else state
    Nothing -> state

-- | IndexedDB のオフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザー ('currentUserId') と 'ownerId' が一致するレコードのみを採用する。
applyOfflineStoreLoaded ::
       Either Text [CachedDocument]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineStoreLoaded eCached ePending eConflicts state = case currentUserId state of
    Nothing  -> state
    Just uid ->
        let loadedCached :: Map DocumentId CachedDocument
            loadedCached = case eCached of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cd.document.id, cd) | cd <- xs, cd.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union state.cachedDocSummaries (Map.map toCachedDocumentSummary loadedCached)

            useCachedFacets :: Bool
            useCachedFacets =
                state.isServingOfflineCache
                    || state.networkStatus == NetworkOffline
                    || isNothing (currentAuthSession state)

            (cachedTags, _) = collectCachedTagsAndFolders uid nextSummaries
            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status nextSummaries
        in  state
                { cachedDocuments      = Map.union state.cachedDocuments loadedCached
                , cachedDocSummaries   = nextSummaries
                , availableTags        = if useCachedFacets || null state.availableTags then cachedTags else state.availableTags
                , availableFolders     = if useCachedFacets || null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                , folderCountsResponse = if useCachedFacets || state.folderCountsResponse.totalCount == 0 then cachedFolderRes else state.folderCountsResponse
                , pendingSaves         = mergeLoadedPendingSaves state.pendingSaves loadedPending
                , syncConflicts        = Map.union state.syncConflicts loadedConflicts
                }

-- | 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ反映する。
-- 本文をメモリに展開しないため、32-bit Wasm 環境でも多数の大規模文書を安全に起動できる。
applyOfflineSummariesLoaded ::
       Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineSummariesLoaded eSummaries ePending eConflicts state = case currentUserId state of
    Nothing  -> state
    Just uid ->
        let loadedSummaries :: Map DocumentId CachedDocumentSummary
            loadedSummaries = case eSummaries of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cs.summary.id, cs) | cs <- xs, cs.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union state.cachedDocSummaries loadedSummaries

            useCachedFacets :: Bool
            useCachedFacets =
                state.isServingOfflineCache
                    || state.networkStatus == NetworkOffline
                    || isNothing (currentAuthSession state)

            (cachedTags, _) = collectCachedTagsAndFolders uid nextSummaries
            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status nextSummaries
        in  state
                { cachedDocSummaries   = nextSummaries
                , availableTags        = if useCachedFacets || null state.availableTags then cachedTags else state.availableTags
                , availableFolders     = if useCachedFacets || null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                , folderCountsResponse = if useCachedFacets || state.folderCountsResponse.totalCount == 0 then cachedFolderRes else state.folderCountsResponse
                , pendingSaves         = mergeLoadedPendingSaves state.pendingSaves loadedPending
                , syncConflicts        = Map.union state.syncConflicts loadedConflicts
                }

-- | ブラウザのオンライン / オフライン状態変化を状態へ純粋に反映する。
applyNetworkStatusChanged :: NetworkStatus -> ClientState -> ClientState
applyNetworkStatusChanged nextStatus state = state
    { networkStatus = nextStatus
    }

-- | 単一文書取得応答を反映する。より新しい選択要求が発生済みの古い応答は無視する。
-- ローカル IndexedDB に未保存ドラフトが存在する場合は 'reconcileDocumentWithDraft' に従って復元または警告提示する。
applyDocumentLoaded ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentLoaded msgs reqId result state
    | state.openingDocumentId /= Just reqId = state
    | otherwise = case result of
        Right doc ->
            let nextRecent :: [DocumentId]
                nextRecent =
                    if isTrashed doc
                        then removeMruItem doc.id state.recentDocIds
                        else recordMruItem maxRecentDocuments doc.id state.recentDocIds
            in  invalidateOutlineCache $ case reconcileDocumentWithDraft doc (Map.lookup doc.id state.storedDrafts) of
                RestoreLocalDraft sd ->
                    setAutoDismissNotice msgs.noticeDraftRestored $ syncAllDirtyFlags state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , selectedDocument    = Just doc
                        , recentDocIds        = nextRecent
                        , draft               = editorDraftFromStored sd
                        , draftSyncState      = DraftSyncSaved sd.savedAt
                        , restoredDraftDocId  = Just doc.id
                        , staleDraftPrompt    = Nothing
                        , editorSyncVersion   = state.editorSyncVersion + 1
                        , editorStats         = computeTextStats (toText sd.body)
                        , editorViewMode      = normalizeViewMode sd.format state.editorViewMode
                        , canUndo             = False
                        , canRedo             = False
                        , revisionHistory     = resetRevisionHistory state.revisionHistory
                        , extensionsPanelOpen = False
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , exportModalOpen     = False
                        , diffBeforeSave      = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
                PromptStaleLocalDraft sd ->
                    clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , selectedDocument    = Just doc
                        , recentDocIds        = nextRecent
                        , draft               = draftFromDocument doc
                        , draftSyncState      = DraftSyncIdle
                        , restoredDraftDocId  = Nothing
                        , staleDraftPrompt    = Just sd
                        , editorSyncVersion   = state.editorSyncVersion + 1
                        , editorStats         = computeTextStats (toText doc.body)
                        , editorViewMode      = normalizeViewMode doc.format state.editorViewMode
                        , canUndo             = False
                        , canRedo             = False
                        , revisionHistory     = resetRevisionHistory state.revisionHistory
                        , extensionsPanelOpen = False
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , exportModalOpen     = False
                        , diffBeforeSave      = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
                RedundantLocalDraft ->
                    clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , selectedDocument    = Just doc
                        , recentDocIds        = nextRecent
                        , draft               = draftFromDocument doc
                        , storedDrafts        = Map.delete doc.id state.storedDrafts
                        , draftSyncState      = DraftSyncIdle
                        , restoredDraftDocId  = Nothing
                        , staleDraftPrompt    = Nothing
                        , editorSyncVersion   = state.editorSyncVersion + 1
                        , editorStats         = computeTextStats (toText doc.body)
                        , editorViewMode      = normalizeViewMode doc.format state.editorViewMode
                        , canUndo             = False
                        , canRedo             = False
                        , revisionHistory     = resetRevisionHistory state.revisionHistory
                        , extensionsPanelOpen = False
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , exportModalOpen     = False
                        , diffBeforeSave      = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
                NoLocalDraft ->
                    clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , selectedDocument    = Just doc
                        , recentDocIds        = nextRecent
                        , draft               = draftFromDocument doc
                        , draftSyncState      = DraftSyncIdle
                        , restoredDraftDocId  = Nothing
                        , staleDraftPrompt    = Nothing
                        , editorSyncVersion   = state.editorSyncVersion + 1
                        , editorStats         = computeTextStats (toText doc.body)
                        , editorViewMode      = normalizeViewMode doc.format state.editorViewMode
                        , canUndo             = False
                        , canRedo             = False
                        , revisionHistory     = resetRevisionHistory state.revisionHistory
                        , extensionsPanelOpen = False
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , exportModalOpen     = False
                        , diffBeforeSave      = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane          = PaneEditor
                        , lastError           = Nothing
                        }
        Left err ->
            let wasAutoOpen :: Bool
                wasAutoOpen = state.autoOpeningDraftId == Just reqId

                wasDeepLink :: Bool
                wasDeepLink = state.openingFromDeepLink

                mOrphan :: Maybe StoredDraft
                mOrphan =
                    if isNotFoundError err
                        then Map.lookup reqId state.storedDrafts
                        else Nothing

                errMessage :: Text
                errMessage
                    | wasDeepLink && isNotFoundError err = msgs.errDeepLinkUnavailable
                    | otherwise                          = formatApiClientError msgs err
            in  case mOrphan of
                    Just sd -> state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , mobilePane          = PaneList
                        , orphanedDrafts      = Map.insert reqId sd state.orphanedDrafts
                        , lastError           = if wasAutoOpen then Nothing else Just errMessage
                        }
                    Nothing -> state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , mobilePane          = if wasAutoOpen || wasDeepLink then PaneList else state.mobilePane
                        , lastError           = Just errMessage
                        }

-- | 文書新規作成応答をクライアント状態へ純粋に反映する。
applyDocumentCreated ::
       UiMessages
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentCreated _ (Right doc) state =
    let summary :: DocumentSummary
        summary = toDocumentSummary doc

        remaining :: [DocumentSummary]
        remaining = filter (\ item -> item.id /= doc.id) state.documentSummaries

        isNewDoc :: Bool
        isNewDoc = length remaining == length state.documentSummaries

        nextTotal :: Int
        nextTotal =
            if isNewDoc
                then state.totalDocuments + 1
                else state.totalDocuments

        localCount :: Int
        localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

        prevServerTotal :: Int
        prevServerTotal = max 0 (state.totalDocuments - localCount)

        -- 未読ページが残っている状態で非 UpdatedDesc/CreatedDesc ソート時に新規作成すると、
        -- 新規文書はサーバ側の未読ページ末尾側に位置し得るため serverListOffset を進めない
        -- (進めると 1 件スキップして取りこぼす)。全件読込済みか先頭挿入ソート時のみ +1 する。
        nextServerOffset :: Int
        nextServerOffset =
            if isNewDoc
                && not (isLocalDocumentId doc.id)
                && (state.serverListOffset >= prevServerTotal
                    || state.filterState.sortOrder == SortUpdatedDesc
                    || state.filterState.sortOrder == SortCreatedDesc)
                then state.serverListOffset + 1
                else state.serverListOffset
    in  invalidateOutlineCache $ clearDirtyFlags state
            { documentSummaries  = sortDocumentSummaries state.filterState.sortOrder (summary : remaining)
            , totalDocuments     = nextTotal
            , serverListOffset   = nextServerOffset
            , isCreatingDocument = False
            , openingDocumentId  = Nothing
            , autoOpeningDraftId = Nothing
            , selectedDocument   = Just doc
            , recentDocIds       = recordMruItem maxRecentDocuments doc.id state.recentDocIds
            , draft              = draftFromDocument doc
            , draftSyncState     = DraftSyncIdle
            , restoredDraftDocId = Nothing
            , staleDraftPrompt   = Nothing
            , editorSyncVersion  = state.editorSyncVersion + 1
            , editorStats        = computeTextStats (toText doc.body)
            , editorViewMode     = ModeEdit
            , canUndo             = False
            , canRedo             = False
            , revisionHistory     = resetRevisionHistory state.revisionHistory
            , extensionsPanelOpen = False
            , commandPaletteOpen  = False
            , commandPaletteQuery = ""
            , exportModalOpen     = False
            , diffBeforeSave      = closeDiffBeforeSaveState state.diffBeforeSave
            , mobilePane          = PaneEditor
            , lastError          = Nothing
            , statusNotice       = Nothing
            }
applyDocumentCreated msgs (Left err) state =
    state
        { isCreatingDocument           = False
        , pendingListReloadAfterCreate = False
        , lastError                    = Just (formatApiClientError msgs err)
        }

-- | 文書保存 (@PUT /api/documents/{id}@) の応答をクライアント状態へ反映する。
-- 保存通信中にユーザーが追記したフィールドは 'mergeDraftAfterSave' で保持し、
-- ゴミ箱タブ表示中の一覧へ稼働中文書が誤混入することも防ぐ。
applyDocumentSaved ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSaved msgs savedId result state = case state.savingDocument of
    Just (inFlightId, sentDraft)
        | inFlightId == savedId -> case result of
            Right doc ->
                let summary :: DocumentSummary
                    summary = toDocumentSummary doc

                    nextSummaries :: [DocumentSummary]
                    nextSummaries = case state.filterState.status of
                        StatusTrashed -> state.documentSummaries
                        _             ->
                            if any (\ item -> item.id == savedId || item.id == doc.id) state.documentSummaries
                                then sortDocumentSummaries state.filterState.sortOrder (summary : filter (\ item -> item.id /= savedId && item.id /= doc.id) state.documentSummaries)
                                else state.documentSummaries

                    isSameSelected :: Bool
                    isSameSelected =
                        fmap (.id) state.selectedDocument == Just savedId
                            || fmap (.id) state.selectedDocument == Just doc.id

                    nextDraft :: EditorDraft
                    nextDraft =
                        if isSameSelected
                            then mergeDraftAfterSave sentDraft (draftFromDocument doc) state.draft
                            else state.draft

                    stillDirty :: Bool
                    stillDirty = isSameSelected && isDraftDirty doc nextDraft

                    idChanged :: Bool
                    idChanged = savedId /= doc.id

                    nextStoredDrafts :: Map DocumentId StoredDraft
                    nextStoredDrafts =
                        let baseWithoutOld :: Map DocumentId StoredDraft
                            baseWithoutOld = Map.delete savedId state.storedDrafts
                        in  if isSameSelected
                                then
                                    if stillDirty
                                        then baseWithoutOld
                                        else Map.delete doc.id baseWithoutOld
                                else case (idChanged, Map.lookup savedId state.storedDrafts) of
                                    (True, Just oldDraft) ->
                                        let migrated :: StoredDraft
                                            migrated = StoredDraft
                                                { docId         = doc.id
                                                , ownerId       = oldDraft.ownerId
                                                , titleInput    = oldDraft.titleInput
                                                , body          = oldDraft.body
                                                , format        = oldDraft.format
                                                , folderInput   = oldDraft.folderInput
                                                , tagsInput     = oldDraft.tagsInput
                                                , baseUpdatedAt = doc.updatedAt
                                                , savedAt       = oldDraft.savedAt
                                                }
                                        in  Map.insert doc.id migrated baseWithoutOld
                                    _ -> Map.delete doc.id baseWithoutOld

                    nextDraftSyncState :: DraftSyncState
                    nextDraftSyncState
                        | not isSameSelected = state.draftSyncState
                        | stillDirty         = DraftSyncPending
                        | otherwise          = DraftSyncIdle

                    nextRestoredDocId :: Maybe DocumentId
                    nextRestoredDocId
                        | not isSameSelected = state.restoredDraftDocId
                        | stillDirty         =
                            if idChanged && state.restoredDraftDocId == Just savedId
                                then Just doc.id
                                else state.restoredDraftDocId
                        | otherwise          = Nothing

                    nextStalePrompt :: Maybe StoredDraft
                    nextStalePrompt =
                        if isSameSelected then Nothing else state.staleDraftPrompt
                in  (if isSameSelected then syncDirtyFlagsKeepPending else id) state
                        { savingDocument     = Nothing
                        , savingBaseDocument = Nothing
                        , documentSummaries  = nextSummaries
                        , selectedDocument   = if isSameSelected then Just doc else state.selectedDocument
                        , draft              = nextDraft
                        , storedDrafts       = nextStoredDrafts
                        , draftSyncState     = nextDraftSyncState
                        , restoredDraftDocId = nextRestoredDocId
                        , staleDraftPrompt   = nextStalePrompt
                        , diffBeforeSave     =
                            if isSameSelected
                                then closeDiffBeforeSaveState state.diffBeforeSave
                                else state.diffBeforeSave
                        , connectionStatus   = ConnOnline
                        , networkStatus      = NetworkOnline
                        , lastError          = Nothing
                        }
                        & setAutoDismissNotice msgs.noticeSaved
            Left err ->
                state
                    { savingDocument     = Nothing
                    , savingBaseDocument = Nothing
                    , lastError          = Just (formatApiClientError msgs err)
                    }
    _ -> state

-- | ピン留め状態のみを置き換えた新しい 'Document' を返す。
setDocPinned :: Bool -> Document -> Document
setDocPinned nextPinned doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = nextPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

-- | ピン留め状態のみを置き換えた新しい 'DocumentSummary' を返す。
setSummaryPinned :: Bool -> DocumentSummary -> DocumentSummary
setSummaryPinned nextPinned summary = DocumentSummary
    { id        = summary.id
    , title     = summary.title
    , format    = summary.format
    , folder    = summary.folder
    , tags      = summary.tags
    , isPinned  = nextPinned
    , revision  = summary.revision
    , createdAt = summary.createdAt
    , updatedAt = summary.updatedAt
    , deletedAt = summary.deletedAt
    }

-- | 指定文書のピン留め状態を一覧・選択文書・キャッシュへ一貫反映し、現在のソート順（ピン優先）で再整列する。
-- 編集中ドラフトやダーティ状態は一切変更しない。
applyPinFlagToState :: DocumentId -> Bool -> ClientState -> ClientState
applyPinFlagToState targetId nextPinned state =
    let nextSummaries :: [DocumentSummary]
        nextSummaries =
            if any (\ item -> item.id == targetId) state.documentSummaries
                then sortDocumentSummaries state.filterState.sortOrder
                    (map (\ item -> if item.id == targetId then setSummaryPinned nextPinned item else item) state.documentSummaries)
                else state.documentSummaries

        nextSelected :: Maybe Document
        nextSelected = case state.selectedDocument of
            Just sel | sel.id == targetId -> Just (setDocPinned nextPinned sel)
            other                         -> other

        nextCachedDocs :: Map DocumentId CachedDocument
        nextCachedDocs = Map.adjust (\ cd -> cd { document = setDocPinned nextPinned cd.document }) targetId state.cachedDocuments

        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
        nextCachedSummaries = Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (setSummaryPinned nextPinned cs.summary) cs.cachedAt) targetId state.cachedDocSummaries
    in  state
            { documentSummaries  = nextSummaries
            , selectedDocument   = nextSelected
            , cachedDocuments    = nextCachedDocs
            , cachedDocSummaries = nextCachedSummaries
            }

-- | 軽量ピン留め切替 (@PUT /api/documents/{id}/pin@) の応答をクライアント状態へ反映する。
-- 編集中のドラフトやリビジョン番号・@updated_at@ を壊さず一覧をピン留め優先で即座に再整列する。
applyDocumentPinned ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError DocumentSummary
    -> ClientState
    -> ClientState
applyDocumentPinned msgs targetId result state = case result of
    Right updatedSummary ->
        let nextPin :: Bool
            nextPin = updatedSummary.isPinned

            noticeMsg :: Text
            noticeMsg =
                if nextPin
                    then msgs.organizeUi.noticeDocumentPinned
                    else msgs.organizeUi.noticeDocumentUnpinned

            -- サーバ側ピン留めが確定したため、同文書の未同期編集キューに残っていた旧ピン指定をクリアして巻き戻りを防ぐ
            nextPending :: Map DocumentId PendingSyncSave
            nextPending = Map.adjust
                (\ ps -> PendingSyncSave
                    { docId         = ps.docId
                    , ownerId       = ps.ownerId
                    , title         = ps.title
                    , body          = ps.body
                    , format        = ps.format
                    , folder        = ps.folder
                    , tags          = ps.tags
                    , isPinned      = Nothing
                    , baseRevision  = ps.baseRevision
                    , baseUpdatedAt = ps.baseUpdatedAt
                    , baseMetadata  = fmap (\ bm -> BaseMetadataSnapshot bm.folder bm.tags (Just nextPin)) ps.baseMetadata
                    , isLocalCreate = ps.isLocalCreate
                    , queuedAt      = ps.queuedAt
                    }
                )
                targetId
                state.pendingSaves

            updated :: ClientState
            updated = (applyPinFlagToState targetId nextPin state)
                { pinningDocIds    = Set.delete targetId state.pinningDocIds
                , pendingSaves     = nextPending
                , connectionStatus = ConnOnline
                , networkStatus    = NetworkOnline
                , lastError        = Nothing
                }
        in  setAutoDismissNotice noticeMsg updated
    Left err ->
        state
            { pinningDocIds = Set.delete targetId state.pinningDocIds
            , lastError     = Just (formatApiClientError msgs err)
            }

-- | 論理削除 (ゴミ箱移動) の応答をクライアント状態へ反映する。
applyDocumentSoftDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSoftDeleted msgs targetId result state = case result of
    Right doc ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            nextSummaries :: [DocumentSummary]
            nextSummaries = case state.filterState.status of
                StatusActive  -> remaining
                StatusTrashed -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)
                StatusAll     -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextTotal :: Int
            nextTotal = case state.filterState.status of
                StatusActive -> max 0 (state.totalDocuments - removedCount)
                _            -> state.totalDocuments

            nextServerOffset :: Int
            nextServerOffset = case state.filterState.status of
                StatusActive | not (isLocalDocumentId targetId) ->
                    max 0 (state.serverListOffset - removedCount)
                _ -> state.serverListOffset

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId = Nothing
                , documentSummaries  = nextSummaries
                , totalDocuments     = nextTotal
                , serverListOffset   = nextServerOffset
                , selectedDocument   = if wasSelected then Nothing else state.selectedDocument
                , draft              = if wasSelected then emptyEditorDraft else state.draft
                , storedDrafts       = Map.delete targetId state.storedDrafts
                , recentDocIds       = removeMruItem targetId state.recentDocIds
                , draftSyncState     = if wasSelected then DraftSyncIdle else state.draftSyncState
                , restoredDraftDocId = if wasSelected then Nothing else state.restoredDraftDocId
                , staleDraftPrompt   = if wasSelected then Nothing else state.staleDraftPrompt
                , editorStats        = if wasSelected then emptyEditorStats else state.editorStats
                , canUndo             = not wasSelected && state.canUndo
                , canRedo             = not wasSelected && state.canRedo
                , revisionHistory     = if wasSelected then resetRevisionHistory state.revisionHistory else state.revisionHistory
                , extensionsPanelOpen = not wasSelected && state.extensionsPanelOpen
                , diffBeforeSave      = if wasSelected then closeDiffBeforeSaveState state.diffBeforeSave else state.diffBeforeSave
                , mobilePane          = if wasSelected then PaneList else state.mobilePane
                , lastError          = Nothing
                }
                & setAutoDismissNotice msgs.noticeMovedToTrash
    Left err ->
        state
            { mutatingDocumentId = Nothing
            , lastError          = Just (formatApiClientError msgs err)
            }

-- | ゴミ箱からの復元応答をクライアント状態へ反映する。
applyDocumentRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentRestored msgs targetId result state = case result of
    Right doc ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            nextSummaries :: [DocumentSummary]
            nextSummaries = case state.filterState.status of
                StatusTrashed -> remaining
                StatusActive  -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)
                StatusAll     -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextTotal :: Int
            nextTotal = case state.filterState.status of
                StatusTrashed -> max 0 (state.totalDocuments - removedCount)
                _             -> state.totalDocuments

            nextServerOffset :: Int
            nextServerOffset = case state.filterState.status of
                StatusTrashed | not (isLocalDocumentId targetId) ->
                    max 0 (state.serverListOffset - removedCount)
                _ -> state.serverListOffset

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId = Nothing
                , documentSummaries  = nextSummaries
                , totalDocuments     = nextTotal
                , serverListOffset   = nextServerOffset
                , selectedDocument   = if wasSelected then Just doc else state.selectedDocument
                , draft              = if wasSelected then draftFromDocument doc else state.draft
                , editorSyncVersion  = if wasSelected then state.editorSyncVersion + 1 else state.editorSyncVersion
                , lastError          = Nothing
                }
                & setAutoDismissNotice msgs.noticeRestored
    Left err ->
        state
            { mutatingDocumentId = Nothing
            , lastError          = Just (formatApiClientError msgs err)
            }

-- | 完全削除応答をクライアント状態へ反映する。
applyDocumentPermanentlyDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError ()
    -> ClientState
    -> ClientState
applyDocumentPermanentlyDeleted msgs targetId result state = case result of
    Right () ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextServerOffset :: Int
            nextServerOffset =
                if isLocalDocumentId targetId
                    then state.serverListOffset
                    else max 0 (state.serverListOffset - removedCount)

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId     = Nothing
                , confirmPermanentDelete = Nothing
                , documentSummaries      = remaining
                , totalDocuments         = max 0 (state.totalDocuments - removedCount)
                , serverListOffset       = nextServerOffset
                , selectedDocument       = if wasSelected then Nothing else state.selectedDocument
                , draft                  = if wasSelected then emptyEditorDraft else state.draft
                , storedDrafts           = Map.delete targetId state.storedDrafts
                , recentDocIds           = removeMruItem targetId state.recentDocIds
                , draftSyncState         = if wasSelected then DraftSyncIdle else state.draftSyncState
                , restoredDraftDocId     = if wasSelected then Nothing else state.restoredDraftDocId
                , staleDraftPrompt       = if wasSelected then Nothing else state.staleDraftPrompt
                , editorStats            = if wasSelected then emptyEditorStats else state.editorStats
                , canUndo                = not wasSelected && state.canUndo
                , canRedo                = not wasSelected && state.canRedo
                , revisionHistory        = if wasSelected then resetRevisionHistory state.revisionHistory else state.revisionHistory
                , extensionsPanelOpen    = not wasSelected && state.extensionsPanelOpen
                , mobilePane             = if wasSelected then PaneList else state.mobilePane
                , lastError              = Nothing
                }
                & setAutoDismissNotice msgs.noticePermanentlyDeleted
    Left err ->
        state
            { mutatingDocumentId     = Nothing
            , confirmPermanentDelete = Nothing
            , lastError              = Just (formatApiClientError msgs err)
            }

-- | リビジョン履歴一覧 (@GET /api/documents/{id}/revisions@) の応答をクライアント状態へ反映する。
-- パネルが閉じられている場合・対象文書が変わっていた場合・一覧世代番号が一致しない陳腐応答は無視する。
applyRevisionListLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> Bool
    -> Either ApiClientError RevisionListResponse
    -> ClientState
    -> ClientState
applyRevisionListLoaded msgs reqSeq docId isAppend result state
    | not state.revisionHistory.isHistoryOpen         = state
    | reqSeq /= state.revisionHistory.listRequestSeq  = state
    | state.revisionHistory.documentId /= Just docId  = state
    | fmap (.id) state.selectedDocument /= Just docId = state
    | otherwise = case result of
        Right res ->
            let rh :: RevisionHistoryState
                rh = state.revisionHistory

                mergedRevisions :: [RevisionSummary]
                mergedRevisions
                    | isAppend =
                        let existingNums :: [RevisionNumber]
                            existingNums = map (.revision) rh.revisions
                        in  rh.revisions <> filter (\ item -> item.revision `notElem` existingNums) res.revisions
                    | otherwise = res.revisions

                stillHasSelected :: Bool
                stillHasSelected = case rh.selectedRevision of
                    Nothing  -> False
                    Just rev -> any (\ item -> item.revision == rev) mergedRevisions

                nextSelected :: Maybe RevisionNumber
                nextSelected
                    | stillHasSelected = rh.selectedRevision
                    | otherwise        = case mergedRevisions of
                        firstRev : _ -> Just firstRev.revision
                        []           -> Nothing

                nextDetail :: Maybe RevisionDetail
                nextDetail = case (nextSelected, rh.revisionDetail) of
                    (Just sel, Just detail)
                        | detail.documentId == docId && detail.revision == sel -> Just detail
                    _ -> Nothing
            in  state
                    { revisionHistory = rh
                        { isLoadingList    = False
                        , isLoadingMore    = False
                        , revisions        = mergedRevisions
                        , totalRevisions   = res.total
                        , selectedRevision = nextSelected
                        , revisionDetail   = nextDetail
                        }
                    , lastError = Nothing
                    }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingList = False
                    , isLoadingMore = False
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 特定リビジョン詳細 (@GET /api/documents/{id}/revisions/{revision}@) の応答を状態へ反映する。
-- パネルが閉じられている場合・詳細世代番号・対象文書 ID・選択中リビジョン番号が一致しない陳腐応答は無視する。
applyRevisionDetailLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionDetail
    -> ClientState
    -> ClientState
applyRevisionDetailLoaded msgs reqSeq docId revNo result state
    | not state.revisionHistory.isHistoryOpen              = state
    | reqSeq /= state.revisionHistory.detailRequestSeq     = state
    | state.revisionHistory.documentId /= Just docId       = state
    | state.revisionHistory.selectedRevision /= Just revNo = state
    | otherwise = case result of
        Right detail ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingDetail  = False
                    , revisionDetail   = Just detail
                    , bodyDisplayLimit = defaultRevBodyDisplayLimit
                    , diffLineLimit    = defaultDiffLineLimit
                    }
                , lastError = Nothing
                }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingDetail = False
                    , revisionDetail  = Nothing
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 任意 2 リビジョン比較 (@GET /api/documents/{id}/revisions/compare@) の応答を状態へ純粋に反映する。
-- パネルが閉じられている場合・比較世代番号・対象文書 ID が一致しない陳腐応答は無視する。
applyRevisionCompareLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> Either ApiClientError RevisionCompareResponse
    -> ClientState
    -> ClientState
applyRevisionCompareLoaded msgs reqSeq docId result state
    | not state.revisionHistory.isHistoryOpen           = state
    | reqSeq /= state.revisionHistory.compareRequestSeq = state
    | state.revisionHistory.documentId /= Just docId    = state
    | otherwise = case result of
        Right cmpRes ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingCompare = False
                    , compareResult    = Just cmpRes
                    , diffLineLimit    = defaultDiffLineLimit
                    }
                , lastError = Nothing
                }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingCompare = False
                    , compareResult    = Nothing
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 過去リビジョン復元 (@POST /api/documents/{id}/revisions/{revision}/restore@) の応答を状態へ反映する。
-- 進行中の復元対象文書 ID ('restoringRevisionDoc') と一致しない陳腐応答は無視する。
-- 成功時は本文・タイトル・形式を復元済み最新文書へ同期し、未保存ローカルドラフトを破棄する。
applyRevisionRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyRevisionRestored msgs targetId result state
    | state.restoringRevisionDoc /= Just targetId = state
    | otherwise = case result of
        Right doc ->
            let summary :: DocumentSummary
                summary = toDocumentSummary doc

                nextSummaries :: [DocumentSummary]
                nextSummaries = case state.filterState.status of
                    StatusTrashed -> state.documentSummaries
                    _             ->
                        if any (\ item -> item.id == doc.id) state.documentSummaries
                            then sortDocumentSummaries state.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) state.documentSummaries)
                            else state.documentSummaries

                isSameSelected :: Bool
                isSameSelected = fmap (.id) state.selectedDocument == Just targetId

                restoredDraft :: EditorDraft
                restoredDraft = draftFromDocument doc

                nextRevisionHistory :: RevisionHistoryState
                nextRevisionHistory = state.revisionHistory
                    { confirmRestoreRev = Nothing
                    , selectedRevision  = if isSameSelected then Just doc.revision else state.revisionHistory.selectedRevision
                    , revisionDetail    = if isSameSelected then Nothing else state.revisionHistory.revisionDetail
                    }
            in  (if isSameSelected then clearDirtyFlags else id) state
                    { restoringRevisionDoc = Nothing
                    , documentSummaries    = nextSummaries
                    , selectedDocument     = if isSameSelected then Just doc else state.selectedDocument
                    , draft                = if isSameSelected then restoredDraft else state.draft
                    , storedDrafts             = Map.delete targetId state.storedDrafts
                    , pendingSaves             = Map.delete targetId state.pendingSaves
                    , syncConflicts            = Map.delete targetId state.syncConflicts
                    , syncSkippedDocIds        = Set.delete targetId state.syncSkippedDocIds
                    , failedOfflineWriteDocIds = Set.delete targetId state.failedOfflineWriteDocIds
                    , pendingSaveRollbacks     = Map.delete targetId state.pendingSaveRollbacks
                    , conflictWriteRollbacks   = Map.delete targetId state.conflictWriteRollbacks
                    , draftSyncState       = if isSameSelected then DraftSyncIdle else state.draftSyncState
                    , restoredDraftDocId   = if isSameSelected then Nothing else state.restoredDraftDocId
                    , staleDraftPrompt     = if isSameSelected then Nothing else state.staleDraftPrompt
                    , editorSyncVersion    = if isSameSelected then state.editorSyncVersion + 1 else state.editorSyncVersion
                    , editorStats          = if isSameSelected then computeTextStats (toText doc.body) else state.editorStats
                    , editorViewMode       = if isSameSelected then normalizeViewMode doc.format state.editorViewMode else state.editorViewMode
                    , canUndo              = not isSameSelected && state.canUndo
                    , canRedo              = not isSameSelected && state.canRedo
                    , revisionHistory      = nextRevisionHistory
                    , lastError            = Nothing
                    }
                    & setAutoDismissNotice msgs.noticeRevisionRestored
        Left err ->
            state
                { restoringRevisionDoc = Nothing
                , revisionHistory      = state.revisionHistory { confirmRestoreRev = Nothing }
                , lastError            = Just (formatApiClientError msgs err)
                }

-- | エディタから届いた本文イベントの送信元 (@docId@, @syncVersion@) が現在の選択文書と整合するか検証する。
-- @Nothing@ のフィールドは検証を省略し、指定がある場合のみ厳密一致を要求する。
matchesEditorOrigin :: Document -> ClientState -> Maybe Text -> Maybe Int -> Bool
matchesEditorOrigin doc state mDocId mSyncVer =
    let docMatches :: Bool
        docMatches = case mDocId of
            Nothing  -> True
            Just did -> did == toText doc.id

        verMatches :: Bool
        verMatches = case mSyncVer of
            Nothing  -> True
            Just ver -> ver == state.editorSyncVersion
    in  docMatches && verMatches

-- | CodeMirror 6 から受信したイベントを状態へ純粋に反映する (保存ショートカット実行は MVU 側で処理)。
applyEditorEvent :: EditorEvent -> ClientState -> ClientState
applyEditorEvent evt state = case evt of
    EvtBodyDirty stats mDocId mSyncVer ->
        case state.selectedDocument of
            Just doc
                | not (isTrashed doc) && matchesEditorOrigin doc state mDocId mSyncVer ->
                    clearAutoDismissNotice state
                        { hasPendingEditorBody = True
                        , editorStats          = stats
                        }
            _ ->
                state
    EvtBodyChanged nextBodyText stats mDocId mSyncVer ->
        case state.selectedDocument of
            Just doc
                | not (isTrashed doc) && matchesEditorOrigin doc state mDocId mSyncVer ->
                    clearAutoDismissNotice $ syncBodyDirtyFlag state
                        { draft       = setDraftBody (DocumentBody nextBodyText) state.draft
                        , editorStats = stats
                        }
            _ ->
                state
    EvtCursorMoved stats ->
        state { editorStats = stats }
    EvtCursorPositionChanged{} ->
        state
    EvtSaveShortcut ->
        state
    EvtOpenSearch showRep mInitQuery ->
        let isEditable :: Bool
            isEditable = maybe False (not . isTrashed) state.selectedDocument
            nextQuery :: Text
            nextQuery = case mInitQuery of
                Just q | not (Txt.null q) -> q
                _                         -> state.searchPanel.query
        in  state
                { searchPanel = state.searchPanel
                    { isOpen      = True
                    , showReplace = (showRep && isEditable) || state.searchPanel.showReplace
                    , query       = nextQuery
                    }
                }
    EvtCloseSearch ->
        state
            { searchPanel = state.searchPanel { isOpen = False }
            }
    EvtSearchStatus status ->
        state
            { searchPanel = setSearchStatus status state.searchPanel
            }
    EvtHistoryState undoable redoable ->
        state
            { canUndo = undoable
            , canRedo = redoable
            }
    EvtOpenCommandPalette ->
        state
    EvtOpenQuickSwitcher ->
        state
    EvtPaletteKeyNav{} ->
        state
    EvtTogglePreview ->
        state
    EvtToggleOutline ->
        state
    EvtToggleZenMode ->
        state
    EvtSplitRatioChanged{} ->
        state
    EvtOpenShortcutsHelp ->
        state
    EvtRunExtensionShortcut{} ->
        state
    EvtShortcutKeyRecorded{} ->
        state
    EvtShortcutRecordCancelled ->
        state
    EvtShortcutRecordUnsupported{} ->
        state
    EvtMacroToggleRecordShortcut ->
        state
    EvtMacroPlayOnceShortcut ->
        state
    EvtMacroPlayRepeatShortcut ->
        state
    EvtMacroOpenManagerShortcut ->
        state
    EvtMacroRecordingStateChanged{} ->
        state
    EvtMacroRecorded{} ->
        state
    EvtMacroReplayNeedExtension{} ->
        state
    EvtMacroReplayFinished{} ->
        state

-- | 表示中のエラーメッセージをクリアする。
dismissError :: ClientState -> ClientState
dismissError state = state { lastError = Nothing, pendingRouteError = Nothing }

-- | 表示中の通知トーストをクリアする。
dismissNotice :: ClientState -> ClientState
dismissNotice state = state { statusNotice = Nothing }

-- | 指定した持続方式で通知トーストを発行し、単調増加の世代トークンを進める。
setStatusNotice :: NoticePersistence -> Text -> ClientState -> ClientState
setStatusNotice persist msg state =
    let nextSeq :: Int
        nextSeq = state.noticeSeqCounter + 1
    in  state
            { statusNotice     = Just StatusNotice
                { message     = msg
                , persistence = persist
                , noticeSeq   = nextSeq
                , isPaused    = False
                }
            , noticeSeqCounter = nextSeq
            }

-- | 一定時間後に自動消去される通常の正常系通知を発行する。
setAutoDismissNotice :: Text -> ClientState -> ClientState
setAutoDismissNotice = setStatusNotice NoticeAutoDismiss

-- | 手動クローズまで表示を維持する注意喚起・次アクション案内通知を発行する。
setStickyNotice :: Text -> ClientState -> ClientState
setStickyNotice = setStatusNotice NoticeSticky

-- | すでに通知が表示されていない場合のみ自動消去通知を発行する。
setAutoDismissNoticeIfEmpty :: Text -> ClientState -> ClientState
setAutoDismissNoticeIfEmpty msg state = case state.statusNotice of
    Just _  -> state
    Nothing -> setAutoDismissNotice msg state

-- | 任意の通知設定 ('Just (persist, msg)') があれば発行し、'Nothing' なら通知をクリアする。
setMaybeNotice :: Maybe (NoticePersistence, Text) -> ClientState -> ClientState
setMaybeNotice Nothing               state = state { statusNotice = Nothing }
setMaybeNotice (Just (persist, msg)) state = setStatusNotice persist msg state

-- | 自動消去対象の正常系通知のみをクリアし、スティッキー通知は維持する。
clearAutoDismissNotice :: ClientState -> ClientState
clearAutoDismissNotice state = case state.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss -> state { statusNotice = Nothing }
    _                                           -> state

-- | 指定世代の自動消去通知が未停止のまま表示中であれば消去する。
-- 世代不一致・スティッキー通知・ホバー／フォーカス一時停止中の場合は何もしない。
expireNoticeIfMatches :: Int -> ClientState -> ClientState
expireNoticeIfMatches seqNo state = case state.statusNotice of
    Just n
        | n.noticeSeq == seqNo
        , n.persistence == NoticeAutoDismiss
        , not n.isPaused ->
            state { statusNotice = Nothing }
    _ -> state

-- | 自動消去トーストのホバー／フォーカス一時停止状態を切り替える。
-- スティッキー通知や非表示時は状態を変更しない。
setNoticePaused :: Bool -> ClientState -> ClientState
setNoticePaused paused state = case state.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss ->
        state { statusNotice = Just n { isPaused = paused } }
    _ -> state

-- | 表示中の通知文言のみを取り出す。
statusNoticeMessage :: ClientState -> Maybe Text
statusNoticeMessage state = (.message) <$> state.statusNotice

-- | 編集 / プレビュー切替ショートカット (@Ctrl+Alt+P@ / @Cmd+Option+P@) 押下時の次モードを算出する。
-- 広幅時は @ModeEdit -> ModeSplit -> ModePreview -> ModeEdit@、狭幅時は @ModeEdit <-> ModePreview@ を巡回し、
-- プレーンテキスト文書では常に @ModeEdit@ を維持する。
nextEditorViewModeForToggle :: Bool -> DocumentFormat -> EditorViewMode -> EditorViewMode
nextEditorViewModeForToggle _        FormatPlainText _           = ModeEdit
nextEditorViewModeForToggle True     FormatMarkdown  ModeEdit    = ModePreview
nextEditorViewModeForToggle True     FormatMarkdown  ModeSplit   = ModePreview
nextEditorViewModeForToggle True     FormatMarkdown  ModePreview = ModeEdit
nextEditorViewModeForToggle False    FormatMarkdown  ModeEdit    = ModeSplit
nextEditorViewModeForToggle False    FormatMarkdown  ModeSplit   = ModePreview
nextEditorViewModeForToggle False    FormatMarkdown  ModePreview = ModeEdit

-- | 分割プレビュー更新のデバウンス待機時間 (ミリ秒)。
splitPreviewDebounceMs :: Int
splitPreviewDebounceMs = 350

-- | CodeMirror 6 側でデバウンス待ちの未同期本文を、実行前に同期回収すべきアクションかを判定する。
requiresPendingBodyFlush :: ClientAction -> Bool
requiresPendingBodyFlush action = case action of
    SaveCurrentDocument                           -> True
    ToggleStatsPopover                            -> True
    EditorEventReceived EvtSaveShortcut           -> True
    EditorEventReceived EvtTogglePreview          -> True
    EditorEventReceived EvtToggleOutline          -> True
    ToggleOutlinePanel                            -> True
    EditorEventReceived EvtRunExtensionShortcut{} -> True
    SetEditorViewMode ModePreview        -> True
    SetEditorViewMode ModeSplit          -> True
    ExportCurrentDocument                -> True
    OpenExportModal                      -> True
    OpenDiffBeforeSaveModal              -> True
    SaveFromDiffBeforeSave               -> True
    ExecuteConvertedExport               -> True
    CopyConvertedExport                  -> True
    RunExtensionCommand{}                -> True
    UpdateDraftFormat{}                  -> True
    ConfirmSaveAndNavigate               -> True
    RequestOpenDocument{}                -> True
    RequestCreateDocument                -> True
    DuplicateDocument{}                  -> True
    RequestStatusFilter{}                -> True
    ReturnToList                         -> True
    RequestImportDocument                -> True
    RecoverOrphanedDraft {}              -> True
    ApplyConflictLocalCopy{}             -> True
    RecoverConflictAsNewDocument{}       -> True
    RequestLogout                        -> True
    ConfirmRebuildAppCache               -> True
    BrowserPopState{}                    -> True
    _                                    -> False

-- | プレビューキャッシュの再同期が必要なアクションかを判定する。
-- カーソル移動・検索語変更・パネル開閉など本文や表示モードに影響しないアクションでは
-- @cachedPreviewSource == rawBody@ の全文比較すら実行しない。
mayAffectPreview :: ClientAction -> Bool
mayAffectPreview action = case action of
    EditorEventReceived EvtCursorMoved{}               -> False
    EditorEventReceived EvtCursorPositionChanged{}     -> False
    EditorEventReceived EvtHistoryState{}              -> False
    EditorEventReceived EvtSearchStatus{}              -> False
    EditorEventReceived EvtBodyDirty{}                 -> False
    EditorEventReceived EvtOpenSearch{}                -> False
    EditorEventReceived EvtCloseSearch                 -> False
    EditorEventReceived EvtSaveShortcut                -> False
    EditorEventReceived EvtOpenCommandPalette          -> False
    EditorEventReceived EvtOpenQuickSwitcher           -> False
    EditorEventReceived EvtPaletteKeyNav{}             -> False
    EditorEventReceived EvtOpenShortcutsHelp           -> False
    EditorEventReceived EvtShortcutKeyRecorded{}       -> False
    EditorEventReceived EvtShortcutRecordCancelled     -> False
    EditorEventReceived EvtShortcutRecordUnsupported{}  -> False
    EditorEventReceived EvtMacroToggleRecordShortcut    -> False
    EditorEventReceived EvtMacroPlayOnceShortcut        -> False
    EditorEventReceived EvtMacroPlayRepeatShortcut      -> False
    EditorEventReceived EvtMacroOpenManagerShortcut     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    FlushSplitPreview{}                   -> False
    UpdateSearchQuery{}                   -> False
    UpdateReplaceText{}                   -> False
    ToggleSearchPanel{}                   -> False
    ToggleReplaceRow                      -> False
    CloseSearchPanel                      -> False
    ToggleSearchCaseSensitive             -> False
    ToggleSearchWholeWord                 -> False
    ToggleSearchRegex                     -> False
    FindNextMatch                         -> False
    FindPrevMatch                         -> False
    ToggleDisplaySettings                 -> False
    ToggleDisplayAdvancedSettings         -> False
    ToggleHeaderMenu                      -> False
    ToggleToolbarMenu                     -> False
    CloseOverflowMenus                    -> False
    ViewportNarrowChanged{}               -> False
    ViewportCompactChanged{}              -> False
    CoarsePointerChanged{}                -> False
    PlatformDetected{}                    -> False
    SetThemeMode{}                        -> False
    SetEditorFontSize{}                   -> False
    SetLayoutDensity{}                    -> False
    SetMobileToolbarPosition{}            -> False
    SetShowInvisibles{}                   -> False
    SetEditorFontFamily{}                 -> False
    SetEditorLineHeight{}                 -> False
    SetEditorContentWidth{}               -> False
    SetShowLineNumbers{}                  -> False
    SetLineWrapping{}                     -> False
    SetTypewriterScroll{}                 -> False
    ToggleDesktopSidebar                  -> False
    SetSplitRatioPercent{}                -> False
    ResetSplitRatio                       -> False
    SetScrollSyncEnabled{}                -> False
    SetPreviewWritingDirection{}          -> False
    ToggleZenMode                         -> False
    ExitZenMode                           -> False
    EditorEventReceived EvtToggleZenMode  -> False
    EditorEventReceived EvtSplitRatioChanged{} -> False
    FoldAllEditor                         -> False
    UnfoldAllEditor                       -> False
    CloseOutlinePanel                     -> False
    JumpToOutlineHeading{}                -> False
    ToggleMdHelperBar                     -> False
    ToggleExtQuickBar                     -> False
    ToggleListFilters                     -> False
    ToggleMetadataPanel                   -> False
    ToggleExtensionsPanel                 -> False
    UpdateExtensionParam{}                -> False
    ToggleCommandPalette                  -> False
    OpenQuickSwitcher                     -> False
    SetPaletteMode{}                      -> False
    CloseCommandPalette                   -> False
    UpdateCommandPaletteQuery{}           -> False
    PaletteMoveSelection{}                -> False
    ToggleShortcutsModal                  -> False
    CloseShortcutsModal                   -> False
    ShortcutEditorAct{}                   -> False
    ToggleInlineFormat{}                  -> False
    SetHeadingLevel{}                     -> False
    ToggleListFormat{}                    -> False
    ToggleBlockquote                      -> False
    InsertLinkSnippet                     -> False
    CopyPreviewCode{}                     -> False
    PreviewCodeCopied{}                   -> False
    ToggleStatsPopover                    -> False
    CloseStatsPopover                     -> False
    UpdateWritingGoalInput{}              -> False
    ApplyWritingGoal                      -> False
    SetWritingGoalPreset{}                -> False
    ClearWritingGoal                      -> False
    OpenExportModal                       -> False
    CloseExportModal                      -> False
    SetExportTarget{}                     -> False
    SetExportBoutenOption{}               -> False
    SetExportHtmlBoutenStyle{}            -> False
    SetExportHtmlWritingDirection{}       -> False
    ToggleExportStripMarkdown             -> False
    ExecuteConvertedExport                -> False
    CopyConvertedExport                   -> False
    ConvertedExportCopied{}               -> False
    CancelBulkExport                      -> False
    BulkExportPageLoaded{}                -> False
    OfflineBulkExportLoaded{}             -> False
    OfflineBulkExportStreamStarted{}      -> False
    OfflineBulkExportDocLoaded{}          -> False
    OfflineBulkExportDocAppended{}        -> False
    BulkExportStreamStarted{}             -> False
    BulkExportDocLoaded{}                 -> False
    BulkExportDocAppended{}               -> False
    OpenBackupZipModal                    -> False
    CloseBackupZipModal                   -> False
    SetZipExportScope{}                   -> False
    RequestZipExport                      -> False
    CancelZipExport                       -> False
    ZipExportPageLoaded{}                 -> False
    ZipExportStreamStarted{}              -> False
    ZipExportDocLoaded{}                  -> False
    ZipExportDocAppended{}                -> False
    OfflineZipExportLoaded{}              -> False
    OfflineZipExportStreamStarted{}       -> False
    OfflineZipExportDocLoaded{}           -> False
    OfflineZipExportDocAppended{}         -> False
    ZipExportFinished{}                   -> False
    RequestPickBackupJsonFile             -> False
    BackupJsonFilePicked{}                -> False
    ClearBackupRestoreFile                -> False
    SetBackupRestoreConflictPolicy{}      -> False
    BackupRestoreExistingPageLoaded{}     -> False
    BackupRestoreExistingOfflineLoaded{}  -> False
    StartBackupRestore                    -> False
    CancelBackupRestore                   -> False
    BackupRestoreItemCompleted{}          -> False
    BackupRestoreOfflineItemSaved{}       -> False
    ToggleMergeCleanRegion{}              -> False
    JumpToNextUnresolvedConflict          -> False
    ExpandPreviewBlocks{}                 -> False
    ExpandRevisionBody{}                  -> False
    ExpandRevisionDiff{}                  -> False
    UpdateListSearchInput{}               -> False
    UpdateDraftTitle{}                    -> False
    UpdateDraftFolder{}                   -> False
    SelectDraftFolderSuggestion{}         -> False
    UpdateDraftTags{}                     -> False
    ToggleDraftTagSuggestion{}            -> False
    DraftStorageEventReceived{}           -> False
    OfflineBodySearchFinished{}           -> False
    StoredDraftProbed{}                   -> False
    SyncConflictPersisted{}               -> False
    InitialRouteLoaded{}                  -> False
    GuestDisplaySettingsLoaded{}          -> False
    SetSyncDisplaySettings{}              -> False
    TabBecameVisible                      -> False
    TabBecameHidden                       -> False
    VisibilityAuthChecked{}               -> False
    ServerUserPreferencesLoaded{}         -> False
    ServerUserPreferencesSaved{}          -> False
    ServerCursorPositionsLoaded{}         -> False
    ServerCursorPositionsSaved{}          -> False
    TriggerSyncPreferencesNow             -> False
    BootCachedAuthScrubChecked{}          -> False
    CursorPositionTimestamped{}           -> False
    DismissError                          -> False
    DismissNotice                         -> False
    NoticeAutoDismissExpired{}            -> False
    PauseNoticeAutoDismiss                -> False
    ResumeNoticeAutoDismiss               -> False
    OpenVersionInfoModal                  -> False
    CloseVersionInfoModal                 -> False
    RefreshVersionInfo                    -> False
    VersionDiagnosticsLoaded{}            -> False
    ServerVersionLoadedResult{}           -> False
    TriggerSwUpdateCheck                  -> False
    SwUpdateCheckCompleted{}              -> False
    RequestRebuildAppCache                -> False
    CancelRebuildAppCache                 -> False
    ConfirmRebuildAppCache                -> False
    AppCacheRebuildCompleted{}            -> False
    OpenMacroRepeatModal{}                -> False
    CloseMacroRepeatModal                 -> False
    UpdateMacroRepeatSlot{}               -> False
    UpdateMacroRepeatCountInput{}         -> False
    ToggleMacroRepeatUntilEnd             -> False
    OpenMacroManagerModal                 -> False
    CloseMacroManagerModal                -> False
    SelectMacroSlot{}                     -> False
    UpdateMacroNewSlotName{}              -> False
    StartRenameMacroSlot{}                -> False
    UpdateMacroRenameInput{}              -> False
    CancelRenameMacroSlot                 -> False
    ExportMacrosJson                      -> False
    MacrosJsonExported{}                  -> False
    RequestImportMacrosJson               -> False
    MacrosJsonFilePicked{}                -> False
    ShortcutsJsonExported{}               -> False
    ShortcutsJsonFilePicked{}             -> False
    SetDiffDisplayMode{}                  -> False
    SetCompareContextLines{}              -> False
    OpenDiffBeforeSaveModal               -> False
    CloseDiffBeforeSaveModal              -> False
    SetDiffBeforeSaveContext{}            -> False
    ExpandDiffBeforeSave{}                -> False
    _                                     -> True

-- | 現在選択中の文書に設定されている目標文字数を取得する。
currentDocWritingGoal :: ClientState -> Maybe Int
currentDocWritingGoal state =
    state.selectedDocument >>= (\ doc -> Map.lookup doc.id state.writingGoals)

-- | 執筆統計キャッシュの再計算が必要なアクションかを判定する。
-- カーソル移動・デバウンス前ダーティ通知・検索ステータス・メタデータ入力などでは
-- 詳細統計算出（ルビ除去・原稿用紙換算）を一切走らせない。
mayAffectWritingStats :: ClientAction -> Bool
mayAffectWritingStats action = case action of
    EditorEventReceived EvtCursorMoved{}           -> False
    EditorEventReceived EvtCursorPositionChanged{} -> False
    EditorEventReceived EvtBodyDirty{}             -> False
    EditorEventReceived EvtHistoryState{}          -> False
    EditorEventReceived EvtSearchStatus{}          -> False
    EditorEventReceived EvtOpenSearch{}            -> False
    EditorEventReceived EvtCloseSearch             -> False
    UpdateWritingGoalInput{}                       -> False
    CloseStatsPopover                              -> False
    UpdateDraftTitle{}                             -> False
    UpdateDraftFolder{}                            -> False
    SelectDraftFolderSuggestion{}                  -> False
    UpdateDraftTags{}                              -> False
    ToggleDraftTagSuggestion{}                     -> False
    UpdateListSearchInput{}                        -> False
    SetShowInvisibles{}                            -> False
    SetEditorFontFamily{}                          -> False
    SetEditorLineHeight{}                          -> False
    SetEditorContentWidth{}                        -> False
    SetShowLineNumbers{}                           -> False
    SetLineWrapping{}                              -> False
    SetTypewriterScroll{}                          -> False
    ToggleDesktopSidebar                           -> False
    SetSplitRatioPercent{}                         -> False
    ResetSplitRatio                                -> False
    SetScrollSyncEnabled{}                         -> False
    SetPreviewWritingDirection{}                   -> False
    ToggleDisplayAdvancedSettings                  -> False
    ToggleZenMode                                  -> False
    ExitZenMode                                    -> False
    FoldAllEditor                                  -> False
    UnfoldAllEditor                                -> False
    ToggleOutlinePanel                             -> False
    CloseOutlinePanel                              -> False
    JumpToOutlineHeading{}                         -> False
    EditorEventReceived EvtToggleOutline           -> False
    EditorEventReceived EvtToggleZenMode           -> False
    EditorEventReceived EvtOpenCommandPalette      -> False
    EditorEventReceived EvtOpenQuickSwitcher       -> False
    EditorEventReceived EvtPaletteKeyNav{}         -> False
    ToggleCommandPalette                           -> False
    OpenQuickSwitcher                              -> False
    SetPaletteMode{}                               -> False
    CloseCommandPalette                            -> False
    UpdateCommandPaletteQuery{}                    -> False
    PaletteMoveSelection{}                         -> False
    EditorEventReceived EvtSplitRatioChanged{}     -> False
    DismissError                                   -> False
    DismissNotice                                  -> False
    NoticeAutoDismissExpired{}                     -> False
    PauseNoticeAutoDismiss                         -> False
    ResumeNoticeAutoDismiss                        -> False
    CopyPreviewCode{}                              -> False
    PreviewCodeCopied{}                            -> False
    OpenExportModal                                -> False
    CloseExportModal                               -> False
    SetExportTarget{}                              -> False
    SetExportBoutenOption{}                        -> False
    SetExportHtmlBoutenStyle{}                     -> False
    SetExportHtmlWritingDirection{}                -> False
    ToggleExportStripMarkdown                      -> False
    ExecuteConvertedExport                         -> False
    CopyConvertedExport                            -> False
    ConvertedExportCopied{}                        -> False
    ExportFinished{}                               -> False
    OpenBackupZipModal                             -> False
    CloseBackupZipModal                            -> False
    SetZipExportScope{}                            -> False
    RequestZipExport                               -> False
    CancelZipExport                                -> False
    ZipExportPageLoaded{}                          -> False
    ZipExportStreamStarted{}                       -> False
    ZipExportDocLoaded{}                           -> False
    ZipExportDocAppended{}                         -> False
    OfflineZipExportLoaded{}                       -> False
    OfflineZipExportStreamStarted{}                -> False
    OfflineZipExportDocLoaded{}                    -> False
    OfflineZipExportDocAppended{}                  -> False
    ZipExportFinished{}                            -> False
    RequestPickBackupJsonFile                      -> False
    BackupJsonFilePicked{}                         -> False
    ClearBackupRestoreFile                         -> False
    SetBackupRestoreConflictPolicy{}               -> False
    BackupRestoreExistingPageLoaded{}              -> False
    BackupRestoreExistingOfflineLoaded{}           -> False
    StartBackupRestore                             -> False
    CancelBackupRestore                            -> False
    BackupRestoreItemCompleted{}                   -> False
    BackupRestoreOfflineItemSaved{}                -> False
    SetDiffDisplayMode{}                           -> False
    SetCompareContextLines{}                       -> False
    OpenDiffBeforeSaveModal                        -> False
    CloseDiffBeforeSaveModal                       -> False
    SetDiffBeforeSaveContext{}                     -> False
    ExpandDiffBeforeSave{}                         -> False
    ExportMacrosJson                               -> False
    MacrosJsonExported{}                           -> False
    RequestImportMacrosJson                        -> False
    MacrosJsonFilePicked{}                         -> False
    ShortcutsJsonExported{}                        -> False
    ShortcutsJsonFilePicked{}                      -> False
    RequestRebuildAppCache                         -> False
    CancelRebuildAppCache                          -> False
    ConfirmRebuildAppCache                         -> False
    AppCacheRebuildCompleted{}                     -> False
    FlushSplitPreview{}                            -> False
    _                                              -> True

-- | 執筆統計詳細ポップオーバー展開中または現在文書に目標文字数が設定されている場合のみ、
-- 本文変更差分に応じて 'cachedWritingStats' を遅延再計算・メモ化する。
syncWritingStatsCache :: ClientState -> ClientState
syncWritingStatsCache state = case state.selectedDocument of
    Nothing ->
        if Txt.null state.cachedWritingStatsSource && state.cachedWritingStats == emptyWritingStats
            then state
            else state
                { cachedWritingStatsSource = ""
                , cachedWritingStats       = emptyWritingStats
                }
    Just _
        | not state.statsPopoverOpen && isNothing (currentDocWritingGoal state) ->
            state
        | otherwise ->
            let rawBody :: Text
                rawBody = toText state.draft.body
            in  if rawBody == state.cachedWritingStatsSource
                    then state
                    else state
                        { cachedWritingStatsSource = rawBody
                        , cachedWritingStats       = computeWritingStats rawBody
                        }

shouldCloseOverflowMenus :: ClientAction -> Bool
shouldCloseOverflowMenus action = case action of
    ToggleSearchPanel{}                       -> True
    ToggleRevisionHistory                     -> True
    ToggleExtensionsPanel                     -> True
    ToggleCommandPalette                      -> True
    OpenQuickSwitcher                         -> True
    FoldAllEditor                             -> True
    UnfoldAllEditor                           -> True
    ToggleOutlinePanel                        -> True
    ToggleZenMode                             -> True
    EditorEventReceived EvtToggleOutline      -> True
    EditorEventReceived EvtToggleZenMode      -> True
    ToggleShortcutsModal                      -> True
    EditorEventReceived EvtOpenCommandPalette -> True
    EditorEventReceived EvtOpenQuickSwitcher  -> True
    EditorEventReceived EvtTogglePreview      -> True
    EditorEventReceived EvtOpenShortcutsHelp  -> True
    ToggleAccountSettings                           -> True
    OpenVersionInfoModal                            -> True
    ToggleMacroRecording                            -> True
    StopMacroRecording                              -> True
    PlayActiveMacroOnce                             -> True
    PlayMacroSlotOnce{}                             -> True
    OpenMacroRepeatModal{}                          -> True
    OpenMacroManagerModal                           -> True
    EditorEventReceived EvtMacroOpenManagerShortcut -> True
    EditorEventReceived EvtMacroPlayRepeatShortcut  -> True
    ExportCurrentDocument    -> True
    OpenExportModal          -> True
    OpenBackupZipModal       -> True
    OpenDiffBeforeSaveModal  -> True
    SoftDeleteDocument{}     -> True
    TogglePinDocument{}      -> True
    DuplicateDocument{}      -> True
    RequestPermanentDelete{} -> True
    RefreshAll             -> True
    RequestImportDocument  -> True
    RequestLogout          -> True
    RequestCreateDocument  -> True
    RequestOpenDocument{}  -> True
    ReturnToList           -> True
    SaveCurrentDocument    -> True
    EditorUndoClicked      -> True
    EditorRedoClicked      -> True
    ApplyMarkdownSnippet{} -> True
    ToggleInlineFormat{}   -> True
    SetHeadingLevel{}      -> True
    ToggleListFormat{}     -> True
    ToggleBlockquote       -> True
    InsertLinkSnippet      -> True
    ApplyRubySnippet{}     -> True
    RequestStatusFilter{}  -> True
    BrowserPopState{}      -> True
    _                      -> False

-- | @selectedDocument@ を変更し得るアクションかを判定する (安全側デフォルト @True@)。
-- 毎打鍵・カーソル移動・検索語入力などの高頻度アクションで最大 5 MiB の @Eq Document@ 比較を避けるために用いる。
mayChangeSelectedDocument :: ClientAction -> Bool
mayChangeSelectedDocument action = case action of
    SelectedDocumentRefreshed{}                    -> False
    EditorEventReceived EvtCursorMoved{}           -> False
    EditorEventReceived EvtCursorPositionChanged{} -> False
    EditorEventReceived EvtBodyDirty{}             -> False
    EditorEventReceived EvtBodyChanged{}           -> False
    EditorEventReceived EvtHistoryState{}          -> False
    EditorEventReceived EvtSearchStatus{}          -> False
    EditorEventReceived EvtOpenSearch{}            -> False
    EditorEventReceived EvtCloseSearch             -> False
    EditorEventReceived EvtOpenCommandPalette      -> False
    EditorEventReceived EvtOpenQuickSwitcher       -> False
    EditorEventReceived EvtPaletteKeyNav{}         -> False
    EditorEventReceived EvtTogglePreview           -> False
    EditorEventReceived EvtToggleOutline           -> False
    EditorEventReceived EvtToggleZenMode           -> False
    EditorEventReceived EvtSplitRatioChanged{}     -> False
    EditorEventReceived EvtOpenShortcutsHelp           -> False
    EditorEventReceived EvtShortcutKeyRecorded{}       -> False
    EditorEventReceived EvtShortcutRecordCancelled     -> False
    EditorEventReceived EvtShortcutRecordUnsupported{}  -> False
    EditorEventReceived EvtMacroToggleRecordShortcut    -> False
    EditorEventReceived EvtMacroPlayOnceShortcut        -> False
    EditorEventReceived EvtMacroPlayRepeatShortcut      -> False
    EditorEventReceived EvtMacroOpenManagerShortcut     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    FlushSplitPreview{}                       -> False
    UpdateDraftTitle{}                        -> False
    UpdateDraftFormat{}                       -> False
    UpdateDraftFolder{}                       -> False
    SelectDraftFolderSuggestion{}             -> False
    UpdateDraftTags{}                         -> False
    ToggleDraftTagSuggestion{}                -> False
    UpdateListSearchInput{}                   -> False
    UpdateSearchQuery{}                       -> False
    UpdateReplaceText{}                       -> False
    ToggleSearchPanel{}                       -> False
    ToggleReplaceRow                          -> False
    CloseSearchPanel                          -> False
    ToggleSearchCaseSensitive                 -> False
    ToggleSearchWholeWord                     -> False
    ToggleSearchRegex                         -> False
    FindNextMatch                             -> False
    FindPrevMatch                             -> False
    ToggleDisplaySettings                     -> False
    ToggleDisplayAdvancedSettings             -> False
    GuestDisplaySettingsLoaded{}              -> False
    SetSyncDisplaySettings{}                  -> False
    TabBecameHidden                           -> False
    ServerUserPreferencesLoaded{}             -> False
    ServerUserPreferencesSaved{}              -> False
    ServerCursorPositionsLoaded{}             -> False
    ServerCursorPositionsSaved{}              -> False
    TriggerSyncPreferencesNow                 -> False
    BootCachedAuthScrubChecked{}              -> False
    CursorPositionTimestamped{}               -> False
    ToggleHeaderMenu                          -> False
    ToggleToolbarMenu                         -> False
    CloseOverflowMenus                        -> False
    ViewportNarrowChanged{}                   -> False
    ViewportCompactChanged{}                  -> False
    CoarsePointerChanged{}                    -> False
    PlatformDetected{}                        -> False
    SetThemeMode{}                            -> False
    SetEditorFontSize{}                       -> False
    SetLayoutDensity{}                        -> False
    SetMobileToolbarPosition{}                -> False
    SetShowInvisibles{}                       -> False
    SetEditorFontFamily{}                     -> False
    SetEditorLineHeight{}                     -> False
    SetEditorContentWidth{}                   -> False
    SetShowLineNumbers{}                      -> False
    SetLineWrapping{}                         -> False
    SetTypewriterScroll{}                     -> False
    ToggleDesktopSidebar                      -> False
    SetSplitRatioPercent{}                    -> False
    ResetSplitRatio                           -> False
    SetScrollSyncEnabled{}                    -> False
    SetPreviewWritingDirection{}              -> False
    ToggleZenMode                             -> False
    ExitZenMode                               -> False
    FoldAllEditor                             -> False
    UnfoldAllEditor                           -> False
    ToggleOutlinePanel                        -> False
    CloseOutlinePanel                         -> False
    JumpToOutlineHeading{}                    -> False
    ToggleMdHelperBar                         -> False
    ToggleExtQuickBar                         -> False
    ToggleListFilters                         -> False
    ToggleMetadataPanel                       -> False
    ToggleExtensionsPanel                     -> False
    UpdateExtensionParam{}                    -> False
    ToggleCommandPalette                      -> False
    OpenQuickSwitcher                         -> False
    SetPaletteMode{}                          -> False
    CloseCommandPalette                       -> False
    UpdateCommandPaletteQuery{}               -> False
    PaletteMoveSelection{}                    -> False
    ToggleShortcutsModal                      -> False
    CloseShortcutsModal                       -> False
    ShortcutEditorAct{}                       -> False
    ToggleInlineFormat{}                      -> False
    SetHeadingLevel{}                         -> False
    ToggleListFormat{}                        -> False
    ToggleBlockquote                          -> False
    InsertLinkSnippet                         -> False
    OpenExportModal                           -> False
    CloseExportModal                          -> False
    OpenBackupZipModal                        -> False
    CloseBackupZipModal                       -> False
    SetZipExportScope{}                       -> False
    RequestZipExport                          -> False
    CancelZipExport                           -> False
    ZipExportPageLoaded{}                     -> False
    ZipExportStreamStarted{}                  -> False
    ZipExportDocLoaded{}                      -> False
    ZipExportDocAppended{}                    -> False
    OfflineZipExportLoaded{}                  -> False
    OfflineZipExportStreamStarted{}           -> False
    OfflineZipExportDocLoaded{}               -> False
    OfflineZipExportDocAppended{}             -> False
    ZipExportFinished{}                       -> False
    RequestPickBackupJsonFile                 -> False
    BackupJsonFilePicked{}                    -> False
    ClearBackupRestoreFile                    -> False
    SetBackupRestoreConflictPolicy{}          -> False
    BackupRestoreExistingPageLoaded{}         -> False
    BackupRestoreExistingOfflineLoaded{}      -> False
    StartBackupRestore                        -> False
    CancelBackupRestore                       -> False
    BackupRestoreItemCompleted{}              -> False
    BackupRestoreOfflineItemSaved{}           -> False
    SetDiffDisplayMode{}                      -> False
    SetCompareContextLines{}                  -> False
    OpenDiffBeforeSaveModal                   -> False
    CloseDiffBeforeSaveModal                  -> False
    SetDiffBeforeSaveContext{}                -> False
    ExpandDiffBeforeSave{}                    -> False
    CopyPreviewCode{}                         -> False
    PreviewCodeCopied{}                       -> False
    ToggleStatsPopover                        -> False
    CloseStatsPopover                         -> False
    UpdateWritingGoalInput{}                  -> False
    ApplyWritingGoal                          -> False
    SetWritingGoalPreset{}                    -> False
    ClearWritingGoal                          -> False
    SetExportTarget{}                         -> False
    SetExportBoutenOption{}                   -> False
    SetExportHtmlBoutenStyle{}                -> False
    SetExportHtmlWritingDirection{}           -> False
    ToggleExportStripMarkdown                 -> False
    ExecuteConvertedExport                    -> False
    CopyConvertedExport                       -> False
    ConvertedExportCopied{}                   -> False
    ExportFinished{}                          -> False
    DraftStorageEventReceived{}               -> False
    OfflineBodySearchFinished{}               -> False
    StoredDraftProbed{}                       -> False
    DismissError                              -> False
    DismissNotice                             -> False
    NoticeAutoDismissExpired{}                -> False
    PauseNoticeAutoDismiss                    -> False
    ResumeNoticeAutoDismiss                   -> False
    OpenVersionInfoModal                      -> False
    CloseVersionInfoModal                     -> False
    ToggleMacroRecording                      -> False
    StopMacroRecording                        -> False
    PlayActiveMacroOnce                       -> False
    PlayMacroSlotOnce{}                       -> False
    OpenMacroRepeatModal{}                    -> False
    CloseMacroRepeatModal                     -> False
    UpdateMacroRepeatSlot{}                   -> False
    UpdateMacroRepeatCountInput{}             -> False
    ToggleMacroRepeatUntilEnd                 -> False
    ExecuteMacroRepeat                        -> False
    OpenMacroManagerModal                     -> False
    CloseMacroManagerModal                    -> False
    SelectMacroSlot{}                         -> False
    UpdateMacroNewSlotName{}                  -> False
    SaveActiveMacroAsNewSlot                  -> False
    StartRenameMacroSlot{}                    -> False
    UpdateMacroRenameInput{}                  -> False
    ConfirmRenameMacroSlot                    -> False
    CancelRenameMacroSlot                     -> False
    DeleteMacroSlotAct{}                      -> False
    ExportMacrosJson                          -> False
    MacrosJsonExported{}                      -> False
    RequestImportMacrosJson                   -> False
    MacrosJsonFilePicked{}                    -> False
    ShortcutsJsonExported{}                   -> False
    ShortcutsJsonFilePicked{}                 -> False
    RefreshVersionInfo                        -> False
    VersionDiagnosticsLoaded{}                -> False
    ServerVersionLoadedResult{}               -> False
    TriggerSwUpdateCheck                      -> False
    SwUpdateCheckCompleted{}                  -> False
    RequestRebuildAppCache                    -> False
    CancelRebuildAppCache                     -> False
    ConfirmRebuildAppCache                    -> False
    AppCacheRebuildCompleted{}                -> False
    _                                         -> True

-- | Miso の MVU 更新関数。純粋な状態更新・認証状態管理・API 呼び出し・CodeMirror 6 コマンド送出を調停し、
-- 未保存変更や保存通信状態の遷移に応じてブラウザの @beforeunload@ 離脱確認ガードを自動同期する。
updateClient :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClient env action = do
    st0 <- get
    let prevGuard :: Bool
        prevGuard = st0.lastBeforeUnloadGuard
    if st0.hasPendingEditorBody && requiresPendingBodyFlush action
        then io (PendingBodySynced action <$> env.consumePendingBody)
        else do
            updateClientCore env action
            when (shouldCloseOverflowMenus action) $
                modify (\ s -> s { headerMenuOpen = False, toolbarMenuOpen = False })
            stAfterDocCheck <- get
            let docChangedOrLeft :: Bool
                docChangedOrLeft =
                    fmap (.id) stAfterDocCheck.selectedDocument /= fmap (.id) st0.selectedDocument
                        || maybe False isTrashed stAfterDocCheck.selectedDocument
                        || (isEditorPaneVisible st0 && not (isEditorPaneVisible stAfterDocCheck))
                enteredPreview :: Bool
                enteredPreview =
                    st0.editorViewMode /= ModePreview && stAfterDocCheck.editorViewMode == ModePreview
                sameAuthSession :: Bool
                sameAuthSession = st0.authSessionSeq == stAfterDocCheck.authSessionSeq
            when (fmap (.id) stAfterDocCheck.selectedDocument /= fmap (.id) st0.selectedDocument) $
                modify $ \ s ->
                    let nextGoalTxt :: Text
                        nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal s)
                    in  s
                            { previewRenderLimit = defaultPreviewRenderLimit
                            , statsPopoverOpen   = False
                            , goalInput          = nextGoalTxt
                            , goalInputError     = Nothing
                            }
            when ( ( not (isEditorPaneVisible stAfterDocCheck)
                        || hasBlockingModalOpen stAfterDocCheck
                        || stAfterDocCheck.commandPaletteOpen
                        || stAfterDocCheck.shortcutsModalOpen
                        || stAfterDocCheck.exportModalOpen
                        || stAfterDocCheck.headerMenuOpen
                        || stAfterDocCheck.toolbarMenuOpen
                   )
                   && stAfterDocCheck.statsPopoverOpen
                 ) $
                modify (\ s -> s { statsPopoverOpen = False, goalInputError = Nothing })
            when (sameAuthSession && (docChangedOrLeft || enteredPreview)) $ do
                when stAfterDocCheck.macroUiState.macroRecording $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
                    io_ (env.sendEditorCmd CmdMacroStopRecording)
                when (isJust stAfterDocCheck.macroUiState.macroActiveReplayId) $ do
                    modify (\ s -> s { macroUiState = s.macroUiState { macroActiveReplayId = Nothing } })
                    io_ (env.sendEditorCmd CmdMacroCancelReplay)
                when stAfterDocCheck.macroUiState.macroRepeatModalOpen $
                    modify $ \ s -> s
                        { macroUiState = s.macroUiState
                            { macroRepeatModalOpen = False
                            , macroRepeatError     = Nothing
                            }
                        }
            when (mayChangeSelectedDocument action && stAfterDocCheck.selectedDocument /= st0.selectedDocument) $
                modify (\ s -> s { selectedRefreshSeq = s.selectedRefreshSeq + 1 })
            stAfter <- get
            case action of
                EditorEventReceived EvtBodyChanged{}
                    | stAfter.editorViewMode == ModeSplit
                        && stAfter.draft.format == FormatMarkdown
                        && isJust stAfter.selectedDocument -> do
                        let nextSeq :: Int
                            nextSeq = stAfter.previewDebounceSeq + 1
                        modify (\ s -> s { previewDebounceSeq = nextSeq })
                        io $ do
                            env.delayMs splitPreviewDebounceMs
                            pure (FlushSplitPreview nextSeq)
                _ ->
                    when (mayAffectPreview action) (modify syncPreviewCache)
            when (mayAffectWritingStats action) (modify syncWritingStatsCache)
    stFinal0 <- get
    when (stFinal0.zenModeActive && not (canToggleZenMode stFinal0)) $
        modify (\ s -> s { zenModeActive = False })
    when (stFinal0.diffBeforeSave.diffModalOpen
            && (isNothing stFinal0.selectedDocument
                || maybe False isTrashed stFinal0.selectedDocument
                || fmap (.id) stFinal0.selectedDocument /= fmap (.id) st0.selectedDocument
                || fmap (.revision) stFinal0.selectedDocument /= fmap (.revision) st0.selectedDocument
                || fmap (.updatedAt) stFinal0.selectedDocument /= fmap (.updatedAt) st0.selectedDocument)) $
        modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
    stFinal <- get
    let shouldClearShortcutEditor :: Bool
        shouldClearShortcutEditor =
            (st0.shortcutsModalOpen && not stFinal.shortcutsModalOpen)
                || (stFinal.isNarrowViewport && stFinal.hasCoarsePointer && stFinal.shortcutEditor /= emptyShortcutEditorState)
    when shouldClearShortcutEditor $ do
        modify (\ s -> s { shortcutEditor = emptyShortcutEditorState })
        when (isJust st0.shortcutEditor.recordingTarget || isJust stFinal.shortcutEditor.recordingTarget || (st0.shortcutsModalOpen && not stFinal.shortcutsModalOpen)) $
            io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
    when (not stFinal.shortcutsModalOpen && isJust stFinal.shortcutsTransferError) $
        modify (\ s -> s { shortcutsTransferError = Nothing })
    let nextGuard :: Bool
        nextGuard = shouldGuardUnload stFinal
    when (prevGuard /= nextGuard) $ do
        modify (\ s -> s { lastBeforeUnloadGuard = nextGuard })
        io_ (env.offlineStore.setBeforeUnloadGuard nextGuard)
    syncNoticeTimerForTransition env.noticeTimer st0.statusNotice stFinal.statusNotice
    let nextDraftCtxKey :: Maybe (DocumentId, UserId, Text, DocumentFormat, Text, Text, UTCTime)
        nextDraftCtxKey = case (currentUserId stFinal, stFinal.selectedDocument) of
            (Just uid, Just doc) | not (isTrashed doc) ->
                Just
                    ( doc.id
                    , uid
                    , stFinal.draft.titleInput
                    , stFinal.draft.format
                    , stFinal.draft.folderInput
                    , stFinal.draft.tagsInput
                    , doc.updatedAt
                    )
            _ -> Nothing
    when (stFinal.lastSyncedDraftContextKey /= nextDraftCtxKey) $ do
        modify (\ s -> s { lastSyncedDraftContextKey = nextDraftCtxKey })
        let mLightDraft :: Maybe StoredDraft
            mLightDraft = fmap
                (\ (docId, uid, titleIn, fmt, folderIn, tagsIn, baseUpd) -> StoredDraft
                    { docId         = docId
                    , ownerId       = Just uid
                    , titleInput    = titleIn
                    , body          = DocumentBody ""
                    , format        = fmt
                    , folderInput   = folderIn
                    , tagsInput     = tagsIn
                    , baseUpdatedAt = baseUpd
                    , savedAt       = baseUpd
                    }
                )
                nextDraftCtxKey
        io_ (env.draftStorage.setActiveDraftContext mLightDraft)
    let nextCursorCtxKey :: Maybe (UserId, DocumentId)
        nextCursorCtxKey = (,) <$> currentUserId stFinal <*> fmap (.id) stFinal.selectedDocument
    when (stFinal.lastSyncedCursorContextKey /= nextCursorCtxKey) $ do
        modify (\ s -> s { lastSyncedCursorContextKey = nextCursorCtxKey })
        io_ (env.offlineStore.setActiveCursorContext nextCursorCtxKey)

-- | 文書切替やアウトライン閉鎖時にライブアウトラインのキャッシュを O(1) で無効化・解放する。
invalidateOutlineCache :: ClientState -> ClientState
invalidateOutlineCache state
    | not state.hasCachedOutline && Txt.null state.cachedOutlineSource && null state.cachedOutlineHeadings =
        state
    | otherwise =
        state
            { hasCachedOutline      = False
            , cachedOutlineSource   = ""
            , cachedOutlineHeadings = []
            }

-- | プレビュー表示中またはライブアウトライン表示中かつ本文が変更された場合のみ、
-- ソース行番号付き Markdown AST ('parseMarkdownLocated') を 1 回だけパースしてキャッシュ更新する。
-- 文書未選択時は旧文書の AST・見出し一覧を解放してメモリ残留を防ぐ。
syncPreviewCache :: ClientState -> ClientState
syncPreviewCache state
    | isNothing state.selectedDocument =
        if not state.hasCachedPreview
            && Txt.null state.cachedPreviewSource
            && null state.cachedPreviewBlocks
            && not state.hasCachedOutline
            && Txt.null state.cachedOutlineSource
            && null state.cachedOutlineHeadings
            then state
            else state
                { hasCachedPreview      = False
                , cachedPreviewSource   = ""
                , cachedPreviewBlocks   = []
                , hasCachedOutline      = False
                , cachedOutlineSource   = ""
                , cachedOutlineHeadings = []
                }
    | state.draft.format /= FormatMarkdown =
        if not state.hasCachedOutline && Txt.null state.cachedOutlineSource && null state.cachedOutlineHeadings
            then state
            else state
                { hasCachedOutline      = False
                , cachedOutlineSource   = ""
                , cachedOutlineHeadings = []
                }
    | not previewStale && not outlineStale =
        state
    | otherwise =
        let located :: [LocatedMarkdownBlock]
            located = parseMarkdownLocated rawBody

            withPreview :: ClientState
            withPreview =
                if previewStale
                    then state
                        { hasCachedPreview    = True
                        , cachedPreviewSource = rawBody
                        , cachedPreviewBlocks = located
                        }
                    else state
        in  if outlineStale
                then withPreview
                    { hasCachedOutline      = True
                    , cachedOutlineSource   = rawBody
                    , cachedOutlineHeadings = extractOutlineHeadings located
                    }
                else withPreview
  where
    rawBody :: Text
    rawBody = toText state.draft.body

    needsPreview :: Bool
    needsPreview = state.editorViewMode /= ModeEdit

    needsOutline :: Bool
    needsOutline = state.outlinePanelOpen

    previewStale :: Bool
    previewStale =
        needsPreview && not (state.hasCachedPreview && state.cachedPreviewSource == rawBody)

    outlineStale :: Bool
    outlineStale =
        needsOutline && not (state.hasCachedOutline && state.cachedOutlineSource == rawBody)

canRunEditableHelper :: ClientState -> Bool
canRunEditableHelper st =
    maybe False (not . isTrashed) st.selectedDocument
        && isEditorPaneVisible st
        && st.editorViewMode /= ModePreview
        && not st.revisionHistory.isHistoryOpen
        && not st.extensionsPanelOpen

canRunMarkdownHelper :: ClientState -> Bool
canRunMarkdownHelper st =
    canRunEditableHelper st && st.draft.format == FormatMarkdown

-- | コード折りたたみ操作（全折畳・全展開）は本文を変更しない表示操作のため、
-- ゴミ箱内の読み取り専用 Markdown 文書でもエディタ表示中であれば許可する。
canFoldMarkdownEditor :: ClientState -> Bool
canFoldMarkdownEditor st =
    isJust st.selectedDocument
        && st.draft.format == FormatMarkdown
        && isEditorPaneVisible st
        && st.editorViewMode /= ModePreview
        && not st.revisionHistory.isHistoryOpen
        && not st.extensionsPanelOpen

-- | ライブアウトラインパネルの開閉・ジャンプ操作を受け付けられる Markdown 表示コンテキストか判定する。
-- 編集・分割・プレビューの全モードおよびゴミ箱内の読み取り専用 Markdown 文書で許可する。
canToggleOutlinePanel :: ClientState -> Bool
canToggleOutlinePanel st =
    isJust st.selectedDocument
        && st.draft.format == FormatMarkdown
        && isEditorPaneVisible st
        && not st.revisionHistory.isHistoryOpen
        && not st.extensionsPanelOpen

-- | 集中（Zen）モードを有効・維持できる編集コンテキストか判定する。
-- Markdown / プレーンテキスト双方で利用でき、文書未選択・一覧ペイン・履歴／拡張パネル展開時は解除する。
canToggleZenMode :: ClientState -> Bool
canToggleZenMode st =
    isJust st.selectedDocument
        && isEditorPaneVisible st
        && not st.revisionHistory.isHistoryOpen
        && not st.extensionsPanelOpen

-- | 集中（Zen）モードの ON/OFF 遷移を純粋に適用する。
-- ツールバーボタン ('ToggleZenMode') とショートカット ('EvtToggleZenMode') で単一ソース化し、
-- 突入時は競合する表示バー・整理パネル・統計ポップオーバー・オーバーフローメニューを閉じる。
toggleZenModeState :: ClientState -> ClientState
toggleZenModeState s =
    let nextZen :: Bool
        nextZen = not s.zenModeActive
    in  s
            { zenModeActive       = nextZen
            , displaySettingsOpen = not nextZen && s.displaySettingsOpen
            , displayAdvancedOpen = not nextZen && s.displayAdvancedOpen
            , metadataPanelOpen   = not nextZen && s.metadataPanelOpen
            , statsPopoverOpen    = not nextZen && s.statsPopoverOpen
            , headerMenuOpen      = False
            , toolbarMenuOpen     = False
            }

isEditorPaneVisible :: ClientState -> Bool
isEditorPaneVisible st = not (st.isNarrowViewport && st.mobilePane == PaneList)

-- | 現在エディタがキーボードマクロの録画・再生を受け付けられる状態かを判定する。
-- ビュー層 ('View.hs') と更新層 ('App.hs') で判定を単一ソース化するために公開する。
isEditorEditableForMacro :: ClientState -> Bool
isEditorEditableForMacro stNow = case stNow.selectedDocument of
    Just doc ->
        not (isTrashed doc)
            && isEditorPaneVisible stNow
            && stNow.editorViewMode /= ModePreview
            && not stNow.revisionHistory.isHistoryOpen
            && not stNow.extensionsPanelOpen
            && isNothing stNow.savingDocument
            && isNothing stNow.mutatingDocumentId
            && isNothing stNow.restoringRevisionDoc
    Nothing ->
        False

hasBlockingModalOpen :: ClientState -> Bool
hasBlockingModalOpen st =
    st.accountSettings.accountModalOpen
        || st.versionInfo.modalOpen
        || st.backupZip.backupModalOpen
        || st.diffBeforeSave.diffModalOpen
        || st.macroUiState.macroRepeatModalOpen
        || st.macroUiState.macroManagerModalOpen
        || isJust st.conflictMerge
        || isJust st.pendingNavigation
        || isJust st.confirmSoftDelete
        || isJust st.confirmPermanentDelete
        || st.confirmEmptyTrash
        || isJust st.revisionHistory.confirmRestoreRev

updateClientCore :: ClientEnv -> ClientAction -> Effect () () ClientState ClientAction
updateClientCore env action = case action of
    Initialize -> do
        modify (\ s -> s { initialRoutePending = True, appBasePath = env.router.appBasePath })
        io $
            ClientPreferencesLoaded
                <$> env.offlineStore.getTimezoneOffsetMinutes
                <*> env.offlineStore.loadDisplaySettings
        io (GuestDisplaySettingsLoaded <$> env.offlineStore.loadGuestDisplaySettings)
        io (ViewportNarrowChanged <$> env.offlineStore.isViewportNarrow)
        io (ViewportCompactChanged <$> env.offlineStore.isViewportCompact)
        io (CoarsePointerChanged <$> env.offlineStore.isCoarsePointer)
        io (PlatformDetected . shortcutPlatformFromBool <$> env.offlineStore.isMacPlatform)
        io (InitialRouteLoaded <$> env.router.readPathname)
        triggerSessionBootstrap
    InitialRouteLoaded rawPath -> do
        modify (\ s -> s { initialRoutePending = False })
        case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> do
                modify $ \ s -> s
                    { pendingDeepLinkDocId         = Nothing
                    , suppressInitialDraftAutoOpen = True
                    , pendingRouteError            =
                        if s.authState == AuthChecking
                            then Just env.messages.errInvalidDocumentUrl
                            else Nothing
                    , lastError                    = Just env.messages.errInvalidDocumentUrl
                    }
                syncBrowserUrl HistoryReplace RouteHome
            ParsedRoute (RouteDocument docId) -> do
                modify (\ s -> s { pendingDeepLinkDocId = Just docId, suppressInitialDraftAutoOpen = False })
                stNow <- get
                when (isJust (currentUserProfile stNow)
                        && not stNow.offlineStoreLoading
                        && not stNow.draftsLoading
                        && not stNow.cursorPositionsLoading) $
                    maybeOpenInitialDocument stNow.authSessionSeq
            ParsedRoute RouteHome -> do
                modify (\ s -> s { pendingDeepLinkDocId = Nothing, suppressInitialDraftAutoOpen = False })
                stNow <- get
                when (isJust (currentUserProfile stNow)
                        && not stNow.offlineStoreLoading
                        && not stNow.draftsLoading
                        && not stNow.cursorPositionsLoading) $
                    maybeOpenInitialDocument stNow.authSessionSeq
    BrowserPopState rawPath -> do
        st <- get
        case parseAppRoute env.router.appBasePath rawPath of
            InvalidDocumentRoute{} -> do
                modify $ \ s -> s
                    { pendingDeepLinkDocId = Nothing
                    , pendingRouteError    =
                        if s.authState == AuthChecking
                            then Just env.messages.errInvalidDocumentUrl
                            else Nothing
                    , lastError            = Just env.messages.errInvalidDocumentUrl
                    }
                reconcileFailedDeepLinkRoute
            ParsedRoute targetRoute -> case currentUserProfile st of
                Nothing ->
                    case targetRoute of
                        RouteDocument docId ->
                            modify (\ s -> s { pendingDeepLinkDocId = Just docId })
                        RouteHome ->
                            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                Just _ -> do
                    let sameRoute :: Bool
                        sameRoute = case targetRoute of
                            RouteDocument docId -> fmap (.id) st.selectedDocument == Just docId
                            RouteHome           -> isNothing st.selectedDocument && st.mobilePane == PaneList
                    if sameRoute
                        then do
                            let staleInFlightOpen :: Bool
                                staleInFlightOpen = case (targetRoute, st.openingDocumentId) of
                                    (RouteDocument docId, Just openId) -> openId /= docId
                                    (RouteHome,           Just _)      -> True
                                    _                                  -> False
                            when staleInFlightOpen $
                                modify $ \ s -> s
                                    { openingDocumentId   = Nothing
                                    , autoOpeningDraftId  = Nothing
                                    , openingHistoryMode  = Nothing
                                    , openingFromDeepLink = False
                                    }
                            case targetRoute of
                                RouteDocument _ | st.mobilePane == PaneList -> do
                                    modify (\ s -> s { mobilePane = PaneEditor, pendingDeepLinkDocId = Nothing })
                                    refreshSelectedDocumentIfClean
                                _ ->
                                    -- 同一文書上でのページ内 #heading TOC アンカー遷移による popstate では
                                    -- 未保存確認や URL 上書きを行わず、ハッシュ付き URL を保護する。
                                    pure ()
                        else if isCurrentDocumentDirty st
                            then do
                                -- popstate 時点でアドレスバーは既に遷移先へ移動済みのため、確認モーダル表示中は
                                -- 現在編集中の文書 URL へ戻し、キャンセル時・リロード時の整合性を保つ。
                                syncBrowserUrl HistoryReplace (currentAppRoute st)
                                modify $ \ s -> s
                                    { pendingNavigation  = Just (NavPopStateRoute targetRoute)
                                    , shortcutsModalOpen = False
                                    , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                                    , backupZip          = closeBackupZipIfIdle s.backupZip
                                    }
                            else do
                                modify $ \ s -> s
                                    { pendingDeepLinkDocId = Nothing
                                    , shortcutsModalOpen   = False
                                    , versionInfo          = closeVersionInfoIfIdle s.versionInfo
                                    , backupZip            = closeBackupZipIfIdle s.backupZip
                                    }
                                case targetRoute of
                                    RouteHome -> do
                                        flushSelectedCursorPosition
                                        modify $ \ s -> (clearSelectedDocumentState s)
                                            { openingDocumentId   = Nothing
                                            , autoOpeningDraftId  = Nothing
                                            , openingHistoryMode  = Nothing
                                            , openingFromDeepLink = False
                                            , mobilePane          = PaneList
                                            }
                                        resetEditorForDocumentLeave
                                    RouteDocument docId ->
                                        openDocumentWithMode Nothing True docId
    ClientPreferencesLoaded tzOff ds -> do
        modify $ \ st ->
            let effectiveDs :: DisplaySettings
                effectiveDs =
                    if st.prefsLocalLoaded || st.prefsServerLoaded || st.userPrefsMutationSeq > 0
                        then applySyncedDisplaySettings (extractSyncedDisplaySettings st.displaySettings) ds
                        else ds
            in  st
                    { tzOffsetMinutes = tzOff
                    , displaySettings = effectiveDs
                    }
        stAfter <- get
        let effDs :: DisplaySettings
            effDs = stAfter.displaySettings
        io_ $ do
            env.sendEditorCmd (CmdSetShowInvisibles effDs.showInvisibles)
            env.sendEditorCmd (CmdSetEditorOptions effDs.showLineNumbers effDs.lineWrapping effDs.typewriterScroll)
    GuestDisplaySettingsLoaded guestDs ->
        modify (\ st -> st { guestDisplaySettings = guestDs })
    SetSyncDisplaySettings enabled -> do
        st <- get
        unless st.isLoggingOut $ do
            let nextDs :: DisplaySettings
                nextDs = st.displaySettings { syncDisplaySettings = enabled }
            modify $ \ s -> s
                { displaySettings                = nextDs
                , prefsUserDisplayLoadedOrEdited = not enabled && s.prefsUserDisplayLoadedOrEdited
                , prefsPreEditDisplay            = if enabled then Nothing else s.prefsPreEditDisplay
                }
            io_ (env.offlineStore.saveDisplaySettings nextDs)
            when (enabled && isJust (currentUserId st)) $ do
                stAfter <- get
                case stAfter.authState of
                    AuthAuthenticated{}
                        | stAfter.networkStatus == NetworkOnline && not stAfter.isLoggingOut ->
                            if stAfter.prefsPushInFlight
                                then modify (\ s -> s { prefsNeedPullAfterPush = True })
                                else triggerPreferencesPullOnly
                    _ ->
                        for_ (stAfter.prefsLastSyncedPayload >>= (.display)) $ \ cachedSd -> do
                            modify $ \ s -> s
                                { displaySettings                = applySyncedDisplaySettings cachedSd s.displaySettings
                                , prefsUserDisplayLoadedOrEdited = True
                                }
                            syncDisplaySettingsToDomAndEditor
    ToggleDisplaySettings ->
        modify $ \ st ->
            let nextOpen :: Bool
                nextOpen = not st.displaySettingsOpen
            in  st
                    { displaySettingsOpen = nextOpen
                    , displayAdvancedOpen = nextOpen && st.displayAdvancedOpen
                    , headerMenuOpen      = False
                    }
    ToggleDisplayAdvancedSettings ->
        modify $ \ st -> st
            { displayAdvancedOpen = not st.displayAdvancedOpen
            }
    ToggleHeaderMenu ->
        modify $ \ st -> st
            { headerMenuOpen  = not st.headerMenuOpen
            , toolbarMenuOpen = False
            }
    ToggleToolbarMenu ->
        modify $ \ st -> st
            { toolbarMenuOpen = not st.toolbarMenuOpen
            , headerMenuOpen  = False
            }
    CloseOverflowMenus ->
        modify $ \ st -> st
            { headerMenuOpen  = False
            , toolbarMenuOpen = False
            }
    ViewportNarrowChanged isNarrow ->
        modify $ \ st -> st
            { isNarrowViewport  = isNarrow
            , isCompactViewport = isNarrow && st.isCompactViewport
            , editorViewMode    =
                if isNarrow && st.editorViewMode == ModeSplit
                    then ModeEdit
                    else st.editorViewMode
            , headerMenuOpen    = isNarrow && st.headerMenuOpen
            , toolbarMenuOpen   = isNarrow && st.toolbarMenuOpen
            }
    ViewportCompactChanged isCompact ->
        modify $ \ st -> st
            { isCompactViewport = isCompact
            , isNarrowViewport  = st.isNarrowViewport || isCompact
            , editorViewMode    =
                if isCompact && st.editorViewMode == ModeSplit
                    then ModeEdit
                    else st.editorViewMode
            }
    CoarsePointerChanged isCoarse ->
        modify (\ st -> st { hasCoarsePointer = isCoarse })
    PlatformDetected platform -> do
        modify $ \ st ->
            let knownCmdKeys :: Set (ExtensionId, CommandId)
                knownCmdKeys = Set.fromList
                    [ (entry.metadata.extensionId, cmd.commandId)
                    | entry <- st.extensionCatalog
                    , cmd <- entry.commands
                    ]
            in  st
                    { shortcutPlatform = platform
                    , customShortcuts  = sanitizeCustomShortcuts platform knownCmdKeys st.customShortcuts
                    , shortcutEditor   = st.shortcutEditor { pendingConflict = Nothing }
                    }
        syncEditorShortcuts
    SetThemeMode nextTheme ->
        applySyncedDisplayUpdate (\ ds -> ds { theme = nextTheme }) Nothing
    SetEditorFontSize nextSize ->
        applySyncedDisplayUpdate (\ ds -> ds { fontSize = nextSize }) Nothing
    SetLayoutDensity nextDensity -> do
        modify (\ s -> s { listFiltersExpandedOverride = Nothing })
        applyDeviceLocalDisplayUpdate (\ ds -> ds { layoutDensity = nextDensity })
    SetMobileToolbarPosition nextPos ->
        applyDeviceLocalDisplayUpdate (\ ds -> ds { mobileToolbarPosition = nextPos })
    SetShowInvisibles enabled ->
        applySyncedDisplayUpdate
            (\ ds -> ds { showInvisibles = enabled })
            (Just (\ ds -> CmdSetShowInvisibles ds.showInvisibles))
    SetEditorFontFamily nextFamily ->
        applySyncedDisplayUpdate (\ ds -> ds { fontFamily = nextFamily }) Nothing
    SetEditorLineHeight nextLh ->
        applySyncedDisplayUpdate (\ ds -> ds { lineHeight = nextLh }) Nothing
    SetEditorContentWidth nextWidth ->
        applySyncedDisplayUpdate (\ ds -> ds { contentWidth = nextWidth }) Nothing
    SetShowLineNumbers enabled ->
        applySyncedDisplayUpdate
            (\ ds -> ds { showLineNumbers = enabled })
            (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))
    SetLineWrapping enabled ->
        applySyncedDisplayUpdate
            (\ ds -> ds { lineWrapping = enabled })
            (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))
    SetTypewriterScroll enabled ->
        applySyncedDisplayUpdate
            (\ ds -> ds { typewriterScroll = enabled })
            (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))
    ToggleDesktopSidebar ->
        applyDeviceLocalDisplayUpdate (\ ds -> ds { sidebarCollapsed = not ds.sidebarCollapsed })
    SetSplitRatioPercent rawRatio ->
        applyDeviceLocalDisplayUpdate (\ ds -> ds { splitRatioPercent = clampSplitRatioPercent rawRatio })
    ResetSplitRatio ->
        applyDeviceLocalDisplayUpdate (\ ds -> ds { splitRatioPercent = defaultSplitRatioPercent })
    SetScrollSyncEnabled enabled ->
        applySyncedDisplayUpdate (\ ds -> ds { scrollSyncEnabled = enabled }) Nothing
    SetPreviewWritingDirection dir ->
        applySyncedDisplayUpdate (\ ds -> ds { previewWritingDirection = dir }) Nothing
    ToggleZenMode -> do
        st <- get
        when (canToggleZenMode st) $
            modify toggleZenModeState
    ExitZenMode ->
        modify (\ s -> s { zenModeActive = False })
    FoldAllEditor -> do
        st <- get
        when (canFoldMarkdownEditor st) $
            io_ (env.sendEditorCmd CmdFoldAll)
    UnfoldAllEditor -> do
        st <- get
        when (canFoldMarkdownEditor st) $
            io_ (env.sendEditorCmd CmdUnfoldAll)
    ToggleOutlinePanel -> do
        st <- get
        when (canToggleOutlinePanel st) $
            let nextOpen :: Bool
                nextOpen = not st.outlinePanelOpen
            in  modify (\ s -> s
                    { outlinePanelOpen      = nextOpen
                    , hasCachedOutline      = nextOpen && s.hasCachedOutline
                    , cachedOutlineSource   = if nextOpen then s.cachedOutlineSource else ""
                    , cachedOutlineHeadings = if nextOpen then s.cachedOutlineHeadings else []
                    , headerMenuOpen        = False
                    , toolbarMenuOpen       = False
                    })
    CloseOutlinePanel ->
        modify (\ s -> s
            { outlinePanelOpen      = False
            , hasCachedOutline      = False
            , cachedOutlineSource   = ""
            , cachedOutlineHeadings = []
            })
    JumpToOutlineHeading sourceLine anchorId -> do
        st <- get
        when (canToggleOutlinePanel st) $ do
            let targetLine :: Int
                targetLine = max 1 sourceLine

                shouldFocusEditor :: Bool
                shouldFocusEditor =
                    st.editorViewMode /= ModePreview
                        && not st.isNarrowViewport
                        && not st.hasCoarsePointer
                        && maybe False (not . isTrashed) st.selectedDocument

                previewBlocks :: [MarkdownBlock]
                previewBlocks =
                    if st.hasCachedPreview
                        then map (.block) st.cachedPreviewBlocks
                        else map (.block) (parseMarkdownLocated (toText st.draft.body))

                shouldExpandPreview :: Bool
                shouldExpandPreview =
                    st.editorViewMode /= ModeEdit
                        && st.previewRenderLimit < maxBound
                        && not (Txt.null anchorId)
                        && not (null (drop st.previewRenderLimit previewBlocks))
                        && not (hasHeadingAnchorInBlocks anchorId (take st.previewRenderLimit previewBlocks))
            modify $ \ s -> s
                { editorStats        = s.editorStats { cursorLine = targetLine, cursorCol = 1 }
                , previewRenderLimit = if shouldExpandPreview then maxBound else s.previewRenderLimit
                }
            io_ $ do
                env.sendEditorCmd (CmdScrollToLine targetLine shouldFocusEditor)
                when (st.editorViewMode /= ModeEdit && not (Txt.null anchorId)) $
                    env.sendEditorCmd (CmdScrollPreviewToAnchor anchorId)
    ToggleMdHelperBar ->
        applyDeviceLocalDisplayUpdate (\ ds -> ds { mdHelperCollapsed = not ds.mdHelperCollapsed })
    ToggleExtQuickBar -> do
        st <- get
        let nextMode :: ExtQuickBarMode
            nextMode =
                if isExtQuickBarExpanded st
                    then ExtQuickBarCollapsed
                    else ExtQuickBarExpanded
        applyDeviceLocalDisplayUpdate (\ ds -> ds { extQuickBarMode = nextMode })
    ToggleListFilters ->
        modify (\ s -> s { listFiltersExpandedOverride = Just (not (isListFiltersExpanded s)) })
    ApplyMarkdownSnippet prefix suffix isLinePrefix -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd (CmdInsertMarkdownSnippet prefix suffix isLinePrefix))
    ToggleInlineFormat kind -> do
        st <- get
        let allowed :: Bool
            allowed = case kind of
                InlineFmtBouten -> canRunEditableHelper st
                _               -> canRunMarkdownHelper st
        when allowed $ do
            modify (\ s -> s { toolbarMenuOpen = False })
            io_ (env.sendEditorCmd (CmdToggleInlineFormat kind))
    SetHeadingLevel level -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd (CmdSetHeadingLevel level))
    ToggleListFormat kind -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd (CmdToggleListFormat kind))
    ToggleBlockquote -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd CmdToggleBlockquote)
    InsertLinkSnippet -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd CmdInsertLink)
    ToggleShortcutsModal -> do
        st <- get
        let opening :: Bool
            opening = not st.shortcutsModalOpen
        when (isJust (currentUserProfile st) && (not opening || not (hasBlockingModalOpen st))) $
            modify $ \ s -> s
                { shortcutsModalOpen  = opening
                , commandPaletteOpen  = not opening && s.commandPaletteOpen
                , commandPaletteQuery = if opening then "" else s.commandPaletteQuery
                , exportModalOpen     = not opening && s.exportModalOpen
                , headerMenuOpen      = False
                , toolbarMenuOpen     = False
                }
    CloseShortcutsModal ->
        modify (\ s -> s { shortcutsModalOpen = False })
    ShortcutEditorAct op -> handleShortcutEditorOp op
    ApplyRubySnippet opener readOpen readClose -> do
        st <- get
        when (canRunEditableHelper st) $ do
            modify (\ s -> s { toolbarMenuOpen = False })
            io_ (env.sendEditorCmd (CmdInsertRubySnippet opener readOpen readClose))
    EditorIndentMore -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd CmdIndentMore)
    EditorIndentLess -> do
        st <- get
        when (canRunMarkdownHelper st) $
            io_ (env.sendEditorCmd CmdIndentLess)
    RefreshAll -> do
        st <- get
        case st.authState of
            AuthAuthenticated{}
                | not st.isLoggingOut -> triggerRefreshWorkspace
                | otherwise           -> pure ()
            AuthOfflineCached{}
                | not st.isLoggingOut -> triggerRevalidateOfflineAuth True
                | otherwise           -> pure ()
            AuthChecking ->
                pure ()
            AuthUnauthenticated form
                | form.isSubmitting -> pure ()
                | otherwise         -> triggerSessionBootstrap
    HealthChecked eHealth -> do
        modify (applyHealthResult env.messages eHealth)
        case eHealth of
            Right _ -> do
                st <- get
                case st.authState of
                    AuthAuthenticated{} -> do
                        unless (Map.null st.pendingSaves) triggerSyncNext
                        when (st.prefsDirty || not (Set.null st.dirtyCursorDocIds))
                            triggerPreferencesAndCursorsSync
                    AuthOfflineCached{} ->
                        triggerRevalidateOfflineAuth False
                    _ -> pure ()
            Left _ -> pure ()
    AuthSessionChecked seqNo eSession -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq) $ case eSession of
            Right session -> do
                modify (applyAuthSessionChecked env.messages seqNo (Right session))
                stAfterAuth <- get
                let nextAuthSeq :: Int
                    nextAuthSeq = stAfterAuth.authSessionSeq
                io $ do
                    ePrevCached <- env.offlineStore.loadCachedAuthProfile
                    now <- env.getCurrentUtcTime
                    env.offlineStore.putCachedAuthProfile CachedAuthProfile
                        { user             = session.user
                        , cachedAt         = now
                        , sessionExpiresAt = session.sessionExpiresAt
                        }
                    case ePrevCached of
                        Right (Just prevCap) | prevCap.user.id /= session.user.id -> do
                            env.offlineStore.clearUserCachedDocs prevCap.user.id
                            pure (BootCachedAuthScrubChecked nextAuthSeq (Just prevCap.user.id))
                        _ ->
                            pure (BootCachedAuthScrubChecked nextAuthSeq Nothing)
            Left err
                | isUnauthorizedError err -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    stAfterUnauth <- get
                    let nextAuthSeq :: Int
                        nextAuthSeq = stAfterUnauth.authSessionSeq
                    io $ do
                        eCached <- env.offlineStore.loadCachedAuthProfile
                        env.offlineStore.deleteCachedAuthProfile
                        case eCached of
                            Right (Just cap) -> do
                                env.offlineStore.clearUserCachedDocs cap.user.id
                                pure (BootCachedAuthScrubChecked nextAuthSeq (Just cap.user.id))
                            _ ->
                                pure (BootCachedAuthScrubChecked nextAuthSeq Nothing)
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts
                | isNetworkError err ->
                    io $ do
                        now <- env.getCurrentUtcTime
                        OfflineAuthProfileLoaded seqNo now <$> env.offlineStore.loadCachedAuthProfile
                | otherwise -> do
                    modify (applyAuthSessionChecked env.messages seqNo (Left err))
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts
    OfflineAuthProfileLoaded seqNo now eCachedProfile -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq && stBefore.authState == AuthChecking) $
            case eCachedProfile of
                Right (Just cached)
                    | isCachedAuthProfileExpired now cached -> do
                        modify $ \ s ->
                            (resetWorkspaceForUnauthenticated
                                emptyAuthFormState
                                (Just env.messages.errOfflineAuthExpired)
                                Nothing
                                s)
                                { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings
                                }
                        io_ $ do
                            env.offlineStore.deleteCachedAuthProfile
                            env.offlineStore.clearUserCachedDocs cached.user.id
                            env.sendEditorCmd CmdResetEditor
                            env.sendEditorCmd (CmdSetShortcutRecording False)
                        syncDisplaySettingsToDomAndEditor
                        syncEditorShortcuts
                    | otherwise -> do
                        modify (resetWorkspaceForOfflineCached cached.user (Just (NoticeSticky, env.messages.noticeOfflineAuthRestored)))
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                        syncEditorShortcuts
                        loadOfflineWorkspace
                _ -> do
                    modify $ resetWorkspaceForUnauthenticated
                        emptyAuthFormState
                        (Just (formatApiClientError env.messages (ClientNetworkError "offline")))
                        Nothing
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    syncEditorShortcuts
    AuthSessionRevalidated seqNo isManual eSession -> do
        stBefore <- get
        case stBefore.authState of
            AuthOfflineCached cachedUser | seqNo == stBefore.authSessionSeq -> case eSession of
                Right session
                    | session.user.id == cachedUser.id -> do
                        modify $ \ s -> setAutoDismissNotice env.messages.noticeOfflineAuthRevalidated s
                            { authState          = AuthAuthenticated session
                            , isRevalidatingAuth = False
                            , connectionStatus   = ConnOnline
                            , networkStatus      = NetworkOnline
                            , lastError          = Nothing
                            }
                        cacheAuthProfileLocally session.user session.sessionExpiresAt
                        stAfter <- get
                        if not (Map.null stAfter.pendingSaves)
                            then triggerSyncNext
                            else do
                                reloadDocumentsForCurrentFilter
                                reloadTagsAndFolders
                                refreshSelectedDocumentIfClean
                        triggerPreferencesAndCursorsSync
                    | otherwise -> do
                        flushSelectedCursorPosition
                        io_ (env.draftStorage.setActiveDraftContext Nothing)
                        io_ (env.offlineStore.setActiveCursorContext Nothing)
                        stCur <- get
                        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) stCur.bulkExportHandle
                        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) stCur.backupZip.zipExportHandle
                        releaseSyncLockIfHeld
                        modify $ \ s ->
                            (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, env.messages.noticeLoggedIn)) s)
                                { connectionStatus     = ConnOnline
                                , networkStatus        = NetworkOnline
                                , pendingDeepLinkDocId = Nothing
                                }
                        cacheAuthProfileLocally session.user session.sessionExpiresAt
                        io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                        io_ (env.sendEditorCmd CmdResetEditor)
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                        syncDisplaySettingsToDomAndEditor
                        syncEditorShortcuts
                        syncBrowserUrl HistoryReplace RouteHome
                        loadAuthenticatedWorkspace
                Left err
                    | isUnauthorizedError err ->
                        handleSessionExpired
                    | otherwise ->
                        modify $ \ s -> s
                            { isRevalidatingAuth = False
                            , lastError          =
                                if isManual
                                    then Just (formatApiClientError env.messages err)
                                    else s.lastError
                            }
            _ -> pure ()
    SwitchAuthMode nextMode ->
        modify $ \ st -> case st.authState of
            AuthUnauthenticated form
                | not form.isSubmitting
                    && (nextMode /= AuthModeRegister || st.registrationEnabled) ->
                    st
                        { authState = AuthUnauthenticated form
                            { mode                 = nextMode
                            , passwordConfirmInput = ""
                            , showPassword         = False
                            , showPasswordConfirm  = False
                            , formError            = Nothing
                            }
                        }
            _ -> st
    UpdateAuthUsername txt ->
        updateAuthFormField (\ form -> form { usernameInput = txt, formError = Nothing })
    UpdateAuthDisplayName txt ->
        updateAuthFormField (\ form -> form { displayNameInput = txt, formError = Nothing })
    UpdateAuthPassword txt ->
        updateAuthFormField (\ form -> form { passwordInput = txt, formError = Nothing })
    UpdateAuthPasswordConfirm txt ->
        updateAuthFormField (\ form -> form { passwordConfirmInput = txt, formError = Nothing })
    ToggleAuthPasswordVisibility ->
        updateAuthFormField $ \ form ->
            if form.isSubmitting
                then form
                else form { showPassword = not form.showPassword }
    ToggleAuthPasswordConfirmVisibility ->
        updateAuthFormField $ \ form ->
            if form.isSubmitting || form.mode /= AuthModeRegister
                then form
                else form { showPasswordConfirm = not form.showPasswordConfirm }
    SubmitAuthForm -> do
        st <- get
        case st.authState of
            AuthUnauthenticated form
                | not form.isSubmitting -> case form.mode of
                    AuthModeLogin ->
                        case validateLoginForm env.messages form of
                            Left errMsg ->
                                updateAuthFormField (\ f -> f { formError = Just errMsg })
                            Right loginReq -> do
                                let seqNo :: Int
                                    seqNo = st.authSessionSeq
                                modify $ \ s -> s
                                    { authState    = AuthUnauthenticated form
                                        { showPassword        = False
                                        , showPasswordConfirm = False
                                        , isSubmitting        = True
                                        , formError           = Nothing
                                        }
                                    , lastError    = Nothing
                                    , statusNotice = Nothing
                                    }
                                io (AuthSubmitted seqNo AuthModeLogin <$> loginUser env.apiClient loginReq)
                    AuthModeRegister
                        | not st.registrationEnabled ->
                            updateAuthFormField $ \ f -> f
                                { mode                 = AuthModeLogin
                                , passwordConfirmInput = ""
                                , showPassword         = False
                                , showPasswordConfirm  = False
                                , formError            = Nothing
                                }
                        | otherwise ->
                            case validateRegisterForm env.messages form of
                            Left errMsg ->
                                updateAuthFormField (\ f -> f { formError = Just errMsg })
                            Right regReq -> do
                                let seqNo :: Int
                                    seqNo = st.authSessionSeq
                                modify $ \ s -> s
                                    { authState    = AuthUnauthenticated form
                                        { showPassword        = False
                                        , showPasswordConfirm = False
                                        , isSubmitting        = True
                                        , formError           = Nothing
                                        }
                                    , lastError    = Nothing
                                    , statusNotice = Nothing
                                    }
                                io (AuthSubmitted seqNo AuthModeRegister <$> registerUser env.apiClient regReq)
            _ -> pure ()
    AuthSubmitted seqNo submittedMode eSession -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq) $ do
            modify (applyAuthSubmitted env.messages seqNo submittedMode eSession)
            case eSession of
                Right session -> do
                    when (submittedMode == AuthModeRegister) $ do
                        -- 新規登録直後のユーザーは既存文書を所有しないため、未ログイン時に保持していた
                        -- ディープリンク URL を破棄してルートへ戻し、不要な 404 エラーを防ぐ。
                        modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                        syncBrowserUrl HistoryReplace RouteHome
                    cacheAuthProfileLocally session.user session.sessionExpiresAt
                    io_ (env.offlineStore.broadcastTabEvent (TabAuthStateChanged (Just session.user.id)))
                    loadAuthenticatedWorkspace
                Left _  -> pure ()
    RequestLogout -> do
        st <- get
        case st.authState of
            AuthAuthenticated{}
                | not st.isLoggingOut ->
                    if st.networkStatus == NetworkOffline
                        then modify (\ s -> s { pendingNavigation = Just NavLogout })
                        else
                            let hasLogoutBlockers :: Bool
                                hasLogoutBlockers =
                                    isCurrentDocumentDirty st
                                        || not (Map.null st.pendingSaves)
                                        || not (Map.null st.syncConflicts)
                                        || not (Map.null st.storedDrafts)
                                        || not (Map.null st.orphanedDrafts)
                            in  if hasLogoutBlockers
                                    then modify (\ s -> s { pendingNavigation = Just NavLogout })
                                    else executeLogout
            AuthOfflineCached{}
                | not st.isLoggingOut ->
                    modify (\ s -> s { pendingNavigation = Just NavLogout })
            _ -> pure ()
    LoggedOut seqNo eUnit -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eUnit of
            Right () ->
                finalizeLocalLogout (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
            Left err
                | isUnauthorizedError err || isAuthMismatchError err ->
                    finalizeLocalLogout (currentUserId st) NoticeAutoDismiss env.messages.noticeLoggedOut
                | otherwise ->
                    modify $ \ s -> s
                        { isLoggingOut = False
                        , lastError    = Just (formatApiClientError env.messages err)
                        }
    DocumentsLoaded seqNo reqSeq eDocs ->
        guardAuthResponse seqNo eDocs $ do
            modify (applyDocumentsResult env.messages reqSeq eDocs)
            stAfter <- get
            when (stAfter.isServingOfflineCache && reqSeq == stAfter.listRequestSeq) $
                for_ (currentUserId stAfter) $ \ uid ->
                    let q :: Text
                        q = Txt.strip stAfter.filterState.searchInput
                    in  unless (Txt.null q) $
                            io (OfflineBodySearchFinished seqNo reqSeq <$> env.offlineStore.searchCachedDocumentIds uid q)
    LoadMoreDocuments -> do
        st <- get
        case currentAuthSession st of
            Just _
                | not st.isLoadingDocuments
                    && not st.isLoadingMoreDocuments
                    && not st.isServingOfflineCache
                    && st.networkStatus == NetworkOnline
                    && st.serverListOffset < max 0 (st.totalDocuments - length (filter (isLocalDocumentId . (.id)) st.documentSummaries)) ->
                    case buildListQueryFromFilter st.filterState of
                        Left vErr ->
                            modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                        Right baseQuery ->
                            let effectiveOffset :: Int
                                effectiveOffset = st.serverListOffset
                            in  case mkListOffset effectiveOffset of
                                Left _ -> pure ()
                                Right nextOffset -> do
                                    let authSeq :: Int
                                        authSeq = st.authSessionSeq

                                        nextSeq :: Int
                                        nextSeq = st.listRequestSeq + 1

                                        pageQuery :: DocumentListQuery
                                        pageQuery = baseQuery { offset = nextOffset }
                                    modify $ \ s -> s
                                        { listRequestSeq         = nextSeq
                                        , isLoadingMoreDocuments = True
                                        , lastError              = Nothing
                                        }
                                    withAuthedApi (\ api -> MoreDocumentsLoaded authSeq nextSeq effectiveOffset <$> listDocuments api pageQuery)
            _ -> pure ()
    MoreDocumentsLoaded seqNo reqSeq sentOffset eDocs ->
        guardAuthResponse seqNo eDocs $
            modify (applyMoreDocumentsResult env.messages reqSeq sentOffset eDocs)
    SelectSortOrder nextSort -> do
        st <- get
        when (st.filterState.sortOrder /= nextSort) $ do
            modify (\ s -> s { filterState = s.filterState { sortOrder = nextSort } })
            reloadDocumentsForCurrentFilter
    TagsLoaded seqNo eTags ->
        guardAuthResponse seqNo eTags $
            modify (applyTagsResult eTags)
    FoldersLoaded seqNo fetchedStatus eFolders ->
        guardAuthResponse seqNo eFolders $ do
            st <- get
            when (fetchedStatus == st.filterState.status) $
                modify (applyFoldersResult eFolders)
    RequestStatusFilter nextStatus -> do
        st <- get
        if isNothing (currentUserProfile st) || st.filterState.status == nextStatus
            then pure ()
            else if isCurrentDocumentDirty st
                then modify (\ s -> s { pendingNavigation = Just (NavSwitchStatus nextStatus) })
                else executeNavigation (NavSwitchStatus nextStatus)
    UpdateListSearchInput txt -> do
        st <- get
        let wasNonEmpty :: Bool
            wasNonEmpty = not (Txt.null (Txt.strip st.filterState.searchInput))

            isNowEmpty :: Bool
            isNowEmpty = Txt.null (Txt.strip txt)
        modify (\ s -> s { filterState = s.filterState { searchInput = txt } })
        when (wasNonEmpty && isNowEmpty) reloadDocumentsForCurrentFilter
    SubmitListSearch ->
        reloadDocumentsForCurrentFilter
    SelectFilterTag mTag -> do
        modify (\ st -> st { filterState = st.filterState { selectedTag = mTag } })
        reloadDocumentsForCurrentFilter
    SelectFilterFolder nextSel -> do
        modify (\ st -> st { filterState = st.filterState { folderSelection = nextSel } })
        reloadDocumentsForCurrentFilter
    ToggleFolderTreeExpand fp ->
        modify (\ st -> st { collapsedFolders = toggleCollapsedFolder fp st.collapsedFolders })
    ToggleIncludeSubfolders inc -> do
        modify (\ st -> st { filterState = setFilterIncludeSubfolders inc st.filterState })
        reloadDocumentsForCurrentFilter
    ClearFilters -> do
        modify $ \ st -> st
            { filterState = (setFilterStatus st.filterState.status defaultFilterState)
                { sortOrder = st.filterState.sortOrder
                }
            , lastError   = Nothing
            }
        reloadDocumentsForCurrentFilter
    TogglePinDocument docId -> do
        st <- get
        case currentUserId st of
            Nothing -> pure ()
            Just uid
                | Set.member docId st.pinningDocIds
                    || fmap fst st.savingDocument == Just docId
                    || st.restoringRevisionDoc == Just docId
                    || isJust st.mutatingDocumentId
                    || st.isBulkTrashMutating
                    || st.syncingDocId == Just docId -> pure ()
                | otherwise ->
                    case resolvePinTargetState docId st of
                        Nothing -> pure ()
                        Just (_, True) -> pure () -- ゴミ箱内文書はピン留め不可
                        Just (currentPinned, False) -> do
                            let nextPinned :: Bool
                                nextPinned = not currentPinned
                            case currentAuthSession st of
                                Just session
                                    | st.networkStatus == NetworkOnline && not (isLocalDocumentId docId) -> do
                                        modify $ \ s -> s
                                            { pinningDocIds = Set.insert docId s.pinningDocIds
                                            , lastError     = Nothing
                                            }
                                        withAuthedApi (\ api -> DocumentPinToggled st.authSessionSeq docId nextPinned <$> setDocumentPinned api session.csrfToken docId nextPinned)
                                _ ->
                                    applyOfflinePinToggle uid docId nextPinned
    DocumentPinToggled seqNo docId nextPinned eSummary ->
        guardAuthResponse seqNo eSummary $ do
            stBefore <- get
            case eSummary of
                Right updatedSummary -> do
                    modify (applyDocumentPinned env.messages docId (Right updatedSummary))
                    stAfter <- get
                    for_ (currentUserId stAfter) $ \ uid -> do
                        io_ (env.offlineStore.broadcastTabEvent (TabDocPinned uid docId updatedSummary.isPinned))
                        case Map.lookup docId stAfter.cachedDocuments of
                            Just cd ->
                                io_ $ do
                                    now <- env.getCurrentUtcTime
                                    _ <- env.offlineStore.putCachedDocument (CachedDocument cd.ownerId cd.document now)
                                    pure ()
                            Nothing
                                | Map.member docId stAfter.cachedDocSummaries ->
                                    io_ $ do
                                        eDisk <- env.offlineStore.getCachedDocument uid docId
                                        case eDisk of
                                            Right (Just diskCd) | diskCd.ownerId == uid -> do
                                                now <- env.getCurrentUtcTime
                                                _ <- env.offlineStore.putCachedDocument
                                                    (CachedDocument uid (setDocPinned updatedSummary.isPinned diskCd.document) now)
                                                pure ()
                                            _ -> pure ()
                                | otherwise -> pure ()
                        for_ (Map.lookup docId stAfter.pendingSaves) $ \ ps ->
                            io_ $ do
                                eWrite <- env.offlineStore.putPendingSave ps
                                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated uid))
                Left err | isNetworkError err, Just uid <- currentUserId stBefore -> do
                    modify $ \ s -> s
                        { pinningDocIds = Set.delete docId s.pinningDocIds
                        , networkStatus = NetworkOffline
                        }
                    applyOfflinePinToggle uid docId nextPinned
                Left err ->
                    modify (applyDocumentPinned env.messages docId (Left err))
    OfflinePinSourceLoaded seqNo docId nextPinned eCached -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ do
            modify (\ s -> s { pinningDocIds = Set.delete docId s.pinningDocIds })
            case (currentUserId st, eCached) of
                (Just uid, Right (Just cd))
                    | cd.ownerId == uid && not (isTrashed cd.document) ->
                        persistOfflinePinToggle uid cd.document nextPinned
                _ ->
                    modify (\ s -> s { lastError = Just env.messages.organizeUi.errOfflinePinNotCached })
    DuplicateDocument docId -> do
        st <- get
        if isNothing (currentUserProfile st)
            || st.isCreatingDocument
            || st.isImportingDocument
            || isJust st.duplicatingDocId
            || isJust st.savingDocument
            || isJust st.restoringRevisionDoc
            || isJust st.mutatingDocumentId
            || st.isBulkTrashMutating
            then pure ()
            else case resolvePinTargetState docId st of
                Just (_, True) -> pure () -- ゴミ箱内文書は複製不可
                _ ->
                    if isCurrentDocumentDirty st
                        then modify (\ s -> s { pendingNavigation = Just (NavDuplicateDocument docId) })
                        else executeNavigation (NavDuplicateDocument docId)
    DuplicateSourceLoaded seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            when (st.duplicatingDocId == Just docId) $ case (currentAuthSession st, eDoc) of
                (Just session, Right sourceDoc) | not (isTrashed sourceDoc) ->
                    let effectiveSource :: Document
                        effectiveSource = case Map.lookup docId st.pendingSaves of
                            Just ps | Just ps.ownerId == currentUserId st -> overlayPendingSaveOnDocument ps sourceDoc
                            _                                             -> sourceDoc
                    in  case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix effectiveSource of
                        Left vErr ->
                            modify $ \ s -> s
                                { duplicatingDocId = Nothing
                                , lastError        = Just (formatValidationError env.messages vErr)
                                }
                        Right createReq ->
                            withAuthedApi (\ api -> DocumentDuplicated seqNo <$> createDocument api session.csrfToken createReq)
                (_, Right _) ->
                    modify (\ s -> s { duplicatingDocId = Nothing })
                (_, Left err)
                    | isNetworkError err, Just uid <- currentUserId st -> do
                        modify (\ s -> s { networkStatus = NetworkOffline })
                        duplicateDocumentOffline uid docId
                    | otherwise ->
                        modify $ \ s -> s
                            { duplicatingDocId = Nothing
                            , lastError        = Just (formatApiClientError env.messages err)
                            }
    DocumentDuplicated seqNo eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            case eDoc of
                Right doc -> do
                    let shouldReloadList :: Bool
                        shouldReloadList = stBefore.filterState.status == StatusTrashed
                    modify $ \ s ->
                        let base :: ClientState
                            base = (applyDocumentCreated env.messages (Right doc) s)
                                { duplicatingDocId             = Nothing
                                , pendingListReloadAfterCreate = False
                                , pendingDeepLinkDocId         = Nothing
                                }
                            nextState :: ClientState
                            nextState = if shouldReloadList then base { filterState = defaultFilterState } else base
                        in  setAutoDismissNotice env.messages.organizeUi.noticeDocumentDuplicated nextState
                    syncEditorFromCurrentState False
                    cacheDocumentLocally doc
                    syncBrowserUrl HistoryPush (RouteDocument doc.id)
                    when shouldReloadList reloadDocumentsForCurrentFilter
                    reloadTagsAndFolders
                    for_ (currentUserId stBefore) $ \ uid ->
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                    io_ (env.sendEditorCmd CmdFocus)
                Left err
                    | isNetworkError err, Just uid <- currentUserId stBefore, Just srcId <- stBefore.duplicatingDocId -> do
                        modify (\ s -> s { networkStatus = NetworkOffline })
                        duplicateDocumentOffline uid srcId
                    | otherwise ->
                        modify $ \ s -> s
                            { duplicatingDocId = Nothing
                            , lastError        = Just (formatApiClientError env.messages err)
                            }
    OfflineDuplicateSourceLoaded seqNo docId eCached -> do
        st <- get
        when (seqNo == st.authSessionSeq && st.duplicatingDocId == Just docId) $
            case (currentUserId st, eCached) of
                (Just uid, Right (Just cd))
                    | cd.ownerId == uid && not (isTrashed cd.document) ->
                        let effectiveDoc :: Document
                            effectiveDoc = case Map.lookup docId st.pendingSaves of
                                Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps cd.document
                                _                           -> cd.document
                        in  createLocalDuplicateFromDoc uid effectiveDoc
                _ ->
                    modify $ \ s -> s
                        { duplicatingDocId = Nothing
                        , lastError        = Just env.messages.organizeUi.errOfflineDuplicateNotCached
                        }
    LocalDocumentDuplicated seqNo localDoc pendingItem -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
            let fromTrash :: Bool
                fromTrash = stBefore.filterState.status == StatusTrashed

                cachedRec :: CachedDocument
                cachedRec = CachedDocument
                    { ownerId  = pendingItem.ownerId
                    , document = localDoc
                    , cachedAt = pendingItem.queuedAt
                    }
            modify $ \ s ->
                let base :: ClientState
                    base = setAutoDismissNotice env.messages.organizeUi.noticeDuplicatedOffline $ insertCachedDocWithLru cachedRec $
                        (applyDocumentCreated env.messages (Right localDoc) s)
                            { duplicatingDocId             = Nothing
                            , pendingListReloadAfterCreate = False
                            , pendingDeepLinkDocId         = Nothing
                            , filterState                  = if fromTrash then defaultFilterState else s.filterState
                            , pendingSaves                 = enqueuePendingSave pendingItem s.pendingSaves
                            , pendingOfflineWrites         = s.pendingOfflineWrites + 1
                            }
                    cachedFolderRes :: FolderListResponse
                    cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId base.filterState.status base.cachedDocSummaries
                    withCounts :: ClientState
                    withCounts = base
                        { availableFolders     = cachedFolderRes.folders
                        , folderCountsResponse = cachedFolderRes
                        }
                in  if fromTrash
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                            in  withCounts
                                    { documentSummaries     = activeSummaries
                                    , totalDocuments        = length activeSummaries
                                    , isServingOfflineCache = True
                                    }
                        else withCounts
            io $ do
                eCache <- env.offlineStore.putCachedDocument cachedRec
                eWrite <- env.offlineStore.putPendingSave pendingItem
                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId))
                let combined :: Either Text ()
                    combined = eWrite >> eCache
                pure (OfflineWriteChecked seqNo (Just localDoc.id) combined)
            syncBrowserUrl HistoryPush (RouteDocument localDoc.id)
            syncEditorFromCurrentState False
            io_ (env.sendEditorCmd CmdFocus)
    RequestOpenDocument docId -> do
        st <- get
        if isNothing (currentUserProfile st)
            then pure ()
            else if fmap (.id) st.selectedDocument == Just docId
                then do
                    modify $ \ s -> s
                        { openingDocumentId    = Nothing
                        , pendingDeepLinkDocId = Nothing
                        , mobilePane           = PaneEditor
                        , lastError            = Nothing
                        }
                    syncBrowserUrl HistoryPush (RouteDocument docId)
                    -- オフライン時はローカル保持中の文書を待ち時間なく即座に表示したまま完了し、
                    -- オンラインかつ未編集時のみバックグラウンドでサーバ最新版へ非破壊リフレッシュする。
                    refreshSelectedDocumentIfClean
                else if isCurrentDocumentDirty st
                    then modify (\ s -> s { pendingNavigation = Just (NavOpenDocument docId) })
                    else executeNavigation (NavOpenDocument docId)
    SelectedDocumentRefreshed seqNo refreshSeq docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            case st.selectedDocument of
                Just curDoc
                    | refreshSeq == st.selectedRefreshSeq
                        && curDoc.id == docId
                        && isNothing st.openingDocumentId ->
                        let hasLocalPending :: Bool
                            hasLocalPending = Map.member docId st.pendingSaves

                            isBusyOrDirty :: Bool
                            isBusyOrDirty =
                                isCurrentDocumentDirty st
                                    || isDraftDirty curDoc st.draft
                                    || st.hasPendingEditorBody
                                    || isJust st.savingDocument
                                    || isJust st.mutatingDocumentId
                                    || isJust st.restoringRevisionDoc
                                    || isJust st.conflictMerge
                                    || st.syncingDocId == Just docId
                                    || hasLocalPending
                        in  case eDoc of
                                Right doc -> do
                                    unless hasLocalPending (cacheDocumentLocally doc)
                                    unless isBusyOrDirty $ do
                                        let bodyChanged :: Bool
                                            bodyChanged =
                                                curDoc.body /= doc.body || st.draft.body /= doc.body

                                            editorConfigChanged :: Bool
                                            editorConfigChanged =
                                                curDoc.deletedAt /= doc.deletedAt
                                                    || curDoc.format /= doc.format

                                            metaChanged :: Bool
                                            metaChanged =
                                                curDoc.title /= doc.title
                                                    || curDoc.folder /= doc.folder
                                                    || curDoc.tags /= doc.tags
                                                    || curDoc.isPinned /= doc.isPinned
                                                    || curDoc.revision /= doc.revision
                                                    || curDoc.updatedAt /= doc.updatedAt

                                            docChanged :: Bool
                                            docChanged = bodyChanged || editorConfigChanged || metaChanged

                                            reconcileRes :: DraftReconcileResult
                                            reconcileRes = reconcileDocumentWithDraft doc (Map.lookup doc.id st.storedDrafts)

                                            clearCacheNotice :: Maybe StatusNotice -> Maybe StatusNotice
                                            clearCacheNotice mNotice = case mNotice of
                                                Just n | n.message == env.messages.noticeOpenedFromCache -> Nothing
                                                _                                                        -> mNotice
                                        if not docChanged && reconcileRes == NoLocalDraft
                                            then modify $ \ s -> s
                                                { connectionStatus = ConnOnline
                                                , networkStatus    = NetworkOnline
                                                , statusNotice     = clearCacheNotice s.statusNotice
                                                }
                                            else do
                                                modify $ \ s ->
                                                    let summary :: DocumentSummary
                                                        summary = toDocumentSummary doc

                                                        presentInList :: Bool
                                                        presentInList = any (\ item -> item.id == doc.id) s.documentSummaries

                                                        nextSummaries :: [DocumentSummary]
                                                        nextSummaries
                                                            | not presentInList = s.documentSummaries
                                                            | matchesDocumentStatus s.filterState.status doc.deletedAt =
                                                                sortDocumentSummaries s.filterState.sortOrder
                                                                    (summary : filter (\ item -> item.id /= doc.id) s.documentSummaries)
                                                            | otherwise =
                                                                filter (\ item -> item.id /= doc.id) s.documentSummaries

                                                        removedCount :: Int
                                                        removedCount = max 0 (length s.documentSummaries - length nextSummaries)

                                                        nextTotal :: Int
                                                        nextTotal = max 0 (s.totalDocuments - removedCount)

                                                        nextOffset :: Int
                                                        nextOffset = max 0 (s.serverListOffset - removedCount)

                                                        nextHistory :: RevisionHistoryState
                                                        nextHistory =
                                                            if s.revisionHistory.isHistoryOpen
                                                                then s.revisionHistory
                                                                else resetRevisionHistory s.revisionHistory
                                                    in  case reconcileRes of
                                                            RestoreLocalDraft sd ->
                                                                let restoredDraft :: EditorDraft
                                                                    restoredDraft = editorDraftFromStored sd
                                                                in  setAutoDismissNotice env.messages.noticeDraftRestored $ syncAllDirtyFlags s
                                                                        { selectedDocument   = Just doc
                                                                        , draft              = restoredDraft
                                                                        , documentSummaries  = nextSummaries
                                                                        , totalDocuments     = nextTotal
                                                                        , serverListOffset   = nextOffset
                                                                        , draftSyncState     = DraftSyncSaved sd.savedAt
                                                                        , restoredDraftDocId = Just doc.id
                                                                        , staleDraftPrompt   = Nothing
                                                                        , editorStats        = computeTextStats (toText restoredDraft.body)
                                                                        , editorViewMode     = normalizeViewMode restoredDraft.format s.editorViewMode
                                                                        , editorSyncVersion  = s.editorSyncVersion + 1
                                                                        , canUndo            = False
                                                                        , canRedo            = False
                                                                        , revisionHistory    = nextHistory
                                                                        , connectionStatus   = ConnOnline
                                                                        , networkStatus      = NetworkOnline
                                                                        }
                                                            _ ->
                                                                let nextStoredDrafts :: Map DocumentId StoredDraft
                                                                    nextStoredDrafts = case reconcileRes of
                                                                        RedundantLocalDraft -> Map.delete doc.id s.storedDrafts
                                                                        _                   -> s.storedDrafts

                                                                    nextStalePrompt :: Maybe StoredDraft
                                                                    nextStalePrompt = case reconcileRes of
                                                                        PromptStaleLocalDraft sd -> Just sd
                                                                        _                        -> Nothing
                                                                in  clearDirtyFlags s
                                                                        { selectedDocument  = Just doc
                                                                        , draft             = draftFromDocument doc
                                                                        , documentSummaries = nextSummaries
                                                                        , totalDocuments    = nextTotal
                                                                        , serverListOffset  = nextOffset
                                                                        , storedDrafts      = nextStoredDrafts
                                                                        , staleDraftPrompt  = nextStalePrompt
                                                                        , editorStats       =
                                                                            if bodyChanged
                                                                                then computeTextStats (toText doc.body)
                                                                                else s.editorStats
                                                                        , editorViewMode    = normalizeViewMode doc.format s.editorViewMode
                                                                        , editorSyncVersion =
                                                                            if bodyChanged || editorConfigChanged
                                                                                then s.editorSyncVersion + 1
                                                                                else s.editorSyncVersion
                                                                        , canUndo           = not bodyChanged && s.canUndo
                                                                        , canRedo           = not bodyChanged && s.canRedo
                                                                        , revisionHistory   = nextHistory
                                                                        , connectionStatus  = ConnOnline
                                                                        , networkStatus     = NetworkOnline
                                                                        , statusNotice      = clearCacheNotice s.statusNotice
                                                                        }
                                                case reconcileRes of
                                                    RestoreLocalDraft{} ->
                                                        syncEditorFromCurrentState True
                                                    RedundantLocalDraft -> do
                                                        for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                                                        when (bodyChanged || editorConfigChanged) $
                                                            syncEditorFromCurrentState bodyChanged
                                                    _ ->
                                                        when (bodyChanged || editorConfigChanged) $
                                                            syncEditorFromCurrentState bodyChanged
                                                stAfter <- get
                                                when (docChanged && stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                                                    loadRevisionListForDocument doc.id False
                                Left err
                                    | isNotFoundError err && not isBusyOrDirty -> do
                                        let mOrphanDraft :: Maybe StoredDraft
                                            mOrphanDraft = Map.lookup docId st.storedDrafts
                                        modify $ \ s ->
                                            let remaining :: [DocumentSummary]
                                                remaining = filter (\ item -> item.id /= docId) s.documentSummaries

                                                removedCount :: Int
                                                removedCount = max 0 (length s.documentSummaries - length remaining)
                                            in  (clearSelectedDocumentState s)
                                                    { documentSummaries  = remaining
                                                    , totalDocuments     = max 0 (s.totalDocuments - removedCount)
                                                    , serverListOffset   = max 0 (s.serverListOffset - removedCount)
                                                    , cachedDocuments    = Map.delete docId s.cachedDocuments
                                                    , cachedDocSummaries = Map.delete docId s.cachedDocSummaries
                                                    , recentDocIds       = removeMruItem docId s.recentDocIds
                                                    , storedDrafts       = case mOrphanDraft of
                                                        Just _  -> s.storedDrafts
                                                        Nothing -> Map.delete docId s.storedDrafts
                                                    , orphanedDrafts     = case mOrphanDraft of
                                                        Just sd -> Map.insert docId sd s.orphanedDrafts
                                                        Nothing -> s.orphanedDrafts
                                                    , mobilePane         = PaneList
                                                    , statusNotice       = Nothing
                                                    , lastError          = Just (formatApiClientError env.messages err)
                                                    }
                                        io_ $
                                            for_ (currentUserId st) $ \ uid -> do
                                                env.offlineStore.deleteCachedDocument uid docId
                                                when (isNothing mOrphanDraft) (env.draftStorage.deleteStoredDraft uid docId)
                                        resetEditorForDocumentLeave
                                        syncBrowserUrl HistoryReplace RouteHome
                                    | otherwise ->
                                        -- ネットワーク一時断等の場合は、すでに開いているローカル保持版を維持する。
                                        pure ()
                _ -> pure ()
    DocumentLoaded seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            let isCurrentOpen :: Bool
                isCurrentOpen = stBefore.openingDocumentId == Just docId

                mHistoryMode :: Maybe HistoryMode
                mHistoryMode = stBefore.openingHistoryMode

                wasDeepLink :: Bool
                wasDeepLink = stBefore.openingFromDeepLink
            case eDoc of
                Right serverDoc -> do
                    let mPending :: Maybe PendingSyncSave
                        mPending = Map.lookup docId stBefore.pendingSaves

                        doc :: Document
                        doc = maybe serverDoc (`applyPendingSaveToDocument` serverDoc) mPending

                        shouldCleanRedundant :: Bool
                        shouldCleanRedundant =
                            isCurrentOpen
                                && reconcileDocumentWithDraft doc (Map.lookup doc.id stBefore.storedDrafts) == RedundantLocalDraft
                    modify $ \ s ->
                        (applyDocumentLoaded env.messages docId (Right doc) s)
                            { connectionStatus = ConnOnline
                            , networkStatus    = NetworkOnline
                            }
                    when (isNothing mPending) (cacheDocumentLocally doc)
                    when shouldCleanRedundant $
                        for_ (currentUserId stBefore) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid docId))
                    when isCurrentOpen $
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument doc.id))
                    if isCurrentOpen
                        then syncEditorForOpen False
                        else syncEditorFromCurrentState False
                Left err
                    | isNetworkError err, isCurrentOpen, Just uid <- currentUserId stBefore, Just cached <- Map.lookup docId stBefore.cachedDocuments, cached.ownerId == uid -> do
                        let wasAutoOpen :: Bool
                            wasAutoOpen = stBefore.autoOpeningDraftId == Just docId

                            effectiveDoc :: Document
                            effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup docId stBefore.pendingSaves)
                        modify $ \ s ->
                            let opened :: ClientState
                                opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) (touchCachedDoc docId s)
                            in  if wasAutoOpen
                                    then opened
                                    else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument effectiveDoc.id))
                        syncEditorForOpen False
                    | isNetworkError err
                        , isCurrentOpen
                        , Just uid <- currentUserId stBefore
                        , Map.member docId stBefore.cachedDocSummaries || Map.member docId stBefore.pendingSaves ->
                        let wasAutoOpen :: Bool
                            wasAutoOpen = stBefore.autoOpeningDraftId == Just docId
                        in  io (CachedDocumentLoaded seqNo docId wasAutoOpen (Just err) <$> env.offlineStore.getCachedDocument uid docId)
                    | otherwise -> do
                        modify (applyDocumentLoaded env.messages docId (Left err))
                        if isCurrentOpen && wasDeepLink
                            then reconcileFailedDeepLinkRoute
                            else syncEditorFromCurrentState False
    RequestCreateDocument -> do
        st <- get
        if isNothing (currentUserProfile st) || st.isCreatingDocument || st.isImportingDocument || isJust st.duplicatingDocId
            then pure ()
            else if isCurrentDocumentDirty st
                then modify (\ s -> s { pendingNavigation = Just NavCreateDocument })
                else executeNavigation NavCreateDocument
    DocumentCreated seqNo eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            case eDoc of
                Left err | isNetworkError err -> do
                    modify $ \ s -> s
                        { isCreatingDocument           = False
                        , pendingListReloadAfterCreate = False
                        , networkStatus                = NetworkOffline
                        }
                    createLocalOfflineDocument
                _ -> do
                    let shouldReloadList :: Bool
                        shouldReloadList = stBefore.pendingListReloadAfterCreate
                    modify $ \ s ->
                        let base :: ClientState
                            base = (applyDocumentCreated env.messages eDoc s)
                                { pendingListReloadAfterCreate = False
                                }
                        in  case eDoc of
                                Right _ | shouldReloadList -> base { filterState = defaultFilterState }
                                _                          -> base
                    syncEditorFromCurrentState False
                    case eDoc of
                        Right doc -> do
                            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                            cacheDocumentLocally doc
                            syncBrowserUrl HistoryPush (RouteDocument doc.id)
                            when shouldReloadList reloadDocumentsForCurrentFilter
                            reloadTagsAndFolders
                            io_ (env.sendEditorCmd CmdFocus)
                        Left _ -> pure ()
    LocalDocumentCreated seqNo localDoc pendingItem -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
            let fromTrash :: Bool
                fromTrash = stBefore.filterState.status == StatusTrashed

                cachedRec :: CachedDocument
                cachedRec = CachedDocument
                    { ownerId  = pendingItem.ownerId
                    , document = localDoc
                    , cachedAt = pendingItem.queuedAt
                    }
            modify $ \ s ->
                let base :: ClientState
                    base = setAutoDismissNotice env.messages.noticeCreatedOffline $ insertCachedDocWithLru cachedRec $
                        (applyDocumentCreated env.messages (Right localDoc) s)
                            { pendingListReloadAfterCreate = False
                            , pendingDeepLinkDocId         = Nothing
                            , filterState                  = if fromTrash then defaultFilterState else s.filterState
                            , pendingSaves                 = enqueuePendingSave pendingItem s.pendingSaves
                            , pendingOfflineWrites         = s.pendingOfflineWrites + 1
                            }
                    cachedFolderRes :: FolderListResponse
                    cachedFolderRes = collectFolderListFromSummaries pendingItem.ownerId base.filterState.status base.cachedDocSummaries
                    withCounts :: ClientState
                    withCounts = base
                        { availableFolders     = cachedFolderRes.folders
                        , folderCountsResponse = cachedFolderRes
                        }
                in  if fromTrash
                        then
                            let activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState pendingItem.ownerId withCounts
                            in  withCounts
                                    { documentSummaries     = activeSummaries
                                    , totalDocuments        = length activeSummaries
                                    , isServingOfflineCache = True
                                    }
                        else withCounts
            io $ do
                eCache <- env.offlineStore.putCachedDocument cachedRec
                eWrite <- env.offlineStore.putPendingSave pendingItem
                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId))
                let combined :: Either Text ()
                    combined = eWrite >> eCache
                pure (OfflineWriteChecked seqNo (Just localDoc.id) combined)
            syncBrowserUrl HistoryPush (RouteDocument localDoc.id)
            syncEditorFromCurrentState False
            io_ (env.sendEditorCmd CmdFocus)
    ReturnToList -> do
        st <- get
        if isCurrentDocumentDirty st
            then modify (\ s -> s { pendingNavigation = Just NavReturnToList })
            else do
                flushSelectedCursorPosition
                modify (\ s -> s { mobilePane = PaneList, exportModalOpen = False, commandPaletteOpen = False, pendingDeepLinkDocId = Nothing })
                syncBrowserUrl HistoryPush RouteHome
    ConfirmDiscardNavigation -> do
        st <- get
        case st.pendingNavigation of
            Just NavImportDocument -> do
                -- インポートはファイルピッカーでキャンセルされ得るため、この時点ではドラフトと
                -- Undo 履歴を破棄せず、実際にインポートが成功して新規文書へ切り替わるときに破棄する。
                let mDiscardDocId :: Maybe DocumentId
                    mDiscardDocId = fmap (.id) st.selectedDocument
                modify $ \ s -> s
                    { pendingNavigation         = Nothing
                    , pendingNavAfterSave       = Nothing
                    , pendingImportDiscardDocId = mDiscardDocId
                    }
                executeNavigation NavImportDocument
            Just NavLogout
                | isOfflineLogoutContext st ->
                    finalizeLocalLogout (currentUserId st) NoticeSticky env.messages.noticeOfflineLocalLoggedOut
            mNav -> do
                let mDiscardDocId :: Maybe DocumentId
                    mDiscardDocId = fmap (.id) st.selectedDocument

                    shouldRevertDraft :: Bool
                    shouldRevertDraft = case mNav of
                        Just NavRecoverOrphanedDraft{} -> True
                        Just NavApplyConflictLocal{}   -> True
                        Just NavRecoverConflictAsNew{} -> True
                        Just NavLogout                 -> True
                        Just NavPopStateRoute{}        -> True
                        _                              -> False
                modify $ \ s ->
                    let base :: ClientState
                        base = s
                            { pendingNavigation         = Nothing
                            , pendingNavAfterSave       = Nothing
                            , pendingImportDiscardDocId = Nothing
                            , storedDrafts              = maybe s.storedDrafts (`Map.delete` s.storedDrafts) mDiscardDocId
                            , draftSyncState            = DraftSyncIdle
                            , restoredDraftDocId        = Nothing
                            , staleDraftPrompt          = Nothing
                            }
                    in  if shouldRevertDraft
                            then
                                let resetDraft :: EditorDraft
                                    resetDraft = maybe emptyEditorDraft draftFromDocument s.selectedDocument
                                in  clearDirtyFlags base
                                        { draft             = resetDraft
                                        , editorSyncVersion = s.editorSyncVersion + 1
                                        , editorStats       = computeTextStats (toText resetDraft.body)
                                        , canUndo           = False
                                        , canRedo           = False
                                        }
                            else base
                for_ (currentUserId st) $ \ uid ->
                    for_ mDiscardDocId (io_ . env.draftStorage.deleteStoredDraft uid)
                when shouldRevertDraft (syncEditorFromCurrentState True)
                for_ mNav executeNavigation
    CancelPendingNavigation ->
        modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing })
    ConfirmSaveAndNavigate -> do
        st <- get
        case st.pendingNavigation of
            Nothing -> pure ()
            Just NavLogout
                | isOfflineLogoutContext st -> pure ()
            Just nav ->
                case st.selectedDocument of
                    Just doc
                        | isCurrentDocumentDirty st || isDraftDirty doc st.draft ->
                            if not (isTrashed doc)
                                && isNothing st.savingDocument
                                && isNothing st.restoringRevisionDoc
                                && isNothing st.conflictMerge
                                && st.syncingDocId /= Just doc.id
                                then do
                                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Just (doc.id, nav), pendingImportDiscardDocId = Nothing })
                                    triggerSaveCurrentDocument
                                else
                                    modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingImportDiscardDocId = Nothing })
                    _ -> do
                        modify (\ s -> s { pendingNavigation = Nothing, pendingNavAfterSave = Nothing, pendingImportDiscardDocId = Nothing })
                        executeNavigation nav
    UpdateDraftTitle txt -> do
        modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
            { draft = setDraftTitle txt st.draft
            }
        syncLocalDraftMetaForCurrentState
    UpdateDraftFormat nextFmt -> do
        modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
            { draft          = setDraftFormat nextFmt st.draft
            , editorViewMode = normalizeViewMode nextFmt st.editorViewMode
            }
        syncLocalDraftMetaForCurrentState
        syncEditorFromCurrentState False
    UpdateDraftFolder txt -> do
        modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
            { draft = setDraftFolder txt st.draft
            }
        syncLocalDraftMetaForCurrentState
    SelectDraftFolderSuggestion fp -> do
        stBefore <- get
        case stBefore.selectedDocument of
            Just doc | not (isTrashed doc) -> do
                let nextFolder :: Text
                    nextFolder = applyFolderSuggestion stBefore.draft.folderInput fp
                modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
                    { draft = setDraftFolder nextFolder st.draft
                    }
                syncLocalDraftMetaForCurrentState
            _ -> pure ()
    UpdateDraftTags txt -> do
        modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
            { draft = setDraftTags txt st.draft
            }
        syncLocalDraftMetaForCurrentState
    ToggleDraftTagSuggestion tg -> do
        stBefore <- get
        case stBefore.selectedDocument of
            Just doc | not (isTrashed doc) -> do
                let nextTags :: Text
                    nextTags = applyTagSuggestion stBefore.availableTags stBefore.draft.tagsInput tg
                modify $ \ st -> clearAutoDismissNotice $ syncMetaDirtyFlag st
                    { draft = setDraftTags nextTags st.draft
                    }
                syncLocalDraftMetaForCurrentState
            _ -> pure ()
    ToggleMetadataPanel ->
        modify (\ st -> st { metadataPanelOpen = not st.metadataPanelOpen, headerMenuOpen = False, toolbarMenuOpen = False })
    SetEditorViewMode mode -> do
        stBefore <- get
        let requestedMode :: EditorViewMode
            requestedMode =
                if stBefore.isNarrowViewport && mode == ModeSplit
                    then ModeEdit
                    else mode
            nextMode :: EditorViewMode
            nextMode = normalizeViewMode stBefore.draft.format requestedMode
            shouldCloseSearch :: Bool
            shouldCloseSearch = nextMode == ModePreview && stBefore.searchPanel.isOpen
        modify $ \ st -> st
            { editorViewMode  = nextMode
            , searchPanel     = if shouldCloseSearch then st.searchPanel { isOpen = False } else st.searchPanel
            , headerMenuOpen  = False
            , toolbarMenuOpen = False
            }
        when shouldCloseSearch (io_ (env.sendEditorCmd CmdClearSearch))
    SaveCurrentDocument ->
        triggerSaveCurrentDocument
    DocumentSaved seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            case eDoc of
                Right doc -> do
                    let idChanged :: Bool
                        idChanged = docId /= doc.id

                        -- Idempotency-Key 付き POST が他タブ／前回作成済みの異なる内容の既存文書を返した場合、
                        -- ユーザーの最新ドラフトを旧版で無言上書きしないよう昇格のみ行いドラフトを保護する。
                        idempotencyReplayMismatch :: Bool
                        idempotencyReplayMismatch =
                            idChanged && isLocalDocumentId docId && case stBefore.savingDocument of
                                Just (inFlightId, sentDraft)
                                    | inFlightId == docId -> case validateEditorDraft sentDraft of
                                        Right req ->
                                            req.title /= doc.title
                                                || req.body /= doc.body
                                                || req.format /= doc.format
                                                || req.folder /= doc.folder
                                                || req.tags /= doc.tags
                                        Left _ -> False
                                _ -> False
                    if idempotencyReplayMismatch
                        then do
                            let wasSelectedBefore :: Bool
                                wasSelectedBefore =
                                    fmap (.id) stBefore.selectedDocument == Just docId
                                        || fmap (.id) stBefore.selectedDocument == Just doc.id
                            modify $ \ s ->
                                let hadLocal :: Bool
                                    hadLocal = any (\ item -> item.id == docId) s.documentSummaries

                                    hadServer :: Bool
                                    hadServer = any (\ item -> item.id == doc.id) s.documentSummaries

                                    isSameSelected :: Bool
                                    isSameSelected =
                                        fmap (.id) s.selectedDocument == Just docId
                                            || fmap (.id) s.selectedDocument == Just doc.id

                                    nextSummaries :: [DocumentSummary]
                                    nextSummaries = case s.filterState.status of
                                        StatusTrashed -> filter (\ item -> item.id /= docId) s.documentSummaries
                                        _ ->
                                            if hadLocal || hadServer
                                                then sortDocumentSummaries s.filterState.sortOrder
                                                    (toDocumentSummary doc : filter (\ item -> item.id /= docId && item.id /= doc.id) s.documentSummaries)
                                                else s.documentSummaries

                                    nextTotal :: Int
                                    nextTotal = case s.filterState.status of
                                        StatusTrashed
                                            | hadLocal -> max 0 (s.totalDocuments - 1)
                                            | otherwise -> s.totalDocuments
                                        _
                                            | hadLocal && hadServer -> max 0 (s.totalDocuments - 1)
                                            | otherwise -> s.totalDocuments

                                    nextStoredDrafts :: Map DocumentId StoredDraft
                                    nextStoredDrafts =
                                        let withoutOld :: Map DocumentId StoredDraft
                                            withoutOld = Map.delete docId s.storedDrafts
                                        in  if isSameSelected
                                                then withoutOld
                                                else case Map.lookup docId s.storedDrafts of
                                                    Just oldSd ->
                                                        let migrated :: StoredDraft
                                                            migrated = StoredDraft
                                                                { docId         = doc.id
                                                                , ownerId       = oldSd.ownerId
                                                                , titleInput    = oldSd.titleInput
                                                                , body          = oldSd.body
                                                                , format        = oldSd.format
                                                                , folderInput   = oldSd.folderInput
                                                                , tagsInput     = oldSd.tagsInput
                                                                , baseUpdatedAt = doc.updatedAt
                                                                , savedAt       = oldSd.savedAt
                                                                }
                                                        in  Map.insert doc.id migrated withoutOld
                                                    Nothing -> withoutOld

                                    nextS :: ClientState
                                    nextS = s
                                        { savingDocument           = Nothing
                                        , savingBaseDocument       = Nothing
                                        , documentSummaries        = nextSummaries
                                        , totalDocuments           = nextTotal
                                        , selectedDocument         = if isSameSelected then Just doc else s.selectedDocument
                                        , openingDocumentId        = if s.openingDocumentId == Just docId then Just doc.id else s.openingDocumentId
                                        , pendingDeepLinkDocId     = if s.pendingDeepLinkDocId == Just docId then Just doc.id else s.pendingDeepLinkDocId
                                        , restoredDraftDocId       = if s.restoredDraftDocId == Just docId then Just doc.id else s.restoredDraftDocId
                                        , confirmSoftDelete        = if s.confirmSoftDelete == Just docId then Nothing else s.confirmSoftDelete
                                        , confirmPermanentDelete   = if s.confirmPermanentDelete == Just docId then Nothing else s.confirmPermanentDelete
                                        , storedDrafts             = nextStoredDrafts
                                        , cursorPositions          = maybe s.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id s.cursorPositions) (currentUserId s)
                                        , dirtyCursorDocIds        =
                                            if idChanged && (Set.member docId s.dirtyCursorDocIds || Map.member docId s.cursorPositions)
                                                then Set.insert doc.id (Set.delete docId s.dirtyCursorDocIds)
                                                else s.dirtyCursorDocIds
                                        , cursorTouchedInSession   =
                                            if idChanged
                                                then renameDocIdInSet docId doc.id s.cursorTouchedInSession
                                                else s.cursorTouchedInSession
                                        , cursorNeedsStamp         =
                                            if idChanged
                                                then renameDocIdInSet docId doc.id s.cursorNeedsStamp
                                                else s.cursorNeedsStamp
                                        , writingGoals             = renameWritingGoalInMap docId doc.id s.writingGoals
                                        , recentDocIds             = renameMruItem docId doc.id s.recentDocIds
                                        , pendingSaves             = Map.delete docId (Map.delete doc.id s.pendingSaves)
                                        , cachedDocuments          = Map.delete docId s.cachedDocuments
                                        , cachedDocSummaries       = Map.delete docId s.cachedDocSummaries
                                        , syncConflicts            = Map.delete docId (Map.delete doc.id s.syncConflicts)
                                        , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id s.failedOfflineWriteDocIds)
                                        , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id s.pendingSaveRollbacks)
                                        , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id s.conflictWriteRollbacks)
                                        , pendingNavAfterSave      = Nothing
                                        }
                                        & setStickyNotice env.messages.noticeOtherTabUpdated
                                in  if isSameSelected
                                        then syncDirtyFlagsKeepPending nextS
                                        else nextS
                            cacheDocumentLocally doc
                            stAfter <- get
                            let mMigratedDraft :: Maybe StoredDraft
                                mMigratedDraft =
                                    if not wasSelectedBefore
                                        then Map.lookup doc.id stAfter.storedDrafts
                                        else Nothing
                            io_ $ do
                                for_ (currentUserId stAfter) $ \ uid -> do
                                    env.offlineStore.deletePendingSave uid docId
                                    env.offlineStore.deletePendingSave uid doc.id
                                    env.offlineStore.deleteCachedDocument uid docId
                                    env.offlineStore.deleteSyncConflict uid docId
                                    env.offlineStore.deleteSyncConflict uid doc.id
                                    env.draftStorage.deleteStoredDraft uid docId
                                    env.offlineStore.renameCursorPosition uid docId doc.id
                                for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                                when (fmap (.id) stBefore.selectedDocument == Just docId) $
                                    env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id))
                            when (Map.member docId stBefore.writingGoals && docId /= doc.id) $ do
                                modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                                persistCurrentUserPrefs
                            when (fmap (.id) stAfter.selectedDocument == Just doc.id && isShowingDocumentUrl stAfter) $
                                syncBrowserUrl HistoryReplace (RouteDocument doc.id)
                            when wasSelectedBefore syncLocalDraftForCurrentState
                        else do
                            modify $ \ s ->
                                let base :: ClientState
                                    base = applyDocumentSaved env.messages docId (Right doc) s
                                in  base
                                        { pendingSaves             = Map.delete docId (Map.delete doc.id base.pendingSaves)
                                        , cursorPositions          =
                                            if idChanged
                                                then maybe base.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id base.cursorPositions) (currentUserId base)
                                                else base.cursorPositions
                                        , dirtyCursorDocIds        =
                                            if idChanged && (Set.member docId base.dirtyCursorDocIds || Map.member docId base.cursorPositions)
                                                then Set.insert doc.id (Set.delete docId base.dirtyCursorDocIds)
                                                else base.dirtyCursorDocIds
                                        , cursorTouchedInSession   =
                                            if idChanged
                                                then renameDocIdInSet docId doc.id base.cursorTouchedInSession
                                                else base.cursorTouchedInSession
                                        , cursorNeedsStamp         =
                                            if idChanged
                                                then renameDocIdInSet docId doc.id base.cursorNeedsStamp
                                                else base.cursorNeedsStamp
                                        , writingGoals             =
                                            if idChanged
                                                then renameWritingGoalInMap docId doc.id base.writingGoals
                                                else base.writingGoals
                                        , recentDocIds             =
                                            if idChanged
                                                then renameMruItem docId doc.id base.recentDocIds
                                                else base.recentDocIds
                                        , cachedDocuments          = if idChanged then Map.delete docId base.cachedDocuments else base.cachedDocuments
                                        , cachedDocSummaries       = if idChanged then Map.delete docId base.cachedDocSummaries else base.cachedDocSummaries
                                        , syncConflicts            = Map.delete docId (Map.delete doc.id base.syncConflicts)
                                        , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id base.failedOfflineWriteDocIds)
                                        , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id base.pendingSaveRollbacks)
                                        , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id base.conflictWriteRollbacks)
                                        , openingDocumentId        =
                                            if idChanged && base.openingDocumentId == Just docId
                                                then Just doc.id
                                                else base.openingDocumentId
                                        , pendingDeepLinkDocId     =
                                            if idChanged && base.pendingDeepLinkDocId == Just docId
                                                then Just doc.id
                                                else base.pendingDeepLinkDocId
                                        }
                            cacheDocumentLocally doc
                            stAfter <- get
                            let mMigratedDraft :: Maybe StoredDraft
                                mMigratedDraft =
                                    if idChanged && fmap (.id) stAfter.selectedDocument /= Just doc.id
                                        then Map.lookup doc.id stAfter.storedDrafts
                                        else Nothing
                            io_ $ do
                                for_ (currentUserId stAfter) $ \ uid -> do
                                    env.offlineStore.deletePendingSave uid docId
                                    env.offlineStore.deleteSyncConflict uid docId
                                    when idChanged $ do
                                        env.offlineStore.deleteCachedDocument uid docId
                                        env.offlineStore.deletePendingSave uid doc.id
                                        env.offlineStore.deleteSyncConflict uid doc.id
                                        env.draftStorage.deleteStoredDraft uid docId
                                        env.offlineStore.renameCursorPosition uid docId doc.id
                                for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                            when (idChanged && Map.member docId stBefore.writingGoals) $ do
                                modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                                persistCurrentUserPrefs
                            if fmap (.id) stAfter.selectedDocument == Just doc.id
                                then do
                                    when idChanged $ do
                                        io_ (env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id)))
                                        when (isShowingDocumentUrl stAfter) $
                                            syncBrowserUrl HistoryReplace (RouteDocument doc.id)
                                    if isDraftDirty doc stAfter.draft
                                        then syncLocalDraftForCurrentState
                                        else for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                                else when (isNothing mMigratedDraft) $
                                    for_ (currentUserId stAfter) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
                            for_ (currentUserId stAfter) $ \ uid ->
                                io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                            when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                                loadRevisionListForDocument doc.id False
                            reloadTagsAndFolders
                            flushDirtyCursorsToServer
                            case (stBefore.savingDocument, stBefore.pendingNavAfterSave) of
                                (Just (inFlightId, _), Just (navDocId, nav))
                                    | inFlightId == docId && navDocId == docId -> do
                                        modify (\ s -> s { pendingNavAfterSave = Nothing })
                                        unless (isCurrentDocumentDirty stAfter) $ case nav of
                                            NavImportDocument ->
                                                -- 非同期保存後はブラウザのユーザージェスチャ期限切れで input.click() が
                                                -- ブロックされ得るため、保存完了を通知して再押下を案内する。
                                                modify (setStickyNotice env.messages.noticeSavedRetryImport)
                                            NavDuplicateDocument targetId
                                                | idChanged && targetId == docId ->
                                                    executeNavigation (NavDuplicateDocument doc.id)
                                            _ -> executeNavigation nav
                                (_, Just (navDocId, _))
                                    | navDocId == docId ->
                                        modify (\ s -> s { pendingNavAfterSave = Nothing })
                                _ -> pure ()
                Left err
                    | isNetworkError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                        modify $ \ s -> s
                            { savingDocument     = Nothing
                            , savingBaseDocument = Nothing
                            , networkStatus      = NetworkOffline
                            }
                        queueOfflineDraftSave docId stBefore.savingBaseDocument sentDraft
                    | isConflictError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                        let (conflictKind, reasonText) =
                                if isDocumentInTrashError err
                                    then (ConflictInTrash, env.messages.errSyncInTrashReason)
                                    else (ConflictRevisionMismatch, env.messages.errSyncConflictReason)
                        modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, pendingNavAfterSave = Nothing, lastError = Nothing })
                        stashSaveConflictFromDraft docId stBefore.savingBaseDocument sentDraft conflictKind reasonText
                    | isNotFoundError err, Just (inFlightId, sentDraft) <- stBefore.savingDocument, inFlightId == docId -> do
                        modify (\ s -> s { savingDocument = Nothing, savingBaseDocument = Nothing, pendingNavAfterSave = Nothing, lastError = Nothing })
                        stashSaveConflictFromDraft docId stBefore.savingBaseDocument sentDraft ConflictServerNotFound env.messages.errSyncNotFoundReason
                    | otherwise ->
                        modify (\ s -> (applyDocumentSaved env.messages docId (Left err) s) { pendingNavAfterSave = Nothing })
    EditorUndoClicked ->
        io_ (env.sendEditorCmd CmdUndo)
    EditorRedoClicked ->
        io_ (env.sendEditorCmd CmdRedo)
    EditorEventReceived evt -> case evt of
        EvtSaveShortcut -> do
            st <- get
            when (isEditorPaneVisible st) triggerSaveCurrentDocument
        EvtCursorPositionChanged rawDocId rawOffset rawScroll isImmediate mMovedAt -> do
            st <- get
            -- 選択文書が解放済み (完全削除・ログアウト・別ユーザー切替等) の後に
            -- アンマウント経由で届く遅延イベントによる削除レコード復活やユーザー間漏洩を遮断する。
            case (currentUserId st, st.selectedDocument, mkDocumentId rawDocId) of
                (Just uid, Just curDoc, Right docId) -> do
                    let authSeq :: Int
                        authSeq = st.authSessionSeq

                        clampedOffset :: Int
                        clampedOffset
                            | curDoc.id == docId =
                                clampCursorOffsetToBody (toText st.draft.body) rawOffset
                            | otherwise = case Map.lookup docId st.cachedDocuments of
                                Just cached | cached.ownerId == uid ->
                                    clampCursorOffsetToBody (toText cached.document.body) rawOffset
                                _ ->
                                    max 0 rawOffset

                        clampedScroll :: Int
                        clampedScroll = normalizeScrollTop rawScroll

                        fallbackUpdatedAt :: UTCTime
                        fallbackUpdatedAt = case Map.lookup docId st.cursorPositions of
                            Just prev -> prev.updatedAt
                            Nothing   -> curDoc.updatedAt

                        inMemoryUpdatedAt :: UTCTime
                        inMemoryUpdatedAt = fromMaybe fallbackUpdatedAt mMovedAt

                        inMemoryPos :: DocumentCursorPosition
                        inMemoryPos = DocumentCursorPosition
                            { ownerId      = uid
                            , docId        = docId
                            , cursorOffset = clampedOffset
                            , scrollTop    = clampedScroll
                            , updatedAt    = inMemoryUpdatedAt
                            }
                    modify $ \ s -> s
                        { cursorPositions        = Map.insert docId inMemoryPos s.cursorPositions
                        , dirtyCursorDocIds      =
                            if isLocalDocumentId docId
                                then s.dirtyCursorDocIds
                                else Set.insert docId s.dirtyCursorDocIds
                        , cursorTouchedInSession = Set.insert docId s.cursorTouchedInSession
                        , cursorNeedsStamp       = case mMovedAt of
                            Just _  -> Set.delete docId s.cursorNeedsStamp
                            Nothing -> Set.insert docId s.cursorNeedsStamp
                        }
                    case mMovedAt of
                        Just movedAt ->
                            io_ $ do
                                let persistedPos :: DocumentCursorPosition
                                    persistedPos = DocumentCursorPosition
                                        { ownerId      = uid
                                        , docId        = docId
                                        , cursorOffset = clampedOffset
                                        , scrollTop    = clampedScroll
                                        , updatedAt    = movedAt
                                        }
                                if isImmediate
                                    then env.offlineStore.flushCursorPosition persistedPos
                                    else env.offlineStore.putCursorPosition persistedPos
                        Nothing ->
                            io $ do
                                now <- env.getCurrentUtcTime
                                let persistedPos :: DocumentCursorPosition
                                    persistedPos = DocumentCursorPosition
                                        { ownerId      = uid
                                        , docId        = docId
                                        , cursorOffset = clampedOffset
                                        , scrollTop    = clampedScroll
                                        , updatedAt    = now
                                        }
                                if isImmediate
                                    then env.offlineStore.flushCursorPosition persistedPos
                                    else env.offlineStore.putCursorPosition persistedPos
                                pure (CursorPositionTimestamped authSeq uid docId clampedOffset clampedScroll now)
                _ -> pure ()
        EvtOpenCommandPalette ->
            openOrTogglePalette PaletteModeCommands
        EvtOpenQuickSwitcher ->
            openOrTogglePalette PaletteModeQuickSwitcher
        EvtPaletteKeyNav navKey -> case navKey of
            "next"    -> updateClient env (PaletteMoveSelection 1)
            "prev"    -> updateClient env (PaletteMoveSelection (-1))
            "confirm" -> updateClient env PaletteConfirmSelection
            _         -> pure ()
        EvtTogglePreview -> do
            st <- get
            when (isJust st.selectedDocument
                    && isEditorPaneVisible st
                    && st.draft.format == FormatMarkdown
                    && not st.revisionHistory.isHistoryOpen
                    && not st.extensionsPanelOpen) $ do
                let nextMode :: EditorViewMode
                    nextMode = nextEditorViewModeForToggle st.isNarrowViewport st.draft.format st.editorViewMode
                    shouldCloseSearch :: Bool
                    shouldCloseSearch = nextMode == ModePreview && st.searchPanel.isOpen
                    shouldRestoreFocus :: Bool
                    shouldRestoreFocus =
                        st.editorViewMode == ModePreview
                            && nextMode /= ModePreview
                            && not st.isNarrowViewport
                            && not st.hasCoarsePointer
                            && maybe False (not . isTrashed) st.selectedDocument
                modify $ \ s -> s
                    { editorViewMode  = nextMode
                    , searchPanel     = if shouldCloseSearch then s.searchPanel { isOpen = False } else s.searchPanel
                    , headerMenuOpen  = False
                    , toolbarMenuOpen = False
                    }
                when shouldCloseSearch (io_ (env.sendEditorCmd CmdClearSearch))
                when shouldRestoreFocus (io_ (env.sendEditorCmd CmdFocus))
        EvtToggleOutline -> do
            st <- get
            when (canToggleOutlinePanel st) $
                let nextOpen :: Bool
                    nextOpen = not st.outlinePanelOpen
                in  modify (\ s -> s
                        { outlinePanelOpen      = nextOpen
                        , hasCachedOutline      = nextOpen && s.hasCachedOutline
                        , cachedOutlineSource   = if nextOpen then s.cachedOutlineSource else ""
                        , cachedOutlineHeadings = if nextOpen then s.cachedOutlineHeadings else []
                        , headerMenuOpen        = False
                        , toolbarMenuOpen       = False
                        })
        EvtToggleZenMode -> do
            st <- get
            when (canToggleZenMode st) $
                modify toggleZenModeState
        EvtSplitRatioChanged rawRatio -> do
            st <- get
            let clampedRatio :: Int
                clampedRatio = clampSplitRatioPercent rawRatio

                nextDs :: DisplaySettings
                nextDs = st.displaySettings { splitRatioPercent = clampedRatio }
            when (st.displaySettings.splitRatioPercent /= clampedRatio) $ do
                modify (\ s -> s { displaySettings = nextDs })
                io_ (env.offlineStore.saveDisplaySettings nextDs)
        EvtOpenShortcutsHelp -> do
            st <- get
            let opening :: Bool
                opening = not st.shortcutsModalOpen
            when (isJust (currentUserProfile st) && (not opening || not (hasBlockingModalOpen st))) $ do
                modify $ \ s -> s
                    { shortcutsModalOpen  = opening
                    , commandPaletteOpen  = not opening && s.commandPaletteOpen
                    , commandPaletteQuery = if opening then "" else s.commandPaletteQuery
                    , exportModalOpen     = not opening && s.exportModalOpen
                    , headerMenuOpen      = False
                    , toolbarMenuOpen     = False
                    }
        EvtRunExtensionShortcut extId cmdId -> do
            st <- get
            let isEligible :: Bool
                isEligible = case st.selectedDocument of
                    Just doc
                        | not (isTrashed doc)
                            && Set.member extId st.enabledExtensions ->
                            any
                                (\ entry ->
                                    entry.metadata.extensionId == extId
                                        && any
                                            (\ cmd ->
                                                cmd.commandId == cmdId
                                                    && (not cmd.markdownOnly || st.draft.format == FormatMarkdown)
                                            )
                                            entry.commands
                                )
                                st.extensionCatalog
                    _ -> False
            when isEligible (updateClientCore env (RunExtensionCommand extId cmdId))
        EvtShortcutKeyRecorded rawChord -> do
            st <- get
            case (st.shortcutsModalOpen, st.shortcutEditor.recordingTarget) of
                (True, Just recTarget) -> do
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    case parseKeyChord rawChord of
                        Nothing ->
                            modify $ \ s -> s
                                { shortcutEditor = s.shortcutEditor
                                    { recordingTarget = Nothing
                                    , pendingConflict = Nothing
                                    , validationError = Just env.messages.shortcutUi.errShortcutInvalidKey
                                    }
                                }
                        Just chord -> case validateKeyChord st.shortcutPlatform chord of
                            Left vErr ->
                                modify $ \ s -> s
                                    { shortcutEditor = s.shortcutEditor
                                        { recordingTarget = Nothing
                                        , pendingConflict = Nothing
                                        , validationError = Just (formatShortcutValidationError env.messages vErr)
                                        }
                                    }
                            Right () ->
                                let knownCmds :: Set (ExtensionId, CommandId)
                                    knownCmds = knownExtensionCommandKeys st

                                    conflicts :: [ShortcutTarget]
                                    conflicts = findConflictingTargets st.shortcutPlatform st.customShortcuts knownCmds recTarget chord
                                in  if null conflicts
                                        then do
                                            let nextCustom :: CustomShortcutMap
                                                nextCustom = applyShortcutOverride
                                                    st.shortcutPlatform
                                                    st.customShortcuts
                                                    knownCmds
                                                    recTarget
                                                    (OverrideChord chord)
                                            modify $ \ s -> s
                                                { customShortcuts      = nextCustom
                                                , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                                                , shortcutEditor       = s.shortcutEditor
                                                    { recordingTarget = Nothing
                                                    , pendingConflict = Nothing
                                                    , validationError = Nothing
                                                    }
                                                }
                                            persistCurrentUserPrefs
                                            syncEditorShortcuts
                                        else
                                            modify $ \ s -> s
                                                { shortcutEditor = s.shortcutEditor
                                                    { recordingTarget = Nothing
                                                    , pendingConflict = Just PendingShortcutConflict
                                                        { conflictTarget     = recTarget
                                                        , conflictChord      = chord
                                                        , conflictingTargets = conflicts
                                                        }
                                                    , validationError = Nothing
                                                    }
                                                }
                _ ->
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
        EvtShortcutRecordCancelled -> do
            modify $ \ s -> s
                { shortcutEditor = s.shortcutEditor
                    { recordingTarget = Nothing
                    , validationError = Nothing
                    }
                }
            io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
        EvtShortcutRecordUnsupported rawKey -> do
            st <- get
            when (st.shortcutsModalOpen && isJust st.shortcutEditor.recordingTarget) $
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { recordingTarget = Nothing
                        , pendingConflict = Nothing
                        , validationError = Just (env.messages.shortcutUi.errShortcutUnsupportedKey <> rawKey)
                        }
                    }
            io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
        EvtMacroToggleRecordShortcut ->
            updateClientCore env ToggleMacroRecording
        EvtMacroPlayOnceShortcut ->
            updateClientCore env PlayActiveMacroOnce
        EvtMacroPlayRepeatShortcut ->
            updateClientCore env (OpenMacroRepeatModal Nothing)
        EvtMacroOpenManagerShortcut ->
            updateClientCore env OpenMacroManagerModal
        EvtMacroRecordingStateChanged recId isRec cnt -> do
            st <- get
            when (isJust (currentUserId st) && st.macroUiState.macroActiveRecordId == Just recId) $
                modify $ \ s -> s
                    { macroUiState = s.macroUiState
                        { macroRecording      = isRec
                        , macroStepCount      = if isRec then max 0 cnt else 0
                        , macroRecordingSlot  = if isRec then s.macroUiState.macroRecordingSlot else Nothing
                        }
                    }
        EvtMacroRecorded recId slotId recordedSteps truncated -> do
            st <- get
            when (isJust (currentUserId st) && st.macroUiState.macroActiveRecordId == Just recId) $ do
                let ui :: MacroUiMessages
                    ui = env.messages.macroUi
                if null recordedSteps
                    then modify $ \ s -> setAutoDismissNotice ui.noticeRecordEmpty s
                        { macroUiState = s.macroUiState
                            { macroRecording      = False
                            , macroStepCount      = 0
                            , macroActiveRecordId = Nothing
                            , macroRecordingSlot  = Nothing
                            }
                        }
                    else do
                        let nextStore :: MacroStore
                            nextStore = upsertRecordedMacro slotId ui.quickSlotDefaultName recordedSteps st.macroStore
                            countTxt :: Text
                            countTxt = Txt.pack (show (length recordedSteps))
                            truncSuffix :: Text
                            truncSuffix = if truncated then ui.noticeRecordTruncatedSuffix else ""
                            noticeMsg :: Text
                            noticeMsg = ui.noticeRecordStoppedPrefix <> countTxt <> ui.noticeRecordStoppedSuffix <> truncSuffix
                        modify $ \ s -> setAutoDismissNotice noticeMsg s
                            { macroStore           = nextStore
                            , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                            , macroUiState         = s.macroUiState
                                { macroRecording      = False
                                , macroStepCount      = 0
                                , macroActiveRecordId = Nothing
                                , macroRecordingSlot  = Nothing
                                }
                            }
                        persistCurrentUserPrefs
        EvtMacroReplayNeedExtension rid extId cmdId bodyTx anc hd -> do
            st <- get
            when (st.macroUiState.macroActiveReplayId == Just rid) $ do
                let extRes :: MacroReplayExtResult
                    extRes = runExtensionCommandForMacroReplay
                        env.messages
                        env.extensions
                        rid
                        extId
                        cmdId
                        bodyTx
                        anc
                        hd
                        st
                io_ (env.sendEditorCmd (CmdMacroReplayExtResult extRes))
        EvtMacroReplayFinished payload -> do
            st <- get
            when (st.macroUiState.macroActiveReplayId == Just payload.replayId) $ do
                let mNotice :: Maybe (NoticePersistence, Text)
                    mNotice = formatMacroReplayFinishNotice env.messages payload
                modify $ \ s ->
                    let cleared :: ClientState
                        cleared = s
                            { macroUiState = s.macroUiState
                                { macroActiveReplayId = Nothing
                                }
                            }
                    in  case mNotice of
                            Nothing          -> cleared
                            Just (pers, msg) -> setStatusNotice pers msg cleared
        _ -> do
            modify (applyEditorEvent evt)
            case evt of
                EvtBodyChanged{} -> syncLocalDraftForCurrentState
                EvtOpenSearch{}  -> do
                    dispatchCurrentSearch
                    io_ (env.sendEditorCmd CmdFocusSearchInput)
                EvtCloseSearch   -> io_ (env.sendEditorCmd CmdClearSearch)
                _                -> pure ()
    PendingBodySynced nextAction mPending -> do
        case mPending of
            Just pending -> do
                modify (applyEditorEvent (EvtBodyChanged pending.body pending.stats pending.docId pending.syncVersion))
                modify (\ s -> s { hasPendingEditorBody = False })
                syncLocalDraftForCurrentState
            Nothing ->
                modify (\ s -> s { hasPendingEditorBody = False })
        updateClientCore env nextAction
        when (shouldCloseOverflowMenus nextAction) $
            modify (\ s -> s { headerMenuOpen = False, toolbarMenuOpen = False })
    FlushSplitPreview seqNo -> do
        st <- get
        when (st.previewDebounceSeq == seqNo) (modify syncPreviewCache)
    ToggleSearchPanel openReplace -> do
        st <- get
        when (st.editorViewMode /= ModePreview) $
            if st.searchPanel.isOpen && not openReplace
                then do
                    modify (\ s -> s { searchPanel = s.searchPanel { isOpen = False } })
                    io_ (env.sendEditorCmd CmdClearSearch)
                else do
                    modify $ \ s -> s
                        { searchPanel = s.searchPanel
                            { isOpen      = True
                            , showReplace = openReplace || s.searchPanel.showReplace
                            }
                        }
                    dispatchCurrentSearch
                    io_ (env.sendEditorCmd CmdFocusSearchInput)
    ToggleReplaceRow ->
        modify $ \ st -> st
            { searchPanel = st.searchPanel { showReplace = not st.searchPanel.showReplace }
            }
    CloseSearchPanel -> do
        modify (\ st -> st { searchPanel = st.searchPanel { isOpen = False } })
        io_ (env.sendEditorCmd CmdClearSearch)
    UpdateSearchQuery txt -> do
        modify (\ st -> st { searchPanel = setSearchQueryText txt st.searchPanel })
        dispatchCurrentSearch
    UpdateReplaceText txt -> do
        modify (\ st -> st { searchPanel = setSearchReplaceText txt st.searchPanel })
        dispatchCurrentSearch
    ToggleSearchCaseSensitive -> do
        modify $ \ st -> st
            { searchPanel = toggleSearchCase st.searchPanel
            }
        dispatchCurrentSearch
    ToggleSearchWholeWord -> do
        modify $ \ st -> st
            { searchPanel = toggleSearchWholeWord st.searchPanel
            }
        dispatchCurrentSearch
    ToggleSearchRegex -> do
        modify $ \ st -> st
            { searchPanel = toggleSearchRegexMode st.searchPanel
            }
        dispatchCurrentSearch
    FindNextMatch ->
        io_ (env.sendEditorCmd CmdFindNext)
    FindPrevMatch ->
        io_ (env.sendEditorCmd CmdFindPrevious)
    ReplaceCurrentMatch ->
        io_ (env.sendEditorCmd CmdReplaceNext)
    ReplaceAllMatches ->
        io_ (env.sendEditorCmd CmdReplaceAll)
    SoftDeleteDocument docId -> do
        st <- get
        let hasUnsaved :: Bool
            hasUnsaved =
                isLocalDocumentId docId
                    || Map.member docId st.storedDrafts
                    || Map.member docId st.pendingSaves
                    || (fmap (.id) st.selectedDocument == Just docId && isCurrentDocumentDirty st)
        if hasUnsaved
            then modify (\ s -> s { confirmSoftDelete = Just docId })
            else executeSoftDelete docId
    ConfirmSoftDeleteDocument docId -> do
        modify (\ s -> s { confirmSoftDelete = Nothing })
        executeSoftDelete docId
    CancelSoftDeleteDocument ->
        modify (\ s -> s { confirmSoftDelete = Nothing })
    DocumentSoftDeleted seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            let wasSelected :: Bool
                wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
            modify (applyDocumentSoftDeleted env.messages docId eDoc)
            case eDoc of
                Right doc -> do
                    cacheDocumentLocally doc
                    modify (\ s -> s { pendingSaves = Map.delete docId s.pendingSaves, conflictWriteRollbacks = Map.delete docId s.conflictWriteRollbacks })
                    for_ (currentUserId stBefore) $ \ uid -> do
                        io_ (env.offlineStore.deletePendingSave uid docId)
                        io_ (env.draftStorage.deleteStoredDraft uid docId)
                        io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId (TabSoftDelete doc.deletedAt)))
                    when wasSelected $ do
                        resetEditorForDocumentLeave
                        syncBrowserUrl HistoryReplace RouteHome
                    reloadTagsAndFolders
                Left _ -> pure ()
    RestoreDocument docId -> do
        st <- get
        case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not st.isBulkTrashMutating
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc -> do
                    modify $ \ s -> s
                        { mutatingDocumentId = Just docId
                        , lastError          = Nothing
                        }
                    withAuthedApi (\ api -> DocumentRestored st.authSessionSeq docId <$> restoreDocument api session.csrfToken docId)
            _ -> pure ()
    DocumentRestored seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            modify (applyDocumentRestored env.messages docId eDoc)
            syncEditorFromCurrentState False
            case eDoc of
                Right doc -> do
                    cacheDocumentLocally doc
                    stAfter <- get
                    for_ (currentUserId stAfter) $ \ uid ->
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                    reloadTagsAndFolders
                Left _ -> pure ()
    RequestPermanentDelete docId -> do
        st <- get
        when ((isLocalDocumentId docId && isJust (currentUserProfile st)) || (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline)) $
            modify (\ s -> s { confirmPermanentDelete = Just docId })
    CancelPermanentDelete ->
        modify (\ st -> st { confirmPermanentDelete = Nothing })
    ConfirmPermanentDelete docId -> do
        st <- get
        if isLocalDocumentId docId && isJust (currentUserProfile st)
            then do
                modify (\ s -> s { confirmPermanentDelete = Nothing })
                when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
                    discardLocalUnsyncedDocument docId
            else case currentAuthSession st of
                Just session
                    | st.networkStatus == NetworkOnline
                        && not st.isBulkTrashMutating
                        && isNothing st.mutatingDocumentId
                        && isNothing st.restoringRevisionDoc -> do
                        modify $ \ s -> s
                            { confirmPermanentDelete = Nothing
                            , mutatingDocumentId     = Just docId
                            , lastError              = Nothing
                            }
                        withAuthedApi (\ api -> DocumentPermanentlyDeleted st.authSessionSeq docId <$> permanentDeleteDocument api session.csrfToken docId)
                _ ->
                    modify (\ s -> s { confirmPermanentDelete = Nothing })
    DocumentPermanentlyDeleted seqNo docId eUnit ->
        guardAuthResponse seqNo eUnit $ do
            stBefore <- get
            let wasSelected :: Bool
                wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
            modify (applyDocumentPermanentlyDeleted env.messages docId eUnit)
            case eUnit of
                Right () -> do
                    modify $ \ s -> s
                        { cachedDocuments          = Map.delete docId s.cachedDocuments
                        , cachedDocSummaries       = Map.delete docId s.cachedDocSummaries
                        , pendingSaves             = Map.delete docId s.pendingSaves
                        , syncConflicts            = Map.delete docId s.syncConflicts
                        , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                        , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                        , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                        , orphanedDrafts           = Map.delete docId s.orphanedDrafts
                        , cursorPositions          = Map.delete docId s.cursorPositions
                        , dirtyCursorDocIds        = Set.delete docId s.dirtyCursorDocIds
                        , cursorTouchedInSession   = Set.delete docId s.cursorTouchedInSession
                        , cursorNeedsStamp         = Set.delete docId s.cursorNeedsStamp
                        , writingGoals             = Map.delete docId s.writingGoals
                        }
                    when (Map.member docId stBefore.writingGoals) $ do
                        modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                        persistCurrentUserPrefs
                    for_ (currentUserId stBefore) $ \ uid -> do
                        io_ (env.offlineStore.deleteCachedDocument uid docId)
                        io_ (env.offlineStore.deletePendingSave uid docId)
                        io_ (env.offlineStore.deleteSyncConflict uid docId)
                        io_ (env.draftStorage.deleteStoredDraft uid docId)
                        io_ (env.offlineStore.deleteCursorPosition uid docId)
                        io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete))
                    when wasSelected $ do
                        resetEditorForDocumentLeave
                        syncBrowserUrl HistoryReplace RouteHome
                    reloadTagsAndFolders
                Left _ -> pure ()
    UpdateExtensionParam extId cmdId paramKey paramVal -> do
        stBefore <- get
        let knownCmd :: Bool
            knownCmd = any (\ entry -> entry.metadata.extensionId == extId && any (\ c -> c.commandId == cmdId) entry.commands) stBefore.extensionCatalog
        when knownCmd $ do
            let key :: (ExtensionId, CommandId)
                key = (extId, cmdId)
                prevMap :: Map Text Text
                prevMap = Map.findWithDefault Map.empty key stBefore.extensionParams
                nextMap :: Map Text Text
                nextMap = Map.insert paramKey paramVal prevMap
                nextParams :: Map (ExtensionId, CommandId) (Map Text Text)
                nextParams = Map.insert key nextMap stBefore.extensionParams
            modify (\ s -> s { extensionParams = nextParams, userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
            persistCurrentUserPrefs
    ToggleCommandPalette ->
        openOrTogglePalette PaletteModeCommands
    OpenQuickSwitcher ->
        openOrTogglePalette PaletteModeQuickSwitcher
    SetPaletteMode nextMode -> do
        st <- get
        when (isJust (currentUserProfile st) && not (hasBlockingModalOpen st)) $ do
            modify $ \ s -> s
                { commandPaletteOpen  = True
                , paletteMode         = nextMode
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , exportModalOpen     = False
                , shortcutsModalOpen  = False
                }
            io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
    CloseCommandPalette ->
        modify (\ s -> s { commandPaletteOpen = False, commandPaletteQuery = "", paletteActiveIndex = 0 })
    UpdateCommandPaletteQuery q ->
        modify (\ s -> s { commandPaletteQuery = q, paletteActiveIndex = 0 })
    PaletteMoveSelection delta -> do
        st <- get
        when st.commandPaletteOpen $ do
            let itemCount :: Int
                itemCount = case st.paletteMode of
                    PaletteModeQuickSwitcher -> length (buildQuickDocCandidates env.messages st)
                    PaletteModeCommands      -> length (buildPaletteCommands env.messages st)
                nextIdx :: Int
                nextIdx = moveActiveIndex itemCount st.paletteActiveIndex delta
            modify (\ s -> s { paletteActiveIndex = nextIdx })
            when (itemCount > 0) (io_ (env.sendEditorCmd CmdScrollActivePaletteOption))
    PaletteConfirmSelection -> do
        st <- get
        when st.commandPaletteOpen $ case st.paletteMode of
            PaletteModeQuickSwitcher ->
                let docs :: [QuickDocCandidate]
                    docs = buildQuickDocCandidates env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length docs) st.paletteActiveIndex
                in  case safeIndexList idx docs of
                        Nothing   -> pure ()
                        Just cand -> updateClient env (SelectQuickSwitcherDocument cand.summary.id)
            PaletteModeCommands ->
                let cmds :: [QuickCommandCandidate ClientAction]
                    cmds = buildPaletteCommands env.messages st
                    idx :: Int
                    idx = clampActiveIndex (length cmds) st.paletteActiveIndex
                in  case safeIndexList idx cmds of
                        Nothing -> pure ()
                        Just cand
                            | cand.isDisabled -> pure ()
                            | otherwise       -> updateClient env cand.action
    SelectQuickSwitcherDocument docId -> do
        modify (\ s -> s { commandPaletteOpen = False, commandPaletteQuery = "", paletteActiveIndex = 0 })
        updateClient env (RequestOpenDocument docId)
    ExecutePaletteAppCommand appCmdId -> do
        st <- get
        unless (isAppCommandDisabled st appCmdId) $ do
            let nextRecent :: [PaletteCommandKey]
                nextRecent = recordMruItem maxRecentCommands (PalKeyApp appCmdId) st.recentCmdKeys
            case appCmdId of
                AppCmdOpenQuickSwitcher -> do
                    modify $ \ s -> s
                        { commandPaletteOpen  = True
                        , paletteMode         = PaletteModeQuickSwitcher
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , recentCmdKeys       = nextRecent
                        }
                    io_ (env.sendEditorCmd CmdFocusCommandPaletteInput)
                _ -> do
                    modify $ \ s -> s
                        { commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , paletteActiveIndex  = 0
                        , recentCmdKeys       = nextRecent
                        }
                    case appCmdId of
                        AppCmdNewDocument ->
                            updateClient env RequestCreateDocument
                        AppCmdSaveDocument ->
                            updateClient env SaveCurrentDocument
                        AppCmdOpenDiffBeforeSave ->
                            updateClient env OpenDiffBeforeSaveModal
                        AppCmdTogglePinDocument ->
                            for_ st.selectedDocument (\ d -> updateClient env (TogglePinDocument d.id))
                        AppCmdDuplicateDocument ->
                            for_ st.selectedDocument (\ d -> updateClient env (DuplicateDocument d.id))
                        AppCmdMoveToTrash ->
                            for_ st.selectedDocument (\ d -> updateClient env (SoftDeleteDocument d.id))
                        AppCmdExportOriginal ->
                            updateClient env ExportCurrentDocument
                        AppCmdOpenExportModal ->
                            updateClient env OpenExportModal
                        AppCmdImportDocument ->
                            updateClient env RequestImportDocument
                        AppCmdOpenBackupZipModal ->
                            updateClient env OpenBackupZipModal
                        AppCmdPrintDocument -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            io_ (env.sendEditorCmd CmdPrintWindow)
                        AppCmdToggleSearch -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (ToggleSearchPanel False)
                        AppCmdToggleReplace -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (ToggleSearchPanel True)
                        AppCmdToggleMetadata -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env ToggleMetadataPanel
                        AppCmdToggleHistory -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env ToggleRevisionHistory
                        AppCmdToggleExtensions ->
                            updateClient env ToggleExtensionsPanel
                        AppCmdToggleOutline -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env ToggleOutlinePanel
                        AppCmdFoldAll -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env FoldAllEditor
                        AppCmdUnfoldAll -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env UnfoldAllEditor
                        AppCmdModeEdit -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (SetEditorViewMode ModeEdit)
                        AppCmdModeSplit -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (SetEditorViewMode ModeSplit)
                        AppCmdModePreview -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (SetEditorViewMode ModePreview)
                        AppCmdToggleVerticalPreview -> do
                            let nextDir :: PreviewWritingDirection
                                nextDir = case st.displaySettings.previewWritingDirection of
                                    WritingHorizontal -> WritingVertical
                                    WritingVertical   -> WritingHorizontal
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env (SetPreviewWritingDirection nextDir)
                            when (nextDir == WritingVertical && st.editorViewMode == ModeEdit) $
                                updateClient env (SetEditorViewMode ModePreview)
                        AppCmdToggleZenMode -> do
                            modify (\ s -> s { mobilePane = PaneEditor })
                            updateClient env ToggleZenMode
                        AppCmdToggleDesktopSidebar ->
                            updateClient env ToggleDesktopSidebar
                        AppCmdCycleTheme ->
                            let nextTheme :: ThemeMode
                                nextTheme = case st.displaySettings.theme of
                                    ThemeSystem -> ThemeLight
                                    ThemeLight  -> ThemeDark
                                    ThemeDark   -> ThemeSystem
                            in  updateClient env (SetThemeMode nextTheme)
                        AppCmdCycleLayoutDensity ->
                            let nextDensity :: LayoutDensity
                                nextDensity = case st.displaySettings.layoutDensity of
                                    DensityAuto     -> DensityStandard
                                    DensityStandard -> DensityCompact
                                    DensityCompact  -> DensityAuto
                            in  updateClient env (SetLayoutDensity nextDensity)
                        AppCmdToggleDisplaySettings ->
                            updateClient env ToggleDisplaySettings
                        AppCmdSyncNow ->
                            updateClient env TriggerSyncQueue
                        AppCmdOpenShortcutsHelp ->
                            updateClient env ToggleShortcutsModal
                        AppCmdOpenAccountSettings ->
                            updateClient env ToggleAccountSettings
                        AppCmdOpenVersionInfo ->
                            updateClient env OpenVersionInfoModal
    ExecutePaletteExtensionCommand extId cmdId -> do
        st <- get
        unless (isExtensionCommandDisabled st extId cmdId) $ do
            modify $ \ s -> s
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyExt extId cmdId) s.recentCmdKeys
                , mobilePane          = PaneEditor
                }
            updateClient env (RunExtensionCommand extId cmdId)
    ExecutePaletteMacroBasic macroCmd -> do
        st <- get
        unless (isMacroBasicCommandDisabled st macroCmd) $ do
            let palKey :: PaletteCommandKey
                palKey = macroBasicCommandKey macroCmd
                switchToEditor :: Bool
                switchToEditor = macroCmd /= MacroBasicOpenManager && isJust st.selectedDocument
            modify $ \ s -> s
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands palKey s.recentCmdKeys
                , mobilePane          = if switchToEditor then PaneEditor else s.mobilePane
                }
            case macroCmd of
                MacroBasicToggleRecord -> updateClient env ToggleMacroRecording
                MacroBasicPlayActive   -> updateClient env PlayActiveMacroOnce
                MacroBasicPlayRepeat   -> updateClient env (OpenMacroRepeatModal Nothing)
                MacroBasicOpenManager  -> updateClient env OpenMacroManagerModal
    ExecutePaletteMacroSlot targetSlotId -> do
        st <- get
        unless (isMacroSlotCommandDisabled st targetSlotId) $ do
            modify $ \ s -> s
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , recentCmdKeys       = recordMruItem maxRecentCommands (PalKeyMacroRunSlot targetSlotId) s.recentCmdKeys
                , mobilePane          = PaneEditor
                }
            updateClient env (PlayMacroSlotOnce targetSlotId)
    ToggleExtensionsPanel -> do
        st <- get
        when (isJust (currentUserProfile st)) $
            if st.extensionsPanelOpen
                then modify $ \ s -> s
                    { extensionsPanelOpen = False
                    , mobilePane          = if isNothing s.selectedDocument then PaneList else s.mobilePane
                    }
                else modify $ \ s -> s
                    { extensionsPanelOpen = True
                    , headerMenuOpen      = False
                    , toolbarMenuOpen     = False
                    , revisionHistory     = resetRevisionHistory s.revisionHistory
                    , mobilePane          = PaneEditor
                    }
    ToggleExtensionEnabled extId -> do
        stBefore <- get
        let known :: Bool
            known = any (\ entry -> entry.metadata.extensionId == extId) stBefore.extensionCatalog

            nextEnabled :: Set ExtensionId
            nextEnabled
                | not known                                   = stBefore.enabledExtensions
                | Set.member extId stBefore.enabledExtensions = Set.delete extId stBefore.enabledExtensions
                | otherwise                                   = Set.insert extId stBefore.enabledExtensions
        when known $ do
            modify (\ s -> s { enabledExtensions = nextEnabled, userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
            persistCurrentUserPrefs
            syncEditorShortcuts
    UserExtensionPrefsLoaded seqNo expectedMutSeq uid ePrefs -> do
        stBefore <- get
        let sameSession :: Bool
            sameSession =
                stBefore.authSessionSeq == seqNo
                    && currentUserId stBefore == Just uid

            wasInitialBootLoad :: Bool
            wasInitialBootLoad = not stBefore.prefsLocalLoaded

            canApply :: Bool
            canApply = sameSession && not stBefore.prefsPushInFlight

            mutatedDuringBoot :: Bool
            mutatedDuringBoot =
                canApply
                    && wasInitialBootLoad
                    && stBefore.prefsLocalLoading
                    && stBefore.prefsDirty
                    && stBefore.userPrefsMutationSeq > expectedMutSeq

            shouldApplyDirect :: Bool
            shouldApplyDirect =
                canApply
                    && stBefore.userPrefsMutationSeq == expectedMutSeq

            prevDisplay :: DisplaySettings
            prevDisplay = stBefore.displaySettings
        when sameSession $
            modify (\ s -> s { prefsLocalLoaded = True, prefsLocalLoading = False })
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
                                    { writingGoals      = Map.union s.writingGoals localOnlyLoadedGoals
                                    , prefsLocalLoading = False
                                    }
                            in  (applyServerPayloadToState
                                    loadedPrefs.prefsVersion
                                    Nothing
                                    True
                                    loadedPrefs.lastSyncedPayload
                                    mergedBootPayload
                                    withLocalGoals)
                                    { prefsServerLoaded              = s.prefsServerLoaded
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                        s.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    }
                    _ ->
                        modify (\ s -> s { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) })
                stMergedBoot <- get
                io_ $ do
                    env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stMergedBoot)
                    env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
                when (stMergedBoot.displaySettings /= prevDisplay)
                    syncDisplaySettingsToDomAndEditor
                syncEditorShortcuts
                case stMergedBoot.prefsPendingServerResp of
                    Just srvResp -> do
                        modify (\ s -> s { prefsPendingServerResp = Nothing })
                        reconcileServerUserPreferences uid srvResp
                    Nothing ->
                        when (isJust (currentAuthSession stMergedBoot)
                                && stMergedBoot.networkStatus == NetworkOnline
                                && not stMergedBoot.isLoggingOut
                                && stMergedBoot.prefsServerLoaded
                                && not stMergedBoot.prefsPushInFlight)
                            pushUserPreferencesToServer
            else do
                when shouldApplyDirect $ case ePrefs of
                    Right (Just loadedPrefs) -> do
                        let loadedPayload :: UserPreferencesPayload
                            loadedPayload = userExtensionPrefsToServerPayload loadedPrefs
                        modify $ \ s ->
                            let allCatalogIds :: Set ExtensionId
                                allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.extensionCatalog)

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
                                    Just sd | s.displaySettings.syncDisplaySettings ->
                                        applySyncedDisplaySettings sd s.displaySettings
                                    _ -> s.displaySettings

                                nextStatus :: PrefsSyncStatus
                                nextStatus
                                    | loadedPrefs.prefsDirty = PrefsSyncPending
                                    | loadedPrefs.prefsVersion > 0 = case s.prefsSyncStatus of
                                        PrefsSyncSynced prevV prevAt | prevV == loadedPrefs.prefsVersion ->
                                            PrefsSyncSynced prevV prevAt
                                        _ ->
                                            PrefsSyncSynced loadedPrefs.prefsVersion Nothing
                                    | otherwise = case s.prefsSyncStatus of
                                        PrefsSyncPending -> PrefsSyncIdle
                                        other            -> other
                            in  s
                                    { enabledExtensions              = Set.intersection loadedPrefs.enabledIds allCatalogIds
                                    , extensionParams                = sanitizedParams
                                    , customShortcuts                = sanitizedShortcuts
                                    , macroStore                     = sanitizeMacroStore loadedPrefs.keyboardMacros
                                    , writingGoals                   = sanitizedGoals
                                    , displaySettings                = nextDisplay
                                    , prefsVersion                   = loadedPrefs.prefsVersion
                                    , prefsDirty                     = loadedPrefs.prefsDirty
                                    , prefsLastSyncedPayload         = loadedPrefs.lastSyncedPayload
                                    , prefsLocalBasePayload          = Just loadedPayload
                                    , prefsUserDisplayLoadedOrEdited =
                                        s.prefsUserDisplayLoadedOrEdited || isJust loadedPrefs.syncedDisplay
                                    , prefsSyncStatus                = nextStatus
                                    , goalInput                      =
                                        if s.statsPopoverOpen
                                            then s.goalInput
                                            else maybe "" (Txt.pack . show) (s.selectedDocument >>= (\ doc -> Map.lookup doc.id sanitizedGoals))
                                    , shortcutEditor                 = s.shortcutEditor { pendingConflict = Nothing }
                                    }
                        stAfterLocalApply <- get
                        when (stAfterLocalApply.displaySettings /= prevDisplay)
                            syncDisplaySettingsToDomAndEditor
                        syncEditorShortcuts
                    _ -> do
                        when wasInitialBootLoad $
                            modify (\ s -> s { prefsLocalBasePayload = Just (defaultSessionBaselinePayload s) })
                        syncEditorShortcuts
                when canApply $ do
                    stAfterLocal <- get
                    case stAfterLocal.prefsPendingServerResp of
                        Just srvResp -> do
                            modify (\ s -> s { prefsPendingServerResp = Nothing })
                            reconcileServerUserPreferences uid srvResp
                        Nothing -> pure ()
    RequestBulkExport -> do
        st <- get
        when (not st.isBulkExporting && not st.isLoggingOut) $ case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextExportSeq :: Int
                    nextExportSeq = st.bulkExportSeq + 1

                    firstQuery :: DocumentListQuery
                    firstQuery = defaultDocumentListQuery
                        { status = StatusActive
                        , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = defaultListOffsetValue
                        }
                modify $ \ s -> s
                    { isBulkExporting    = True
                    , bulkExportSeq      = nextExportSeq
                    , bulkExportProgress = Just (0, 0)
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                withAuthedApi (\ api -> BulkExportPageLoaded seqNo nextExportSeq [] <$> listDocuments api firstQuery)
            _ | isJust (currentUserId st) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextExportSeq :: Int
                    nextExportSeq = st.bulkExportSeq + 1
                modify $ \ s -> s
                    { isBulkExporting    = True
                    , bulkExportSeq      = nextExportSeq
                    , bulkExportProgress = Just (0, 0)
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                io (OfflineBulkExportLoaded seqNo nextExportSeq <$> env.offlineStore.listCachedDocumentSummaries)
            _ -> pure ()
    OfflineBulkExportLoaded seqNo exportSeq eStored -> do
        st <- get
        when (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq) $
            case currentUserId st of
                Nothing -> pure ()
                Just uid -> case eStored of
                    Left err ->
                        io (pure (BulkExportFinished seqNo (Right (Left err))))
                    Right summaries -> do
                        let memActiveIds :: Set DocumentId
                            memActiveIds = Set.fromList
                                [ cd.document.id
                                | cd <- Map.elems st.cachedDocuments
                                , cd.ownerId == uid
                                , not (isTrashed cd.document)
                                ]

                            storedActiveIds :: Set DocumentId
                            storedActiveIds = Set.fromList
                                [ cs.summary.id
                                | cs <- summaries
                                , cs.ownerId == uid
                                , isNothing cs.summary.deletedAt
                                ]

                            cachedIdSet :: Set DocumentId
                            cachedIdSet = Set.union memActiveIds storedActiveIds

                            cachedIds :: [DocumentId]
                            cachedIds = Set.toList cachedIdSet

                            localOnlyPending :: [PendingSyncSave]
                            localOnlyPending =
                                [ ps
                                | ps <- Map.elems st.pendingSaves
                                , ps.ownerId == uid
                                , not (Set.member ps.docId cachedIdSet)
                                ]

                            totalCnt :: Int
                            totalCnt = length cachedIds + length localOnlyPending
                        if totalCnt == 0
                            then io (pure (BulkExportFinished seqNo (Right (Right 0))))
                            else do
                                modify (\ s -> s { bulkExportProgress = Just (0, totalCnt) })
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    eHandle <- env.fileTransfer.beginBulkExport now
                                    pure (OfflineBulkExportStreamStarted seqNo exportSeq cachedIds localOnlyPending eHandle)
    OfflineBulkExportStreamStarted seqNo exportSeq cachedIds localOnlyPending eHandle -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq)
            then case eHandle of
                Right h -> io_ (env.fileTransfer.abortBulkExport h)
                Left _  -> pure ()
            else case eHandle of
                Left err ->
                    io (pure (BulkExportFinished seqNo (Right (Left err))))
                Right handle -> do
                    let totalCnt :: Int
                        totalCnt = length cachedIds + length localOnlyPending
                    modify (\ s -> s { bulkExportHandle = Just handle })
                    stepOfflineBulkExport seqNo exportSeq handle 0 totalCnt cachedIds localOnlyPending
    OfflineBulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt targetId rest localOnlyPending eCached -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eCached of
                Left err -> do
                    io_ (env.fileTransfer.abortBulkExport handle)
                    io (pure (BulkExportFinished seqNo (Right (Left err))))
                Right (Just cd) | Just cd.ownerId == currentUserId st && not (isTrashed cd.document) -> do
                    let effectiveDoc :: Document
                        effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                            Just ps -> overlayPendingSaveOnDocument ps cd.document
                            Nothing -> cd.document
                    io (OfflineBulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt rest localOnlyPending <$> env.fileTransfer.appendBulkExportDoc handle effectiveDoc)
                Right _ ->
                    -- 削除済みまたはキャッシュ消失済みの場合は総件数から除外して次へ進む
                    stepOfflineBulkExport seqNo exportSeq handle doneCnt (max doneCnt (totalCnt - 1)) rest localOnlyPending
    OfflineBulkExportDocAppended seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending eAppend -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eAppend of
                Left err -> do
                    io_ (env.fileTransfer.abortBulkExport handle)
                    io (pure (BulkExportFinished seqNo (Right (Left err))))
                Right () ->
                    stepOfflineBulkExport seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending
    CancelBulkExport -> do
        st <- get
        when st.isBulkExporting $ do
            modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkExportCancelled s
                { isBulkExporting    = False
                , bulkExportSeq      = s.bulkExportSeq + 1
                , bulkExportProgress = Nothing
                , bulkExportHandle   = Nothing
                }
            maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExportHandle
    BulkExportStreamStarted seqNo exportSeq deduped localOnlyPending eHandle -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq)
            then case eHandle of
                Right h -> io_ (env.fileTransfer.abortBulkExport h)
                Left _  -> pure ()
            else case eHandle of
                Left err ->
                    io (pure (BulkExportFinished seqNo (Right (Left err))))
                Right handle -> do
                    let totalCnt :: Int
                        totalCnt = length deduped + length localOnlyPending
                    modify (\ s -> s { bulkExportHandle = Just handle })
                    stepBulkExportBodyFetch seqNo exportSeq handle 0 totalCnt deduped localOnlyPending
    BulkExportPageLoaded seqNo exportSeq accSummaries ePage ->
        guardAuthResponse seqNo ePage $ do
            st <- get
            when (st.isBulkExporting && st.bulkExportSeq == exportSeq) $
                case ePage of
                    Left apiErr ->
                        modify $ \ s -> s
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , lastError          = Just (formatApiClientError env.messages apiErr)
                            }
                    Right page ->
                        let merged :: [DocumentSummary]
                            merged = accSummaries <> page.documents

                            nextOff :: Int
                            nextOff = length merged
                        in  if not (null page.documents) && nextOff < page.total
                                then case mkListOffset nextOff of
                                    Left _ -> startBulkExportBodyFetch seqNo exportSeq merged
                                    Right off ->
                                        let nextQuery :: DocumentListQuery
                                            nextQuery = defaultDocumentListQuery
                                                { status = StatusActive
                                                , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                                                , offset = off
                                                }
                                        in  withAuthedApi (\ api -> BulkExportPageLoaded seqNo exportSeq merged <$> listDocuments api nextQuery)
                                else startBulkExportBodyFetch seqNo exportSeq merged
    BulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            if not (st.isBulkExporting && st.bulkExportSeq == exportSeq)
                then io_ (env.fileTransfer.abortBulkExport handle)
                else case eDoc of
                    Left apiErr -> do
                        modify $ \ s -> s
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , lastError          = Just (formatApiClientError env.messages apiErr)
                            }
                        io_ (env.fileTransfer.abortBulkExport handle)
                    Right doc -> do
                        let uidMay :: Maybe UserId
                            uidMay = currentUserId st

                            effectiveDoc :: Document
                            effectiveDoc = case uidMay >>= \ uid -> findOwnedPendingSave uid doc.id st.pendingSaves of
                                Just ps -> overlayPendingSaveOnDocument ps doc
                                Nothing -> doc
                        io (BulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt remaining localOnlyPending <$> env.fileTransfer.appendBulkExportDoc handle effectiveDoc)
    BulkExportDocAppended seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending eAppend -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.isBulkExporting && st.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eAppend of
                Left err -> do
                    io_ (env.fileTransfer.abortBulkExport handle)
                    io (pure (BulkExportFinished seqNo (Right (Left err))))
                Right () ->
                    stepBulkExportBodyFetch seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending
    BulkExportFinished seqNo eResult -> do
        st <- get
        when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $
            case eResult of
                Left apiErr | isAuthMismatchError apiErr -> do
                    maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExportHandle
                    handleAuthUserMismatch
                Left apiErr | isUnauthorizedError apiErr && isJust (currentAuthSession st) -> do
                    maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExportHandle
                    handleSessionExpired
                _ | st.isBulkExporting ->
                    modify $ \ s ->
                        let base :: ClientState
                            base = s { isBulkExporting = False, bulkExportProgress = Nothing, bulkExportHandle = Nothing }
                        in  case eResult of
                                Left apiErr ->
                                    base { lastError = Just (formatApiClientError env.messages apiErr) }
                                Right (Left exportErr) ->
                                    base { lastError = Just (env.messages.errExportFailedPrefix <> " (" <> exportErr <> ")") }
                                Right (Right 0) ->
                                    setAutoDismissNotice env.messages.noticeBulkExportEmpty base
                                Right (Right cnt) ->
                                    setAutoDismissNotice
                                        ( env.messages.noticeBulkExportPrefix
                                            <> Txt.pack (show cnt)
                                            <> env.messages.noticeBulkExportSuffix
                                        )
                                        base
                _ -> pure ()
    OpenBackupZipModal -> do
        st <- get
        when (isJust (currentUserProfile st) && not st.isLoggingOut && (not (hasBlockingModalOpen st) || st.backupZip.backupModalOpen)) $ do
            let shouldRefreshExisting :: Bool
                shouldRefreshExisting =
                    not st.backupZip.backupModalOpen
                        && isJust st.backupZip.parsedBundle
                        && not st.backupZip.isRestoring
                        && not st.backupZip.isLoadingExisting
            modify $ \ s -> s
                { backupZip           = s.backupZip
                    { backupModalOpen = True
                    , zipExportError  = Nothing
                    }
                , commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , shortcutsModalOpen  = False
                , exportModalOpen     = False
                , headerMenuOpen      = False
                , toolbarMenuOpen     = False
                }
            when shouldRefreshExisting $
                refreshBackupRestoreExistingSummaries st.authSessionSeq
    CloseBackupZipModal -> do
        st <- get
        when (not st.backupZip.isZipExporting && not st.backupZip.isRestoring) $
            modify (\ s -> s { backupZip = s.backupZip { backupModalOpen = False } })
    SetZipExportScope nextScope ->
        modify $ \ s ->
            if s.backupZip.isZipExporting || s.backupZip.isRestoring
                then s
                else s { backupZip = s.backupZip { zipScope = nextScope, zipExportError = Nothing } }
    RequestZipExport -> do
        st <- get
        when (not st.backupZip.isZipExporting && not st.backupZip.isRestoring && not st.isLoggingOut) $ do
            let effectiveScope :: ZipExportScope
                effectiveScope = case (st.backupZip.zipScope, st.filterState.status) of
                    (ZipScopeCurrentFilter, StatusTrashed) -> ZipScopeAllActive
                    (sc, _)                                -> sc

                nextZipSeq :: Int
                nextZipSeq = st.backupZip.zipExportSeq + 1
            case st.authState of
                AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                    let seqNo :: Int
                        seqNo = st.authSessionSeq

                        firstQuery :: DocumentListQuery
                        firstQuery = buildZipListQuery effectiveScope st.filterState defaultListOffsetValue
                    modify $ \ s -> s
                        { backupZip    = s.backupZip
                            { isZipExporting    = True
                            , zipExportSeq      = nextZipSeq
                            , zipExportProgress = Just (0, 0)
                            , zipExportError    = Nothing
                            }
                        , lastError    = Nothing
                        , statusNotice = Nothing
                        }
                    withAuthedApi (\ api -> ZipExportPageLoaded seqNo nextZipSeq effectiveScope [] <$> listDocuments api firstQuery)
                _ | Just uid <- currentUserId st -> do
                    let seqNo :: Int
                        seqNo = st.authSessionSeq

                        trimmedQuery :: Text
                        trimmedQuery = Txt.strip st.filterState.searchInput
                    modify $ \ s -> s
                        { backupZip    = s.backupZip
                            { isZipExporting    = True
                            , zipExportSeq      = nextZipSeq
                            , zipExportProgress = Just (0, 0)
                            , zipExportError    = Nothing
                            }
                        , lastError    = Nothing
                        , statusNotice = Nothing
                        }
                    io $ do
                        eStored <- env.offlineStore.listCachedDocumentSummaries
                        mBodyIds <- if effectiveScope == ZipScopeCurrentFilter && not (Txt.null trimmedQuery)
                            then do
                                eBody <- env.offlineStore.searchCachedDocumentIds uid trimmedQuery
                                pure $ case eBody of
                                    Right ids -> Just (Set.fromList ids)
                                    Left _    -> Nothing
                            else pure Nothing
                        pure (OfflineZipExportLoaded seqNo nextZipSeq effectiveScope mBodyIds eStored)
                _ -> pure ()
    CancelZipExport -> do
        st <- get
        when st.backupZip.isZipExporting $ do
            modify $ \ s -> setAutoDismissNotice env.messages.backupZipUi.noticeZipExportCancelled s
                { backupZip = s.backupZip
                    { isZipExporting    = False
                    , zipExportSeq      = s.backupZip.zipExportSeq + 1
                    , zipExportProgress = Nothing
                    , zipExportHandle   = Nothing
                    , zipExportError    = Nothing
                    }
                }
            maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
    ZipExportPageLoaded seqNo zipSeq effectiveScope accSummaries ePage ->
        guardAuthResponse seqNo ePage $ do
            st <- get
            when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
                case ePage of
                    Left apiErr ->
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { isZipExporting    = False
                                , zipExportProgress = Nothing
                                , zipExportHandle   = Nothing
                                , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                }
                            }
                    Right page ->
                        let merged :: [DocumentSummary]
                            merged = accSummaries <> page.documents

                            nextOff :: Int
                            nextOff = length merged
                        in  if not (null page.documents) && nextOff < page.total
                                then case mkListOffset nextOff of
                                    Left _ -> startZipExportBodyFetch seqNo zipSeq effectiveScope merged
                                    Right off ->
                                        let nextQuery :: DocumentListQuery
                                            nextQuery = buildZipListQuery effectiveScope st.filterState off
                                        in  withAuthedApi (\ api -> ZipExportPageLoaded seqNo zipSeq effectiveScope merged <$> listDocuments api nextQuery)
                                else startZipExportBodyFetch seqNo zipSeq effectiveScope merged
    ZipExportStreamStarted seqNo zipSeq deduped localOnlyPending usedSeed eHandle -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then case eHandle of
                Right h -> io_ (env.fileTransfer.abortZipExport h)
                Left _  -> pure ()
            else case eHandle of
                Left err ->
                    io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                Right handle -> do
                    let totalCnt :: Int
                        totalCnt = length deduped + length localOnlyPending
                    modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                    stepZipExportBodyFetch seqNo zipSeq handle 0 totalCnt usedSeed deduped localOnlyPending
    ZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            if not (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
                then io_ (env.fileTransfer.abortZipExport handle)
                else case eDoc of
                    Left apiErr -> do
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { isZipExporting    = False
                                , zipExportProgress = Nothing
                                , zipExportHandle   = Nothing
                                , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                }
                            }
                        io_ (env.fileTransfer.abortZipExport handle)
                    Right doc -> do
                        let uidMay :: Maybe UserId
                            uidMay = currentUserId st

                            effectiveDoc :: Document
                            effectiveDoc = case uidMay >>= \ uid -> findOwnedPendingSave uid doc.id st.pendingSaves of
                                Just ps -> overlayPendingSaveOnDocument ps doc
                                Nothing -> doc

                            (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                        io (ZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed remaining localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
    ZipExportDocAppended seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending eAppend -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then io_ (env.fileTransfer.abortZipExport handle)
            else case eAppend of
                Left err -> do
                    io_ (env.fileTransfer.abortZipExport handle)
                    io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                Right () ->
                    stepZipExportBodyFetch seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending
    OfflineZipExportLoaded seqNo zipSeq effectiveScope mBodyMatchIds eStored -> do
        st <- get
        when (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
            case currentUserId st of
                Nothing -> pure ()
                Just uid -> case eStored of
                    Left err ->
                        io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                    Right storedSummaries -> do
                        let (targetIds, localOnlyPending, effectiveFolders) =
                                selectOfflineZipTargets uid effectiveScope mBodyMatchIds st storedSummaries

                            totalCnt :: Int
                            totalCnt = length targetIds + length localOnlyPending
                        if totalCnt == 0
                            then io (pure (ZipExportFinished seqNo zipSeq (Right (Right 0))))
                            else do
                                let usedSeed :: Set Text
                                    usedSeed = collectZipDirectoryPaths effectiveFolders
                                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (0, totalCnt) } })
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    eHandle <- env.fileTransfer.beginZipExport now
                                    pure (OfflineZipExportStreamStarted seqNo zipSeq targetIds localOnlyPending usedSeed eHandle)
    OfflineZipExportStreamStarted seqNo zipSeq targetIds localOnlyPending usedSeed eHandle -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then case eHandle of
                Right h -> io_ (env.fileTransfer.abortZipExport h)
                Left _  -> pure ()
            else case eHandle of
                Left err ->
                    io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                Right handle -> do
                    let totalCnt :: Int
                        totalCnt = length targetIds + length localOnlyPending
                    modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                    stepOfflineZipExport seqNo zipSeq handle 0 totalCnt usedSeed targetIds localOnlyPending
    OfflineZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths targetId rest localOnlyPending eCached -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then io_ (env.fileTransfer.abortZipExport handle)
            else case eCached of
                Left err -> do
                    io_ (env.fileTransfer.abortZipExport handle)
                    io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                Right (Just cd) | Just cd.ownerId == currentUserId st && not (isTrashed cd.document) -> do
                    let effectiveDoc :: Document
                        effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                            Just ps -> overlayPendingSaveOnDocument ps cd.document
                            Nothing -> cd.document

                        (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                    io (OfflineZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                Right _ ->
                    stepOfflineZipExport seqNo zipSeq handle doneCnt (max doneCnt (totalCnt - 1)) usedPaths rest localOnlyPending
    OfflineZipExportDocAppended seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending eAppend -> do
        st <- get
        if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then io_ (env.fileTransfer.abortZipExport handle)
            else case eAppend of
                Left err -> do
                    io_ (env.fileTransfer.abortZipExport handle)
                    io (pure (ZipExportFinished seqNo zipSeq (Right (Left err))))
                Right () ->
                    stepOfflineZipExport seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending
    ZipExportFinished seqNo zipSeq eResult -> do
        st <- get
        when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $
            case eResult of
                Left apiErr | isAuthMismatchError apiErr -> do
                    maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
                    handleAuthUserMismatch
                Left apiErr | isUnauthorizedError apiErr && isJust (currentAuthSession st) -> do
                    maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
                    handleSessionExpired
                _ | st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq ->
                    modify $ \ s ->
                        let bUi :: BackupZipUiMessages
                            bUi = env.messages.backupZipUi

                            baseBz :: BackupZipModalState
                            baseBz = s.backupZip
                                { isZipExporting    = False
                                , zipExportProgress = Nothing
                                , zipExportHandle   = Nothing
                                }
                        in  case eResult of
                                Left apiErr ->
                                    s { backupZip = baseBz { zipExportError = Just (formatApiClientError env.messages apiErr) } }
                                Right (Left exportErr) ->
                                    s { backupZip = baseBz { zipExportError = Just (env.messages.errExportFailedPrefix <> " (" <> exportErr <> ")") } }
                                Right (Right 0) ->
                                    setAutoDismissNotice bUi.noticeZipExportEmpty (s { backupZip = baseBz { zipExportError = Nothing } })
                                Right (Right cnt) ->
                                    setAutoDismissNotice
                                        (bUi.noticeZipExportDonePrefix <> Txt.pack (show cnt) <> bUi.noticeZipExportDoneSuffix)
                                        (s { backupZip = baseBz { zipExportError = Nothing } })
                _ -> pure ()
    RequestPickBackupJsonFile -> do
        st <- get
        when (isJust (currentUserProfile st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting && not st.isLoggingOut) $ do
            let seqNo :: Int
                seqNo = st.authSessionSeq
            io (BackupJsonFilePicked seqNo <$> env.fileTransfer.pickBackupJsonFile)
    BackupJsonFilePicked seqNo pickRes -> do
        st <- get
        when (st.authSessionSeq == seqNo && isJust (currentUserProfile st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting) $
            case pickRes of
                FilePickCancelled -> pure ()
                FilePickError importErr ->
                    let errMsg :: Text
                        errMsg = case importErr of
                            ImportFileTooLarge{} -> env.messages.backupZipUi.errBackupFileTooLarge
                            other                -> formatFileImportError env.messages other
                    in  modify $ \ s -> s
                            { backupZip = s.backupZip
                                { selectedFileName   = Nothing
                                , parsedBundle       = Nothing
                                , parseError         = Just errMsg
                                , existingSummaries  = Nothing
                                , isLoadingExisting  = False
                                , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
                                , restoreFirstError  = Nothing
                                , restoreReport      = Nothing
                                }
                            }
                FilePickSelected imported ->
                    applyPickedBackupFile seqNo imported
                FilePickSelectedMany (imported : _) _ ->
                    applyPickedBackupFile seqNo imported
                FilePickSelectedMany [] (firstErr : _) ->
                    let errMsg :: Text
                        errMsg = case firstErr of
                            ImportFileTooLarge{} -> env.messages.backupZipUi.errBackupFileTooLarge
                            other                -> formatFileImportError env.messages other
                    in  modify $ \ s -> s
                            { backupZip = s.backupZip
                                { selectedFileName   = Nothing
                                , parsedBundle       = Nothing
                                , parseError         = Just errMsg
                                , existingSummaries  = Nothing
                                , isLoadingExisting  = False
                                , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
                                , restoreFirstError  = Nothing
                                , restoreReport      = Nothing
                                }
                            }
                FilePickSelectedMany [] [] -> pure ()
    ClearBackupRestoreFile -> do
        st <- get
        unless (st.backupZip.isRestoring || st.backupZip.isZipExporting) $
            modify $ \ s -> s
                { backupZip = s.backupZip
                    { selectedFileName   = Nothing
                    , parsedBundle       = Nothing
                    , parseError         = Nothing
                    , existingSummaries  = Nothing
                    , isLoadingExisting  = False
                    , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
                    , restoreFirstError  = Nothing
                    , restoreReport      = Nothing
                    }
                }
    SetBackupRestoreConflictPolicy nextPolicy ->
        modify $ \ s ->
            if s.backupZip.isRestoring || s.backupZip.isZipExporting
                then s
                else s { backupZip = s.backupZip { conflictPolicy = nextPolicy } }
    BackupRestoreExistingPageLoaded seqNo existingSeq accSummaries ePage ->
        guardAuthResponse seqNo ePage $ do
            st <- get
            when (st.backupZip.restoreExistingSeq == existingSeq && st.backupZip.isLoadingExisting) $
                case ePage of
                    Left _ ->
                        -- 既存一覧取得が失敗した場合も現在の画面サマリ + ローカル未同期で安全にフォールバックする
                        let fallbackSums :: [DocumentSummary]
                            fallbackSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves st.documentSummaries
                        in  modify $ \ s -> s
                                { backupZip = s.backupZip
                                    { existingSummaries = Just fallbackSums
                                    , isLoadingExisting = False
                                    }
                                }
                    Right page ->
                        let merged :: [DocumentSummary]
                            merged = accSummaries <> page.documents

                            nextOff :: Int
                            nextOff = length merged
                        in  if not (null page.documents) && nextOff < page.total
                                then case mkListOffset nextOff of
                                    Left _ ->
                                        let finalSums :: [DocumentSummary]
                                            finalSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves merged
                                        in  modify $ \ s -> s
                                                { backupZip = s.backupZip
                                                    { existingSummaries = Just finalSums
                                                    , isLoadingExisting = False
                                                    }
                                                }
                                    Right off ->
                                        let nextQuery :: DocumentListQuery
                                            nextQuery = defaultDocumentListQuery
                                                { status = StatusActive
                                                , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                                                , offset = off
                                                }
                                        in  withAuthedApi (\ api -> BackupRestoreExistingPageLoaded seqNo existingSeq merged <$> listDocuments api nextQuery)
                                else
                                    let finalSums :: [DocumentSummary]
                                        finalSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves merged
                                    in  modify $ \ s -> s
                                            { backupZip = s.backupZip
                                                { existingSummaries = Just finalSums
                                                , isLoadingExisting = False
                                                }
                                            }
    BackupRestoreExistingOfflineLoaded seqNo existingSeq eStored -> do
        st <- get
        when (st.authSessionSeq == seqNo && st.backupZip.restoreExistingSeq == existingSeq && st.backupZip.isLoadingExisting) $ do
            let uidMay :: Maybe UserId
                uidMay = currentUserId st

                baseSums :: [DocumentSummary]
                baseSums = case (uidMay, eStored) of
                    (Just uid, Right stored) ->
                        let storedMap :: Map DocumentId DocumentSummary
                            storedMap = Map.fromList
                                [ (cs.summary.id, cs.summary)
                                | cs <- stored
                                , cs.ownerId == uid
                                , not (isSummaryTrashed cs.summary)
                                ]

                            memMap :: Map DocumentId DocumentSummary
                            memMap = Map.fromList
                                [ (cd.document.id, toDocumentSummary cd.document)
                                | cd <- Map.elems st.cachedDocuments
                                , cd.ownerId == uid
                                , not (isTrashed cd.document)
                                ]
                        in  Map.elems (Map.union memMap storedMap)
                    _ -> st.documentSummaries

                finalSums :: [DocumentSummary]
                finalSums = overlayLocalPendingSummaries uidMay st.pendingSaves baseSums
            modify $ \ s -> s
                { backupZip = s.backupZip
                    { existingSummaries = Just finalSums
                    , isLoadingExisting = False
                    }
                }
    StartBackupRestore -> do
        st <- get
        when (isJust (currentUserId st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting && not st.backupZip.isLoadingExisting && not st.isLoggingOut) $
            case st.backupZip.parsedBundle of
                Nothing -> pure ()
                Just bundle -> do
                    let existing :: [DocumentSummary]
                        existing = fromMaybe st.documentSummaries st.backupZip.existingSummaries

                        plan :: BackupRestorePlan
                        plan = planBackupRestore st.backupZip.conflictPolicy existing bundle

                        totalToCreate :: Int
                        totalToCreate = length plan.entriesToImport
                    if totalToCreate == 0
                        then pure ()
                        else do
                            let seqNo :: Int
                                seqNo = st.authSessionSeq

                                nextRestoreSeq :: Int
                                nextRestoreSeq = st.backupZip.restoreSeq + 1
                            modify $ \ s -> s
                                { backupZip = s.backupZip
                                    { isRestoring       = True
                                    , restoreSeq        = nextRestoreSeq
                                    , restoreProgress   = Just (0, totalToCreate)
                                    , restoreLiveCounts = (0, plan.skippedCount, 0)
                                    , restoreFirstError = Nothing
                                    , restoreReport     = Nothing
                                    }
                                , lastError    = Nothing
                                , statusNotice = Nothing
                                }
                            stepBackupRestore seqNo nextRestoreSeq totalToCreate 0 plan.skippedCount 0 Nothing plan.entriesToImport
    CancelBackupRestore -> do
        st <- get
        when st.backupZip.isRestoring $ do
            let (createdCnt, skippedCnt, failedCnt) = st.backupZip.restoreLiveCounts
                totalCnt :: Int
                totalCnt = maybe 0 snd st.backupZip.restoreProgress

                remCnt :: Int
                remCnt = max 0 (totalCnt - createdCnt - failedCnt)

                report :: BackupRestoreReport
                report = BackupRestoreReport
                    { createdCount   = createdCnt
                    , skippedCount   = skippedCnt
                    , failedCount    = failedCnt
                    , remainingCount = remCnt
                    , stoppedByQuota = False
                    , wasCancelled   = True
                    , stoppedOffline = False
                    , firstError     = st.backupZip.restoreFirstError
                    }
            modify $ \ s -> setAutoDismissNotice env.messages.backupZipUi.restoreReportCancelled s
                { backupZip = s.backupZip
                    { isRestoring       = False
                    , restoreSeq        = s.backupZip.restoreSeq + 1
                    , restoreProgress   = Nothing
                    , restoreFirstError = Nothing
                    , restoreReport     = Just report
                    }
                }
            refreshAfterBackupRestore (createdCnt > 0)
    BackupRestoreItemCompleted seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
                then case eDoc of
                    Right createdDoc -> do
                        let nextCreated :: Int
                            nextCreated = createdCnt + 1

                            doneCnt :: Int
                            doneCnt = nextCreated + failedCnt

                            createdSummary :: DocumentSummary
                            createdSummary = toDocumentSummary createdDoc
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { restoreProgress   = Just (doneCnt, totalCnt)
                                , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                                , existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                                }
                            }
                        stepBackupRestore seqNo rSeq totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
                    Left apiErr ->
                        let nextFailed :: Int
                            nextFailed = failedCnt + 1
                        in  if isBackupRestoreQuotaError apiErr
                                then
                                    let quotaDetail :: Maybe Text
                                        quotaDetail = mFirstErr <|> formatBackupRestoreQuotaDetail apiErr
                                    in  finishBackupRestore BackupRestoreReport
                                            { createdCount   = createdCnt
                                            , skippedCount   = skippedCnt
                                            , failedCount    = nextFailed
                                            , remainingCount = length rest
                                            , stoppedByQuota = True
                                            , wasCancelled   = False
                                            , stoppedOffline = False
                                            , firstError     = quotaDetail
                                            }
                                else
                                    let errDetail :: Text
                                        errDetail = formatApiClientError env.messages apiErr

                                        nextFirstErr :: Maybe Text
                                        nextFirstErr = mFirstErr <|> Just errDetail
                                    in  if isBackupRestoreNetworkError apiErr
                                            then finishBackupRestore BackupRestoreReport
                                                { createdCount   = createdCnt
                                                , skippedCount   = skippedCnt
                                                , failedCount    = nextFailed
                                                , remainingCount = length rest
                                                , stoppedByQuota = False
                                                , wasCancelled   = False
                                                , stoppedOffline = True
                                                , firstError     = nextFirstErr
                                                }
                                            else do
                                                let doneCnt :: Int
                                                    doneCnt = createdCnt + nextFailed
                                                modify $ \ s -> s
                                                    { backupZip = s.backupZip
                                                        { restoreProgress   = Just (doneCnt, totalCnt)
                                                        , restoreLiveCounts = (createdCnt, skippedCnt, nextFailed)
                                                        , restoreFirstError = nextFirstErr
                                                        }
                                                    }
                                                stepBackupRestore seqNo rSeq totalCnt createdCnt skippedCnt nextFailed nextFirstErr rest
                else case eDoc of
                    -- キャンセル直前にサーバ側で作成完了していた 1 件は重複判定キャッシュ・一覧・キャンセルレポートへ反映する
                    Right createdDoc -> do
                        let createdSummary :: DocumentSummary
                            createdSummary = toDocumentSummary createdDoc
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                                , restoreReport     = reconcileCancelledRestoreReport s.backupZip.restoreSeq rSeq s.backupZip.restoreReport
                                }
                            }
                        refreshAfterBackupRestore True
                    Left _ -> pure ()
    BackupRestoreOfflineItemSaved seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eSaved -> do
        st <- get
        when (st.authSessionSeq == seqNo) $
            if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
                then case eSaved of
                    Left dbErr ->
                        finishBackupRestore BackupRestoreReport
                            { createdCount   = createdCnt
                            , skippedCount   = skippedCnt
                            , failedCount    = failedCnt + 1
                            , remainingCount = length rest
                            , stoppedByQuota = False
                            , wasCancelled   = False
                            , stoppedOffline = False
                            , firstError     = mFirstErr <|> Just dbErr
                            }
                    Right (localDoc, pendingItem, cachedRec) -> do
                        let nextCreated :: Int
                            nextCreated = createdCnt + 1

                            doneCnt :: Int
                            doneCnt = nextCreated + failedCnt

                            createdSummary :: DocumentSummary
                            createdSummary = toDocumentSummary localDoc
                        modify $ \ s ->
                            let withLru :: ClientState
                                withLru = insertCachedDocWithLru cachedRec s

                                withPending :: ClientState
                                withPending = withLru
                                    { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                    , backupZip    = withLru.backupZip
                                        { restoreProgress   = Just (doneCnt, totalCnt)
                                        , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                                        , existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                        }
                                    }
                            in  refreshOfflineSummariesInState withPending
                        stepBackupRestore seqNo rSeq totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
                else case eSaved of
                    -- キャンセル直前に IndexedDB へ永続化完了していた 1 件はメモリ状態・キャンセルレポートへも反映して整合性を保つ
                    Right (localDoc, pendingItem, cachedRec) -> do
                        let createdSummary :: DocumentSummary
                            createdSummary = toDocumentSummary localDoc
                        modify $ \ s ->
                            let withLru :: ClientState
                                withLru = insertCachedDocWithLru cachedRec s

                                withPending :: ClientState
                                withPending = withLru
                                    { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                    , backupZip    = withLru.backupZip
                                        { existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                        , restoreReport     = reconcileCancelledRestoreReport withLru.backupZip.restoreSeq rSeq withLru.backupZip.restoreReport
                                        }
                                    }
                            in  refreshOfflineSummariesInState withPending
                        for_ (currentUserId st) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)
                    Left _ -> pure ()
    MultiImportFinished seqNo eRes ->
        guardAuthResponse seqNo eRes $ do
            stBefore <- get
            let shouldReloadList :: Bool
                shouldReloadList = stBefore.pendingListReloadAfterImport
            case eRes of
                Left apiErr ->
                    modify $ \ s -> s
                        { isImportingDocument          = False
                        , pendingListReloadAfterImport = False
                        , pendingImportDiscardDocId    = Nothing
                        , lastError                    = Just (formatApiClientError env.messages apiErr)
                        }
                Right (createdDocs, failCount, mFirstErr) -> do
                    let lastCreated :: Maybe Document
                        lastCreated = case reverse createdDocs of
                            (d : _) -> Just d
                            []      -> Nothing

                        okCount :: Int
                        okCount = length createdDocs

                        mDiscardOldId :: Maybe DocumentId
                        mDiscardOldId = if okCount > 0 then stBefore.pendingImportDiscardDocId else Nothing

                        failSuffix :: Text
                        failSuffix
                            | failCount == 0 = ""
                            | otherwise =
                                env.messages.noticeBulkFailCountPrefix
                                    <> Txt.pack (show failCount)
                                    <> env.messages.noticeBulkFailCountSuffix
                                    <> maybe "" (": " <>) mFirstErr
                                    <> env.messages.noticeBulkFailDetailClose

                        summaryNotice :: Maybe (NoticePersistence, Text)
                        summaryNotice
                            | okCount == 0 = Nothing
                            | otherwise =
                                let persist :: NoticePersistence
                                    persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                                in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeMultiImportSuffix <> failSuffix)

                        summaryErr :: Maybe Text
                        summaryErr
                            | okCount > 0 || failCount == 0 = Nothing
                            | otherwise = Just $ case mFirstErr of
                                Just detail -> detail
                                Nothing     -> env.messages.errImportFailedPrefix <> " (" <> Txt.pack (show failCount) <> ")"
                    modify $ \ s ->
                        let base :: ClientState
                            base = case lastCreated of
                                Just doc -> applyDocumentCreated env.messages (Right doc) s
                                Nothing  -> s
                        in  base
                                { isImportingDocument          = False
                                , pendingListReloadAfterImport = False
                                , pendingImportDiscardDocId    = Nothing
                                , storedDrafts                 = maybe base.storedDrafts (`Map.delete` base.storedDrafts) mDiscardOldId
                                , filterState                  = if shouldReloadList && okCount > 0 then defaultFilterState else base.filterState
                                , lastError                    = summaryErr
                                }
                                & setMaybeNotice summaryNotice
                    for_ (currentUserId stBefore) $ \ uid ->
                        for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
                    for_ lastCreated $ \ doc -> do
                        modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                        syncBrowserUrl HistoryPush (RouteDocument doc.id)
                        syncEditorFromCurrentState False
                    for_ createdDocs cacheDocumentLocally
                    when (okCount > 0) $ do
                        reloadDocumentsForCurrentFilter
                        reloadTagsAndFolders
    RequestRestoreAllTrash ->
        startBulkTrashOperation False
    CancelBulkTrash -> do
        st <- get
        when st.isBulkTrashMutating $ do
            modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkTrashCancelled s
                { isBulkTrashMutating = False
                , bulkTrashSeq        = s.bulkTrashSeq + 1
                , bulkTrashProgress   = Nothing
                }
            reloadDocumentsForCurrentFilter
            reloadTagsAndFolders
    BulkTrashTargetsLoaded seqNo trashSeq isEmptyTrash eIds ->
        guardAuthResponse seqNo eIds $ do
            st <- get
            when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $
                case eIds of
                    Left apiErr ->
                        modify $ \ s -> s
                            { isBulkTrashMutating = False
                            , bulkTrashProgress   = Nothing
                            , lastError           = Just (formatApiClientError env.messages apiErr)
                            }
                    Right ids ->
                        let totalCnt :: Int
                            totalCnt = length ids
                        in  if totalCnt == 0
                                then do
                                    modify (\ s -> s { isBulkTrashMutating = False, bulkTrashProgress = Nothing })
                                    if isEmptyTrash
                                        then io (pure (BulkEmptyTrashFinished seqNo (Right ([], 0))))
                                        else io (pure (BulkRestoreAllTrashFinished seqNo (Right ([], 0))))
                                else do
                                    modify (\ s -> s { bulkTrashProgress = Just (0, totalCnt) })
                                    stepBulkTrashOperation seqNo trashSeq isEmptyTrash totalCnt ids [] 0
    BulkTrashStepCompleted seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt eOne ->
        guardAuthResponse seqNo eOne $ do
            st <- get
            when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $ do
                case eOne of
                    Right did -> do
                        let clearSelected :: Bool
                            clearSelected = fmap (.id) st.selectedDocument == Just did
                        if isEmptyTrash
                            then do
                                modify $ \ s ->
                                    let base :: ClientState
                                        base = if clearSelected then clearSelectedDocumentState s else s

                                        nextConfirmDel :: Maybe DocumentId
                                        nextConfirmDel =
                                            if base.confirmPermanentDelete == Just did
                                                then Nothing
                                                else base.confirmPermanentDelete

                                        nextConfirmSoft :: Maybe DocumentId
                                        nextConfirmSoft =
                                            if base.confirmSoftDelete == Just did
                                                then Nothing
                                                else base.confirmSoftDelete
                                    in  base
                                            { confirmPermanentDelete = nextConfirmDel
                                            , confirmSoftDelete      = nextConfirmSoft
                                            , cachedDocuments        = Map.delete did base.cachedDocuments
                                            , cachedDocSummaries     = Map.delete did base.cachedDocSummaries
                                            , storedDrafts           = Map.delete did base.storedDrafts
                                            , orphanedDrafts         = Map.delete did base.orphanedDrafts
                                            , pendingSaves           = Map.delete did base.pendingSaves
                                            , syncConflicts          = Map.delete did base.syncConflicts
                                            , conflictWriteRollbacks = Map.delete did base.conflictWriteRollbacks
                                            , cursorPositions        = Map.delete did base.cursorPositions
                                            , dirtyCursorDocIds      = Set.delete did base.dirtyCursorDocIds
                                            , cursorTouchedInSession = Set.delete did base.cursorTouchedInSession
                                            , cursorNeedsStamp       = Set.delete did base.cursorNeedsStamp
                                            , writingGoals           = Map.delete did base.writingGoals
                                            , recentDocIds           = removeMruItem did base.recentDocIds
                                            }
                                when (Map.member did st.writingGoals) $ do
                                    modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                                    persistCurrentUserPrefs
                                for_ (currentUserId st) $ \ uid -> do
                                    io_ (env.offlineStore.deleteCachedDocument uid did)
                                    io_ (env.offlineStore.deletePendingSave uid did)
                                    io_ (env.offlineStore.deleteSyncConflict uid did)
                                    io_ (env.draftStorage.deleteStoredDraft uid did)
                                    io_ (env.offlineStore.deleteCursorPosition uid did)
                                    io_ (env.offlineStore.broadcastTabEvent (TabDocDeleted uid did TabPermanentDelete))
                            else do
                                modify $ \ s ->
                                    let base :: ClientState
                                        base = if clearSelected then clearSelectedDocumentState s else s
                                    in  base
                                            { cachedDocuments    = Map.delete did base.cachedDocuments
                                            , cachedDocSummaries = Map.delete did base.cachedDocSummaries
                                            }
                                for_ (currentUserId st) $ \ uid ->
                                    io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing did initialRevisionNumber))
                        when clearSelected $ do
                            resetEditorForDocumentLeave
                            syncBrowserUrl HistoryReplace RouteHome
                    Left _ -> pure ()
                let (nextOkAcc, nextFailCnt) = case eOne of
                        Right did -> (did : okAcc, failCnt)
                        Left _    -> (okAcc, failCnt + 1)
                stepBulkTrashOperation seqNo trashSeq isEmptyTrash totalCnt rest nextOkAcc nextFailCnt
    BulkRestoreAllTrashFinished seqNo eRes ->
        guardAuthResponse seqNo eRes $ do
            case eRes of
                Left apiErr ->
                    modify $ \ s -> s
                        { isBulkTrashMutating = False
                        , bulkTrashProgress   = Nothing
                        , lastError           = Just (formatApiClientError env.messages apiErr)
                        }
                Right (restoredIds, failCount) -> do
                    let okCount :: Int
                        okCount = length restoredIds

                        failNote :: Text
                        failNote =
                            if failCount > 0
                                then env.messages.noticeBulkFailCountPrefix
                                    <> Txt.pack (show failCount)
                                    <> env.messages.noticeBulkFailCountSuffix
                                    <> env.messages.noticeBulkFailDetailClose
                                else ""
                    modify $ \ s ->
                        let mNotice :: Maybe (NoticePersistence, Text)
                            mNotice
                                | okCount > 0 =
                                    let persist :: NoticePersistence
                                        persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                                    in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeRestoreAllTrash <> failNote)
                                | otherwise = Nothing
                        in  setMaybeNotice mNotice s
                                { isBulkTrashMutating = False
                                , bulkTrashProgress   = Nothing
                                , lastError           =
                                    if okCount == 0 && failCount > 0
                                        then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                        else Nothing
                                }
                    when (okCount > 0) $ do
                        reloadDocumentsForCurrentFilter
                        reloadTagsAndFolders
    RequestEmptyTrash -> do
        st <- get
        when (not st.isBulkTrashMutating && isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $
            modify (\ s -> s { confirmEmptyTrash = True })
    CancelEmptyTrash ->
        modify (\ s -> s { confirmEmptyTrash = False })
    ConfirmEmptyTrash ->
        startBulkTrashOperation True
    BulkEmptyTrashFinished seqNo eRes ->
        guardAuthResponse seqNo eRes $ do
            case eRes of
                Left apiErr ->
                    modify $ \ s -> s
                        { isBulkTrashMutating = False
                        , bulkTrashProgress   = Nothing
                        , lastError           = Just (formatApiClientError env.messages apiErr)
                        }
                Right (deletedIds, failCount) -> do
                    let okCount :: Int
                        okCount = length deletedIds

                        failNote :: Text
                        failNote =
                            if failCount > 0
                                then env.messages.noticeBulkFailCountPrefix
                                    <> Txt.pack (show failCount)
                                    <> env.messages.noticeBulkFailCountSuffix
                                    <> env.messages.noticeBulkFailDetailClose
                                else ""
                    modify $ \ s ->
                        let mNotice :: Maybe (NoticePersistence, Text)
                            mNotice
                                | okCount > 0 =
                                    let persist :: NoticePersistence
                                        persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                                    in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeEmptyTrash <> failNote)
                                | otherwise = Nothing
                        in  setMaybeNotice mNotice s
                                { isBulkTrashMutating = False
                                , bulkTrashProgress   = Nothing
                                , lastError           =
                                    if okCount == 0 && failCount > 0
                                        then Just (env.messages.errServerPrefix <> " (" <> Txt.pack (show failCount) <> ")")
                                        else Nothing
                                }
                    when (okCount > 0) $ do
                        reloadDocumentsForCurrentFilter
                        reloadTagsAndFolders
    RunExtensionCommand extId cmdId -> do
        st <- get
        case st.selectedDocument of
            Just doc
                | not (isTrashed doc)
                    && isNothing st.savingDocument
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc ->
                    if not (Set.member extId st.enabledExtensions)
                        then modify $ \ s -> s
                            { lastError    = Just env.messages.errExtensionNotEnabled
                            , statusNotice = Nothing
                            }
                        else case applyExtensionCommand env.extensions extId cmdId st of
                            Left err ->
                                modify $ \ s -> s
                                    { commandPaletteOpen  = False
                                    , commandPaletteQuery = ""
                                    , lastError           = Just (formatExtensionError env.messages err)
                                    , statusNotice        = Nothing
                                    }
                            Right (nextState, mSummary, mNextSel) -> do
                                let cmdParams :: Map Text Text
                                    cmdParams = Map.findWithDefault Map.empty (extId, cmdId) st.extensionParams

                                    noticeMsg :: Text
                                    noticeMsg = localizeExtensionSummary env.messages extId cmdId cmdParams mSummary

                                    bodyChanged :: Bool
                                    bodyChanged = nextState.draft.body /= st.draft.body
                                modify $ const $ setAutoDismissNotice noticeMsg nextState
                                    { commandPaletteOpen  = False
                                    , commandPaletteQuery = ""
                                    , lastError           = Nothing
                                    }
                                when bodyChanged syncLocalDraftForCurrentState
                                when (bodyChanged || isJust mNextSel) $
                                    syncEditorWithSelection False (fmap (\ sel -> (sel.anchor, sel.headPos)) mNextSel)
                                when (st.macroUiState.macroRecording && isNothing st.macroUiState.macroActiveReplayId) $
                                    io_ (env.sendEditorCmd (CmdMacroAppendStep (MacroExtensionCmd extId cmdId)))
            _ -> pure ()
    DraftsLoaded seqNo eDrafts -> do
        stBefore <- get
        case currentUserId stBefore of
            Just uid | seqNo == stBefore.authSessionSeq -> do
                modify (\ s -> (applyDraftsLoaded env.messages eDrafts s) { draftsLoading = False })
                case eDrafts of
                    Left _ -> pure ()
                    Right drafts -> do
                        let ownedDrafts :: [StoredDraft]
                            ownedDrafts = filterDraftsForOwner uid drafts

                            loadedMap :: Map DocumentId StoredDraft
                            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]
                        case stBefore.selectedDocument of
                            Just doc | not (isCurrentDocumentDirty stBefore || isDraftDirty doc stBefore.draft) ->
                                case reconcileDocumentWithDraft doc (Map.lookup doc.id (Map.union stBefore.storedDrafts loadedMap)) of
                                    RedundantLocalDraft ->
                                        io_ (env.draftStorage.deleteStoredDraft uid doc.id)
                                    RestoreLocalDraft{} ->
                                        syncEditorFromCurrentState False
                                    _ -> pure ()
                            _ -> pure ()
                stAfterDrafts <- get
                -- ドラフト読込が成功・失敗のいずれであっても、OfflineSummariesLoaded および
                -- CursorPositionsLoaded 完了後かつ未選択であれば初期文書オープンを決定的に実行する。
                when (isNothing stAfterDrafts.selectedDocument
                        && not stAfterDrafts.offlineStoreLoading
                        && not stAfterDrafts.cursorPositionsLoading) $
                    maybeOpenInitialDocument seqNo
                stAfterInit <- get
                when (not stAfterInit.offlineStoreLoading
                        && not stAfterInit.cursorPositionsLoading
                        && stAfterInit.networkStatus == NetworkOnline
                        && not (Map.null stAfterInit.pendingSaves))
                    triggerSyncNext
            _ -> pure ()
    DraftStorageEventReceived evt ->
        modify (applyDraftStorageEvent evt)
    ApplyStaleDraft -> do
        st <- get
        case (st.selectedDocument, st.staleDraftPrompt) of
            (Just doc, Just sd)
                | not (isTrashed doc)
                    && sd.docId == doc.id
                    && isNothing st.savingDocument -> do
                    let restoredDraft :: EditorDraft
                        restoredDraft = editorDraftFromStored sd
                    modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftRestored $ syncAllDirtyFlags s
                        { draft              = restoredDraft
                        , editorSyncVersion  = s.editorSyncVersion + 1
                        , editorStats        = computeTextStats (toText restoredDraft.body)
                        , editorViewMode     = normalizeViewMode restoredDraft.format s.editorViewMode
                        , canUndo            = False
                        , canRedo            = False
                        , commandPaletteOpen  = False
                        , commandPaletteQuery = ""
                        , exportModalOpen     = False
                        , diffBeforeSave      = closeDiffBeforeSaveState s.diffBeforeSave
                        , restoredDraftDocId  = Just doc.id
                        , staleDraftPrompt    = Nothing
                        }
                    syncLocalDraftForCurrentState
                    syncEditorFromCurrentState True
            _ -> pure ()
    DiscardCurrentDraft -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just doc
                | isJust st.savingDocument -> pure ()
                | otherwise -> do
                    let isOnlyStalePrompt :: Bool
                        isOnlyStalePrompt = isJust st.staleDraftPrompt
                    if isOnlyStalePrompt
                        then modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded s
                            { storedDrafts     = Map.delete doc.id s.storedDrafts
                            , staleDraftPrompt = Nothing
                            }
                        else do
                            let serverDraft :: EditorDraft
                                serverDraft = draftFromDocument doc
                            modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded $ clearDirtyFlags s
                                { draft              = serverDraft
                                , storedDrafts       = Map.delete doc.id s.storedDrafts
                                , draftSyncState     = DraftSyncIdle
                                , restoredDraftDocId = Nothing
                                , staleDraftPrompt   = Nothing
                                , editorSyncVersion  = s.editorSyncVersion + 1
                                , editorStats        = computeTextStats (toText serverDraft.body)
                                , editorViewMode     = normalizeViewMode serverDraft.format s.editorViewMode
                                , diffBeforeSave     = closeDiffBeforeSaveState s.diffBeforeSave
                                , canUndo            = False
                                , canRedo            = False
                                }
                            syncEditorFromCurrentState True
                    for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid doc.id))
    RecoverOrphanedDraft docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.orphanedDrafts) of
            (Just _, Just _)
                | st.networkStatus /= NetworkOnline || st.isCreatingDocument || st.isImportingDocument -> pure ()
                | isCurrentDocumentDirty st ->
                    modify (\ s -> s { pendingNavigation = Just (NavRecoverOrphanedDraft docId) })
                | otherwise ->
                    executeNavigation (NavRecoverOrphanedDraft docId)
            _ -> pure ()
    OrphanDraftRecovered seqNo oldDocId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            let shouldReloadList :: Bool
                shouldReloadList = stBefore.pendingListReloadAfterCreate
            modify $ \ s ->
                let base :: ClientState
                    base = (applyDocumentCreated env.messages eDoc s)
                        { pendingListReloadAfterCreate = False
                        }
                in  case eDoc of
                        Right _ -> setAutoDismissNotice env.messages.noticeDraftRestored base
                            { orphanedDrafts = Map.delete oldDocId base.orphanedDrafts
                            , storedDrafts   = Map.delete oldDocId base.storedDrafts
                            , filterState    = if shouldReloadList then defaultFilterState else base.filterState
                            }
                        Left _ -> base
            syncEditorFromCurrentState False
            case eDoc of
                Right doc -> do
                    modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                    syncBrowserUrl HistoryPush (RouteDocument doc.id)
                    for_ (currentUserId stBefore) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid oldDocId))
                    when shouldReloadList reloadDocumentsForCurrentFilter
                    reloadTagsAndFolders
                    io_ (env.sendEditorCmd CmdFocus)
                Left _ -> pure ()
    DiscardOrphanedDraft docId -> do
        st <- get
        for_ (Map.lookup docId st.orphanedDrafts) $ \ sd -> do
            modify $ \ s -> setAutoDismissNotice env.messages.noticeDraftDiscarded s
                { orphanedDrafts = Map.delete sd.docId s.orphanedDrafts
                , storedDrafts   = Map.delete sd.docId s.storedDrafts
                }
            for_ (currentUserId st) (\ uid -> io_ (env.draftStorage.deleteStoredDraft uid sd.docId))
    ExportCurrentDocument -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just _  -> do
                let spec :: ExportSpec
                    spec = buildExportSpec st.draft.titleInput st.draft.body st.draft.format
                io (ExportFinished spec.fileName <$> env.fileTransfer.exportFile spec)
    CopyPreviewCode codeTxt ->
        io (PreviewCodeCopied <$> env.fileTransfer.copyText codeTxt)
    PreviewCodeCopied (Right ()) ->
        modify $ \ s -> setAutoDismissNotice env.messages.noticeCodeCopied s
            { lastError = Nothing
            }
    PreviewCodeCopied (Left errTxt) ->
        modify (\ s -> s { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })
    ToggleStatsPopover -> do
        st <- get
        when (isJust st.selectedDocument && isEditorPaneVisible st) $ do
            let opening :: Bool
                opening = not st.statsPopoverOpen
                nextGoalTxt :: Text
                nextGoalTxt = maybe "" (Txt.pack . show) (currentDocWritingGoal st)
            modify $ \ s -> s
                { statsPopoverOpen = opening
                , goalInput        = if opening then nextGoalTxt else s.goalInput
                , goalInputError   = Nothing
                , headerMenuOpen   = False
                , toolbarMenuOpen  = False
                }
    CloseStatsPopover ->
        modify (\ s -> s { statsPopoverOpen = False, goalInputError = Nothing })
    UpdateWritingGoalInput rawTxt ->
        modify (\ s -> s { goalInput = rawTxt, goalInputError = Nothing })
    ApplyWritingGoal -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just doc -> case parseWritingGoalInput st.goalInput of
                Nothing ->
                    modify (\ s -> s { goalInputError = Just env.messages.writingStatsUi.statsGoalInvalidError })
                Just Nothing -> do
                    modify $ \ s -> s
                        { writingGoals         = Map.delete doc.id s.writingGoals
                        , goalInput            = ""
                        , goalInputError       = Nothing
                        , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                        }
                    persistCurrentUserPrefs
                Just (Just validGoal) -> do
                    modify $ \ s -> s
                        { writingGoals         = upsertWritingGoal doc.id validGoal s.writingGoals
                        , goalInput            = Txt.pack (show validGoal)
                        , goalInputError       = Nothing
                        , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                        }
                    persistCurrentUserPrefs
    SetWritingGoalPreset presetVal -> do
        st <- get
        case (st.selectedDocument, sanitizeWritingGoal presetVal) of
            (Just doc, Just validGoal) -> do
                modify $ \ s -> s
                    { writingGoals         = upsertWritingGoal doc.id validGoal s.writingGoals
                    , goalInput            = Txt.pack (show validGoal)
                    , goalInputError       = Nothing
                    , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                    }
                persistCurrentUserPrefs
            _ -> pure ()
    ClearWritingGoal -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just doc -> do
                modify $ \ s -> s
                    { writingGoals         = Map.delete doc.id s.writingGoals
                    , goalInput            = ""
                    , goalInputError       = Nothing
                    , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                    }
                persistCurrentUserPrefs
    OpenExportModal ->
        modify $ \ s ->
            if isJust s.selectedDocument
                then s
                    { exportModalOpen     = True
                    , commandPaletteOpen  = False
                    , commandPaletteQuery = ""
                    , shortcutsModalOpen  = False
                    }
                else s
    CloseExportModal ->
        modify (\ s -> s { exportModalOpen = False })
    SetExportTarget tgt ->
        modify (\ s -> s { exportOptions = s.exportOptions { target = tgt } })
    SetExportBoutenOption bOpt ->
        modify (\ s -> s { exportOptions = s.exportOptions { boutenOption = bOpt } })
    SetExportHtmlBoutenStyle hStyle ->
        modify (\ s -> s { exportOptions = s.exportOptions { htmlBoutenStyle = hStyle } })
    SetExportHtmlWritingDirection hDir ->
        modify (\ s -> s { exportOptions = s.exportOptions { htmlWritingDirection = hDir } })
    ToggleExportStripMarkdown ->
        modify (\ s -> s { exportOptions = s.exportOptions { stripMarkdown = not s.exportOptions.stripMarkdown } })
    ExecuteConvertedExport -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just _  -> do
                let spec :: ExportSpec
                    spec = buildConvertedExportSpec st.draft.titleInput st.draft.body st.draft.format st.exportOptions
                modify (\ s -> s { exportModalOpen = False })
                io (ExportFinished spec.fileName <$> env.fileTransfer.exportFile spec)
    CopyConvertedExport -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just _  -> do
                let spec :: ExportSpec
                    spec = buildConvertedExportSpec st.draft.titleInput st.draft.body st.draft.format st.exportOptions
                modify (\ s -> s { exportModalOpen = False })
                io (ConvertedExportCopied st.authSessionSeq <$> env.fileTransfer.copyText spec.content)
    ConvertedExportCopied seqNo eRes -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eRes of
            Right () ->
                modify $ \ s -> setAutoDismissNotice env.messages.noticeConvertedExportCopied s
                    { lastError = Nothing
                    }
            Left errTxt ->
                modify (\ s -> s { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })
    ExportFinished fileName eRes -> case eRes of
        Right () ->
            modify $ \ s -> setAutoDismissNotice (env.messages.noticeExportedPrefix <> fileName) s
                { lastError = Nothing
                }
        Left errMsg ->
            modify $ \ s -> s
                { lastError = Just (env.messages.errExportFailedPrefix <> " (" <> errMsg <> ")")
                }
    RequestImportDocument -> do
        st <- get
        if isNothing (currentUserProfile st) || st.isImportingDocument || st.isCreatingDocument
            then pure ()
            else if isCurrentDocumentDirty st
                then modify (\ s -> s { pendingNavigation = Just NavImportDocument })
                else do
                    modify (\ s -> s { pendingImportDiscardDocId = Nothing })
                    executeNavigation NavImportDocument
    ImportFilePicked pickRes -> case pickRes of
        FilePickCancelled ->
            modify (\ s -> s { pendingImportDiscardDocId = Nothing })
        FilePickError err ->
            modify (\ s -> s { pendingImportDiscardDocId = Nothing, lastError = Just (formatFileImportError env.messages err) })
        FilePickSelectedMany importedFiles readErrors -> do
            st <- get
            let fromTrash :: Bool
                fromTrash = st.filterState.status == StatusTrashed

                targetFolder :: Maybe FolderPath
                targetFolder = if fromTrash then Nothing else selectedFolderPath st.filterState

                targetTags :: TagSet
                targetTags =
                    if fromTrash
                        then emptyTagSet
                        else case st.filterState.selectedTag of
                            Nothing -> emptyTagSet
                            Just t  -> fromRight emptyTagSet (mkTagSetFromTexts [toText t])

                seqNo :: Int
                seqNo = st.authSessionSeq
            case currentAuthSession st of
                Just session
                    | st.networkStatus == NetworkOnline
                        && not st.isImportingDocument
                        && not st.isCreatingDocument -> do
                        modify $ \ s -> s
                            { isImportingDocument          = True
                            , pendingListReloadAfterImport = fromTrash
                            , lastError                    = Nothing
                            , statusNotice                 = Nothing
                            }
                        withAuthedApi $ \ api -> MultiImportFinished seqNo <$>
                            runMultiImport env.messages api session.csrfToken targetFolder targetTags importedFiles readErrors
                _ | Just uid <- currentUserId st
                  , not st.isImportingDocument
                  , not st.isCreatingDocument ->
                    runOfflineLocalImport uid seqNo fromTrash targetFolder targetTags importedFiles (map (formatFileImportError env.messages) readErrors)
                _ -> modify (\ s -> s { pendingImportDiscardDocId = Nothing })
        FilePickSelected imported -> do
            st <- get
            let fromTrash :: Bool
                fromTrash = st.filterState.status == StatusTrashed

                targetFolder :: Maybe FolderPath
                targetFolder = if fromTrash then Nothing else selectedFolderPath st.filterState

                targetTags :: TagSet
                targetTags =
                    if fromTrash
                        then emptyTagSet
                        else case st.filterState.selectedTag of
                            Nothing -> emptyTagSet
                            Just t  -> fromRight emptyTagSet (mkTagSetFromTexts [toText t])
            case currentAuthSession st of
                Just session
                    | st.networkStatus == NetworkOnline
                        && not st.isImportingDocument
                        && not st.isCreatingDocument ->
                        case prepareImportedDocumentRequest imported targetFolder targetTags of
                            Left err ->
                                modify (\ s -> s { pendingImportDiscardDocId = Nothing, lastError = Just (formatFileImportError env.messages err) })
                            Right createReq -> do
                                modify $ \ s -> s
                                    { isImportingDocument          = True
                                    , pendingListReloadAfterImport = fromTrash
                                    , lastError                    = Nothing
                                    , statusNotice                 = Nothing
                                    }
                                withAuthedApi (\ api -> DocumentImported st.authSessionSeq imported.fileName <$> createDocument api session.csrfToken createReq)
                _ | Just uid <- currentUserId st
                  , not st.isImportingDocument
                  , not st.isCreatingDocument ->
                    runOfflineLocalImport uid st.authSessionSeq fromTrash targetFolder targetTags [imported] []
                _ -> modify (\ s -> s { pendingImportDiscardDocId = Nothing })
    OfflineImportCreated seqNo createdTuples failCount mFirstErr -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
            let okCount :: Int
                okCount = length createdTuples

                mDiscardOldId :: Maybe DocumentId
                mDiscardOldId = if okCount > 0 then stBefore.pendingImportDiscardDocId else Nothing

                mLastDoc :: Maybe Document
                mLastDoc = case reverse createdTuples of
                    ((d, _, _) : _) -> Just d
                    []              -> Nothing

                failSuffix :: Text
                failSuffix
                    | failCount == 0 = ""
                    | otherwise =
                        env.messages.noticeBulkFailCountPrefix
                            <> Txt.pack (show failCount)
                            <> env.messages.noticeBulkFailCountSuffix
                            <> maybe "" (": " <>) mFirstErr
                            <> env.messages.noticeBulkFailDetailClose

                summaryNotice :: Maybe (NoticePersistence, Text)
                summaryNotice
                    | okCount == 0 = Nothing
                    | otherwise =
                        let persist :: NoticePersistence
                            persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                        in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeMultiImportSuffix <> failSuffix)

                summaryErr :: Maybe Text
                summaryErr
                    | okCount > 0 || failCount == 0 = Nothing
                    | otherwise = Just $ case mFirstErr of
                        Just detail -> detail
                        Nothing     -> env.messages.errImportFailedPrefix <> " (" <> Txt.pack (show failCount) <> ")"
            modify $ \ s ->
                let withSelected :: ClientState
                    withSelected = case mLastDoc of
                        Just doc -> applyDocumentCreated env.messages (Right doc) s
                        Nothing  -> s

                    withCaches :: ClientState
                    withCaches = foldl'
                        (\ acc (_, ps, cd) ->
                            let accLru :: ClientState
                                accLru = insertCachedDocWithLru cd acc
                            in  accLru { pendingSaves = enqueuePendingSave ps accLru.pendingSaves }
                        )
                        withSelected
                        createdTuples

                    nextFilter :: FilterState
                    nextFilter =
                        if stBefore.pendingListReloadAfterImport && okCount > 0
                            then defaultFilterState
                            else withCaches.filterState

                    base :: ClientState
                    base = withCaches
                        { isImportingDocument          = False
                        , pendingListReloadAfterImport = False
                        , pendingImportDiscardDocId    = Nothing
                        , storedDrafts                 = maybe withCaches.storedDrafts (`Map.delete` withCaches.storedDrafts) mDiscardOldId
                        , filterState                  = nextFilter
                        , pendingOfflineWrites         = withCaches.pendingOfflineWrites + okCount
                        , lastError                    = summaryErr
                        }
                        & setMaybeNotice summaryNotice
                in  case currentUserId base of
                        Just uid | okCount > 0 ->
                            let (cachedTags, _) = collectCachedTagsAndFolders uid base.cachedDocSummaries
                                cachedFolderRes :: FolderListResponse
                                cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
                                activeSummaries :: [DocumentSummary]
                                activeSummaries = filterOfflineSummariesForState uid base
                            in  base
                                    { availableTags         = cachedTags
                                    , availableFolders      = cachedFolderRes.folders
                                    , folderCountsResponse  = cachedFolderRes
                                    , documentSummaries     = if base.isServingOfflineCache || base.networkStatus == NetworkOffline then activeSummaries else base.documentSummaries
                                    , totalDocuments        = if base.isServingOfflineCache || base.networkStatus == NetworkOffline then length activeSummaries else base.totalDocuments
                                    , isServingOfflineCache = base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)
                                    }
                        _ -> base
            for_ (currentUserId stBefore) $ \ uid ->
                for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
            for_ createdTuples $ \ (doc, ps, cd) ->
                io $ do
                    eCache <- env.offlineStore.putCachedDocument cd
                    eWrite <- env.offlineStore.putPendingSave ps
                    when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated ps.ownerId))
                    pure (OfflineWriteChecked seqNo (Just doc.id) (eWrite >> eCache))
            for_ mLastDoc $ \ doc -> do
                modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                syncBrowserUrl HistoryPush (RouteDocument doc.id)
                syncEditorFromCurrentState False
                io_ (env.sendEditorCmd CmdFocus)
    DocumentImported seqNo fileName eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            let shouldReloadList :: Bool
                shouldReloadList = stBefore.pendingListReloadAfterImport

                mDiscardOldId :: Maybe DocumentId
                mDiscardOldId = case eDoc of
                    Right _ -> stBefore.pendingImportDiscardDocId
                    Left _  -> Nothing
            modify $ \ s ->
                let base :: ClientState
                    base = (applyDocumentCreated env.messages eDoc s)
                        { isImportingDocument          = False
                        , pendingListReloadAfterImport = False
                        , pendingImportDiscardDocId    = Nothing
                        , storedDrafts                 = maybe s.storedDrafts (`Map.delete` s.storedDrafts) mDiscardOldId
                        }
                in  case eDoc of
                        Right _ -> setAutoDismissNotice (env.messages.noticeImportedPrefix <> fileName) base
                            { filterState = if shouldReloadList then defaultFilterState else base.filterState
                            }
                        Left _ -> base
            for_ (currentUserId stBefore) $ \ uid ->
                for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
            syncEditorFromCurrentState False
            case eDoc of
                Right doc -> do
                    modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                    cacheDocumentLocally doc
                    syncBrowserUrl HistoryPush (RouteDocument doc.id)
                    when shouldReloadList reloadDocumentsForCurrentFilter
                    reloadTagsAndFolders
                    io_ (env.sendEditorCmd CmdFocus)
                Left _ -> pure ()
    ToggleRevisionHistory -> do
        st <- get
        case st.selectedDocument of
            Nothing -> pure ()
            Just doc
                | isLocalDocumentId doc.id -> pure ()
                | otherwise ->
                    if st.revisionHistory.isHistoryOpen
                        then modify $ \ s -> s
                            { revisionHistory = resetRevisionHistory s.revisionHistory
                            }
                        else when (isJust (currentAuthSession st) && st.networkStatus == NetworkOnline) $ do
                            modify $ \ s -> s
                                { extensionsPanelOpen = False
                                , revisionHistory     = (resetRevisionHistory s.revisionHistory)
                                    { isHistoryOpen = True
                                    , documentId    = Just doc.id
                                    }
                                , lastError = Nothing
                                }
                            loadRevisionListForDocument doc.id False
    RefreshRevisionHistory -> do
        st <- get
        case st.selectedDocument of
            Just doc | st.revisionHistory.isHistoryOpen ->
                loadRevisionListForDocument doc.id False
            _ -> pure ()
    LoadMoreRevisions -> do
        st <- get
        case st.selectedDocument of
            Just doc
                | st.revisionHistory.isHistoryOpen
                    && not st.revisionHistory.isLoadingList
                    && not st.revisionHistory.isLoadingMore
                    && length st.revisionHistory.revisions < st.revisionHistory.totalRevisions ->
                    loadRevisionListForDocument doc.id True
            _ -> pure ()
    RevisionListLoaded seqNo reqSeq docId isAppend eList ->
        guardAuthResponse seqNo eList $ do
            stBefore <- get
            let prevDetail :: Maybe RevisionDetail
                prevDetail = stBefore.revisionHistory.revisionDetail
            modify (applyRevisionListLoaded env.messages reqSeq docId isAppend eList)
            stAfter <- get
            case eList of
                Right _
                    | stAfter.revisionHistory.isHistoryOpen
                        && stAfter.revisionHistory.documentId == Just docId ->
                        case stAfter.revisionHistory.selectedRevision of
                            Just revNo
                                | fmap (\ d -> (d.documentId, d.revision)) prevDetail /= Just (docId, revNo)
                                    || isNothing stAfter.revisionHistory.revisionDetail ->
                                    loadRevisionDetailForDocument docId revNo
                            _ -> pure ()
                _ -> pure ()
    SelectRevision revNo -> do
        st <- get
        case st.selectedDocument of
            Just doc | st.revisionHistory.isHistoryOpen -> do
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { selectedRevision  = Just revNo
                        , confirmRestoreRev = Nothing
                        }
                    }
                loadRevisionDetailForDocument doc.id revNo
            _ -> pure ()
    RevisionDetailLoaded seqNo reqSeq docId revNo eDetail ->
        guardAuthResponse seqNo eDetail $
            modify (applyRevisionDetailLoaded env.messages reqSeq docId revNo eDetail)
    SetRevisionDetailTab nextTab -> do
        st <- get
        case nextTab of
            RevTabCompare -> do
                let rh :: RevisionHistoryState
                    rh = st.revisionHistory

                    (defFrom, defTo) = defaultComparePair rh.selectedRevision rh.revisions

                    nextFrom :: Maybe RevisionNumber
                    nextFrom = rh.compareFromRev <|> defFrom

                    nextTo :: Maybe RevisionNumber
                    nextTo = rh.compareToRev <|> defTo
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { activeTab      = RevTabCompare
                        , compareFromRev = nextFrom
                        , compareToRev   = nextTo
                        }
                    }
                case (st.selectedDocument, nextFrom, nextTo) of
                    (Just doc, Just fromRev, Just toRev)
                        | isNothing rh.compareResult -> loadRevisionCompare doc.id fromRev toRev
                    _ -> pure ()
            _ ->
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { activeTab     = nextTab
                        , diffLineLimit = defaultDiffLineLimit
                        }
                    }
    SetCompareFromRevision revNo ->
        modify $ \ s -> s
            { revisionHistory = s.revisionHistory { compareFromRev = Just revNo }
            }
    SetCompareToRevision revNo ->
        modify $ \ s -> s
            { revisionHistory = s.revisionHistory { compareToRev = Just revNo }
            }
    SetCompareContextLines rawCtx -> do
        stBefore <- get
        let clampedCtx :: Int
            clampedCtx = max minDiffContextLines (min maxDiffContextLines rawCtx)
        when (clampedCtx /= stBefore.revisionHistory.compareContextLines) $ do
            modify $ \ s -> s
                { revisionHistory = s.revisionHistory
                    { compareContextLines = clampedCtx
                    , diffLineLimit       = defaultDiffLineLimit
                    }
                }
            st <- get
            case (st.selectedDocument, st.revisionHistory.compareFromRev, st.revisionHistory.compareToRev) of
                (Just doc, Just fromRev, Just toRev)
                    | st.revisionHistory.isHistoryOpen
                        && (isJust st.revisionHistory.compareResult || st.revisionHistory.isLoadingCompare)
                        && st.networkStatus == NetworkOnline
                        && isJust (currentAuthSession st) ->
                        loadRevisionCompare doc.id fromRev toRev
                _ -> pure ()
    SetDiffDisplayMode mode ->
        modify (\ s -> s { diffViewMode = mode })
    OpenDiffBeforeSaveModal -> do
        st <- get
        case (currentUserProfile st, st.selectedDocument) of
            (Just _, Just doc)
                | not (isTrashed doc)
                    && isNothing st.savingDocument
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc
                    && st.syncingDocId /= Just doc.id
                    && (not (hasBlockingModalOpen st) || st.diffBeforeSave.diffModalOpen) ->
                    let nextDiffState :: DiffBeforeSaveState
                        nextDiffState = buildDiffBeforeSaveState st.diffBeforeSave.saveDiffContext doc st.draft
                    in  modify $ \ s -> s
                            { diffBeforeSave      = nextDiffState
                            , commandPaletteOpen  = False
                            , commandPaletteQuery = ""
                            , shortcutsModalOpen  = False
                            , exportModalOpen     = False
                            , headerMenuOpen      = False
                            , toolbarMenuOpen     = False
                            , statsPopoverOpen    = False
                            }
            _ -> pure ()
    CloseDiffBeforeSaveModal ->
        modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
    SetDiffBeforeSaveContext rawCtx -> do
        let normalizedCtx :: DiffBeforeSaveContext
            normalizedCtx = case rawCtx of
                SaveDiffContextLines n -> SaveDiffContextLines (max minDiffContextLines n)
                SaveDiffContextFull    -> SaveDiffContextFull
        st <- get
        case st.selectedDocument of
            Just doc | st.diffBeforeSave.diffModalOpen && not (isTrashed doc) ->
                modify $ \ s -> s
                    { diffBeforeSave = buildDiffBeforeSaveState normalizedCtx doc s.draft
                    }
            _ ->
                modify $ \ s -> s
                    { diffBeforeSave = s.diffBeforeSave { saveDiffContext = normalizedCtx }
                    }
    ExpandDiffBeforeSave showAll ->
        modify $ \ s ->
            let cur :: Int
                cur = s.diffBeforeSave.saveDiffLineLimit
                nextLim :: Int
                nextLim
                    | showAll                                = maxBound
                    | cur > maxBound - defaultDiffLineLimit  = maxBound
                    | otherwise                              = cur + defaultDiffLineLimit
            in  s { diffBeforeSave = s.diffBeforeSave { saveDiffLineLimit = nextLim } }
    SaveFromDiffBeforeSave -> do
        st <- get
        case (currentUserProfile st, st.selectedDocument) of
            (Just _, Just doc)
                | st.diffBeforeSave.diffModalOpen
                    && not (isTrashed doc)
                    && isNothing st.savingDocument
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc
                    && isNothing st.conflictMerge
                    && st.syncingDocId /= Just doc.id ->
                    case validateEditorDraft st.draft of
                        Left vErr ->
                            modify $ \ s -> s
                                { diffBeforeSave = s.diffBeforeSave { saveDiffValidation = Just vErr }
                                , lastError      = Just (formatValidationError env.messages vErr)
                                }
                        Right _ -> do
                            modify (\ s -> s { diffBeforeSave = closeDiffBeforeSaveState s.diffBeforeSave })
                            triggerSaveCurrentDocument
            _ -> pure ()
    CompareRevisions -> do
        st <- get
        case (st.selectedDocument, st.revisionHistory.compareFromRev, st.revisionHistory.compareToRev) of
            (Just doc, Just fromRev, Just toRev) | st.revisionHistory.isHistoryOpen ->
                loadRevisionCompare doc.id fromRev toRev
            _ -> pure ()
    RevisionsCompared seqNo reqSeq docId eCmp ->
        guardAuthResponse seqNo eCmp $
            modify (applyRevisionCompareLoaded env.messages reqSeq docId eCmp)
    RequestRestoreRevision revNo -> do
        st <- get
        case (currentAuthSession st, st.selectedDocument) of
            (Just _, Just doc)
                | not (isTrashed doc)
                    && isNothing st.restoringRevisionDoc
                    && isNothing st.mutatingDocumentId
                    && isNothing st.savingDocument
                    && st.syncingDocId /= Just doc.id
                    && revNo /= doc.revision ->
                    modify $ \ s -> s
                        { revisionHistory = s.revisionHistory { confirmRestoreRev = Just revNo }
                        }
            _ -> pure ()
    CancelRestoreRevision ->
        modify $ \ s -> s
            { revisionHistory = s.revisionHistory { confirmRestoreRev = Nothing }
            }
    ConfirmRestoreRevision revNo -> do
        st <- get
        case (currentAuthSession st, st.selectedDocument) of
            (Just session, Just doc)
                | not (isTrashed doc)
                    && isNothing st.restoringRevisionDoc
                    && isNothing st.mutatingDocumentId
                    && isNothing st.savingDocument
                    && st.syncingDocId /= Just doc.id -> do
                    let req :: RestoreRevisionRequest
                        req = RestoreRevisionRequest
                            { baseRevision = Just doc.revision
                            }
                    modify $ \ s -> s
                        { restoringRevisionDoc = Just doc.id
                        , revisionHistory      = s.revisionHistory { confirmRestoreRev = Nothing }
                        , lastError            = Nothing
                        , statusNotice         = Nothing
                        }
                    withAuthedApi (\ api -> RevisionRestored st.authSessionSeq doc.id <$> restoreDocumentRevision api session.csrfToken doc.id revNo req)
            _ ->
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory { confirmRestoreRev = Nothing }
                    }
    RevisionRestored seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            when (stBefore.restoringRevisionDoc == Just docId) $ do
                modify (applyRevisionRestored env.messages docId eDoc)
                case eDoc of
                    Right doc -> do
                        cacheDocumentLocally doc
                        stAfter <- get
                        for_ (currentUserId stAfter) $ \ uid -> do
                            io_ $ do
                                env.draftStorage.deleteStoredDraft uid doc.id
                                env.offlineStore.deletePendingSave uid doc.id
                                env.offlineStore.deleteSyncConflict uid doc.id
                            io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                        when (fmap (.id) stAfter.selectedDocument == Just doc.id) $ do
                            syncEditorFromCurrentState True
                            when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                                loadRevisionListForDocument doc.id False
                    Left _ -> pure ()
    NetworkStatusChanged nextStatus -> do
        modify (applyNetworkStatusChanged nextStatus)
        case nextStatus of
            NetworkOffline -> releaseSyncLockIfHeld
            NetworkOnline -> do
                modify (\ s -> s { syncSkippedDocIds = Set.empty })
                io (HealthChecked <$> fetchHealth env.apiClient)
                st <- get
                case st.authState of
                    AuthAuthenticated{} -> do
                        unless (Map.null st.pendingSaves) triggerSyncNext
                        triggerPreferencesAndCursorsSync
                    AuthOfflineCached{} ->
                        triggerRevalidateOfflineAuth False
                    _ -> pure ()
    OfflineStoreLoaded seqNo eCached ePending eConflicts -> do
        st <- get
        when (seqNo == st.authSessionSeq && isJust (currentUserProfile st)) $ do
            modify (applyOfflineStoreLoaded eCached ePending eConflicts)
            postOfflineStoreLoaded seqNo
    OfflineSummariesLoaded seqNo eSummaries ePending eConflicts -> do
        st <- get
        when (seqNo == st.authSessionSeq && isJust (currentUserProfile st)) $ do
            modify (applyOfflineSummariesLoaded eSummaries ePending eConflicts)
            postOfflineStoreLoaded seqNo
    CursorPositionsLoaded seqNo uid ePositions -> do
        st <- get
        when (seqNo == st.authSessionSeq && currentUserId st == Just uid) $ do
            modify $ \ s ->
                let loadedMap :: Map DocumentId DocumentCursorPosition
                    loadedMap = case ePositions of
                        Right items -> filterCursorPositionsForUser uid items
                        Left _      -> Map.empty
                in  s
                        { cursorPositions        = mergeLoadedCursorPositions s.dirtyCursorDocIds s.cursorPositions loadedMap
                        , cursorPositionsLoading = False
                        }
            stAfterLoad <- get
            for_ stAfterLoad.cursorPendingServerResp $ \ pendingSrv -> do
                modify (\ s -> s { cursorPendingServerResp = Nothing })
                reconcileServerCursorPositions uid pendingSrv
            stAfter <- get
            when (not stAfter.offlineStoreLoading && not stAfter.draftsLoading) $ do
                when (isNothing stAfter.selectedDocument) $
                    maybeOpenInitialDocument seqNo
                stFinal <- get
                when (stFinal.networkStatus == NetworkOnline && not (Map.null stFinal.pendingSaves))
                    triggerSyncNext
    CachedDocumentLoaded seqNo docId isAutoOpen mFallbackErr eCached -> do
        st <- get
        when (seqNo == st.authSessionSeq && st.openingDocumentId == Just docId) $
            let mPending :: Maybe PendingSyncSave
                mPending = Map.lookup docId st.pendingSaves

                mHistoryMode :: Maybe HistoryMode
                mHistoryMode = st.openingHistoryMode

                wasDeepLink :: Bool
                wasDeepLink = st.openingFromDeepLink
            in  case (currentUserId st, eCached) of
                    (Just uid, Right (Just cached)) | cached.ownerId == uid -> do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending
                        modify $ \ s ->
                            let withLru :: ClientState
                                withLru = insertCachedDocWithLru (cached { document = effectiveDoc }) s

                                opened :: ClientState
                                opened = applyDocumentLoaded env.messages docId (Right effectiveDoc) withLru
                            in  if isAutoOpen
                                    then opened
                                    else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument effectiveDoc.id))
                        syncEditorForOpen False
                    (Just uid, _) | Just ps <- mPending, ps.ownerId == uid -> do
                        let fallbackDoc :: Document
                            fallbackDoc = documentFromPendingSave ps
                        modify $ \ s ->
                            let opened :: ClientState
                                opened = applyDocumentLoaded env.messages docId (Right fallbackDoc) s
                            in  if isAutoOpen
                                    then opened
                                    else setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument fallbackDoc.id))
                        syncEditorForOpen False
                    _ -> case mFallbackErr of
                        Just apiErr -> do
                            modify (applyDocumentLoaded env.messages docId (Left apiErr))
                            if wasDeepLink
                                then reconcileFailedDeepLinkRoute
                                else syncEditorFromCurrentState False
                        Nothing -> do
                            let errDetail :: Text
                                errDetail = case eCached of
                                    Left dbErr -> env.messages.errOfflinePersistPrefix <> " (" <> dbErr <> ")"
                                    Right _
                                        | wasDeepLink -> env.messages.errDeepLinkOfflineUnavailable
                                        | otherwise   -> env.messages.errNotFoundMessage
                            modify $ \ s -> s
                                { openingDocumentId   = Nothing
                                , autoOpeningDraftId  = Nothing
                                , openingHistoryMode  = Nothing
                                , openingFromDeepLink = False
                                , mobilePane          = if isAutoOpen || wasDeepLink then PaneList else s.mobilePane
                                , lastError           =
                                    if isAutoOpen
                                        then s.lastError
                                        else Just errDetail
                                }
                            when wasDeepLink reconcileFailedDeepLinkRoute
    OfflineWriteChecked seqNo mDocId eRes -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eRes of
            Right () ->
                modify $ \ s -> s
                    { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = maybe s.failedOfflineWriteDocIds (`Set.delete` s.failedOfflineWriteDocIds) mDocId
                    }
            Left errMsg ->
                modify $ \ s -> s
                    { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = maybe s.failedOfflineWriteDocIds (`Set.insert` s.failedOfflineWriteDocIds) mDocId
                    , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                    , statusNotice             = Nothing
                    }
    PendingSavePersisted seqNo docId persistedAt eWrite eCache -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eWrite of
            Right () -> do
                modify $ \ s -> s
                    { pendingSaves             = Map.adjust (\ ps -> ps { queuedAt = persistedAt }) docId s.pendingSaves
                    , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                    , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                    , lastError                = case eCache of
                        Left cacheErr -> Just (env.messages.errOfflinePersistPrefix <> " (" <> cacheErr <> ")")
                        Right ()      -> s.lastError
                    }
                stAfter <- get
                case stAfter.pendingNavAfterSave of
                    Just (navDocId, nav) | navDocId == docId -> do
                        modify (\ s -> s { pendingNavAfterSave = Nothing })
                        unless (isCurrentDocumentDirty stAfter) $ case nav of
                            NavImportDocument ->
                                modify (setStickyNotice env.messages.noticeSavedRetryImport)
                            _ -> executeNavigation nav
                    _ -> pure ()
            Left errMsg ->
                modify $ \ s ->
                    let mRollback :: Maybe (Document, Maybe PendingSyncSave)
                        mRollback = Map.lookup docId s.pendingSaveRollbacks

                        isSelected :: Bool
                        isSelected = fmap (.id) s.selectedDocument == Just docId

                        restoredPending :: Map DocumentId PendingSyncSave
                        restoredPending = case mRollback of
                            Just (_, Just prevPs) -> Map.insert docId prevPs s.pendingSaves
                            _                     -> Map.delete docId s.pendingSaves

                        restoredSelected :: Maybe Document
                        restoredSelected = case (isSelected, mRollback) of
                            (True, Just (prevDoc, _)) -> Just prevDoc
                            _                         -> s.selectedDocument

                        restoredCached :: Map DocumentId CachedDocument
                        restoredCached = case mRollback of
                            Just (prevDoc, _) -> Map.adjust (\ cd -> cd { document = prevDoc }) docId s.cachedDocuments
                            Nothing           -> s.cachedDocuments

                        restoredCachedSummaries :: Map DocumentId CachedDocumentSummary
                        restoredCachedSummaries = case mRollback of
                            Just (prevDoc, _) -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (toDocumentSummary prevDoc) cs.cachedAt) docId s.cachedDocSummaries
                            Nothing           -> s.cachedDocSummaries

                        restoredDocSummaries :: [DocumentSummary]
                        restoredDocSummaries = case mRollback of
                            Just (prevDoc, _) ->
                                let prevSum :: DocumentSummary
                                    prevSum = toDocumentSummary prevDoc
                                in  sortDocumentSummaries s.filterState.sortOrder
                                        (map (\ item -> if item.id == docId then prevSum else item) s.documentSummaries)
                            Nothing -> s.documentSummaries

                        baseRolled :: ClientState
                        baseRolled = s
                            { selectedDocument         = restoredSelected
                            , documentSummaries        = restoredDocSummaries
                            , cachedDocuments          = restoredCached
                            , cachedDocSummaries       = restoredCachedSummaries
                            , pendingSaves             = restoredPending
                            , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                            , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                            , failedOfflineWriteDocIds = Set.insert docId s.failedOfflineWriteDocIds
                            , pendingNavAfterSave      = Nothing
                            , diffBeforeSave           =
                                if isSelected
                                    then closeDiffBeforeSaveState s.diffBeforeSave
                                    else s.diffBeforeSave
                            , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                            , statusNotice             = Nothing
                            }
                    in  if isSelected
                            then syncAllDirtyFlags baseRolled
                            else baseRolled
    CachedDocWriteChecked seqNo eRes -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eRes of
            Right () -> pure ()
            Left errMsg ->
                modify $ \ s -> s
                    { lastError = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                    }
    TriggerSyncQueue -> do
        modify (\ s -> s { syncSkippedDocIds = Set.empty })
        st <- get
        case st.authState of
            AuthOfflineCached{} ->
                triggerRevalidateOfflineAuth True
            _ ->
                if st.networkStatus == NetworkOffline
                    then io (HealthChecked <$> fetchHealth env.apiClient)
                    else do
                        case st.connectionStatus of
                            ConnError{} -> io (HealthChecked <$> fetchHealth env.apiClient)
                            _           -> pure ()
                        triggerSyncNext
                        when (st.prefsLocalLoaded || st.prefsDirty || not (Set.null st.dirtyCursorDocIds))
                            triggerPreferencesAndCursorsSync
    SyncLockAcquired seqNo acquired -> do
        st <- get
        if seqNo == st.authSessionSeq
            then do
                let shouldRetry :: Bool
                    shouldRetry = not acquired && st.retrySyncAfterLockFail
                modify $ \ s -> s
                    { syncLockRequesting     = False
                    , syncLockHeld           = acquired
                    , retrySyncAfterLockFail = False
                    }
                if acquired
                    then executeSyncNextItem
                    else when shouldRetry triggerSyncNext
            else when acquired (io_ env.offlineStore.releaseSyncLock)
    TabEventReceived ev -> do
        st <- get
        let authSeq :: Int
            authSeq = st.authSessionSeq
        case (currentUserId st, ev) of
            (Just curUid, TabAuthStateChanged mNextUid)
                | mNextUid /= Just curUid ->
                    handleAuthUserMismatch
            (Just uid, TabDocSaved evUid mOldId newDocId _rev) | uid == evUid -> do
                let matchSelected :: Bool
                    matchSelected = case st.selectedDocument of
                        Just selDoc -> selDoc.id == newDocId || mOldId == Just selDoc.id
                        Nothing     -> False

                    promotedSelected :: Bool
                    promotedSelected = case (mOldId, st.selectedDocument) of
                        (Just oldId, Just selDoc) -> selDoc.id == oldId && oldId /= newDocId
                        _                         -> False

                    isDirtySelected :: Bool
                    isDirtySelected = matchSelected && isCurrentDocumentDirty st
                modify $ \ s ->
                    let promotedDoc :: Maybe Document
                        promotedDoc = case (promotedSelected, s.selectedDocument) of
                            (True, Just selDoc) -> Just Document
                                { id        = newDocId
                                , title     = selDoc.title
                                , body      = selDoc.body
                                , format    = selDoc.format
                                , folder    = selDoc.folder
                                , tags      = selDoc.tags
                                , isPinned  = selDoc.isPinned
                                , revision  = selDoc.revision
                                , createdAt = selDoc.createdAt
                                , updatedAt = selDoc.updatedAt
                                , deletedAt = selDoc.deletedAt
                                }
                            _ -> s.selectedDocument

                        nextStoredDrafts :: Map DocumentId StoredDraft
                        nextStoredDrafts = case mOldId of
                            Just oldId | oldId /= newDocId ->
                                case Map.lookup oldId s.storedDrafts of
                                    Just oldSd | promotedSelected && isDirtySelected ->
                                        let migrated :: StoredDraft
                                            migrated = StoredDraft newDocId oldSd.ownerId oldSd.titleInput oldSd.body oldSd.format oldSd.folderInput oldSd.tagsInput oldSd.baseUpdatedAt oldSd.savedAt
                                        in  Map.insert newDocId migrated (Map.delete oldId s.storedDrafts)
                                    _ -> Map.delete oldId s.storedDrafts
                            _ -> s.storedDrafts
                    in  s
                            { selectedDocument         = promotedDoc
                            , storedDrafts             = nextStoredDrafts
                            , cursorPositions          = maybe s.cursorPositions (\ oldId -> renameCursorPositionInMap uid oldId newDocId s.cursorPositions) mOldId
                            , dirtyCursorDocIds        = maybe s.dirtyCursorDocIds (\ oldId -> renameDocIdInSet oldId newDocId s.dirtyCursorDocIds) mOldId
                            , cursorTouchedInSession   = maybe s.cursorTouchedInSession (\ oldId -> renameDocIdInSet oldId newDocId s.cursorTouchedInSession) mOldId
                            , cursorNeedsStamp         = maybe s.cursorNeedsStamp (\ oldId -> renameDocIdInSet oldId newDocId s.cursorNeedsStamp) mOldId
                            , writingGoals             = maybe s.writingGoals (\ oldId -> renameWritingGoalInMap oldId newDocId s.writingGoals) mOldId
                            , recentDocIds             = maybe s.recentDocIds (\ oldId -> renameMruItem oldId newDocId s.recentDocIds) mOldId
                            , cachedDocuments          = maybe id Map.delete mOldId s.cachedDocuments
                            , cachedDocSummaries       = maybe id Map.delete mOldId s.cachedDocSummaries
                            , pendingSaves             = maybe id Map.delete mOldId (Map.delete newDocId s.pendingSaves)
                            , syncSkippedDocIds        = maybe id Set.delete mOldId (Set.delete newDocId s.syncSkippedDocIds)
                            , syncConflicts            = maybe id Map.delete mOldId (Map.delete newDocId s.syncConflicts)
                            , failedOfflineWriteDocIds = maybe id Set.delete mOldId (Set.delete newDocId s.failedOfflineWriteDocIds)
                            , pendingSaveRollbacks     = maybe id Map.delete mOldId (Map.delete newDocId s.pendingSaveRollbacks)
                            , conflictWriteRollbacks   = maybe id Map.delete mOldId (Map.delete newDocId s.conflictWriteRollbacks)
                            }
                            & (if isDirtySelected then setStickyNotice env.messages.noticeOtherTabUpdated else id)
                for_ mOldId $ \ oldId ->
                    io_ (env.offlineStore.renameCursorPosition uid oldId newDocId)
                when promotedSelected $
                    for_ mOldId $ \ oldId -> do
                        io_ (env.sendEditorCmd (CmdRenameDocumentId (toText oldId) (toText newDocId)))
                        io_ (env.draftStorage.deleteStoredDraft uid oldId)
                        stAfterPromote <- get
                        when (isShowingDocumentUrl stAfterPromote) $
                            syncBrowserUrl HistoryReplace (RouteDocument newDocId)
                        when isDirtySelected syncLocalDraftForCurrentState
                when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $ do
                    when (matchSelected && not isDirtySelected && isNothing st.savingDocument) $
                        withAuthedApi (\ api -> TabDocReloaded authSeq newDocId False <$> getDocument api newDocId)
                    when (isNothing st.savingDocument && isNothing st.syncingDocId) reloadDocumentsForCurrentFilter
            (Just uid, TabDocPinned evUid docId nextPinned) | uid == evUid ->
                modify (applyPinFlagToState docId nextPinned)
            (Just uid, TabDocDeleted evUid docId deleteKind) | uid == evUid -> do
                let matchSelected :: Bool
                    matchSelected = fmap (.id) st.selectedDocument == Just docId

                    isDirtySelected :: Bool
                    isDirtySelected = matchSelected && isCurrentDocumentDirty st

                    isPermanent :: Bool
                    isPermanent = case deleteKind of
                        TabPermanentDelete -> True
                        TabSoftDelete{}    -> False

                    shouldClearLocalSelected :: Bool
                    shouldClearLocalSelected =
                        isPermanent
                            && matchSelected
                            && not isDirtySelected
                            && (isLocalDocumentId docId || st.networkStatus == NetworkOffline || isNothing (currentAuthSession st))

                    becameTrashedOffline :: Bool
                    becameTrashedOffline =
                        not shouldClearLocalSelected
                            && matchSelected
                            && not isDirtySelected
                            && (st.networkStatus == NetworkOffline || isNothing (currentAuthSession st))
                            && case (deleteKind, st.selectedDocument) of
                                (TabSoftDelete (Just _), Just selDoc) -> isNothing selDoc.deletedAt
                                _                                     -> False

                    markDocTrashed :: Maybe UTCTime -> Document -> Document
                    markDocTrashed mTs d = Document
                        { id        = d.id
                        , title     = d.title
                        , body      = d.body
                        , format    = d.format
                        , folder    = d.folder
                        , tags      = d.tags
                        , isPinned  = False
                        , revision  = d.revision
                        , createdAt = d.createdAt
                        , updatedAt = d.updatedAt
                        , deletedAt = mTs <|> d.deletedAt
                        }

                    markSummaryTrashed :: Maybe UTCTime -> DocumentSummary -> DocumentSummary
                    markSummaryTrashed mTs ds = DocumentSummary
                        { id        = ds.id
                        , title     = ds.title
                        , format    = ds.format
                        , folder    = ds.folder
                        , tags      = ds.tags
                        , isPinned  = False
                        , revision  = ds.revision
                        , createdAt = ds.createdAt
                        , updatedAt = ds.updatedAt
                        , deletedAt = mTs <|> ds.deletedAt
                        }
                modify $ \ s ->
                    let nextCachedDocs :: Map DocumentId CachedDocument
                        nextCachedDocs = case deleteKind of
                            TabPermanentDelete -> Map.delete docId s.cachedDocuments
                            TabSoftDelete mTs  -> Map.adjust (\ cd -> cd { document = markDocTrashed mTs cd.document }) docId s.cachedDocuments

                        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                        nextCachedSummaries = case deleteKind of
                            TabPermanentDelete -> Map.delete docId s.cachedDocSummaries
                            TabSoftDelete mTs  -> Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (markSummaryTrashed mTs cs.summary) cs.cachedAt) docId s.cachedDocSummaries

                        nextSelectedDoc :: Maybe Document
                        nextSelectedDoc
                            | shouldClearLocalSelected = Nothing
                            | matchSelected && not isDirtySelected = case deleteKind of
                                TabSoftDelete mTs | st.networkStatus == NetworkOffline || isNothing (currentAuthSession st) ->
                                    fmap (markDocTrashed mTs) s.selectedDocument
                                _ -> s.selectedDocument
                            | otherwise = s.selectedDocument

                        base :: ClientState
                        base = (if shouldClearLocalSelected then clearDirtyFlags else id) s
                            { confirmSoftDelete        = if s.confirmSoftDelete == Just docId then Nothing else s.confirmSoftDelete
                            , confirmPermanentDelete   = if isPermanent && s.confirmPermanentDelete == Just docId then Nothing else s.confirmPermanentDelete
                            , pendingSaves             = Map.delete docId s.pendingSaves
                            , syncSkippedDocIds        = Set.delete docId s.syncSkippedDocIds
                            , syncConflicts            = if isPermanent then Map.delete docId s.syncConflicts else s.syncConflicts
                            , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                            , conflictWriteRollbacks   = if isPermanent then Map.delete docId s.conflictWriteRollbacks else s.conflictWriteRollbacks
                            , storedDrafts             = if isDirtySelected then s.storedDrafts else Map.delete docId s.storedDrafts
                            , orphanedDrafts           = if isPermanent then Map.delete docId s.orphanedDrafts else s.orphanedDrafts
                            , cursorPositions          = if isPermanent then Map.delete docId s.cursorPositions else s.cursorPositions
                            , dirtyCursorDocIds        = if isPermanent then Set.delete docId s.dirtyCursorDocIds else s.dirtyCursorDocIds
                            , cursorTouchedInSession   = if isPermanent then Set.delete docId s.cursorTouchedInSession else s.cursorTouchedInSession
                            , cursorNeedsStamp         = if isPermanent then Set.delete docId s.cursorNeedsStamp else s.cursorNeedsStamp
                            , writingGoals             = if isPermanent then Map.delete docId s.writingGoals else s.writingGoals
                            , recentDocIds             = removeMruItem docId s.recentDocIds
                            , cachedDocuments          = nextCachedDocs
                            , cachedDocSummaries       = nextCachedSummaries
                            , selectedDocument         = nextSelectedDoc
                            , editorSyncVersion        = if becameTrashedOffline then s.editorSyncVersion + 1 else s.editorSyncVersion
                            , openingDocumentId        = if shouldClearLocalSelected && s.openingDocumentId == Just docId then Nothing else s.openingDocumentId
                            , restoredDraftDocId       = if shouldClearLocalSelected && s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                            , staleDraftPrompt         = if shouldClearLocalSelected then case s.staleDraftPrompt of
                                Just sd | sd.docId == docId -> Nothing
                                other                       -> other
                                else s.staleDraftPrompt
                            , draft                    = if shouldClearLocalSelected then emptyEditorDraft else s.draft
                            , editorStats              = if shouldClearLocalSelected then emptyEditorStats else s.editorStats
                            , extensionsPanelOpen      = not shouldClearLocalSelected && s.extensionsPanelOpen
                            , mobilePane               = if shouldClearLocalSelected then PaneList else s.mobilePane
                            }
                            & (if matchSelected then setStickyNotice env.messages.noticeOtherTabDeleted else id)
                    in  if base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)
                            then
                                let activeSummaries :: [DocumentSummary]
                                    activeSummaries = filterOfflineSummariesForState uid base

                                    (cachedTags, _) = collectCachedTagsAndFolders uid base.cachedDocSummaries
                                    cachedFolderRes :: FolderListResponse
                                    cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
                                in  base
                                        { documentSummaries    = activeSummaries
                                        , totalDocuments       = length activeSummaries
                                        , availableTags        = cachedTags
                                        , availableFolders     = cachedFolderRes.folders
                                        , folderCountsResponse = cachedFolderRes
                                        }
                            else base
                when isPermanent $
                    io_ (env.offlineStore.deleteCursorPosition uid docId)
                when shouldClearLocalSelected $ do
                    resetEditorForDocumentLeave
                    syncBrowserUrl HistoryReplace RouteHome
                when becameTrashedOffline (syncEditorFromCurrentState False)
                when (st.networkStatus == NetworkOnline && isJust (currentAuthSession st)) $ do
                    when (matchSelected && not isDirtySelected && isNothing st.savingDocument && not (isLocalDocumentId docId)) $
                        withAuthedApi (\ api -> TabDocReloaded authSeq docId True <$> getDocument api docId)
                    when (isNothing st.savingDocument) reloadDocumentsForCurrentFilter
            (Just uid, TabPendingUpdated evUid) | uid == evUid ->
                io $ do
                    eSummaries <- env.offlineStore.listCachedDocumentSummaries
                    ePending   <- env.offlineStore.listPendingSaves
                    TabPendingReloaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts
            (Just uid, TabSyncLockReleased evUid) | uid == evUid ->
                if st.syncLockRequesting
                    then modify (\ s -> s { retrySyncAfterLockFail = True })
                    else when (not (Map.null st.pendingSaves) && isNothing st.syncingDocId && not st.syncLockHeld)
                        triggerSyncNext
            (Just uid, TabUserPrefsUpdated evUid) | uid == evUid ->
                unless st.prefsPushInFlight $
                    io (UserExtensionPrefsLoaded authSeq st.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
            _ -> pure ()
    TabDocReloaded seqNo docId fromDelete eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            when (fmap (.id) st.selectedDocument == Just docId) $
                case eDoc of
                    Right doc -> do
                        cacheDocumentLocally doc
                        if isCurrentDocumentDirty st || st.hasPendingEditorBody || isJust st.savingDocument
                            then modify (setStickyNotice env.messages.noticeOtherTabUpdated)
                            else do
                                let bodyUnchanged :: Bool
                                    bodyUnchanged =
                                        fmap (.body) st.selectedDocument == Just doc.body
                                            && st.draft.body == doc.body

                                    editorConfigChanged :: Bool
                                    editorConfigChanged =
                                        fmap (.deletedAt) st.selectedDocument /= Just doc.deletedAt
                                            || fmap (.format) st.selectedDocument /= Just doc.format
                                modify $ \ s -> clearDirtyFlags s
                                    { selectedDocument  = Just doc
                                    , draft             = draftFromDocument doc
                                    , editorStats       = computeTextStats (toText doc.body)
                                    , editorViewMode    = normalizeViewMode doc.format s.editorViewMode
                                    , editorSyncVersion = if bodyUnchanged && not editorConfigChanged then s.editorSyncVersion else s.editorSyncVersion + 1
                                    , canUndo           = bodyUnchanged && s.canUndo
                                    , canRedo           = bodyUnchanged && s.canRedo
                                    }
                                when (not bodyUnchanged || editorConfigChanged) (syncEditorFromCurrentState False)
                    Left err | fromDelete && isNotFoundError err -> do
                        modify $ \ s -> clearDirtyFlags s
                            { selectedDocument    = Nothing
                            , draft               = emptyEditorDraft
                            , editorStats         = emptyEditorStats
                            , cursorPositions        = Map.delete docId s.cursorPositions
                            , dirtyCursorDocIds      = Set.delete docId s.dirtyCursorDocIds
                            , cursorTouchedInSession = Set.delete docId s.cursorTouchedInSession
                            , cursorNeedsStamp       = Set.delete docId s.cursorNeedsStamp
                            , writingGoals           = Map.delete docId s.writingGoals
                            , extensionsPanelOpen = False
                            , mobilePane          = PaneList
                            }
                            & setStickyNotice env.messages.noticeOtherTabDeleted
                        for_ (currentUserId st) (\ uid -> io_ (env.offlineStore.deleteCursorPosition uid docId))
                        resetEditorForDocumentLeave
                        syncBrowserUrl HistoryReplace RouteHome
                    Left _ -> pure ()
    TabPendingReloaded seqNo eSummaries ePending eConflicts -> do
        st <- get
        case currentUserId st of
            Just uid | seqNo == st.authSessionSeq -> do
                modify $ \ s ->
                    let loadedSummaries :: Map DocumentId CachedDocumentSummary
                        loadedSummaries = case eSummaries of
                            Right items -> Map.fromList [ (cs.summary.id, cs) | cs <- items, cs.ownerId == uid ]
                            Left _      -> Map.empty

                        nextSummariesMap :: Map DocumentId CachedDocumentSummary
                        nextSummariesMap =
                            if isRight eSummaries
                                then Map.union loadedSummaries s.cachedDocSummaries
                                else s.cachedDocSummaries

                        loadedPending :: Map DocumentId PendingSyncSave
                        loadedPending = case ePending of
                            Right items -> Map.fromList [ (ps.docId, ps) | ps <- items, ps.ownerId == uid ]
                            Left _      -> s.pendingSaves

                        nextPending :: Map DocumentId PendingSyncSave
                        nextPending =
                            if isJust s.syncingDocId || s.pendingOfflineWrites > 0
                                then mergeLoadedPendingSaves s.pendingSaves loadedPending
                                else loadedPending

                        nextConflicts :: Map DocumentId SyncConflict
                        nextConflicts = case eConflicts of
                            Right items -> Map.fromList [ (sc.docId, sc) | sc <- items, sc.ownerId == uid ]
                            Left _      -> s.syncConflicts

                        -- 他タブで更新された文書の旧メモリ LRU キャッシュが最新サマリ・本文検索をシャドウしないよう追い出す
                        updatedIds :: Set DocumentId
                        updatedIds = Set.union (Map.keysSet loadedSummaries) (Map.keysSet loadedPending)

                        base :: ClientState
                        base = s
                            { cachedDocuments    = Map.withoutKeys s.cachedDocuments updatedIds
                            , cachedDocSummaries = nextSummariesMap
                            , pendingSaves       = nextPending
                            , syncConflicts      = nextConflicts
                            }

                        (cachedTags, _) = collectCachedTagsAndFolders uid nextSummariesMap
                        cachedFolderRes :: FolderListResponse
                        cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status nextSummariesMap
                    in  if base.isServingOfflineCache
                            then
                                let activeSummaries :: [DocumentSummary]
                                    activeSummaries = filterOfflineSummariesForState uid base
                                in  base
                                        { documentSummaries    = activeSummaries
                                        , totalDocuments       = length activeSummaries
                                        , availableTags        = cachedTags
                                        , availableFolders     = cachedFolderRes.folders
                                        , folderCountsResponse = cachedFolderRes
                                        }
                            else base
                stAfter <- get
                when stAfter.isServingOfflineCache $
                    let q :: Text
                        q = Txt.strip stAfter.filterState.searchInput
                    in  unless (Txt.null q) $
                            io (OfflineBodySearchFinished seqNo stAfter.listRequestSeq <$> env.offlineStore.searchCachedDocumentIds uid q)
                when (stAfter.networkStatus == NetworkOnline
                        && not (Map.null stAfter.pendingSaves)
                        && isNothing stAfter.syncingDocId
                        && not stAfter.syncLockHeld
                        && not stAfter.syncLockRequesting)
                    triggerSyncNext
            _ -> pure ()
    OfflineBodySearchFinished seqNo reqSeq eMatchedIds -> do
        st <- get
        case (currentUserId st, eMatchedIds) of
            (Just uid, Right matchedIds)
                | seqNo == st.authSessionSeq
                    && reqSeq == st.listRequestSeq
                    && st.isServingOfflineCache ->
                    modify $ \ s ->
                        let matchedSet :: Set DocumentId
                            matchedSet = Set.fromList matchedIds

                            -- ステータス・タグ・フォルダ条件をフィルタしつつ、本文一致した文書 ID を追加合成する
                            candidateSummaries :: [CachedDocumentSummary]
                            candidateSummaries =
                                [ cs
                                | (docId, cs) <- Map.toList s.cachedDocSummaries
                                , Set.member docId matchedSet
                                ]

                            bodyMatchedSummaries :: [DocumentSummary]
                            bodyMatchedSummaries = filterCachedSummariesWithFilter
                                uid
                                s.filterState.status
                                ""
                                s.filterState.selectedTag
                                (filterStateToFolderFilter s.filterState)
                                s.filterState.sortOrder
                                candidateSummaries

                            combinedMap :: Map DocumentId DocumentSummary
                            combinedMap = Map.fromList
                                [ (item.id, item)
                                | item <- s.documentSummaries <> bodyMatchedSummaries
                                ]

                            merged :: [DocumentSummary]
                            merged = sortDocumentSummaries s.filterState.sortOrder (Map.elems combinedMap)
                        in  s
                                { documentSummaries = merged
                                , totalDocuments    = length merged
                                }
            _ -> pure ()
    StoredDraftProbed seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $
            case eDoc of
                Left err | isNotFoundError err ->
                    modify $ \ s -> case Map.lookup docId s.storedDrafts of
                        Just sd -> s { orphanedDrafts = Map.insert docId sd s.orphanedDrafts }
                        Nothing -> s
                _ -> pure ()
    SyncConflictPersisted seqNo docId eWrite -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case eWrite of
            Right () ->
                modify $ \ s -> s
                    { pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                    , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                    , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                    }
            Left errMsg ->
                modify $ \ s ->
                    let mRollback :: Maybe (Maybe PendingSyncSave, Maybe SyncConflict)
                        mRollback = Map.lookup docId s.conflictWriteRollbacks

                        restoredPending :: Map DocumentId PendingSyncSave
                        restoredPending = case mRollback of
                            Just (Just prevPs, _) -> Map.insert docId prevPs s.pendingSaves
                            Just (Nothing, _)     -> Map.delete docId s.pendingSaves
                            Nothing               -> s.pendingSaves

                        restoredConflicts :: Map DocumentId SyncConflict
                        restoredConflicts = case mRollback of
                            Just (_, Just prevSc) -> Map.insert docId prevSc s.syncConflicts
                            Just (_, Nothing)     -> Map.delete docId s.syncConflicts
                            Nothing               -> s.syncConflicts
                    in  s
                            { pendingSaves             = restoredPending
                            , syncConflicts            = restoredConflicts
                            , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                            , pendingOfflineWrites     = max 0 (s.pendingOfflineWrites - 1)
                            , failedOfflineWriteDocIds = Set.insert docId s.failedOfflineWriteDocIds
                            , lastError                = Just (env.messages.errOfflinePersistPrefix <> " (" <> errMsg <> ")")
                            , statusNotice             = Nothing
                            }
    SyncItemCompleted seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            when (stBefore.syncingDocId == Just docId) $ case eDoc of
                Right doc -> do
                    let idChanged :: Bool
                        idChanged = docId /= doc.id

                        isSameSelected :: Bool
                        isSameSelected =
                            fmap (.id) stBefore.selectedDocument == Just docId
                                || fmap (.id) stBefore.selectedDocument == Just doc.id

                        mSentItem :: Maybe PendingSyncSave
                        mSentItem = stBefore.syncingItem <|> Map.lookup docId stBefore.pendingSaves

                        sentDraft :: EditorDraft
                        sentDraft = case mSentItem of
                            Just ps -> draftFromPendingSave ps
                            Nothing -> draftFromDocument doc

                        mergedDraft :: EditorDraft
                        mergedDraft =
                            if isSameSelected
                                then mergeDraftAfterSave sentDraft (draftFromDocument doc) stBefore.draft
                                else stBefore.draft

                        stillDirty :: Bool
                        stillDirty = isSameSelected && (stBefore.hasPendingEditorBody || isDraftDirty doc mergedDraft)

                        -- 同期通信中に実質ペイロードが異なる新しい未同期保存が積まれていた場合は削除せず最新 baseRevision へ引き継ぐ
                        mSupersededPending :: Maybe PendingSyncSave
                        mSupersededPending = case (mSentItem, Map.lookup docId stBefore.pendingSaves) of
                            (Just sent, Just cur)
                                | hasPendingSavePayloadDiff sent cur -> Just PendingSyncSave
                                    { docId         = doc.id
                                    , ownerId       = cur.ownerId
                                    , title         = cur.title
                                    , body          = cur.body
                                    , format        = cur.format
                                    , folder        = cur.folder
                                    , tags          = cur.tags
                                    , isPinned      = cur.isPinned
                                    , baseRevision  = doc.revision
                                    , baseUpdatedAt = Just doc.updatedAt
                                    , baseMetadata  = Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned))
                                    , isLocalCreate = False
                                    , queuedAt      = cur.queuedAt
                                    }
                            _ -> Nothing
                    modify $ \ s ->
                        let basePending :: Map DocumentId PendingSyncSave
                            basePending = Map.delete docId (Map.delete doc.id s.pendingSaves)

                            nextPending :: Map DocumentId PendingSyncSave
                            nextPending = case mSupersededPending of
                                Just newer -> Map.insert doc.id newer basePending
                                Nothing    -> basePending

                            nextCached :: Map DocumentId CachedDocument
                            nextCached = if idChanged then Map.delete docId s.cachedDocuments else s.cachedDocuments

                            nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                            nextCachedSummaries = if idChanged then Map.delete docId s.cachedDocSummaries else s.cachedDocSummaries

                            nextStoredDrafts :: Map DocumentId StoredDraft
                            nextStoredDrafts =
                                let cleanedOld :: Map DocumentId StoredDraft
                                    cleanedOld = Map.delete docId s.storedDrafts
                                in  if isSameSelected
                                        then
                                            if stillDirty
                                                then cleanedOld
                                                else Map.delete doc.id cleanedOld
                                        else case (idChanged, Map.lookup docId s.storedDrafts) of
                                            (True, Just oldDraft) ->
                                                let migrated :: StoredDraft
                                                    migrated = StoredDraft
                                                        { docId         = doc.id
                                                        , ownerId       = oldDraft.ownerId
                                                        , titleInput    = oldDraft.titleInput
                                                        , body          = oldDraft.body
                                                        , format        = oldDraft.format
                                                        , folderInput   = oldDraft.folderInput
                                                        , tagsInput     = oldDraft.tagsInput
                                                        , baseUpdatedAt = doc.updatedAt
                                                        , savedAt       = oldDraft.savedAt
                                                        }
                                                in  Map.insert doc.id migrated cleanedOld
                                            _ -> Map.delete doc.id cleanedOld

                            nextConflicts :: Map DocumentId SyncConflict
                            nextConflicts = Map.delete docId (Map.delete doc.id s.syncConflicts)

                            summary :: DocumentSummary
                            summary = toDocumentSummary doc

                            nextSummaries :: [DocumentSummary]
                            nextSummaries = case s.filterState.status of
                                StatusTrashed -> s.documentSummaries
                                _             ->
                                    if any (\ item -> item.id == docId || item.id == doc.id) s.documentSummaries
                                        then sortDocumentSummaries s.filterState.sortOrder (summary : filter (\ item -> item.id /= docId && item.id /= doc.id) s.documentSummaries)
                                        else s.documentSummaries
                        in  (if isSameSelected then syncDirtyFlagsKeepPending else id) s
                                { syncingDocId             = Nothing
                                , syncingItem              = Nothing
                                , syncSkippedDocIds        = Set.delete docId (Set.delete doc.id s.syncSkippedDocIds)
                                , pendingSaves             = nextPending
                                , pendingOfflineWrites     = s.pendingOfflineWrites + 1
                                , failedOfflineWriteDocIds = Set.delete docId (Set.delete doc.id s.failedOfflineWriteDocIds)
                                , pendingSaveRollbacks     = Map.delete docId (Map.delete doc.id s.pendingSaveRollbacks)
                                , conflictWriteRollbacks   = Map.delete docId (Map.delete doc.id s.conflictWriteRollbacks)
                                , cachedDocuments          = nextCached
                                , cachedDocSummaries = nextCachedSummaries
                                , storedDrafts       = nextStoredDrafts
                                , cursorPositions    =
                                    if idChanged
                                        then maybe s.cursorPositions (\ uid -> renameCursorPositionInMap uid docId doc.id s.cursorPositions) (currentUserId s)
                                        else s.cursorPositions
                                , dirtyCursorDocIds  =
                                    if idChanged && (Set.member docId s.dirtyCursorDocIds || Map.member docId s.cursorPositions)
                                        then Set.insert doc.id (Set.delete docId s.dirtyCursorDocIds)
                                        else s.dirtyCursorDocIds
                                , cursorTouchedInSession =
                                    if idChanged
                                        then renameDocIdInSet docId doc.id s.cursorTouchedInSession
                                        else s.cursorTouchedInSession
                                , cursorNeedsStamp   =
                                    if idChanged
                                        then renameDocIdInSet docId doc.id s.cursorNeedsStamp
                                        else s.cursorNeedsStamp
                                , writingGoals       =
                                    if idChanged
                                        then renameWritingGoalInMap docId doc.id s.writingGoals
                                        else s.writingGoals
                                , recentDocIds       =
                                    if idChanged
                                        then renameMruItem docId doc.id s.recentDocIds
                                        else s.recentDocIds
                                , syncConflicts      = nextConflicts
                                , documentSummaries  = nextSummaries
                                , selectedDocument   = if isSameSelected then Just doc else s.selectedDocument
                                , draft              = mergedDraft
                                , openingDocumentId  =
                                    if idChanged && s.openingDocumentId == Just docId
                                        then Just doc.id
                                        else s.openingDocumentId
                                , pendingDeepLinkDocId =
                                    if idChanged && s.pendingDeepLinkDocId == Just docId
                                        then Just doc.id
                                        else s.pendingDeepLinkDocId
                                , restoredDraftDocId =
                                    if idChanged && s.restoredDraftDocId == Just docId
                                        then if stillDirty then Just doc.id else Nothing
                                        else s.restoredDraftDocId
                                , editorSyncVersion  = if isSameSelected && not stillDirty then s.editorSyncVersion + 1 else s.editorSyncVersion
                                , editorStats        = if isSameSelected && not stillDirty then computeTextStats (toText doc.body) else s.editorStats
                                , connectionStatus   = ConnOnline
                                , networkStatus      = NetworkOnline
                                , lastError          =
                                    let nextSkipped :: Set DocumentId
                                        nextSkipped = Set.delete docId (Set.delete doc.id s.syncSkippedDocIds)
                                    in  if Set.null nextSkipped then Nothing else s.lastError
                                }
                                & (if Map.null nextPending then setAutoDismissNotice env.messages.noticeSyncCompleted else id)
                    cacheDocumentLocally doc
                    when (idChanged && Map.member docId stBefore.writingGoals) $ do
                        modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                        persistCurrentUserPrefs
                    stPostSync <- get
                    let mMigratedDraft :: Maybe StoredDraft
                        mMigratedDraft =
                            if idChanged && not isSameSelected
                                then Map.lookup doc.id stPostSync.storedDrafts
                                else Nothing
                    io $ do
                        let mUid :: Maybe UserId
                            mUid = currentUserId stPostSync
                        eWrite <- case mSupersededPending of
                            Just newer -> do
                                res <- env.offlineStore.putPendingSave newer
                                when (idChanged && isRight res) $
                                    for_ mUid (\ uid -> env.offlineStore.deletePendingSave uid docId)
                                pure res
                            Nothing -> do
                                for_ mUid (\ uid -> env.offlineStore.deletePendingSave uid docId)
                                pure (Right ())
                        for_ mUid $ \ uid -> do
                            env.offlineStore.deleteSyncConflict uid docId
                            when idChanged $ do
                                env.offlineStore.deleteCachedDocument uid docId
                                env.offlineStore.deleteSyncConflict uid doc.id
                                env.draftStorage.deleteStoredDraft uid docId
                                env.offlineStore.renameCursorPosition uid docId doc.id
                        for_ mMigratedDraft env.draftStorage.scheduleSaveDraft
                        when (isSameSelected && not stillDirty) $
                            for_ mUid (\ uid -> env.draftStorage.deleteStoredDraft uid doc.id)
                        pure (OfflineWriteChecked seqNo (Just doc.id) eWrite)
                    when isSameSelected $ do
                        when idChanged $ do
                            io_ (env.sendEditorCmd (CmdRenameDocumentId (toText docId) (toText doc.id)))
                            when (isShowingDocumentUrl stPostSync) $
                                syncBrowserUrl HistoryReplace (RouteDocument doc.id)
                        if stillDirty
                            then syncLocalDraftForCurrentState
                            else syncEditorFromCurrentState False
                    -- 同期中に別経路 (自動ドラフト復元・一覧クリック・popstate) で同文書を開き始めていた場合、
                    -- 後着の古い CachedDocumentLoaded を待たず最新サーバ確定版で即座に開き切る。
                    when (not isSameSelected && stBefore.openingDocumentId == Just docId) $ do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe doc (`applyPendingSaveToDocument` doc) mSupersededPending

                            mHistoryMode :: Maybe HistoryMode
                            mHistoryMode = if idChanged then Just HistoryReplace else stBefore.openingHistoryMode
                        modify $ \ s ->
                            applyDocumentLoaded env.messages doc.id (Right effectiveDoc) (s { openingDocumentId = Just doc.id })
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument doc.id))
                        syncEditorForOpen False
                    stAfter <- get
                    for_ (currentUserId stAfter) $ \ uid ->
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid (if idChanged then Just docId else Nothing) doc.id doc.revision))
                    flushDirtyCursorsToServer
                    if Map.null stAfter.pendingSaves
                        then do
                            releaseSyncLockIfHeld
                            reloadDocumentsForCurrentFilter
                            reloadTagsAndFolders
                        else triggerSyncNext
                Left err
                    | isNetworkError err -> do
                        modify $ \ s -> s
                            { syncingDocId  = Nothing
                            , syncingItem   = Nothing
                            , networkStatus = NetworkOffline
                            }
                        releaseSyncLockIfHeld
                    | isConflictError err || isNotFoundError err || isPermanentSyncError err -> do
                        let reasonText :: Text
                            reasonText
                                | isNotFoundError err        = env.messages.errSyncNotFoundReason
                                | isDocumentInTrashError err = env.messages.errSyncInTrashReason
                                | isConflictError err        = env.messages.errSyncConflictReason
                                | otherwise                  = env.messages.errSyncPermanentPrefix <> formatApiClientError env.messages err

                            conflictKind :: ConflictKind
                            conflictKind
                                | isNotFoundError err        = ConflictServerNotFound
                                | isDocumentInTrashError err = ConflictInTrash
                                | isConflictError err        = ConflictRevisionMismatch
                                | otherwise                  = ConflictPermanentRejected
                        case stBefore.syncingItem <|> Map.lookup docId stBefore.pendingSaves of
                            Nothing ->
                                modify (\ s -> s { syncingDocId = Nothing, syncingItem = Nothing })
                            Just pendingItem -> do
                                let provisionalConflict :: SyncConflict
                                    provisionalConflict = SyncConflict
                                        { docId      = docId
                                        , ownerId    = pendingItem.ownerId
                                        , localSave  = pendingItem
                                        , detectedAt = pendingItem.queuedAt
                                        , reason     = reasonText
                                        , kind       = conflictKind
                                        }
                                modify $ \ s -> s
                                    { syncingDocId           = Nothing
                                    , syncingItem            = Nothing
                                    , syncSkippedDocIds      = Set.delete docId s.syncSkippedDocIds
                                    , pendingSaves           = Map.delete docId s.pendingSaves
                                    , syncConflicts          = Map.insert docId provisionalConflict s.syncConflicts
                                    , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) docId (Map.lookup docId s.pendingSaves, Map.lookup docId s.syncConflicts) s.conflictWriteRollbacks
                                    , pendingOfflineWrites   = s.pendingOfflineWrites + 1
                                    , lastError              = Nothing
                                    }
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    eWrite <- env.offlineStore.putSyncConflict provisionalConflict { detectedAt = now }
                                    when (isRight eWrite) $ do
                                        env.offlineStore.deletePendingSave pendingItem.ownerId docId
                                        env.offlineStore.broadcastTabEvent (TabPendingUpdated pendingItem.ownerId)
                                    pure (SyncConflictPersisted seqNo docId eWrite)
                        stAfter <- get
                        if Map.null stAfter.pendingSaves
                            then do
                                releaseSyncLockIfHeld
                                reloadDocumentsForCurrentFilter
                            else triggerSyncNext
                    | otherwise -> do
                        -- 5xx 等の一時エラーは当パス内のみスキップして後続文書の同期を継続する (Head-of-line blocking 回避)
                        modify $ \ s -> s
                            { syncingDocId      = Nothing
                            , syncingItem       = Nothing
                            , syncSkippedDocIds = Set.insert docId s.syncSkippedDocIds
                            , lastError         = Just (formatApiClientError env.messages err)
                            }
                        triggerSyncNext
    ApplyConflictLocalCopy docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just _, Just conflict)
                | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                    if isCurrentDocumentDirty st
                        then modify (\ s -> s { pendingNavigation = Just (NavApplyConflictLocal docId) })
                        else executeNavigation (NavApplyConflictLocal docId)
            _ -> pure ()
    ConflictLocalApplyLoaded seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            st <- get
            case Map.lookup docId st.syncConflicts of
                Nothing -> pure ()
                Just conflict -> case eDoc of
                    Right serverDoc
                        | isTrashed serverDoc ->
                            markConflictInTrash docId conflict
                        | otherwise -> do
                            cacheDocumentLocally serverDoc
                            applyConflictToEditor serverDoc conflict
                    Left _ ->
                        case fmap (.document) (Map.lookup docId st.cachedDocuments) of
                            Just cachedDoc
                                | isTrashed cachedDoc -> markConflictInTrash docId conflict
                                | otherwise           -> applyConflictToEditor cachedDoc conflict
                            Nothing -> pure ()
    RecoverConflictAsNewDocument docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just _, Just conflict)
                | st.networkStatus == NetworkOnline
                    && not st.isCreatingDocument
                    && not st.isImportingDocument ->
                    -- 同一文書を開いており、かつ現在のドラフトが退避済みの conflict.localSave と完全一致している場合のみ
                    -- 不要な未保存確認モーダルをスキップする (退避後に追記編集がある場合は確認モーダルで保護する)。
                    let isUnmodifiedSameConflictDraft :: Bool
                        isUnmodifiedSameConflictDraft =
                            fmap (.id) st.selectedDocument == Just docId
                                && not st.hasPendingEditorBody
                                && case validateEditorDraft st.draft of
                                    Right req ->
                                        req.title == conflict.localSave.title
                                            && req.body == conflict.localSave.body
                                            && req.format == conflict.localSave.format
                                            && req.folder == conflict.localSave.folder
                                            && req.tags == conflict.localSave.tags
                                    Left _ -> False
                    in  if isCurrentDocumentDirty st && not isUnmodifiedSameConflictDraft
                            then modify (\ s -> s { pendingNavigation = Just (NavRecoverConflictAsNew docId) })
                            else executeNavigation (NavRecoverConflictAsNew docId)
            _ -> pure ()
    ConflictRecoveredAsNew seqNo oldDocId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            let shouldReloadList :: Bool
                shouldReloadList = stBefore.pendingListReloadAfterCreate
            modify $ \ s ->
                let base :: ClientState
                    base = (applyDocumentCreated env.messages eDoc s)
                        { pendingListReloadAfterCreate = False
                        }
                in  case eDoc of
                        Right _ -> setAutoDismissNotice env.messages.noticeConflictRecovered base
                            { syncConflicts          = Map.delete oldDocId base.syncConflicts
                            , conflictWriteRollbacks = Map.delete oldDocId base.conflictWriteRollbacks
                            , storedDrafts           = Map.delete oldDocId base.storedDrafts
                            , filterState            = if shouldReloadList then defaultFilterState else base.filterState
                            }
                        Left _ -> base
            syncEditorFromCurrentState False
            case eDoc of
                Right doc -> do
                    modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                    cacheDocumentLocally doc
                    syncBrowserUrl HistoryPush (RouteDocument doc.id)
                    for_ (currentUserId stBefore) $ \ uid ->
                        io_ $ do
                            env.offlineStore.deleteSyncConflict uid oldDocId
                            env.draftStorage.deleteStoredDraft uid oldDocId
                            env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                            env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision)
                    when shouldReloadList reloadDocumentsForCurrentFilter
                    reloadTagsAndFolders
                    io_ (env.sendEditorCmd CmdFocus)
                Left _ -> pure ()
    DismissSyncConflict docId -> do
        st <- get
        let shouldDeleteDraft :: Bool
            shouldDeleteDraft =
                fmap (.id) st.selectedDocument /= Just docId || not (isCurrentDocumentDirty st)
        modify $ \ s -> s
            { syncConflicts            = Map.delete docId s.syncConflicts
            , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
            , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
            , storedDrafts             = if shouldDeleteDraft then Map.delete docId s.storedDrafts else s.storedDrafts
            , restoredDraftDocId       = if shouldDeleteDraft && s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
            , staleDraftPrompt         = case s.staleDraftPrompt of
                Just sd | shouldDeleteDraft && sd.docId == docId -> Nothing
                other                                            -> other
            , conflictMerge            = case s.conflictMerge of
                Just (MergeLoading _ mid) | mid == docId      -> Nothing
                Just (MergeReady ms)      | ms.docId == docId -> Nothing
                other                                         -> other
            }
            & setAutoDismissNotice env.messages.noticeConflictDismissed
        for_ (currentUserId st) $ \ uid ->
            io_ $ do
                env.offlineStore.deleteSyncConflict uid docId
                when shouldDeleteDraft (env.draftStorage.deleteStoredDraft uid docId)
                env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
    OpenConflictMerge docId -> do
        st <- get
        case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
            (Just _, Just conflict)
                | st.networkStatus == NetworkOnline
                    && isNothing st.conflictMerge
                    && isMergeableConflict conflict -> do
                let nextSeq :: Int
                    nextSeq = st.mergeRequestSeq + 1

                    authSeq :: Int
                    authSeq = st.authSessionSeq
                modify $ \ s -> s
                    { mergeRequestSeq = nextSeq
                    , conflictMerge   = Just (MergeLoading nextSeq docId)
                    , lastError       = Nothing
                    }
                withAuthedApi $ \ api -> do
                    eServerDoc <- getDocument api docId
                    eBaseRev   <- getDocumentRevision api docId conflict.localSave.baseRevision
                    pure (ConflictMergeLoaded authSeq nextSeq docId eServerDoc eBaseRev)
            _ -> pure ()
    ConflictMergeLoaded seqNo reqSeq docId eServerDoc eBaseRev -> do
        let firstAuthErr :: Either ApiClientError ()
            firstAuthErr = case (eServerDoc, eBaseRev) of
                (Left err, _) | isUnauthorizedError err || isAuthMismatchError err -> Left err
                (_, Left err) | isUnauthorizedError err || isAuthMismatchError err -> Left err
                _                                                                  -> Right ()
        guardAuthResponse seqNo firstAuthErr $ do
            st <- get
            case (st.conflictMerge, Map.lookup docId st.syncConflicts) of
                (Just (MergeLoading activeSeq activeDocId), Just conflict)
                    | activeSeq == reqSeq && activeDocId == docId ->
                        case (eServerDoc, eBaseRev) of
                            (Right serverDoc, _) | isTrashed serverDoc ->
                                markConflictInTrash docId conflict
                            (Right serverDoc, Right baseDetail) -> do
                                let outcome :: MergeOutcome
                                    outcome = mergeThreeWay
                                        (toText baseDetail.body)
                                        (toText conflict.localSave.body)
                                        (toText serverDoc.body)

                                    session :: MergeSession
                                    session = MergeSession
                                        { docId                 = docId
                                        , baseRevision          = conflict.localSave.baseRevision
                                        , baseTitle             = baseDetail.title
                                        , baseFormat            = baseDetail.format
                                        , serverDocument        = serverDoc
                                        , localSave             = conflict.localSave
                                        , baseBody              = baseDetail.body
                                        , mergeOutcome          = outcome
                                        , choices               = Map.empty
                                        , metadataChoices       = initialMergeMetadataChoices baseDetail conflict.localSave serverDoc
                                        , isSavingMerge         = False
                                        , expandedCleanRegions  = Set.empty
                                        , lastJumpedConflictIdx = Nothing
                                        }
                                modify $ \ s -> s
                                    { conflictMerge = Just (MergeReady session)
                                    , lastError     = Nothing
                                    }
                            (Left err, _) ->
                                modify $ \ s -> s
                                    { conflictMerge = Nothing
                                    , lastError     = Just (formatApiClientError env.messages err)
                                    }
                            (_, Left err) ->
                                modify $ \ s -> s
                                    { conflictMerge = Nothing
                                    , lastError     = Just (formatApiClientError env.messages err)
                                    }
                _ -> pure ()
    SelectMergeChoice idx choice ->
        modify $ \ s -> case s.conflictMerge of
            Just (MergeReady ms) | not ms.isSavingMerge ->
                s
                    { conflictMerge = Just (MergeReady ms { choices = Map.insert idx choice ms.choices })
                    , lastError     = Nothing
                    }
            _ -> s
    SelectMergeMetadataChoice field metaChoice ->
        modify $ \ s -> case s.conflictMerge of
            Just (MergeReady ms) | not ms.isSavingMerge ->
                s
                    { conflictMerge = Just (MergeReady ms { metadataChoices = Map.insert field metaChoice ms.metadataChoices })
                    , lastError     = Nothing
                    }
            _ -> s
    SelectAllMergeChoices choice ->
        modify $ \ s -> case s.conflictMerge of
            Just (MergeReady ms) | not ms.isSavingMerge ->
                let allChoices :: Map Int ConflictChoice
                    allChoices = Map.fromList [ (i, choice) | i <- [0 .. ms.mergeOutcome.conflictCount - 1] ]

                    nextMeta :: Map MetadataField MetadataChoice
                    nextMeta = case choice of
                        ChooseOurs ->
                            -- 一括「自分の変更を採用」でも、ローカル未変更・サーバ側のみ変更されたメタデータは保護する。
                            let pickOursProtected :: Eq a => Maybe a -> a -> a -> MetadataChoice
                                pickOursProtected (Just baseVal) oursVal theirsVal
                                    | oursVal == baseVal && theirsVal /= baseVal = MetaChooseTheirs
                                pickOursProtected _ _ _ = MetaChooseOurs
                            in  Map.fromList
                                    [ (MetaFieldTitle,  pickOursProtected (Just ms.baseTitle)  ms.localSave.title  ms.serverDocument.title)
                                    , (MetaFieldFormat, pickOursProtected (Just ms.baseFormat) ms.localSave.format ms.serverDocument.format)
                                    , (MetaFieldFolder, pickOursProtected (fmap (.folder) ms.localSave.baseMetadata) ms.localSave.folder ms.serverDocument.folder)
                                    , (MetaFieldTags,   pickOursProtected (fmap (.tags)   ms.localSave.baseMetadata) ms.localSave.tags   ms.serverDocument.tags)
                                    , (MetaFieldPinned, case ms.localSave.isPinned of
                                        Just localPin -> pickOursProtected (ms.localSave.baseMetadata >>= (.isPinned)) localPin ms.serverDocument.isPinned
                                        Nothing       -> MetaChooseTheirs
                                      )
                                    ]
                        ChooseTheirs -> Map.fromList
                            [ (MetaFieldTitle,  MetaChooseTheirs)
                            , (MetaFieldFormat, MetaChooseTheirs)
                            , (MetaFieldFolder, MetaChooseTheirs)
                            , (MetaFieldTags,   MetaChooseTheirs)
                            , (MetaFieldPinned, MetaChooseTheirs)
                            ]
                        _ -> ms.metadataChoices
                in  s
                        { conflictMerge = Just (MergeReady ms { choices = allChoices, metadataChoices = nextMeta })
                        , lastError     = Nothing
                        }
            _ -> s
    SaveResolvedMerge -> do
        st <- get
        case (currentAuthSession st, st.conflictMerge) of
            (Just session, Just (MergeReady ms)) | not ms.isSavingMerge ->
                case resolveMergeOutcome ms.choices ms.mergeOutcome of
                    Left _ ->
                        modify (\ s -> s { lastError = Just env.messages.errMergeUnresolved })
                    Right mergedText ->
                        case validateDocumentBody (DocumentBody mergedText) of
                            Left vErr ->
                                modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                            Right validBody -> do
                                let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, resolvedPinned) =
                                        resolveMergeMetadata ms

                                    updateReq :: UpdateDocumentRequest
                                    updateReq = UpdateDocumentRequest
                                        { title         = resolvedTitle
                                        , body          = validBody
                                        , format        = resolvedFormat
                                        , folder        = resolvedFolder
                                        , tags          = resolvedTags
                                        , isPinned      = resolvedPinned
                                        , baseRevision  = Just ms.serverDocument.revision
                                        , baseUpdatedAt = Just ms.serverDocument.updatedAt
                                        }
                                modify $ \ s -> s
                                    { conflictMerge = Just (MergeReady ms { isSavingMerge = True })
                                    , lastError     = Nothing
                                    }
                                withAuthedApi (\ api -> ConflictMergeSaved st.authSessionSeq ms.docId <$> updateDocument api session.csrfToken ms.docId updateReq)
            _ -> pure ()
    ConflictMergeSaved seqNo docId eDoc ->
        guardAuthResponse seqNo eDoc $ do
            stBefore <- get
            case eDoc of
                Right doc -> do
                    let shouldOpenOrSync :: Bool
                        shouldOpenOrSync =
                            isNothing stBefore.selectedDocument
                                || fmap (.id) stBefore.selectedDocument == Just doc.id
                    modify $ \ s ->
                        let summary :: DocumentSummary
                            summary = toDocumentSummary doc

                            nextSummaries :: [DocumentSummary]
                            nextSummaries = case s.filterState.status of
                                StatusTrashed -> s.documentSummaries
                                _             ->
                                    if any (\ item -> item.id == doc.id) s.documentSummaries
                                        then sortDocumentSummaries s.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) s.documentSummaries)
                                        else s.documentSummaries
                        in  (if shouldOpenOrSync then clearDirtyFlags else id) s
                                { conflictMerge            = Nothing
                                , syncConflicts            = Map.delete doc.id s.syncConflicts
                                , pendingSaves             = Map.delete doc.id s.pendingSaves
                                , storedDrafts             = Map.delete doc.id s.storedDrafts
                                , failedOfflineWriteDocIds = Set.delete doc.id s.failedOfflineWriteDocIds
                                , pendingSaveRollbacks     = Map.delete doc.id s.pendingSaveRollbacks
                                , conflictWriteRollbacks   = Map.delete doc.id s.conflictWriteRollbacks
                                , documentSummaries  = nextSummaries
                                , selectedDocument     = if shouldOpenOrSync then Just doc else s.selectedDocument
                                , pendingDeepLinkDocId = if shouldOpenOrSync then Nothing else s.pendingDeepLinkDocId
                                , draft                = if shouldOpenOrSync then draftFromDocument doc else s.draft
                                , draftSyncState     = if shouldOpenOrSync then DraftSyncIdle else s.draftSyncState
                                , restoredDraftDocId = if shouldOpenOrSync then Nothing else s.restoredDraftDocId
                                , staleDraftPrompt   = if shouldOpenOrSync then Nothing else s.staleDraftPrompt
                                , editorSyncVersion  = if shouldOpenOrSync then s.editorSyncVersion + 1 else s.editorSyncVersion
                                , editorStats        = if shouldOpenOrSync then computeTextStats (toText doc.body) else s.editorStats
                                , editorViewMode     = if shouldOpenOrSync then normalizeViewMode doc.format s.editorViewMode else s.editorViewMode
                                , canUndo            = not shouldOpenOrSync && s.canUndo
                                , canRedo            = not shouldOpenOrSync && s.canRedo
                                , lastError          = Nothing
                                }
                                & setAutoDismissNotice env.messages.noticeMergeSaved
                    cacheDocumentLocally doc
                    stAfter <- get
                    for_ (currentUserId stAfter) $ \ uid ->
                        io_ $ do
                            env.offlineStore.deleteSyncConflict uid doc.id
                            env.offlineStore.deletePendingSave uid doc.id
                            env.draftStorage.deleteStoredDraft uid doc.id
                    when shouldOpenOrSync $ do
                        syncEditorFromCurrentState True
                        syncBrowserUrl HistoryPush (RouteDocument doc.id)
                    for_ (currentUserId stAfter) $ \ uid ->
                        io_ (env.offlineStore.broadcastTabEvent (TabDocSaved uid Nothing doc.id doc.revision))
                    when (stAfter.revisionHistory.isHistoryOpen && stAfter.revisionHistory.documentId == Just doc.id) $
                        loadRevisionListForDocument doc.id False
                    reloadDocumentsForCurrentFilter
                    reloadTagsAndFolders
                Left err ->
                    case stBefore.conflictMerge of
                        Just (MergeReady ms) | ms.docId == docId && isDocumentInTrashError err ->
                            case Map.lookup docId stBefore.syncConflicts of
                                Just conflict -> markConflictInTrash docId conflict
                                Nothing ->
                                    modify $ \ s -> s
                                        { conflictMerge = Nothing
                                        , lastError     = Just env.messages.errSyncInTrashReason
                                        }
                        Just (MergeReady ms) | ms.docId == docId && isConflictError err -> do
                            -- 連続 409 時はユーザーが手動解決・編集済みだった本文とメタデータを保持したまま
                            -- 最新サーバ版を再取得し、再マージセッションへ引き継ぐ。
                            let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, resolvedPinned) = resolveMergeMetadata ms

                                resolvedBody :: DocumentBody
                                resolvedBody = case resolveMergeOutcome ms.choices ms.mergeOutcome of
                                    Right mergedTxt -> DocumentBody mergedTxt
                                    Left _          -> ms.localSave.body

                                preservedLocal :: PendingSyncSave
                                preservedLocal = PendingSyncSave
                                    { docId         = ms.localSave.docId
                                    , ownerId       = ms.localSave.ownerId
                                    , title         = resolvedTitle
                                    , body          = resolvedBody
                                    , format        = resolvedFormat
                                    , folder        = resolvedFolder
                                    , tags          = resolvedTags
                                    , isPinned      = resolvedPinned
                                    , baseRevision  = ms.serverDocument.revision
                                    , baseUpdatedAt = Just ms.serverDocument.updatedAt
                                    , baseMetadata  = Just (BaseMetadataSnapshot ms.serverDocument.folder ms.serverDocument.tags (Just ms.serverDocument.isPinned))
                                    , isLocalCreate = False
                                    , queuedAt      = ms.localSave.queuedAt
                                    }

                                nextReqSeq :: Int
                                nextReqSeq = stBefore.mergeRequestSeq + 1
                            modify $ \ s -> s
                                { mergeRequestSeq = nextReqSeq
                                , conflictMerge   = Just (MergeReady ms { isSavingMerge = True })
                                , lastError       = Nothing
                                }
                            withAuthedApi (\ api -> ConflictMergeReloaded seqNo nextReqSeq docId preservedLocal <$> getDocument api docId)
                        _ ->
                            modify $ \ s -> s
                                { conflictMerge = case s.conflictMerge of
                                    Just (MergeReady ms) | ms.docId == docId -> Just (MergeReady ms { isSavingMerge = False })
                                    other                                    -> other
                                , lastError     = Just (formatApiClientError env.messages err)
                                }
    ConflictMergeReloaded seqNo reqSeq docId preservedLocal eNewServerDoc ->
        guardAuthResponse seqNo eNewServerDoc $ do
            st <- get
            when (st.mergeRequestSeq == reqSeq) $ case (st.conflictMerge, eNewServerDoc) of
                (Just (MergeReady prevMs), Right newServerDoc) | prevMs.docId == docId ->
                    if isTrashed newServerDoc
                        then case Map.lookup docId st.syncConflicts of
                            Just conflict -> markConflictInTrash docId conflict
                            Nothing ->
                                modify $ \ s -> s
                                    { conflictMerge = Nothing
                                    , lastError     = Just env.messages.errSyncInTrashReason
                                    }
                        else do
                            -- 直前のマージ済み内容 (preservedLocal) は prevMs.serverDocument の変更を統合済みのため、
                            -- 新しい共通祖先 (BASE) を prevMs.serverDocument へ進めて再マージすることで、
                            -- 既解決競合の再燃や前回サーバ側メタデータ変更による最新版巻き戻りを防ぐ。
                            let prevSrv :: Document
                                prevSrv = prevMs.serverDocument

                                nextOutcome :: MergeOutcome
                                nextOutcome = mergeThreeWay
                                    (toText prevSrv.body)
                                    (toText preservedLocal.body)
                                    (toText newServerDoc.body)

                                nextSession :: MergeSession
                                nextSession = MergeSession
                                    { docId                 = docId
                                    , baseRevision          = prevSrv.revision
                                    , baseTitle             = prevSrv.title
                                    , baseFormat            = prevSrv.format
                                    , serverDocument        = newServerDoc
                                    , localSave             = preservedLocal
                                    , baseBody              = prevSrv.body
                                    , mergeOutcome          = nextOutcome
                                    , choices               = Map.empty
                                    , metadataChoices       = initialMergeMetadataChoicesFromBase prevSrv.title prevSrv.format preservedLocal newServerDoc
                                    , isSavingMerge         = False
                                    , expandedCleanRegions  = Set.empty
                                    , lastJumpedConflictIdx = Nothing
                                    }
                            modify $ \ s -> setStickyNotice env.messages.noticeMergeReloaded s
                                { conflictMerge = Just (MergeReady nextSession)
                                , lastError     = Nothing
                                }
                (Just (MergeReady prevMs), Left err) | prevMs.docId == docId ->
                    modify $ \ s -> s
                        { conflictMerge = Just (MergeReady prevMs { isSavingMerge = False })
                        , lastError     = Just (formatApiClientError env.messages err)
                        }
                _ -> pure ()
    CloseConflictMerge ->
        modify $ \ s -> case s.conflictMerge of
            Just (MergeReady ms) | ms.isSavingMerge -> s
            _ -> s
                { conflictMerge   = Nothing
                , mergeRequestSeq = s.mergeRequestSeq + 1
                }
    ToggleMergeCleanRegion regionIdx ->
        modify $ \ s -> case s.conflictMerge of
            Just (MergeReady ms) ->
                let nextExpanded :: Set Int
                    nextExpanded =
                        if Set.member regionIdx ms.expandedCleanRegions
                            then Set.delete regionIdx ms.expandedCleanRegions
                            else Set.insert regionIdx ms.expandedCleanRegions
                in  s { conflictMerge = Just (MergeReady ms { expandedCleanRegions = nextExpanded }) }
            _ -> s
    JumpToNextUnresolvedConflict -> do
        st <- get
        case st.conflictMerge of
            Just (MergeReady ms) ->
                let unresolvedIndices :: [Int]
                    unresolvedIndices =
                        [ cb.conflictIndex
                        | MergeConflict cb <- ms.mergeOutcome.regions
                        , not (Map.member cb.conflictIndex ms.choices)
                        ]
                in  case unresolvedIndices of
                        [] -> pure ()
                        (firstIdx : _) ->
                            let nextIdx :: Int
                                nextIdx = case ms.lastJumpedConflictIdx of
                                    Nothing -> firstIdx
                                    Just prevIdx ->
                                        case filter (> prevIdx) unresolvedIndices of
                                            (x : _) -> x
                                            []      -> firstIdx
                            in  do
                                modify (\ s -> s { conflictMerge = Just (MergeReady ms { lastJumpedConflictIdx = Just nextIdx }) })
                                io_ (Ffi.scrollElementIntoViewById ("tt-merge-conflict-" <> Txt.pack (show nextIdx)))
            _ -> pure ()
    ExpandPreviewBlocks showAll ->
        modify $ \ s -> s
            { previewRenderLimit =
                if showAll || s.previewRenderLimit > maxBound - defaultPreviewRenderLimit
                    then maxBound
                    else s.previewRenderLimit + defaultPreviewRenderLimit
            }
    ExpandRevisionBody showAll ->
        modify $ \ s ->
            let cur :: Int
                cur = s.revisionHistory.bodyDisplayLimit
                nextLim :: Int
                nextLim
                    | showAll = maxBound
                    | cur > maxBound - defaultRevBodyDisplayLimit = maxBound
                    | otherwise = cur + defaultRevBodyDisplayLimit
            in  s { revisionHistory = s.revisionHistory { bodyDisplayLimit = nextLim } }
    ExpandRevisionDiff showAll ->
        modify $ \ s ->
            let cur :: Int
                cur = s.revisionHistory.diffLineLimit
                nextLim :: Int
                nextLim
                    | showAll = maxBound
                    | cur > maxBound - defaultDiffLineLimit = maxBound
                    | otherwise = cur + defaultDiffLineLimit
            in  s { revisionHistory = s.revisionHistory { diffLineLimit = nextLim } }
    DismissError ->
        modify dismissError
    DismissNotice ->
        modify dismissNotice
    NoticeAutoDismissExpired seqNo ->
        modify (expireNoticeIfMatches seqNo)
    PauseNoticeAutoDismiss ->
        modify (setNoticePaused True)
    ResumeNoticeAutoDismiss ->
        modify (setNoticePaused False)
    OpenVersionInfoModal -> do
        st <- get
        when ((not (hasBlockingModalOpen st) || st.versionInfo.modalOpen) && not st.versionInfo.isRebuildingCache) $ do
            let nextFetchSeq :: Int
                nextFetchSeq = st.versionInfo.fetchSeq + 1

                initialServerState :: ServerVersionLoadState
                initialServerState = determineServerVersionState st

                shouldFetchServer :: Bool
                shouldFetchServer = initialServerState == ServerVersionLoading
            modify $ \ s -> s
                { shortcutsModalOpen = False
                , commandPaletteOpen = False
                , exportModalOpen    = False
                , versionInfo        = s.versionInfo
                    { modalOpen              = True
                    , serverState            = initialServerState
                    , isCheckingSw           = False
                    , swCheckOutcome         = Nothing
                    , confirmingCacheRebuild = False
                    , isRebuildingCache      = False
                    , cacheRebuildOutcome    = Nothing
                    , fetchSeq               = nextFetchSeq
                    }
                }
            io (VersionDiagnosticsLoaded nextFetchSeq <$> env.diagnostics.readClientBuildInfo <*> env.diagnostics.readServiceWorkerStatus)
            when shouldFetchServer $
                withAuthedApi (fmap (ServerVersionLoadedResult st.authSessionSeq nextFetchSeq) . fetchSystemVersion)
    CloseVersionInfoModal -> do
        st <- get
        unless st.versionInfo.isRebuildingCache $
            modify (\ s -> s { versionInfo = closeVersionInfoState s.versionInfo })
    RefreshVersionInfo -> do
        st <- get
        when (st.versionInfo.modalOpen && not st.versionInfo.isRebuildingCache) $ do
            let nextFetchSeq :: Int
                nextFetchSeq = st.versionInfo.fetchSeq + 1

                nextServerState :: ServerVersionLoadState
                nextServerState = determineServerVersionState st

                shouldFetchServer :: Bool
                shouldFetchServer = nextServerState == ServerVersionLoading
            modify $ \ s -> s
                { versionInfo = s.versionInfo
                    { serverState            = nextServerState
                    , isCheckingSw           = False
                    , swCheckOutcome         = Nothing
                    , confirmingCacheRebuild = False
                    , isRebuildingCache      = False
                    , cacheRebuildOutcome    = Nothing
                    , fetchSeq               = nextFetchSeq
                    }
                }
            io (VersionDiagnosticsLoaded nextFetchSeq <$> env.diagnostics.readClientBuildInfo <*> env.diagnostics.readServiceWorkerStatus)
            when shouldFetchServer $
                withAuthedApi (fmap (ServerVersionLoadedResult st.authSessionSeq nextFetchSeq) . fetchSystemVersion)
    VersionDiagnosticsLoaded fSeq buildInfo swSt ->
        modify $ \ s ->
            if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
                then
                    let nextSwStatus :: Ffi.ServiceWorkerStatus
                        nextSwStatus =
                            if s.versionInfo.isCheckingSw || isJust s.versionInfo.swCheckOutcome
                                then s.versionInfo.swStatus
                                else swSt
                    in  s
                            { versionInfo = s.versionInfo
                                { clientBuildInfo = buildInfo
                                , swStatus        = nextSwStatus
                                }
                            }
                else s
    ServerVersionLoadedResult authSeq fSeq eRes ->
        guardAuthResponse authSeq eRes $
            modify $ \ s ->
                if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
                    then s
                        { versionInfo = s.versionInfo
                            { serverState = case eRes of
                                Right info -> ServerVersionLoaded info
                                Left err   -> ServerVersionError (formatApiClientError env.messages err)
                            }
                        }
                    else s
    TriggerSwUpdateCheck -> do
        st <- get
        when (st.versionInfo.modalOpen && not st.versionInfo.isCheckingSw && not st.versionInfo.isRebuildingCache) $ do
            let curFetchSeq :: Int
                curFetchSeq = st.versionInfo.fetchSeq
            modify $ \ s -> s
                { versionInfo = s.versionInfo
                    { isCheckingSw   = True
                    , swCheckOutcome = Nothing
                    }
                }
            io (SwUpdateCheckCompleted curFetchSeq <$> env.diagnostics.checkServiceWorkerUpdate)
    SwUpdateCheckCompleted fSeq res ->
        modify $ \ s ->
            if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
                then s
                    { versionInfo = s.versionInfo
                        { isCheckingSw   = False
                        , swStatus       = res.status
                        , swCheckOutcome = Just res.outcome
                        }
                    }
                else s
    RequestRebuildAppCache -> do
        st <- get
        when (st.versionInfo.modalOpen && not st.versionInfo.isCheckingSw && not st.versionInfo.isRebuildingCache) $
            modify $ \ s -> s
                { versionInfo = s.versionInfo
                    { confirmingCacheRebuild = True
                    , cacheRebuildOutcome    = Nothing
                    }
                }
    CancelRebuildAppCache ->
        modify $ \ s -> s
            { versionInfo = s.versionInfo { confirmingCacheRebuild = False }
            }
    ConfirmRebuildAppCache -> do
        st <- get
        when
            ( st.versionInfo.modalOpen
                && st.versionInfo.confirmingCacheRebuild
                && not st.versionInfo.isCheckingSw
                && not st.versionInfo.isRebuildingCache
            )
            $ if st.networkStatus == NetworkOffline
                then
                    modify $ \ s -> s
                        { versionInfo = s.versionInfo
                            { confirmingCacheRebuild = False
                            , cacheRebuildOutcome    = Just Ffi.CacheRebuildOffline
                            }
                        }
                else do
                    let curFetchSeq :: Int
                        curFetchSeq = st.versionInfo.fetchSeq
                    modify $ \ s -> s
                        { versionInfo = s.versionInfo
                            { confirmingCacheRebuild = False
                            , isRebuildingCache      = True
                            , cacheRebuildOutcome    = Nothing
                            }
                        }
                    io (AppCacheRebuildCompleted curFetchSeq <$> env.diagnostics.rebuildAppCache)
    AppCacheRebuildCompleted fSeq res ->
        modify $ \ s ->
            if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
                then s
                    { versionInfo = s.versionInfo
                        { isRebuildingCache      = False
                        , confirmingCacheRebuild = False
                        , cacheRebuildOutcome    = Just res.outcome
                        }
                    }
                else s
    ToggleMacroRecording -> do
        st <- get
        modify (\ s -> s { commandPaletteOpen = False, commandPaletteQuery = "" })
        if st.macroUiState.macroRecording
            then do
                modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
                io_ (env.sendEditorCmd CmdMacroStopRecording)
            else if not (isEditorEditableForMacro st) || isJust st.macroUiState.macroActiveReplayId
                then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
                else do
                    let targetSlot :: MacroSlotId
                        targetSlot = st.macroStore.activeSlotId
                        nextRecId :: Int
                        nextRecId = st.macroUiState.macroRecordSeq + 1
                    modify $ \ s -> setAutoDismissNotice env.messages.macroUi.noticeRecordStarted s
                        { macroUiState = s.macroUiState
                            { macroRecording      = True
                            , macroStepCount      = 0
                            , macroRecordSeq      = nextRecId
                            , macroActiveRecordId = Just nextRecId
                            , macroRecordingSlot  = Just targetSlot
                            }
                        }
                    io_ (env.sendEditorCmd (CmdMacroStartRecording nextRecId targetSlot))
                    io_ (env.sendEditorCmd CmdFocus)
    StopMacroRecording -> do
        st <- get
        when st.macroUiState.macroRecording $ do
            modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)
    PlayActiveMacroOnce -> do
        st <- get
        modify (\ s -> s { commandPaletteOpen = False, commandPaletteQuery = "" })
        startMacroReplayForSlot st.macroStore.activeSlotId (MacroPlayCount 1)
    PlayMacroSlotOnce targetSlotId -> do
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroManagerModalOpen = False
                , macroRenamingSlotId   = Nothing
                , macroManagerError     = Nothing
                }
            }
        startMacroReplayForSlot targetSlotId (MacroPlayCount 1)
    OpenMacroRepeatModal mSlotId -> do
        st <- get
        if not (isEditorEditableForMacro st)
            then modify (setAutoDismissNotice env.messages.macroUi.noticeCannotRecordReadOnly)
            else when (not (hasBlockingModalOpen st) || st.macroUiState.macroManagerModalOpen) $ do
                let candidateSlot :: MacroSlotId
                    candidateSlot = fromMaybe st.macroStore.activeSlotId mSlotId
                    slotToUse :: MacroSlotId
                    slotToUse = case findMacroSlot candidateSlot st.macroStore of
                        Just _  -> candidateSlot
                        Nothing -> case find (\ sl -> not (null sl.steps)) st.macroStore.slots of
                            Just firstNonEmpty -> firstNonEmpty.slotId
                            Nothing            -> case st.macroStore.slots of
                                (firstSlot : _) -> firstSlot.slotId
                                []              -> candidateSlot
                modify $ \ s -> s
                    { commandPaletteOpen  = False
                    , commandPaletteQuery = ""
                    , shortcutsModalOpen  = False
                    , exportModalOpen     = False
                    , macroUiState        = s.macroUiState
                        { macroRepeatModalOpen  = True
                        , macroManagerModalOpen = False
                        , macroRepeatSlotId     = slotToUse
                        , macroRepeatCountInput = Txt.pack (show s.macroStore.lastRepeatCount)
                        , macroRepeatUntilEnd   = s.macroStore.lastRepeatUntilEnd
                        , macroRepeatError      = Nothing
                        }
                    }
                io_ (env.sendEditorCmd CmdFocusMacroRepeatInput)
    CloseMacroRepeatModal -> do
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRepeatModalOpen = False
                , macroRepeatError     = Nothing
                }
            }
        io_ (env.sendEditorCmd CmdFocus)
    UpdateMacroRepeatSlot sid ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRepeatSlotId = sid
                , macroRepeatError  = Nothing
                }
            }
    UpdateMacroRepeatCountInput raw ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRepeatCountInput = raw
                , macroRepeatError      = Nothing
                }
            }
    ToggleMacroRepeatUntilEnd ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRepeatUntilEnd = not s.macroUiState.macroRepeatUntilEnd
                , macroRepeatError    = Nothing
                }
            }
    ExecuteMacroRepeat -> do
        st <- get
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
            mParsedCount :: Maybe Int
            mParsedCount = case readMaybe (Txt.unpack (Txt.strip st.macroUiState.macroRepeatCountInput)) of
                Just n | n >= 1 && n <= maxMacroRepeatCount -> Just n
                _                                           -> Nothing
        if st.macroUiState.macroRepeatUntilEnd
            then do
                let savedCount :: Int
                    savedCount = fromMaybe st.macroStore.lastRepeatCount mParsedCount
                modify $ \ s -> s
                    { macroStore           = updateLastRepeatPrefs savedCount True s.macroStore
                    , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                    , macroUiState         = s.macroUiState
                        { macroRepeatModalOpen = False
                        , macroRepeatError     = Nothing
                        }
                    }
                persistCurrentUserPrefs
                startMacroReplayForSlot st.macroUiState.macroRepeatSlotId MacroPlayUntilEnd
            else case mParsedCount of
                Nothing ->
                    modify $ \ s -> s
                        { macroUiState = s.macroUiState
                            { macroRepeatError = Just ui.errInvalidRepeatCount
                            }
                        }
                Just cnt -> do
                    modify $ \ s -> s
                        { macroStore           = updateLastRepeatPrefs cnt False s.macroStore
                        , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                        , macroUiState         = s.macroUiState
                            { macroRepeatModalOpen = False
                            , macroRepeatError     = Nothing
                            }
                        }
                    persistCurrentUserPrefs
                    startMacroReplayForSlot st.macroUiState.macroRepeatSlotId (MacroPlayCount cnt)
    OpenMacroManagerModal -> do
        st <- get
        when (isJust (currentUserProfile st) && not (hasBlockingModalOpen st)) $
            modify $ \ s -> s
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , shortcutsModalOpen  = False
                , exportModalOpen     = False
                , macroUiState       = s.macroUiState
                    { macroManagerModalOpen = True
                    , macroRenamingSlotId   = Nothing
                    , macroRenameInput      = ""
                    , macroManagerError     = Nothing
                    }
                }
    CloseMacroManagerModal ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroManagerModalOpen = False
                , macroRenamingSlotId   = Nothing
                , macroRenameInput      = ""
                , macroManagerError     = Nothing
                }
            }
    SelectMacroSlot sid -> do
        modify $ \ s -> s
            { macroStore           = setActiveMacroSlot sid s.macroStore
            , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
            , macroUiState         = s.macroUiState { macroManagerError = Nothing }
            }
        persistCurrentUserPrefs
    UpdateMacroNewSlotName raw ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroNewSlotName  = raw
                , macroManagerError = Nothing
                }
            }
    SaveActiveMacroAsNewSlot -> do
        st <- get
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
            activeSteps :: [MacroStep]
            activeSteps = maybe [] (.steps) (getActiveMacroSlot st.macroStore)
        case saveMacroAsNewSlot st.macroUiState.macroNewSlotName activeSteps st.macroStore of
            Left "empty_steps" ->
                modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.noticeReplayEmpty } })
            Left "slot_limit_reached" ->
                modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotLimitReached } })
            Left _ ->
                modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotNameRequired } })
            Right (_, nextStore) -> do
                modify $ \ s -> setAutoDismissNotice ui.noticeSlotSaved s
                    { macroStore           = nextStore
                    , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                    , macroUiState         = s.macroUiState
                        { macroNewSlotName  = ""
                        , macroManagerError = Nothing
                        }
                    }
                persistCurrentUserPrefs
    StartRenameMacroSlot sid -> do
        st <- get
        let curName :: Text
            curName = maybe "" (.name) (findMacroSlot sid st.macroStore)
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRenamingSlotId = Just sid
                , macroRenameInput    = curName
                , macroManagerError   = Nothing
                }
            }
    UpdateMacroRenameInput raw ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRenameInput  = raw
                , macroManagerError = Nothing
                }
            }
    ConfirmRenameMacroSlot -> do
        st <- get
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        case st.macroUiState.macroRenamingSlotId of
            Nothing -> pure ()
            Just sid ->
                if Txt.null (Txt.strip st.macroUiState.macroRenameInput)
                    then modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just ui.errSlotNameRequired } })
                    else do
                        modify $ \ s -> setAutoDismissNotice ui.noticeSlotRenamed s
                            { macroStore           = renameMacroSlot sid s.macroUiState.macroRenameInput s.macroStore
                            , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                            , macroUiState         = s.macroUiState
                                { macroRenamingSlotId = Nothing
                                , macroRenameInput    = ""
                                , macroManagerError   = Nothing
                                }
                            }
                        persistCurrentUserPrefs
    CancelRenameMacroSlot ->
        modify $ \ s -> s
            { macroUiState = s.macroUiState
                { macroRenamingSlotId = Nothing
                , macroRenameInput    = ""
                , macroManagerError   = Nothing
                }
            }
    DeleteMacroSlotAct sid -> do
        st <- get
        let deletingRecordingSlot :: Bool
            deletingRecordingSlot =
                st.macroUiState.macroRecording && st.macroUiState.macroRecordingSlot == Just sid
        when deletingRecordingSlot $
            io_ (env.sendEditorCmd CmdMacroCancelRecording)
        modify $ \ s -> setAutoDismissNotice env.messages.macroUi.noticeSlotDeleted s
            { macroStore           = deleteMacroSlot sid s.macroStore
            , recentCmdKeys        = removeMruItem (PalKeyMacroRunSlot sid) s.recentCmdKeys
            , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
            , macroUiState         = s.macroUiState
                { macroRecording      = not deletingRecordingSlot && s.macroUiState.macroRecording
                , macroStepCount      = if deletingRecordingSlot then 0 else s.macroUiState.macroStepCount
                , macroActiveRecordId = if deletingRecordingSlot then Nothing else s.macroUiState.macroActiveRecordId
                , macroRecordingSlot  = if deletingRecordingSlot then Nothing else s.macroUiState.macroRecordingSlot
                , macroRenamingSlotId = if s.macroUiState.macroRenamingSlotId == Just sid then Nothing else s.macroUiState.macroRenamingSlotId
                , macroManagerError   = Nothing
                }
            }
        persistCurrentUserPrefs
    ExportMacrosJson -> do
        st <- get
        when (isJust (currentUserProfile st) && not st.isLoggingOut && not (null st.macroStore.slots)) $ do
            let seqNo :: Int
                seqNo = st.authSessionSeq

                storeSnapshot :: MacroStore
                storeSnapshot = st.macroStore
            modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Nothing } })
            io $ do
                now <- env.getCurrentUtcTime
                MacrosJsonExported seqNo <$> env.fileTransfer.exportFile (buildMacrosExportSpec now storeSnapshot)
    MacrosJsonExported seqNo res -> do
        st <- get
        when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $ case res of
            Right () ->
                modify $ \ s -> setAutoDismissNotice env.messages.prefsSyncUi.noticeMacrosExported s
                    { macroUiState = s.macroUiState { macroManagerError = Nothing } }
            Left errTxt ->
                when st.macroUiState.macroManagerModalOpen $
                    modify $ \ s -> s
                        { macroUiState = s.macroUiState
                            { macroManagerError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")")
                            }
                        }
    RequestImportMacrosJson -> do
        st <- get
        when (st.macroUiState.macroManagerModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut && isNothing st.macroUiState.macroActiveReplayId) $ do
            let seqNo :: Int
                seqNo = st.authSessionSeq
            io (MacrosJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)
    MacrosJsonFilePicked seqNo pickRes -> do
        st <- get
        when (st.authSessionSeq == seqNo && st.macroUiState.macroManagerModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut && isNothing st.macroUiState.macroActiveReplayId) $
            case pickRes of
                FilePickCancelled -> pure ()
                FilePickError importErr ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages importErr
                    in  modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just errMsg } })
                FilePickSelectedMany [] (firstErr : _) ->
                    let errMsg :: Text
                        errMsg = formatPrefsPickError env.messages firstErr
                    in  modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just errMsg } })
                FilePickSelectedMany [] [] -> pure ()
                FilePickSelected imported ->
                    applyImportedMacrosFile imported.content
                FilePickSelectedMany (imported : _) _ ->
                    applyImportedMacrosFile imported.content
    ShortcutsJsonExported seqNo res -> do
        st <- get
        when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $ case res of
            Right () ->
                modify $ \ s -> setAutoDismissNotice env.messages.prefsSyncUi.noticeShortcutsExported s
                    { shortcutsTransferError = Nothing }
            Left errTxt ->
                when st.shortcutsModalOpen $
                    modify $ \ s -> s
                        { shortcutsTransferError = Just (env.messages.errExportFailedPrefix <> " (" <> errTxt <> ")") }
    ShortcutsJsonFilePicked seqNo pickRes -> do
        st <- get
        when (st.authSessionSeq == seqNo && st.shortcutsModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut) $
            case pickRes of
                FilePickCancelled -> pure ()
                FilePickError importErr ->
                    modify $ \ s -> s
                        { shortcutsTransferError = Just (formatPrefsPickError env.messages importErr)
                        , shortcutEditor         = s.shortcutEditor { pendingConflict = Nothing }
                        }
                FilePickSelectedMany [] (firstErr : _) ->
                    modify $ \ s -> s
                        { shortcutsTransferError = Just (formatPrefsPickError env.messages firstErr)
                        , shortcutEditor         = s.shortcutEditor { pendingConflict = Nothing }
                        }
                FilePickSelectedMany [] [] -> pure ()
                FilePickSelected imported ->
                    applyImportedShortcutsFile imported.content
                FilePickSelectedMany (imported : _) _ ->
                    applyImportedShortcutsFile imported.content
    ToggleAccountSettings ->
        modify $ \ s ->
            if s.accountSettings.accountModalOpen
                then
                    if isAccountSettingsBusy s.accountSettings
                        then s
                        else s { accountSettings = emptyAccountSettingsState }
                else case currentAuthSession s of
                    Just session
                        | s.networkStatus == NetworkOnline && not s.versionInfo.isRebuildingCache ->
                        s
                            { accountSettings = emptyAccountSettingsState
                                { accountModalOpen        = True
                                , accountDisplayNameInput = maybe "" toText session.user.displayName
                                }
                            , shortcutsModalOpen = False
                            , versionInfo        = closeVersionInfoIfIdle s.versionInfo
                            }
                    _ -> s
    InputAccountDisplayName raw ->
        modify (\ s -> s { accountSettings = s.accountSettings { accountDisplayNameInput = raw, panelError = Nothing } })
    SubmitAccountProfile -> do
        st <- get
        case currentAuthSession st of
            Just session | not (isAccountSettingsBusy st.accountSettings) ->
                case parseDisplayNameInput st.accountSettings.accountDisplayNameInput of
                    Left vErr ->
                        modify (\ s -> s { accountSettings = s.accountSettings { panelError = Just (formatValidationError env.messages vErr) } })
                    Right mDisp -> do
                        let seqNo :: Int
                            seqNo = st.authSessionSeq

                            req :: UpdateProfileRequest
                            req = UpdateProfileRequest { displayName = mDisp }
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isSavingProfile = True
                                , panelError      = Nothing
                                }
                            }
                        withAuthedApi (\ api -> AccountProfileUpdated seqNo <$> updateUserProfile api session.csrfToken req)
            _ -> pure ()
    AccountProfileUpdated seqNo eRes ->
        guardAuthResponse seqNo eRes $
            case eRes of
                Left err ->
                    modify $ \ s -> s
                        { accountSettings = s.accountSettings
                            { isSavingProfile = False
                            , panelError      = Just (formatApiClientError env.messages err)
                            }
                        }
                Right updatedProfile -> do
                    modify $ \ s ->
                        let nextAuth :: AuthState
                            nextAuth = case s.authState of
                                AuthAuthenticated sess ->
                                    AuthAuthenticated AuthSessionResponse
                                        { user             = updatedProfile
                                        , csrfToken        = sess.csrfToken
                                        , sessionExpiresAt = sess.sessionExpiresAt
                                        }
                                other -> other
                        in  s
                                { authState       = nextAuth
                                , accountSettings = s.accountSettings
                                    { isSavingProfile         = False
                                    , accountDisplayNameInput = maybe "" toText updatedProfile.displayName
                                    , panelError              = Nothing
                                    }
                                }
                                & setAutoDismissNotice env.messages.noticeProfileUpdated
                    stAfterProfile <- get
                    cacheAuthProfileLocally updatedProfile (currentAuthSession stAfterProfile >>= (.sessionExpiresAt))
    InputCurrentPassword raw ->
        modify (\ s -> s { accountSettings = s.accountSettings { currentPasswordInput = raw, panelError = Nothing } })
    InputNewPassword raw ->
        modify (\ s -> s { accountSettings = s.accountSettings { newPasswordInput = raw, panelError = Nothing } })
    InputNewPasswordConfirm raw ->
        modify (\ s -> s { accountSettings = s.accountSettings { newPasswordConfirmInput = raw, panelError = Nothing } })
    ToggleCurrentPasswordVisibility ->
        modify $ \ s ->
            if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
                then s { accountSettings = s.accountSettings { showCurrentPassword = not s.accountSettings.showCurrentPassword } }
                else s
    ToggleNewPasswordVisibility ->
        modify $ \ s ->
            if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
                then s { accountSettings = s.accountSettings { showNewPassword = not s.accountSettings.showNewPassword } }
                else s
    ToggleNewPasswordConfirmVisibility ->
        modify $ \ s ->
            if s.accountSettings.accountModalOpen && not (isAccountSettingsBusy s.accountSettings)
                then s { accountSettings = s.accountSettings { showNewPasswordConfirm = not s.accountSettings.showNewPasswordConfirm } }
                else s
    SubmitChangePassword -> do
        st <- get
        case currentAuthSession st of
            Just session | not (isAccountSettingsBusy st.accountSettings) ->
                let acc :: AccountSettingsState
                    acc = st.accountSettings
                in  if acc.newPasswordInput /= acc.newPasswordConfirmInput
                        then modify (\ s -> s { accountSettings = acc { panelError = Just env.messages.valPasswordMismatch } })
                        else case mkPassword acc.currentPasswordInput of
                            Left vErr ->
                                modify (\ s -> s { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } })
                            Right curPw -> case mkPassword acc.newPasswordInput >>= validateNewPassword of
                                Left vErr ->
                                    modify (\ s -> s { accountSettings = acc { panelError = Just (formatValidationError env.messages vErr) } })
                                Right newPw -> do
                                    let seqNo :: Int
                                        seqNo = st.authSessionSeq

                                        req :: ChangePasswordRequest
                                        req = ChangePasswordRequest
                                            { currentPassword = curPw
                                            , newPassword     = newPw
                                            }
                                    modify $ \ s -> s
                                        { accountSettings = acc
                                            { showCurrentPassword    = False
                                            , showNewPassword        = False
                                            , showNewPasswordConfirm = False
                                            , isChangingPassword     = True
                                            , panelError             = Nothing
                                            }
                                        }
                                    withAuthedApi (\ api -> PasswordChanged seqNo <$> changeUserPassword api session.csrfToken req)
            _ -> pure ()
    PasswordChanged seqNo eRes ->
        case eRes of
            Left (ClientApiError 401 apiErr)
                | apiErr.field == Just "current_password" -> do
                    st <- get
                    when (seqNo == st.authSessionSeq) $
                        modify $ \ s -> s
                            { accountSettings = s.accountSettings
                                { isChangingPassword     = False
                                , currentPasswordInput   = ""
                                , showCurrentPassword    = False
                                , showNewPassword        = False
                                , showNewPasswordConfirm = False
                                , panelError             = Just env.messages.errCurrentPasswordIncorrect
                                }
                            }
            _ ->
                guardAuthResponse seqNo eRes $
                    case eRes of
                        Left err ->
                            modify $ \ s -> s
                                { accountSettings = s.accountSettings
                                    { isChangingPassword     = False
                                    , showCurrentPassword    = False
                                    , showNewPassword        = False
                                    , showNewPasswordConfirm = False
                                    , panelError             = Just (formatApiClientError env.messages err)
                                    }
                                }
                        Right newSession -> do
                            modify $ \ s -> s
                                { authState       = AuthAuthenticated newSession
                                , accountSettings = s.accountSettings
                                    { isChangingPassword      = False
                                    , currentPasswordInput    = ""
                                    , newPasswordInput        = ""
                                    , newPasswordConfirmInput = ""
                                    , showCurrentPassword     = False
                                    , showNewPassword         = False
                                    , showNewPasswordConfirm  = False
                                    , panelError              = Nothing
                                    }
                                }
                                & setAutoDismissNotice env.messages.noticePasswordChanged
                            cacheAuthProfileLocally newSession.user newSession.sessionExpiresAt
    RequestRevokeAllSessions ->
        modify $ \ s ->
            if isAccountSettingsBusy s.accountSettings
                then s
                else s { accountSettings = s.accountSettings { confirmRevokeAll = True, panelError = Nothing } }
    CancelRevokeAllSessions ->
        modify (\ s -> s { accountSettings = s.accountSettings { confirmRevokeAll = False } })
    ConfirmRevokeAllSessions -> do
        st <- get
        case currentAuthSession st of
            Just session | not (isAccountSettingsBusy st.accountSettings) -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { accountSettings = s.accountSettings
                        { isRevokingSessions = True
                        , confirmRevokeAll   = False
                        , panelError         = Nothing
                        }
                    }
                withAuthedApi (\ api -> AllSessionsRevoked seqNo <$> revokeAllSessions api session.csrfToken)
            _ -> pure ()
    AllSessionsRevoked seqNo eRes ->
        guardAuthResponse seqNo eRes $
            case eRes of
                Left err ->
                    modify $ \ s -> s
                        { accountSettings = s.accountSettings
                            { isRevokingSessions = False
                            , panelError         = Just (formatApiClientError env.messages err)
                            }
                        }
                Right _ -> do
                    stCur <- get
                    finalizeLocalLogout (currentUserId stCur) NoticeAutoDismiss env.messages.noticeAllSessionsRevoked
    TabBecameVisible -> do
        st <- get
        case st.authState of
            AuthAuthenticated{}
                | st.networkStatus == NetworkOnline
                    && not st.isLoggingOut
                    && not st.isCheckingVisibilityAuth -> do
                    let seqNo :: Int
                        seqNo = st.authSessionSeq
                    modify (\ s -> s { isCheckingVisibilityAuth = True })
                    withAuthedApi (fmap (VisibilityAuthChecked seqNo) . getCurrentUser)
            _ -> pure ()
    VisibilityAuthChecked seqNo eSession -> do
        stBefore <- get
        when (seqNo == stBefore.authSessionSeq) $ do
            modify (\ s -> s { isCheckingVisibilityAuth = False })
            case stBefore.authState of
                AuthAuthenticated curSession -> case eSession of
                    Right serverSession
                        | serverSession.user.id /= curSession.user.id ->
                            handleAuthUserMismatch
                        | otherwise -> do
                            modify (\ s -> s { authState = AuthAuthenticated serverSession })
                            cacheAuthProfileLocally serverSession.user serverSession.sessionExpiresAt
                            when (stBefore.networkStatus == NetworkOnline)
                                triggerPreferencesAndCursorsSync
                    Left err
                        | isUnauthorizedError err -> handleSessionExpired
                        | isAuthMismatchError err -> handleAuthUserMismatch
                        | otherwise               -> pure ()
                _ -> pure ()
    TabBecameHidden -> do
        flushDirtyCursorsToServer
        stNow <- get
        let isErrorStatus :: Bool
            isErrorStatus = case stNow.prefsSyncStatus of
                PrefsSyncError{} -> True
                _                -> False
        when (stNow.prefsDirty
                && not isErrorStatus
                && not stNow.prefsPushInFlight
                && stNow.prefsLocalLoaded
                && stNow.prefsServerLoaded
                && stNow.networkStatus == NetworkOnline
                && isJust (currentAuthSession stNow))
            pushUserPreferencesToServer
    ServerUserPreferencesLoaded seqNo uid eRes ->
        guardAuthResponse seqNo eRes $ do
            st <- get
            when (currentUserId st == Just uid && not st.prefsPushInFlight) $ case eRes of
                Right srvResp ->
                    if st.prefsLocalLoaded
                        then reconcileServerUserPreferences uid srvResp
                        else modify (\ s -> s { prefsPendingServerResp = Just srvResp })
                Left err ->
                    modify $ \ s -> s
                        { prefsSyncStatus =
                            if isNetworkError err
                                then if s.prefsDirty then PrefsSyncPending else PrefsSyncIdle
                                else PrefsSyncError (formatApiClientError env.messages err)
                        }
    ServerUserPreferencesSaved seqNo sentMutSeq uid eRes ->
        guardAuthResponse seqNo eRes $ do
            stBefore <- get
            when (currentUserId stBefore == Just uid) $ do
                modify (\ s -> s { prefsPushInFlight = False })
                case eRes of
                    Right srvResp -> do
                        let hasNewerLocalMutation :: Bool
                            hasNewerLocalMutation = stBefore.userPrefsMutationSeq /= sentMutSeq

                            needDeferredPull :: Bool
                            needDeferredPull = stBefore.prefsNeedPullAfterPush && not hasNewerLocalMutation
                        modify $ \ s -> s
                            { prefsVersion           = srvResp.version
                            , prefsDirty             = hasNewerLocalMutation
                            , prefsLastSyncedPayload = Just srvResp.preferences
                            , prefsServerLoaded      = True
                            , prefsNeedPullAfterPush = stBefore.prefsNeedPullAfterPush && hasNewerLocalMutation
                            , prefsConflictRetries   = 0
                            , prefsSyncStatus        =
                                if hasNewerLocalMutation
                                    then PrefsSyncPending
                                    else PrefsSyncSynced srvResp.version srvResp.updatedAt
                            }
                        stAfter <- get
                        io_ $ do
                            env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter)
                            env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
                        if hasNewerLocalMutation && stAfter.networkStatus == NetworkOnline
                            then pushUserPreferencesToServer
                            else when (needDeferredPull && stAfter.networkStatus == NetworkOnline)
                                triggerPreferencesPullOnly
                    Left err
                        | isConflictError err && stBefore.prefsConflictRetries < maxPrefsConflictRetries -> do
                            modify $ \ s -> s
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = s.prefsConflictRetries + 1
                                , prefsSyncStatus        = PrefsSyncSyncing
                                }
                            withAuthedApi (fmap (ServerUserPreferencesLoaded stBefore.authSessionSeq uid) . fetchUserPreferences)
                        | isNetworkError err ->
                            modify $ \ s -> s
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = 0
                                , prefsSyncStatus        = PrefsSyncPending
                                }
                        | otherwise -> do
                            modify $ \ s -> s
                                { prefsDirty             = True
                                , prefsNeedPullAfterPush = False
                                , prefsConflictRetries   = 0
                                , prefsSyncStatus        = PrefsSyncError (formatApiClientError env.messages err)
                                }
                            stErr <- get
                            io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stErr))
    ServerCursorPositionsLoaded seqNo uid eRes ->
        guardAuthResponse seqNo eRes $ do
            st <- get
            when (currentUserId st == Just uid) $ case eRes of
                Right srvResp ->
                    if st.cursorPositionsLoading
                        then modify (\ s -> s { cursorPendingServerResp = Just srvResp })
                        else reconcileServerCursorPositions uid srvResp
                Left _ -> pure ()
    ServerCursorPositionsSaved seqNo uid sentSnapshot eRes ->
        guardAuthResponse seqNo eRes $ do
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
                        when hasValidRemaining flushDirtyCursorsToServer
                    Left _ -> pure ()
    TriggerSyncPreferencesNow -> do
        st <- get
        case st.authState of
            AuthAuthenticated{}
                | st.networkStatus == NetworkOnline
                    && not st.isLoggingOut
                    && not st.prefsPushInFlight
                    && st.prefsSyncStatus /= PrefsSyncSyncing -> do
                    modify (\ s -> s { prefsConflictRetries = 0 })
                    triggerPreferencesAndCursorsSync
            _ -> pure ()
    BootCachedAuthScrubChecked seqNo mPrevUid -> do
        st <- get
        when (seqNo == st.authSessionSeq) $ case (st.authState, mPrevUid) of
            (AuthUnauthenticated{}, Just _) -> do
                modify (\ s -> s { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings })
                syncDisplaySettingsToDomAndEditor
            (AuthAuthenticated session, Just prevUid) -> do
                when (prevUid /= session.user.id && not st.prefsUserDisplayLoadedOrEdited) $ do
                    modify (\ s -> s { displaySettings = resetSyncedDisplayToBaseline s.guestDisplaySettings s.displaySettings })
                    syncDisplaySettingsToDomAndEditor
                loadAuthenticatedWorkspace
            (AuthAuthenticated{}, Nothing) ->
                loadAuthenticatedWorkspace
            _ -> pure ()
    CursorPositionTimestamped seqNo uid docId off scr movedAt -> do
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
  where
    triggerSessionBootstrap :: Effect () () ClientState ClientAction
    triggerSessionBootstrap = do
        st <- get
        let nextAuthSeq :: Int
            nextAuthSeq = st.authSessionSeq + 1
        modify $ \ s -> s
            { connectionStatus = ConnChecking
            , authState        = AuthChecking
            , authSessionSeq   = nextAuthSeq
            , lastError        = Nothing
            }
        io $ do
            online <- env.offlineStore.isBrowserOnline
            pure (NetworkStatusChanged (if online then NetworkOnline else NetworkOffline))
        io (HealthChecked <$> fetchHealth env.apiClient)
        io (AuthSessionChecked nextAuthSeq <$> getCurrentUser env.apiClient)

    loadOfflineWorkspace :: Effect () () ClientState ClientAction
    loadOfflineWorkspace = do
        st <- get
        for_ (currentUserId st) $ \ uid -> do
            let authSeq :: Int
                authSeq = st.authSessionSeq
            modify (\ s -> s { offlineStoreLoading = True, draftsLoading = True, cursorPositionsLoading = True, prefsLocalLoading = True })
            io $ do
                eSummaries <- env.offlineStore.listCachedDocumentSummaries
                ePending   <- env.offlineStore.listPendingSaves
                OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts
            io (DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts)
            io (CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
            io (UserExtensionPrefsLoaded authSeq st.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)

    probeRemainingStoredDrafts :: Int -> Maybe DocumentId -> Effect () () ClientState ClientAction
    probeRemainingStoredDrafts seqNo mExcludeId = do
        stNow <- get
        when (isJust (currentAuthSession stNow) && stNow.networkStatus == NetworkOnline) $
            let otherDraftIds :: [DocumentId]
                otherDraftIds =
                    [ sd.docId
                    | sd <- Map.elems stNow.storedDrafts
                    , Just sd.docId /= mExcludeId
                    , fmap (.id) stNow.selectedDocument /= Just sd.docId
                    , stNow.openingDocumentId /= Just sd.docId
                    , not (isLocalDocumentId sd.docId)
                    , not (Map.member sd.docId stNow.pendingSaves)
                    , not (Map.member sd.docId stNow.orphanedDrafts)
                    ]
            in  for_ otherDraftIds $ \ otherId ->
                    withAuthedApi (\ api -> StoredDraftProbed seqNo otherId <$> getDocument api otherId)

    syncBrowserUrl :: HistoryMode -> AppRoute -> Effect () () ClientState ClientAction
    syncBrowserUrl mode route =
        io_ (env.router.updateBrowserPath mode (formatAppRoute env.router.appBasePath route))

    isShowingDocumentUrl :: ClientState -> Bool
    isShowingDocumentUrl st =
        isJust st.selectedDocument && (st.mobilePane == PaneEditor || not st.isNarrowViewport)

    currentAppRoute :: ClientState -> AppRoute
    currentAppRoute st = case st.selectedDocument of
        Just doc | st.mobilePane == PaneEditor || not st.isNarrowViewport -> RouteDocument doc.id
        _                                                                 -> RouteHome

    reconcileFailedDeepLinkRoute :: Effect () () ClientState ClientAction
    reconcileFailedDeepLinkRoute = do
        stNow <- get
        if isCurrentDocumentDirty stNow
            then syncBrowserUrl HistoryReplace (currentAppRoute stNow)
            else do
                when (isJust stNow.selectedDocument) $ do
                    flushSelectedCursorPosition
                    modify $ \ s -> (clearSelectedDocumentState s)
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , mobilePane          = PaneList
                        }
                    resetEditorForDocumentLeave
                syncBrowserUrl HistoryReplace RouteHome

    openDocumentWithMode :: Maybe HistoryMode -> Bool -> DocumentId -> Effect () () ClientState ClientAction
    openDocumentWithMode mHistoryMode isDeepLink docId = do
        st <- get
        when (fmap (.id) st.selectedDocument /= Just docId) flushSelectedCursorPosition
        when (isJust (currentUserProfile st)) $
            let mPending :: Maybe PendingSyncSave
                mPending = Map.lookup docId st.pendingSaves

                preferLocal :: Bool
                preferLocal =
                    st.networkStatus == NetworkOffline
                        || isLocalDocumentId docId
                        || isNothing (currentAuthSession st)
                        || isJust mPending
            in  case (currentUserId st, Map.lookup docId st.cachedDocuments) of
                    (Just uid, Just cached) | preferLocal && cached.ownerId == uid -> do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) mPending
                        modify $ \ s ->
                            let opened :: ClientState
                                opened = applyDocumentLoaded
                                    env.messages
                                    docId
                                    (Right effectiveDoc)
                                    ((touchCachedDoc docId s)
                                        { openingDocumentId   = Just docId
                                        , autoOpeningDraftId  = Nothing
                                        , openingHistoryMode  = mHistoryMode
                                        , openingFromDeepLink = isDeepLink
                                        })
                            in  setAutoDismissNoticeIfEmpty env.messages.noticeOpenedFromCache opened
                        for_ mHistoryMode (\ mode -> syncBrowserUrl mode (RouteDocument effectiveDoc.id))
                        syncEditorForOpen False
                    _ | preferLocal, Just uid <- currentUserId st -> do
                        modify $ \ s -> s
                            { openingDocumentId   = Just docId
                            , autoOpeningDraftId  = Nothing
                            , openingHistoryMode  = mHistoryMode
                            , openingFromDeepLink = isDeepLink
                            , mobilePane          = PaneEditor
                            , lastError           = Nothing
                            }
                        io (CachedDocumentLoaded st.authSessionSeq docId False Nothing <$> env.offlineStore.getCachedDocument uid docId)
                    _ -> when (isJust (currentAuthSession st)) $ do
                        modify $ \ s -> s
                            { openingDocumentId   = Just docId
                            , autoOpeningDraftId  = Nothing
                            , openingHistoryMode  = mHistoryMode
                            , openingFromDeepLink = isDeepLink
                            , mobilePane          = PaneEditor
                            , lastError           = Nothing
                            }
                        withAuthedApi (\ api -> DocumentLoaded st.authSessionSeq docId <$> getDocument api docId)

    maybeOpenInitialDocument :: Int -> Effect () () ClientState ClientAction
    maybeOpenInitialDocument seqNo = do
        stMid <- get
        unless stMid.initialRoutePending $
            if stMid.suppressInitialDraftAutoOpen
                then do
                    modify (\ s -> s { suppressInitialDraftAutoOpen = False })
                    probeRemainingStoredDrafts seqNo Nothing
                else case stMid.pendingDeepLinkDocId of
                    Just deepId
                        | isNothing stMid.selectedDocument
                            && isNothing stMid.openingDocumentId
                            && not stMid.isCreatingDocument
                            && not stMid.isImportingDocument -> do
                            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                            openDocumentWithMode (Just HistoryReplace) True deepId
                            probeRemainingStoredDrafts seqNo (Just deepId)
                        | otherwise ->
                            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
                    Nothing ->
                        maybeAutoOpenLatestDraft seqNo

    maybeAutoOpenLatestDraft :: Int -> Effect () () ClientState ClientAction
    maybeAutoOpenLatestDraft seqNo = do
        stMid <- get
        let mLatest :: Maybe StoredDraft
            mLatest = latestStoredDraft (Map.elems stMid.storedDrafts)

            canAutoOpen :: Bool
            canAutoOpen =
                isNothing stMid.selectedDocument
                    && isNothing stMid.openingDocumentId
                    && isNothing stMid.pendingDeepLinkDocId
                    && not stMid.isCreatingDocument
                    && not stMid.isImportingDocument
        when canAutoOpen $
            for_ mLatest $ \ latest -> do
                let useLocal :: Bool
                    useLocal =
                        stMid.networkStatus == NetworkOffline
                            || isLocalDocumentId latest.docId
                            || isNothing (currentAuthSession stMid)
                            || Map.member latest.docId stMid.pendingSaves
                if useLocal
                    then case (currentUserId stMid, Map.lookup latest.docId stMid.cachedDocuments) of
                        (Just uid, Just cached) | cached.ownerId == uid -> do
                            let effectiveDoc :: Document
                                effectiveDoc = maybe cached.document (`applyPendingSaveToDocument` cached.document) (Map.lookup latest.docId stMid.pendingSaves)
                            modify $ \ s ->
                                applyDocumentLoaded env.messages latest.docId (Right effectiveDoc)
                                    (s
                                        { openingDocumentId   = Just latest.docId
                                        , autoOpeningDraftId  = Just latest.docId
                                        , openingHistoryMode  = Just HistoryReplace
                                        , openingFromDeepLink = False
                                        })
                            syncBrowserUrl HistoryReplace (RouteDocument effectiveDoc.id)
                            syncEditorForOpen False
                        (Just uid, _)
                            | Map.member latest.docId stMid.cachedDocSummaries || Map.member latest.docId stMid.pendingSaves -> do
                                modify $ \ s -> s
                                    { openingDocumentId   = Just latest.docId
                                    , autoOpeningDraftId  = Just latest.docId
                                    , openingHistoryMode  = Just HistoryReplace
                                    , openingFromDeepLink = False
                                    }
                                io (CachedDocumentLoaded seqNo latest.docId True Nothing <$> env.offlineStore.getCachedDocument uid latest.docId)
                            | otherwise -> pure ()
                        (Nothing, _) -> pure ()
                    else do
                        modify $ \ s -> s
                            { openingDocumentId   = Just latest.docId
                            , autoOpeningDraftId  = Just latest.docId
                            , openingHistoryMode  = Just HistoryReplace
                            , openingFromDeepLink = False
                            , mobilePane          = PaneEditor
                            }
                        withAuthedApi (\ api -> DocumentLoaded seqNo latest.docId <$> getDocument api latest.docId)
        -- 最新 1 件以外にも未保存ドラフトが残っている場合 (既に別文書を開いている場合も含む)、
        -- オンラインであればバックグラウンドで存在確認を行い、404 だった複数件の孤立ドラフトも救出バナーへ提示する。
        probeRemainingStoredDrafts seqNo (if canAutoOpen then fmap (.docId) mLatest else Nothing)

    postOfflineStoreLoaded :: Int -> Effect () () ClientState ClientAction
    postOfflineStoreLoaded seqNo = do
        modify (\ s -> s { offlineStoreLoading = False })
        stAfter <- get
        when stAfter.isServingOfflineCache $
            for_ (currentUserId stAfter) $ \ uid ->
                let cachedSummaries :: [DocumentSummary]
                    cachedSummaries = filterOfflineSummariesForState uid stAfter
                in  modify $ \ s ->
                        let keepError :: Bool
                            keepError = case s.connectionStatus of
                                ConnError{} -> True
                                _           -> isStickyRouteError env.messages s.lastError
                        in  s
                                { documentSummaries = cachedSummaries
                                , totalDocuments    = length cachedSummaries
                                , lastError         = if null cachedSummaries || keepError then s.lastError else Nothing
                                }
        stMid <- get
        -- 起動ブートストラップ中は DraftsLoaded および CursorPositionsLoaded と合流してから
        -- 初期文書オープン（ディープリンク優先）および同期を開始することで、
        -- ドラフト取り残しやカーソル未読込レースを構造的に防止する。
        when (not stMid.draftsLoading && not stMid.cursorPositionsLoading) $ do
            maybeOpenInitialDocument seqNo
            stFinal <- get
            when (stFinal.networkStatus == NetworkOnline && not (Map.null stFinal.pendingSaves))
                triggerSyncNext

    cacheAuthProfileLocally :: UserProfile -> Maybe UTCTime -> Effect () () ClientState ClientAction
    cacheAuthProfileLocally profile mSessionExpiresAt =
        io_ $ do
            now <- env.getCurrentUtcTime
            env.offlineStore.putCachedAuthProfile CachedAuthProfile
                { user             = profile
                , cachedAt         = now
                , sessionExpiresAt = mSessionExpiresAt
                }

    triggerRevalidateOfflineAuth :: Bool -> Effect () () ClientState ClientAction
    triggerRevalidateOfflineAuth isManual = do
        st <- get
        case st.authState of
            AuthOfflineCached{} | not st.isRevalidatingAuth -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify (\ s -> s { isRevalidatingAuth = True })
                io (AuthSessionRevalidated seqNo isManual <$> getCurrentUser env.apiClient)
            _ -> pure ()

    createLocalOfflineDocument :: Effect () () ClientState ClientAction
    createLocalOfflineDocument = do
        st <- get
        case currentUserId st of
            Nothing -> pure ()
            Just uid -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextLocalSeq :: Int
                    nextLocalSeq = st.localDocSeq + 1

                    initialReq :: CreateDocumentRequest
                    initialReq = buildCreateRequestFromFilter st.filterState
                modify $ \ s -> s
                    { isCreatingDocument = True
                    , localDocSeq        = nextLocalSeq
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                io $ do
                    now <- env.getCurrentUtcTime
                    case mkLocalDocumentId now nextLocalSeq of
                        Left vErr ->
                            pure (DocumentCreated authSeq (Left (ClientValidationError vErr)))
                        Right localId ->
                            let localDoc :: Document
                                localDoc = Document
                                    { id        = localId
                                    , title     = initialReq.title
                                    , body      = initialReq.body
                                    , format    = initialReq.format
                                    , folder    = initialReq.folder
                                    , tags      = initialReq.tags
                                    , isPinned  = False
                                    , revision  = initialRevisionNumber
                                    , createdAt = now
                                    , updatedAt = now
                                    , deletedAt = Nothing
                                    }

                                pendingItem :: PendingSyncSave
                                pendingItem = PendingSyncSave
                                    { docId         = localId
                                    , ownerId       = uid
                                    , title         = initialReq.title
                                    , body          = initialReq.body
                                    , format        = initialReq.format
                                    , folder        = initialReq.folder
                                    , tags          = initialReq.tags
                                    , isPinned      = Nothing
                                    , baseRevision  = initialRevisionNumber
                                    , baseUpdatedAt = Nothing
                                    , baseMetadata  = Nothing
                                    , isLocalCreate = True
                                    , queuedAt      = now
                                    }
                            in  pure (LocalDocumentCreated authSeq localDoc pendingItem)

    resolvePinTargetState :: DocumentId -> ClientState -> Maybe (Bool, Bool)
    resolvePinTargetState targetId st =
        case st.selectedDocument of
            Just selDoc | selDoc.id == targetId ->
                Just (selDoc.isPinned, isTrashed selDoc)
            _ -> case Map.lookup targetId st.cachedDocuments of
                Just cd -> Just (cd.document.isPinned, isTrashed cd.document)
                Nothing -> case Map.lookup targetId st.cachedDocSummaries of
                    Just cs -> Just (cs.summary.isPinned, isJust cs.summary.deletedAt)
                    Nothing ->
                        fmap (\ s -> (s.isPinned, isJust s.deletedAt))
                            (find (\ s -> s.id == targetId) st.documentSummaries)

    applyOfflinePinToggle :: UserId -> DocumentId -> Bool -> Effect () () ClientState ClientAction
    applyOfflinePinToggle uid targetId nextPinned = do
        st <- get
        let mDoc :: Maybe Document
            mDoc = case st.selectedDocument of
                Just selDoc | selDoc.id == targetId -> Just selDoc
                _ -> case Map.lookup targetId st.cachedDocuments of
                    Just cd | cd.ownerId == uid -> Just cd.document
                    _ -> case Map.lookup targetId st.pendingSaves of
                        Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                        _                           -> Nothing
        case mDoc of
            Just doc
                | isTrashed doc -> pure ()
                | otherwise     -> persistOfflinePinToggle uid doc nextPinned
            Nothing -> do
                modify $ \ s -> s
                    { pinningDocIds = Set.insert targetId s.pinningDocIds
                    , lastError     = Nothing
                    }
                io (OfflinePinSourceLoaded st.authSessionSeq targetId nextPinned <$> env.offlineStore.getCachedDocument uid targetId)

    persistOfflinePinToggle :: UserId -> Document -> Bool -> Effect () () ClientState ClientAction
    persistOfflinePinToggle uid doc nextPinned = do
        st <- get
        let mPrevPending :: Maybe PendingSyncSave
            mPrevPending = Map.lookup doc.id st.pendingSaves

            baseDoc :: Document
            baseDoc = case mPrevPending of
                Just prev | prev.ownerId == uid -> overlayPendingSaveOnDocument prev doc
                _                               -> doc

            nextDoc :: Document
            nextDoc = setDocPinned nextPinned baseDoc

            baseMeta :: Maybe BaseMetadataSnapshot
            baseMeta = mergeBaseMetadata
                (mPrevPending >>= (.baseMetadata))
                (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

            pendingItem :: PendingSyncSave
            pendingItem = case mPrevPending of
                Just prev -> PendingSyncSave
                    { docId         = prev.docId
                    , ownerId       = uid
                    , title         = prev.title
                    , body          = prev.body
                    , format        = prev.format
                    , folder        = prev.folder
                    , tags          = prev.tags
                    , isPinned      = Just nextPinned
                    , baseRevision  = prev.baseRevision
                    , baseUpdatedAt = prev.baseUpdatedAt
                    , baseMetadata  = baseMeta
                    , isLocalCreate = prev.isLocalCreate
                    , queuedAt      = prev.queuedAt
                    }
                Nothing -> PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = doc.body
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Just nextPinned
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = baseMeta
                    , isLocalCreate = isLocalDocumentId doc.id
                    , queuedAt      = doc.updatedAt
                    }

            cachedRec :: CachedDocument
            cachedRec = CachedDocument
                { ownerId  = uid
                , document = nextDoc
                , cachedAt = baseDoc.updatedAt
                }
        modify $ \ s ->
            let withLru :: ClientState
                withLru = insertCachedDocWithLru cachedRec s

                withPin :: ClientState
                withPin = applyPinFlagToState doc.id nextPinned withLru
            in  setAutoDismissNotice env.messages.organizeUi.noticePinQueuedOffline withPin
                    { pendingSaves         = enqueuePendingSave pendingItem withPin.pendingSaves
                    , pendingOfflineWrites = withPin.pendingOfflineWrites + 1
                    , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (baseDoc, mPrevPending) withPin.pendingSaveRollbacks
                    , syncSkippedDocIds    = Set.delete doc.id withPin.syncSkippedDocIds
                    , lastError            = Nothing
                    }
        io $ do
            now <- env.getCurrentUtcTime
            eCache <- env.offlineStore.putCachedDocument (CachedDocument cachedRec.ownerId cachedRec.document now)
            eWrite <- env.offlineStore.putPendingSave pendingItem { queuedAt = now }
            when (isRight eWrite) $ do
                env.offlineStore.broadcastTabEvent (TabDocPinned uid doc.id nextPinned)
                env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
            pure (PendingSavePersisted st.authSessionSeq doc.id now eWrite eCache)

    executeDuplicateDocument :: DocumentId -> Effect () () ClientState ClientAction
    executeDuplicateDocument targetId = do
        st <- get
        case currentUserId st of
            Nothing -> pure ()
            Just uid ->
                case currentAuthSession st of
                    Just session
                        | st.networkStatus == NetworkOnline ->
                            let overlayIfPending :: Document -> Document
                                overlayIfPending d = case Map.lookup targetId st.pendingSaves of
                                    Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                                    _                           -> d

                                mInMemoryDoc :: Maybe Document
                                mInMemoryDoc = case st.selectedDocument of
                                    Just selDoc | selDoc.id == targetId -> Just selDoc
                                    _
                                        | isLocalDocumentId targetId ->
                                            case Map.lookup targetId st.cachedDocuments of
                                                Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                                                _ -> case Map.lookup targetId st.pendingSaves of
                                                    Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                                                    _                           -> Nothing
                                        | otherwise -> Nothing
                            in  case mInMemoryDoc of
                                    Just srcDoc
                                        | isTrashed srcDoc -> pure ()
                                        | otherwise ->
                                            case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix srcDoc of
                                                Left vErr ->
                                                    modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                                                Right createReq -> do
                                                    modify $ \ s -> s
                                                        { duplicatingDocId = Just targetId
                                                        , lastError        = Nothing
                                                        , statusNotice     = Nothing
                                                        }
                                                    withAuthedApi (\ api -> DocumentDuplicated st.authSessionSeq <$> createDocument api session.csrfToken createReq)
                                    Nothing
                                        | isLocalDocumentId targetId ->
                                            duplicateDocumentOffline uid targetId
                                        | otherwise -> do
                                            modify $ \ s -> s
                                                { duplicatingDocId = Just targetId
                                                , lastError        = Nothing
                                                , statusNotice     = Nothing
                                                }
                                            withAuthedApi (\ api -> DuplicateSourceLoaded st.authSessionSeq targetId <$> getDocument api targetId)
                    _ -> duplicateDocumentOffline uid targetId

    duplicateDocumentOffline :: UserId -> DocumentId -> Effect () () ClientState ClientAction
    duplicateDocumentOffline uid targetId = do
        st <- get
        let overlayIfPending :: Document -> Document
            overlayIfPending d = case Map.lookup targetId st.pendingSaves of
                Just ps | ps.ownerId == uid -> overlayPendingSaveOnDocument ps d
                _                           -> d

            mDoc :: Maybe Document
            mDoc = case st.selectedDocument of
                Just selDoc | selDoc.id == targetId -> Just selDoc
                _ -> case Map.lookup targetId st.cachedDocuments of
                    Just cd | cd.ownerId == uid -> Just (overlayIfPending cd.document)
                    _ -> case Map.lookup targetId st.pendingSaves of
                        Just ps | ps.ownerId == uid -> Just (documentFromPendingSave ps)
                        _                           -> Nothing
        case mDoc of
            Just doc
                | isTrashed doc ->
                    modify (\ s -> s { duplicatingDocId = Nothing })
                | otherwise ->
                    createLocalDuplicateFromDoc uid doc
            Nothing -> do
                modify $ \ s -> s
                    { duplicatingDocId = Just targetId
                    , lastError        = Nothing
                    , statusNotice     = Nothing
                    }
                io (OfflineDuplicateSourceLoaded st.authSessionSeq targetId <$> env.offlineStore.getCachedDocument uid targetId)

    createLocalDuplicateFromDoc :: UserId -> Document -> Effect () () ClientState ClientAction
    createLocalDuplicateFromDoc uid sourceDoc = do
        st <- get
        case buildDuplicateDocumentRequest env.messages.organizeUi.duplicateUntitledLabel env.messages.organizeUi.duplicateTitleSuffix sourceDoc of
            Left vErr ->
                modify $ \ s -> s
                    { duplicatingDocId = Nothing
                    , lastError        = Just (formatValidationError env.messages vErr)
                    }
            Right createReq -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextLocalSeq :: Int
                    nextLocalSeq = st.localDocSeq + 1
                modify $ \ s -> s
                    { duplicatingDocId = Just sourceDoc.id
                    , localDocSeq      = nextLocalSeq
                    , lastError        = Nothing
                    , statusNotice     = Nothing
                    }
                io $ do
                    now <- env.getCurrentUtcTime
                    case mkLocalDocumentId now nextLocalSeq of
                        Left vErr ->
                            pure (DocumentDuplicated authSeq (Left (ClientValidationError vErr)))
                        Right localId ->
                            let localDoc :: Document
                                localDoc = Document
                                    { id        = localId
                                    , title     = createReq.title
                                    , body      = createReq.body
                                    , format    = createReq.format
                                    , folder    = createReq.folder
                                    , tags      = createReq.tags
                                    , isPinned  = False
                                    , revision  = initialRevisionNumber
                                    , createdAt = now
                                    , updatedAt = now
                                    , deletedAt = Nothing
                                    }

                                pendingItem :: PendingSyncSave
                                pendingItem = PendingSyncSave
                                    { docId         = localId
                                    , ownerId       = uid
                                    , title         = createReq.title
                                    , body          = createReq.body
                                    , format        = createReq.format
                                    , folder        = createReq.folder
                                    , tags          = createReq.tags
                                    , isPinned      = Nothing
                                    , baseRevision  = initialRevisionNumber
                                    , baseUpdatedAt = Nothing
                                    , baseMetadata  = Nothing
                                    , isLocalCreate = True
                                    , queuedAt      = now
                                    }
                            in  pure (LocalDocumentDuplicated authSeq localDoc pendingItem)

    discardLocalUnsyncedDocument :: DocumentId -> Effect () () ClientState ClientAction
    discardLocalUnsyncedDocument docId = do
        stBefore <- get
        let wasSelected :: Bool
            wasSelected = fmap (.id) stBefore.selectedDocument == Just docId
        modify $ \ s ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= docId) s.documentSummaries

                removedCount :: Int
                removedCount = length s.documentSummaries - length remaining

                nextCachedSummaries :: Map DocumentId CachedDocumentSummary
                nextCachedSummaries = Map.delete docId s.cachedDocSummaries

                nextFoldersAndCounts :: ([FolderPath], FolderListResponse)
                nextFoldersAndCounts = case currentUserId s of
                    Just uid | s.isServingOfflineCache || s.networkStatus == NetworkOffline || isNothing (currentAuthSession s) ->
                        let res :: FolderListResponse
                            res = collectFolderListFromSummaries uid s.filterState.status nextCachedSummaries
                        in  (res.folders, res)
                    _ -> (s.availableFolders, s.folderCountsResponse)
            in  (if wasSelected then clearDirtyFlags else id) s
                    { documentSummaries    = remaining
                    , totalDocuments       = max 0 (s.totalDocuments - removedCount)
                    , availableFolders     = fst nextFoldersAndCounts
                    , folderCountsResponse = snd nextFoldersAndCounts
                    , cachedDocuments      = Map.delete docId s.cachedDocuments
                    , cachedDocSummaries   = nextCachedSummaries
                    , pendingSaves             = Map.delete docId s.pendingSaves
                    , syncConflicts            = Map.delete docId s.syncConflicts
                    , failedOfflineWriteDocIds = Set.delete docId s.failedOfflineWriteDocIds
                    , pendingSaveRollbacks     = Map.delete docId s.pendingSaveRollbacks
                    , conflictWriteRollbacks   = Map.delete docId s.conflictWriteRollbacks
                    , storedDrafts             = Map.delete docId s.storedDrafts
                    , cursorPositions          = Map.delete docId s.cursorPositions
                    , dirtyCursorDocIds        = Set.delete docId s.dirtyCursorDocIds
                    , cursorTouchedInSession   = Set.delete docId s.cursorTouchedInSession
                    , cursorNeedsStamp         = Set.delete docId s.cursorNeedsStamp
                    , selectedDocument    = if wasSelected then Nothing else s.selectedDocument
                    , draft               = if wasSelected then emptyEditorDraft else s.draft
                    , draftSyncState      = if wasSelected then DraftSyncIdle else s.draftSyncState
                    , editorStats         = if wasSelected then emptyEditorStats else s.editorStats
                    , canUndo             = not wasSelected && s.canUndo
                    , canRedo             = not wasSelected && s.canRedo
                    , revisionHistory     = if wasSelected then resetRevisionHistory s.revisionHistory else s.revisionHistory
                    , extensionsPanelOpen = not wasSelected && s.extensionsPanelOpen
                    , restoredDraftDocId  = if s.restoredDraftDocId == Just docId then Nothing else s.restoredDraftDocId
                    , staleDraftPrompt   = case s.staleDraftPrompt of
                        Just sd | sd.docId == docId -> Nothing
                        other                       -> other
                    , mobilePane         = if wasSelected then PaneList else s.mobilePane
                    , writingGoals       = Map.delete docId s.writingGoals
                    , recentDocIds       = removeMruItem docId s.recentDocIds
                    , lastError          = Nothing
                    }
                    & setAutoDismissNotice env.messages.noticeLocalDocDiscarded
        when (Map.member docId stBefore.writingGoals) $ do
            modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
            persistCurrentUserPrefs
        for_ (currentUserId stBefore) $ \ uid ->
            io_ $ do
                env.offlineStore.deleteCachedDocument uid docId
                env.offlineStore.deletePendingSave uid docId
                env.offlineStore.deleteSyncConflict uid docId
                env.draftStorage.deleteStoredDraft uid docId
                env.offlineStore.deleteCursorPosition uid docId
                env.offlineStore.broadcastTabEvent (TabDocDeleted uid docId TabPermanentDelete)
        when wasSelected $ do
            resetEditorForDocumentLeave
            syncBrowserUrl HistoryReplace RouteHome

    loadAuthenticatedWorkspace :: Effect () () ClientState ClientAction
    loadAuthenticatedWorkspace = do
        st <- get
        case currentAuthSession st of
            Nothing -> pure ()
            Just _ -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextListSeq :: Int
                    nextListSeq = st.listRequestSeq + 1
                modify $ \ s -> s
                    { listRequestSeq         = nextListSeq
                    , isLoadingDocuments     = True
                    , offlineStoreLoading    = True
                    , draftsLoading          = True
                    , cursorPositionsLoading = True
                    , prefsLocalLoading      = True
                    }
                withAuthedApi (\ api -> DocumentsLoaded authSeq nextListSeq <$> listDocuments api defaultDocumentListQuery)
                withAuthedApi (fmap (TagsLoaded authSeq) . listTags)
                withAuthedApi (\ api -> FoldersLoaded authSeq st.filterState.status <$> listFoldersWithStatus api st.filterState.status)
                io $ do
                    eSummaries <- env.offlineStore.listCachedDocumentSummaries
                    ePending   <- env.offlineStore.listPendingSaves
                    OfflineSummariesLoaded authSeq eSummaries ePending <$> env.offlineStore.listSyncConflicts
                io (DraftsLoaded authSeq <$> env.draftStorage.listStoredDrafts)
                for_ (currentUserId st) $ \ uid -> do
                    io (CursorPositionsLoaded authSeq uid <$> env.offlineStore.listCursorPositions uid)
                    io (UserExtensionPrefsLoaded authSeq st.userPrefsMutationSeq uid <$> env.offlineStore.loadUserExtensionPrefs uid)
                    when (st.networkStatus == NetworkOnline) $ do
                        modify (\ s -> s { prefsSyncStatus = PrefsSyncSyncing })
                        withAuthedApi (fmap (ServerUserPreferencesLoaded authSeq uid) . fetchUserPreferences)
                        withAuthedApi (fmap (ServerCursorPositionsLoaded authSeq uid) . fetchUserCursorPositions)

    persistCurrentUserPrefs :: Effect () () ClientState ClientAction
    persistCurrentUserPrefs = do
        stBefore <- get
        for_ (currentUserId stBefore) $ \ uid -> do
            let isOnlineAuthed :: Bool
                isOnlineAuthed =
                    isJust (currentAuthSession stBefore)
                        && stBefore.networkStatus == NetworkOnline
                        && not stBefore.isLoggingOut
            modify $ \ s -> s
                { prefsDirty           = True
                , prefsConflictRetries = 0
                , prefsSyncStatus      =
                    if isOnlineAuthed && s.prefsLocalLoaded
                        then PrefsSyncSyncing
                        else PrefsSyncPending
                }
            stNow <- get
            -- 起動時の IndexedDB user_ext_prefs 読込進行中 (prefsLocalLoading == True) は
            -- 未読込の既定値で既存の IndexedDB 設定を上書き破壊しないよう永続化を遅延し、
            -- UserExtensionPrefsLoaded 到着時の 3-way マージ後に一括永続化する。
            unless stNow.prefsLocalLoading $ do
                let prefs :: UserExtensionPrefs
                    prefs = currentUserExtensionPrefs stNow
                io_ $ do
                    env.offlineStore.putUserExtensionPrefs uid prefs
                    env.offlineStore.broadcastTabEvent (TabUserPrefsUpdated uid)
            when (isOnlineAuthed && stNow.prefsLocalLoaded && not stNow.prefsLocalLoading && not stNow.prefsPushInFlight) $
                if stNow.prefsServerLoaded
                    then pushUserPreferencesToServer
                    else withAuthedApi (fmap (ServerUserPreferencesLoaded stNow.authSessionSeq uid) . fetchUserPreferences)

    applySyncedDisplayUpdate ::
           (DisplaySettings -> DisplaySettings)
        -> Maybe (DisplaySettings -> EditorCommand)
        -> Effect () () ClientState ClientAction
    applySyncedDisplayUpdate updateFn mEditorCmd = do
        st <- get
        let nextDs :: DisplaySettings
            nextDs = updateFn st.displaySettings

            isAuthed :: Bool
            isAuthed = isJust (currentUserId st)
        if isAuthed
            then do
                let preEditSnap :: Maybe SyncedDisplaySettings
                    preEditSnap = case st.prefsPreEditDisplay of
                        Just existing -> Just existing
                        Nothing       -> Just (extractSyncedDisplaySettings st.displaySettings)
                modify $ \ s -> s
                    { displaySettings                = nextDs
                    , prefsPreEditDisplay            =
                        if nextDs.syncDisplaySettings
                            then preEditSnap
                            else s.prefsPreEditDisplay
                    , prefsUserDisplayLoadedOrEdited =
                        s.prefsUserDisplayLoadedOrEdited || nextDs.syncDisplaySettings
                    }
                io_ $ do
                    env.offlineStore.saveDisplaySettings nextDs
                    for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextDs))
                when nextDs.syncDisplaySettings $ do
                    modify (\ s -> s { userPrefsMutationSeq = s.userPrefsMutationSeq + 1 })
                    persistCurrentUserPrefs
            else do
                modify (\ s -> s { displaySettings = nextDs, guestDisplaySettings = nextDs })
                io_ $ do
                    env.offlineStore.saveDisplaySettings nextDs
                    env.offlineStore.saveGuestDisplaySettings nextDs
                    for_ mEditorCmd (\ mkCmd -> env.sendEditorCmd (mkCmd nextDs))

    applyDeviceLocalDisplayUpdate ::
           (DisplaySettings -> DisplaySettings)
        -> Effect () () ClientState ClientAction
    applyDeviceLocalDisplayUpdate updateFn = do
        st <- get
        let nextDs :: DisplaySettings
            nextDs = updateFn st.displaySettings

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

    syncDisplaySettingsToDomAndEditor :: Effect () () ClientState ClientAction
    syncDisplaySettingsToDomAndEditor = do
        stNow <- get
        let ds :: DisplaySettings
            ds = stNow.displaySettings
        io_ $ do
            env.offlineStore.saveDisplaySettings ds
            env.sendEditorCmd (CmdSetShowInvisibles ds.showInvisibles)
            env.sendEditorCmd (CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll)

    currentUserExtensionPrefs :: ClientState -> UserExtensionPrefs
    currentUserExtensionPrefs stNow =
        let syncedDisp :: Maybe SyncedDisplaySettings
            syncedDisp
                | stNow.displaySettings.syncDisplaySettings && stNow.prefsUserDisplayLoadedOrEdited =
                    Just (extractSyncedDisplaySettings stNow.displaySettings)
                | otherwise =
                    stNow.prefsLastSyncedPayload >>= (.display)
        in  UserExtensionPrefs
                { enabledIds        = stNow.enabledExtensions
                , commandParams     = stNow.extensionParams
                , customShortcuts   = stNow.customShortcuts
                , keyboardMacros    = stNow.macroStore
                , writingGoals      = sanitizeWritingGoalsMap stNow.writingGoals
                , syncedDisplay     = syncedDisp
                , prefsVersion      = max 0 stNow.prefsVersion
                , prefsDirty        = stNow.prefsDirty
                , lastSyncedPayload = stNow.prefsLastSyncedPayload
                }

    defaultSessionBaselinePayload :: ClientState -> UserPreferencesPayload
    defaultSessionBaselinePayload stNow =
        let baseDisplay :: Maybe SyncedDisplaySettings
            baseDisplay = case stNow.prefsPreEditDisplay of
                Just preEdit -> Just preEdit
                Nothing ->
                    if stNow.prefsUserDisplayLoadedOrEdited
                        then Just (extractSyncedDisplaySettings stNow.guestDisplaySettings)
                        else Nothing
        in  userExtensionPrefsToServerPayload UserExtensionPrefs
                { enabledIds        = defaultEnabledExtensions stNow.extensionCatalog
                , commandParams     = Map.empty
                , customShortcuts   = Map.empty
                , keyboardMacros    = defaultMacroStore
                , writingGoals      = Map.empty
                , syncedDisplay     = baseDisplay
                , prefsVersion      = 0
                , prefsDirty        = False
                , lastSyncedPayload = Nothing
                }

    hasLocalPrefCustomizations :: ClientState -> Bool
    hasLocalPrefCustomizations stNow =
        stNow.prefsDirty
            || stNow.enabledExtensions /= defaultEnabledExtensions stNow.extensionCatalog
            || not (Map.null stNow.extensionParams)
            || not (Map.null stNow.customShortcuts)
            || stNow.macroStore /= defaultMacroStore
            || not (Map.null (Map.filterWithKey (\ did _ -> not (isLocalDocumentId did)) stNow.writingGoals))
            || (stNow.displaySettings.syncDisplaySettings
                    && extractSyncedDisplaySettings stNow.displaySettings /= extractSyncedDisplaySettings stNow.guestDisplaySettings)

    triggerPreferencesPullOnly :: Effect () () ClientState ClientAction
    triggerPreferencesPullOnly = do
        stNow <- get
        case stNow.authState of
            AuthAuthenticated session
                | stNow.networkStatus == NetworkOnline
                    && not stNow.isLoggingOut
                    && not stNow.prefsPushInFlight -> do
                    modify (\ s -> s { prefsSyncStatus = PrefsSyncSyncing })
                    withAuthedApi (fmap (ServerUserPreferencesLoaded stNow.authSessionSeq session.user.id) . fetchUserPreferences)
            _ -> pure ()

    triggerPreferencesAndCursorsSync :: Effect () () ClientState ClientAction
    triggerPreferencesAndCursorsSync = do
        stNow <- get
        case stNow.authState of
            AuthAuthenticated session
                | stNow.networkStatus == NetworkOnline && not stNow.isLoggingOut -> do
                    unless stNow.prefsPushInFlight $ do
                        modify (\ s -> s { prefsSyncStatus = PrefsSyncSyncing })
                        withAuthedApi (fmap (ServerUserPreferencesLoaded stNow.authSessionSeq session.user.id) . fetchUserPreferences)
                    flushDirtyCursorsToServer
                    withAuthedApi (fmap (ServerCursorPositionsLoaded stNow.authSessionSeq session.user.id) . fetchUserCursorPositions)
            _ -> pure ()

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
            converted = serverPayloadToUserExtensionPrefs nextVer payload s.writingGoals

            allCatalogIds :: Set ExtensionId
            allCatalogIds = Set.fromList (map (\ entry -> entry.metadata.extensionId) s.extensionCatalog)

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
                Just sd | s.displaySettings.syncDisplaySettings ->
                    applySyncedDisplaySettings sd s.displaySettings
                _ -> s.displaySettings
        in  s
                { enabledExtensions              = Set.intersection converted.enabledIds allCatalogIds
                , extensionParams                = sanitizedParams
                , customShortcuts                = sanitizedShortcuts
                , macroStore                     = sanitizeMacroStore converted.keyboardMacros
                , writingGoals                   = sanitizedGoals
                , displaySettings                = nextDisplay
                , prefsVersion                   = max 0 nextVer
                , prefsDirty                     = nextDirty
                , prefsLastSyncedPayload         = nextLastSynced
                , prefsUserDisplayLoadedOrEdited =
                    s.prefsUserDisplayLoadedOrEdited || isJust converted.syncedDisplay
                , prefsServerLoaded              = True
                , prefsSyncStatus                =
                    if nextDirty
                        then PrefsSyncPending
                        else PrefsSyncSynced (max 0 nextVer) mUpdatedAt
                , goalInput                      =
                    if s.statsPopoverOpen
                        then s.goalInput
                        else maybe "" (Txt.pack . show) (s.selectedDocument >>= (\ doc -> Map.lookup doc.id sanitizedGoals))
                , shortcutEditor                 = s.shortcutEditor { pendingConflict = Nothing }
                }

    reconcileServerUserPreferences ::
           UserId
        -> UserPreferencesResponse
        -> Effect () () ClientState ClientAction
    reconcileServerUserPreferences uid srvResp = do
        st <- get
        let localPayload :: UserPreferencesPayload
            localPayload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)
        if srvResp.version <= 0
            then if hasLocalPrefCustomizations st
                then do
                    let hasCustomDisplay :: Bool
                        hasCustomDisplay =
                            st.displaySettings.syncDisplaySettings
                                && extractSyncedDisplaySettings st.displaySettings /= extractSyncedDisplaySettings st.guestDisplaySettings
                    modify $ \ s -> s
                        { prefsVersion                   = 0
                        , prefsDirty                     = True
                        , prefsServerLoaded              = True
                        , prefsUserDisplayLoadedOrEdited = s.prefsUserDisplayLoadedOrEdited || hasCustomDisplay
                        , prefsSyncStatus                = PrefsSyncSyncing
                        }
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    pushUserPreferencesToServer
                else
                    modify $ \ s -> s
                        { prefsVersion           = 0
                        , prefsDirty             = False
                        , prefsServerLoaded      = True
                        , prefsConflictRetries   = 0
                        , prefsSyncStatus        = PrefsSyncSynced 0 Nothing
                        }
            else if not st.prefsDirty
                then do
                    let prevDisplay :: DisplaySettings
                        prevDisplay = st.displaySettings
                    modify $ \ s ->
                        (applyServerPayloadToState
                            srvResp.version
                            srvResp.updatedAt
                            False
                            (Just srvResp.preferences)
                            srvResp.preferences
                            s)
                            { prefsConflictRetries = 0
                            , prefsPreEditDisplay  = Nothing
                            }
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    when (stAfter.displaySettings /= prevDisplay)
                        syncDisplaySettingsToDomAndEditor
                    syncEditorShortcuts
                else do
                    let effectiveBase :: Maybe UserPreferencesPayload
                        effectiveBase = case st.prefsLastSyncedPayload of
                            Just lastSynced -> Just lastSynced
                            Nothing ->
                                let base0 :: UserPreferencesPayload
                                    base0 = fromMaybe (defaultSessionBaselinePayload st) st.prefsLocalBasePayload
                                    baseDisp :: Maybe SyncedDisplaySettings
                                    baseDisp = base0.display <|> st.prefsPreEditDisplay
                                in  Just UserPreferencesPayload
                                        { display           = baseDisp
                                        , enabledExtensions = base0.enabledExtensions
                                        , extensionParams   = base0.extensionParams
                                        , customShortcuts   = base0.customShortcuts
                                        , keyboardMacros    = base0.keyboardMacros
                                        , writingGoals      = base0.writingGoals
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
                            srvResp.version
                            srvResp.updatedAt
                            (not alreadyMatchesServer)
                            (Just srvResp.preferences)
                            mergedPayload
                            s)
                            { prefsConflictRetries = if alreadyMatchesServer then 0 else s.prefsConflictRetries
                            , prefsPreEditDisplay  = Nothing
                            }
                    stAfter <- get
                    io_ (env.offlineStore.putUserExtensionPrefs uid (currentUserExtensionPrefs stAfter))
                    when (stAfter.displaySettings /= prevDisplay)
                        syncDisplaySettingsToDomAndEditor
                    syncEditorShortcuts
                    unless alreadyMatchesServer
                        pushUserPreferencesToServer

    pushUserPreferencesToServer :: Effect () () ClientState ClientAction
    pushUserPreferencesToServer = do
        st <- get
        case st.authState of
            AuthAuthenticated session
                | st.networkStatus == NetworkOnline
                    && not st.isLoggingOut
                    && st.prefsLocalLoaded
                    && st.prefsServerLoaded
                    && not st.prefsPushInFlight -> do
                    let authSeq :: Int
                        authSeq = st.authSessionSeq

                        sentMutSeq :: Int
                        sentMutSeq = st.userPrefsMutationSeq

                        uid :: UserId
                        uid = session.user.id

                        payload :: UserPreferencesPayload
                        payload = userExtensionPrefsToServerPayload (currentUserExtensionPrefs st)

                        req :: UpdateUserPreferencesRequest
                        req = UpdateUserPreferencesRequest
                            { baseVersion = Just (max 0 st.prefsVersion)
                            , preferences = payload
                            }
                    modify $ \ s -> s
                        { prefsPushInFlight = True
                        , prefsSyncStatus   = PrefsSyncSyncing
                        }
                    withAuthedApi (\ api -> ServerUserPreferencesSaved authSeq sentMutSeq uid <$> updateUserPreferences api session.csrfToken req)
            _ -> pure ()

    flushDirtyCursorsToServer :: Effect () () ClientState ClientAction
    flushDirtyCursorsToServer = do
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
                            let authSeq :: Int
                                authSeq = st.authSessionSeq

                                needsStampSet :: Set DocumentId
                                needsStampSet = st.cursorNeedsStamp
                            modify (\ s -> s { cursorPushInFlight = True })
                            withAuthedApi $ \ api -> do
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
                                ServerCursorPositionsSaved authSeq uid sentSnapshot
                                    <$> upsertUserCursorPositions api session.csrfToken req
            _ -> pure ()

    renameDocIdInSet :: DocumentId -> DocumentId -> Set DocumentId -> Set DocumentId
    renameDocIdInSet oldId newId docIds
        | oldId == newId          = docIds
        | Set.member oldId docIds = Set.insert newId (Set.delete oldId docIds)
        | otherwise               = docIds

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

    reconcileServerCursorPositions :: UserId -> CursorPositionsResponse -> Effect () () ClientState ClientAction
    reconcileServerCursorPositions uid srvResp = do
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
                    syncEditorForOpen True
            _ -> pure ()
        unless (Set.null stAfter.dirtyCursorDocIds)
            flushDirtyCursorsToServer

    openOrTogglePalette :: PaletteMode -> Effect () () ClientState ClientAction
    openOrTogglePalette targetMode = do
        st <- get
        let closing :: Bool
            closing = st.commandPaletteOpen && st.paletteMode == targetMode
            opening :: Bool
            opening = not closing
        when (isJust (currentUserProfile st) && (not opening || not (hasBlockingModalOpen st))) $ do
            modify $ \ s -> s
                { commandPaletteOpen  = opening
                , paletteMode         = if opening then targetMode else s.paletteMode
                , commandPaletteQuery = ""
                , paletteActiveIndex  = 0
                , exportModalOpen     = not opening && s.exportModalOpen
                , shortcutsModalOpen  = not opening && s.shortcutsModalOpen
                , headerMenuOpen      = False
                , toolbarMenuOpen     = False
                , statsPopoverOpen    = False
                }
            when opening (io_ (env.sendEditorCmd CmdFocusCommandPaletteInput))

    resetEditorForDocumentLeave :: Effect () () ClientState ClientAction
    resetEditorForDocumentLeave = do
        stNow <- get
        when stNow.macroUiState.macroRecording $ do
            modify (\ s -> s { macroUiState = s.macroUiState { macroRecording = False, macroStepCount = 0 } })
            io_ (env.sendEditorCmd CmdMacroStopRecording)
        when (isJust stNow.macroUiState.macroActiveReplayId) $ do
            modify (\ s -> s { macroUiState = s.macroUiState { macroActiveReplayId = Nothing } })
            io_ (env.sendEditorCmd CmdMacroCancelReplay)
        io_ (env.sendEditorCmd CmdResetEditor)

    startMacroReplayForSlot :: MacroSlotId -> MacroPlayMode -> Effect () () ClientState ClientAction
    startMacroReplayForSlot targetSlotId playMode = do
        stNow <- get
        let ui :: MacroUiMessages
            ui = env.messages.macroUi
        if not (isEditorEditableForMacro stNow)
            then modify (setAutoDismissNotice ui.noticeCannotRecordReadOnly)
            else case findMacroSlot targetSlotId stNow.macroStore of
                Nothing ->
                    modify (setAutoDismissNotice ui.noticeReplayEmpty)
                Just slot
                    | null slot.steps ->
                        modify (setAutoDismissNotice ui.noticeReplayEmpty)
                    | otherwise -> do
                        let nextRid :: Int
                            nextRid = stNow.macroUiState.macroReplaySeq + 1
                            req :: MacroReplayRequest
                            req = MacroReplayRequest
                                { replayId = nextRid
                                , slotId   = slot.slotId
                                , steps    = slot.steps
                                , playMode = playMode
                                }
                        when stNow.macroUiState.macroRecording $
                            io_ (env.sendEditorCmd CmdMacroCancelRecording)
                        modify $ \ s -> s
                            { macroUiState = s.macroUiState
                                { macroRecording      = False
                                , macroStepCount      = 0
                                , macroActiveRecordId = Nothing
                                , macroRecordingSlot  = Nothing
                                , macroReplaySeq      = nextRid
                                , macroActiveReplayId = Just nextRid
                                }
                            }
                        io_ (env.sendEditorCmd (CmdMacroPlay req))

    knownExtensionCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
    knownExtensionCommandKeys stNow = Set.fromList
        [ (entry.metadata.extensionId, cmd.commandId)
        | entry <- stNow.extensionCatalog
        , cmd <- entry.commands
        ]

    handleShortcutEditorOp :: ShortcutEditorOp -> Effect () () ClientState ClientAction
    handleShortcutEditorOp op = do
        st <- get
        let stopRecordingIfNeeded :: Effect () () ClientState ClientAction
            stopRecordingIfNeeded =
                when (isJust st.shortcutEditor.recordingTarget) $
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))

            commitCustomMap :: CustomShortcutMap -> Effect () () ClientState ClientAction
            commitCustomMap nextCustom = do
                modify $ \ s -> s
                    { customShortcuts        = nextCustom
                    , userPrefsMutationSeq   = s.userPrefsMutationSeq + 1
                    , shortcutsTransferError = Nothing
                    , shortcutEditor         = s.shortcutEditor
                        { recordingTarget = Nothing
                        , pendingConflict = Nothing
                        , validationError = Nothing
                        }
                    }
                stopRecordingIfNeeded
                persistCurrentUserPrefs
                syncEditorShortcuts
        case op of
            OpToggleEditMode ->
                when st.shortcutsModalOpen $ do
                    let canEnter :: Bool
                        canEnter = not (st.isNarrowViewport && st.hasCoarsePointer)

                        nextEdit :: Bool
                        nextEdit = not st.shortcutEditor.isEditMode && canEnter
                    modify $ \ s -> s
                        { shortcutEditor         = emptyShortcutEditorState { isEditMode = nextEdit }
                        , shortcutsTransferError = Nothing
                        }
                    stopRecordingIfNeeded
            OpStartRecording target -> do
                let canEdit :: Bool
                    canEdit = st.shortcutsModalOpen && not (st.isNarrowViewport && st.hasCoarsePointer)

                    knownTarget :: Bool
                    knownTarget = case target of
                        TargetBuiltin{}             -> True
                        TargetExtension extId cmdId -> Set.member (extId, cmdId) (knownExtensionCommandKeys st)
                when (canEdit && knownTarget) $ do
                    modify $ \ s -> s
                        { shortcutEditor = ShortcutEditorState
                            { isEditMode      = True
                            , recordingTarget = Just target
                            , pendingConflict = Nothing
                            , validationError = Nothing
                            }
                        }
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording True))
            OpCancelRecording ->
                when (isJust st.shortcutEditor.recordingTarget) $ do
                    modify $ \ s -> s
                        { shortcutEditor = s.shortcutEditor
                            { recordingTarget = Nothing
                            , validationError = Nothing
                            }
                        }
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
            OpConfirmConflict -> case st.shortcutEditor.pendingConflict of
                Nothing -> pure ()
                Just pending ->
                    commitCustomMap $ applyShortcutOverride
                        st.shortcutPlatform
                        st.customShortcuts
                        (knownExtensionCommandKeys st)
                        pending.conflictTarget
                        (OverrideChord pending.conflictChord)
            OpCancelConflict ->
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { pendingConflict = Nothing
                        , validationError = Nothing
                        }
                    }
            OpDisableTarget target ->
                when st.shortcutsModalOpen $
                    commitCustomMap $ applyShortcutOverride
                        st.shortcutPlatform
                        st.customShortcuts
                        (knownExtensionCommandKeys st)
                        target
                        OverrideDisabled
            OpResetTarget target ->
                when st.shortcutsModalOpen $
                    commitCustomMap $ resetShortcutTarget
                        st.shortcutPlatform
                        st.customShortcuts
                        (knownExtensionCommandKeys st)
                        target
            OpResetAll ->
                when st.shortcutsModalOpen (commitCustomMap Map.empty)
            OpExportShortcutsJson ->
                when (st.shortcutsModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut) $ do
                    let seqNo :: Int
                        seqNo = st.authSessionSeq

                        customSnapshot :: CustomShortcutMap
                        customSnapshot = st.customShortcuts
                    modify $ \ s -> s
                        { shortcutsTransferError = Nothing
                        , shortcutEditor         = s.shortcutEditor { recordingTarget = Nothing }
                        }
                    stopRecordingIfNeeded
                    io $ do
                        now <- env.getCurrentUtcTime
                        ShortcutsJsonExported seqNo <$> env.fileTransfer.exportFile (buildShortcutsExportSpec now customSnapshot)
            OpImportShortcutsJson ->
                when (st.shortcutsModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut) $ do
                    let seqNo :: Int
                        seqNo = st.authSessionSeq
                    modify $ \ s -> s
                        { shortcutEditor = s.shortcutEditor { recordingTarget = Nothing }
                        }
                    stopRecordingIfNeeded
                    io (ShortcutsJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)

    formatPrefsPickError :: UiMessages -> FileImportError -> Text
    formatPrefsPickError msgs importErr = case importErr of
        ImportFileTooLarge{} -> msgs.prefsSyncUi.errTransferFileTooLarge
        other                -> formatFileImportError msgs other

    applyImportedMacrosFile :: Text -> Effect () () ClientState ClientAction
    applyImportedMacrosFile rawContent = do
        st <- get
        let pUi :: PrefsSyncUiMessages
            pUi = env.messages.prefsSyncUi
        case parseMacrosImportJson rawContent of
            Left err ->
                modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just (formatPrefsTransferError env.messages err) } })
            Right res ->
                let (mergedStore, droppedByLimit) = mergeImportedMacroStoreWithCount st.macroStore res.importedStore
                    appliedSlots :: Int
                    appliedSlots = max 0 (res.importedSlotCount - droppedByLimit)
                in  if appliedSlots <= 0
                        then modify (\ s -> s { macroUiState = s.macroUiState { macroManagerError = Just env.messages.macroUi.errSlotLimitReached } })
                        else do
                            when st.macroUiState.macroRecording $
                                io_ (env.sendEditorCmd CmdMacroCancelRecording)
                            let totalSkippedSlots :: Int
                                totalSkippedSlots = res.skippedSlotCount + droppedByLimit

                                skippedParts :: [Text]
                                skippedParts =
                                    [ Txt.pack (show totalSkippedSlots) <> pUi.noticeMacrosSkippedSlotsUnit
                                    | totalSkippedSlots > 0
                                    ]
                                        <> [ Txt.pack (show res.skippedStepCount) <> pUi.noticeMacrosSkippedStepsUnit
                                           | res.skippedStepCount > 0
                                           ]

                                skippedNote :: Text
                                skippedNote
                                    | null skippedParts = ""
                                    | otherwise =
                                        pUi.noticeMacrosSkippedPrefix
                                            <> Txt.intercalate "・" skippedParts
                                            <> pUi.noticeMacrosSkippedSuffix

                                noticeMsg :: Text
                                noticeMsg =
                                    pUi.noticeMacrosImportedPrefix
                                        <> Txt.pack (show appliedSlots)
                                        <> pUi.noticeMacrosImportedSuffix
                                        <> skippedNote
                            modify $ \ s -> setAutoDismissNotice noticeMsg s
                                { macroStore           = mergedStore
                                , userPrefsMutationSeq = s.userPrefsMutationSeq + 1
                                , macroUiState         = s.macroUiState
                                    { macroRecording      = False
                                    , macroStepCount      = 0
                                    , macroActiveRecordId = Nothing
                                    , macroRecordingSlot  = Nothing
                                    , macroRenamingSlotId = Nothing
                                    , macroRenameInput    = ""
                                    , macroManagerError   = Nothing
                                    }
                                }
                            persistCurrentUserPrefs

    applyImportedShortcutsFile :: Text -> Effect () () ClientState ClientAction
    applyImportedShortcutsFile rawContent = do
        st <- get
        let pUi :: PrefsSyncUiMessages
            pUi = env.messages.prefsSyncUi
        case parseShortcutsImportJson st.shortcutPlatform (knownExtensionCommandKeys st) rawContent of
            Left err ->
                modify $ \ s -> s
                    { shortcutsTransferError = Just (formatPrefsTransferError env.messages err)
                    , shortcutEditor         = s.shortcutEditor { pendingConflict = Nothing }
                    }
            Right res -> do
                when (isJust st.shortcutEditor.recordingTarget) $
                    io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                let skippedNote :: Text
                    skippedNote
                        | res.skippedCount <= 0 = ""
                        | otherwise =
                            pUi.noticeShortcutsSkippedPrefix
                                <> Txt.pack (show res.skippedCount)
                                <> pUi.noticeShortcutsSkippedSuffix

                    noticeMsg :: Text
                    noticeMsg
                        | res.rawEntryCount == 0 = pUi.noticeShortcutsImportedDefault
                        | otherwise =
                            pUi.noticeShortcutsImportedPrefix
                                <> Txt.pack (show res.appliedCount)
                                <> pUi.noticeShortcutsImportedSuffix
                                <> skippedNote
                modify $ \ s -> setAutoDismissNotice noticeMsg s
                    { customShortcuts        = res.importedShortcuts
                    , userPrefsMutationSeq   = s.userPrefsMutationSeq + 1
                    , shortcutsTransferError = Nothing
                    , shortcutEditor         = s.shortcutEditor
                        { recordingTarget = Nothing
                        , pendingConflict = Nothing
                        , validationError = Nothing
                        }
                    }
                persistCurrentUserPrefs
                syncEditorShortcuts

    syncEditorShortcuts :: Effect () () ClientState ClientAction
    syncEditorShortcuts = do
        stNow <- get
        io_ (env.sendEditorCmd (CmdSyncShortcuts (buildShortcutSyncPayload env.messages stNow)))

    triggerRefreshWorkspace :: Effect () () ClientState ClientAction
    triggerRefreshWorkspace = do
        st <- get
        case currentAuthSession st of
            Nothing -> pure ()
            Just _ -> case buildListQueryFromFilter st.filterState of
                Left vErr ->
                    modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                Right listQuery -> do
                    let authSeq :: Int
                        authSeq = st.authSessionSeq

                        nextSeq :: Int
                        nextSeq = st.listRequestSeq + 1
                    modify $ \ s -> s
                        { connectionStatus       = ConnChecking
                        , listRequestSeq         = nextSeq
                        , isLoadingDocuments     = True
                        , isLoadingMoreDocuments = False
                        , lastError              = Nothing
                        }
                    io (HealthChecked <$> fetchHealth env.apiClient)
                    withAuthedApi (\ api -> DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
                    withAuthedApi (fmap (TagsLoaded authSeq) . listTags)
                    withAuthedApi (\ api -> FoldersLoaded authSeq st.filterState.status <$> listFoldersWithStatus api st.filterState.status)
                    refreshSelectedDocumentIfClean

    -- | オンラインかつ認証済みで、現在選択中の文書が未編集・未同期キューなしの場合に限り、
    -- サーバから最新版を非破壊で再取得する。オフライン時やローカル未同期変更あり時は通信を行わず
    -- ローカル保持中の内容をそのまま利用可能に保つ。
    refreshSelectedDocumentIfClean :: Effect () () ClientState ClientAction
    refreshSelectedDocumentIfClean = do
        st <- get
        case (currentAuthSession st, st.selectedDocument) of
            (Just _, Just doc)
                | st.networkStatus == NetworkOnline
                    && not (isLocalDocumentId doc.id)
                    && not (Map.member doc.id st.pendingSaves)
                    && not (isCurrentDocumentDirty st)
                    && not (isDraftDirty doc st.draft)
                    && not st.hasPendingEditorBody
                    && isNothing st.openingDocumentId
                    && isNothing st.savingDocument
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc
                    && isNothing st.conflictMerge
                    && st.syncingDocId /= Just doc.id -> do
                    let nextRefreshSeq :: Int
                        nextRefreshSeq = st.selectedRefreshSeq + 1
                    modify (\ s -> s { selectedRefreshSeq = nextRefreshSeq })
                    withAuthedApi (\ api -> SelectedDocumentRefreshed st.authSessionSeq nextRefreshSeq doc.id <$> getDocument api doc.id)
            _ -> pure ()

    reloadTagsAndFolders :: Effect () () ClientState ClientAction
    reloadTagsAndFolders = do
        st <- get
        let targetStatus :: DocumentStatusFilter
            targetStatus = st.filterState.status
        withAuthedApi (fmap (TagsLoaded st.authSessionSeq) . listTags)
        withAuthedApi (\ api -> FoldersLoaded st.authSessionSeq targetStatus <$> listFoldersWithStatus api targetStatus)

    reloadDocumentsForCurrentFilter :: Effect () () ClientState ClientAction
    reloadDocumentsForCurrentFilter = do
        st <- get
        case (currentAuthSession st, currentUserId st) of
            (_, Nothing) -> pure ()
            (Nothing, Just uid) ->
                applyLocalCachedList uid st
            (Just _, Just uid)
                | st.networkStatus == NetworkOffline ->
                    applyLocalCachedList uid st
                | otherwise -> case buildListQueryFromFilter st.filterState of
                    Left vErr ->
                        modify (\ s -> s { pendingNavAfterSave = Nothing, lastError = Just (formatValidationError env.messages vErr) })
                    Right listQuery -> do
                        let authSeq :: Int
                            authSeq = st.authSessionSeq

                            nextSeq :: Int
                            nextSeq = st.listRequestSeq + 1
                        modify $ \ s -> s
                            { listRequestSeq         = nextSeq
                            , isLoadingDocuments     = True
                            , isLoadingMoreDocuments = False
                            , lastError              = Nothing
                            }
                        withAuthedApi (\ api -> DocumentsLoaded authSeq nextSeq <$> listDocuments api listQuery)
      where
        applyLocalCachedList :: UserId -> ClientState -> Effect () () ClientState ClientAction
        applyLocalCachedList uid st = do
            let nextSeq :: Int
                nextSeq = st.listRequestSeq + 1

                cachedSummaries :: [DocumentSummary]
                cachedSummaries = filterOfflineSummariesForState uid st

                (cachedTags, _) = collectCachedTagsAndFolders uid st.cachedDocSummaries

                cachedFolderRes :: FolderListResponse
                cachedFolderRes = collectFolderListFromSummaries uid st.filterState.status st.cachedDocSummaries

                searchQuery :: Text
                searchQuery = Txt.strip st.filterState.searchInput
            modify $ \ s -> s
                { listRequestSeq         = nextSeq
                , documentSummaries      = cachedSummaries
                , totalDocuments         = length cachedSummaries
                , availableTags          = if null s.availableTags then cachedTags else s.availableTags
                , availableFolders       = cachedFolderRes.folders
                , folderCountsResponse   = cachedFolderRes
                , isLoadingDocuments     = False
                , isLoadingMoreDocuments = False
                , isServingOfflineCache  = True
                , lastError              = Nothing
                }
            unless (Txt.null searchQuery) $
                io (OfflineBodySearchFinished st.authSessionSeq nextSeq <$> env.offlineStore.searchCachedDocumentIds uid searchQuery)

    handleSessionExpired :: Effect () () ClientState ClientAction
    handleSessionExpired = do
        st <- get
        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExportHandle
        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
        releaseSyncLockIfHeld
        modify (\ s -> (applySessionExpired env.messages s) { pendingDeepLinkDocId = Nothing })
        syncBrowserUrl HistoryReplace RouteHome
        case (currentUserId st, st.selectedDocument) of
            (Just uid, Just doc) -> do
                io_ $ do
                    mPending <- if not (isTrashed doc) then env.consumePendingBody else pure Nothing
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
                    now <- env.getCurrentUtcTime
                    let (fallbackOffset, fallbackScroll) = case Map.lookup doc.id st.cursorPositions of
                            Just pos | pos.ownerId == uid -> (pos.cursorOffset, pos.scrollTop)
                            _                             -> (st.editorStats.selectionEnd, 0)
                    env.offlineStore.flushCursorPosition DocumentCursorPosition
                        { ownerId      = uid
                        , docId        = doc.id
                        , cursorOffset = clampCursorOffsetToBody (toText finalDraft.body) fallbackOffset
                        , scrollTop    = normalizeScrollTop fallbackScroll
                        , updatedAt    = now
                        }
                    when (not (isTrashed doc) && isDraftDirty doc finalDraft) $
                        env.draftStorage.saveDraftImmediately (toStoredDraft uid doc finalDraft now)
                    env.draftStorage.setActiveDraftContext Nothing
                    env.offlineStore.setActiveCursorContext Nothing
                    env.offlineStore.deleteCachedAuthProfile
                    env.offlineStore.clearUserCachedDocs uid
                    env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                    env.sendEditorCmd CmdResetEditor
                    env.sendEditorCmd (CmdSetShortcutRecording False)
                syncDisplaySettingsToDomAndEditor
                syncEditorShortcuts
            _ -> do
                io_ $ do
                    env.draftStorage.setActiveDraftContext Nothing
                    env.offlineStore.setActiveCursorContext Nothing
                    env.offlineStore.deleteCachedAuthProfile
                    for_ (currentUserId st) env.offlineStore.clearUserCachedDocs
                    env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
                    env.sendEditorCmd CmdResetEditor
                    env.sendEditorCmd (CmdSetShortcutRecording False)
                syncDisplaySettingsToDomAndEditor
                syncEditorShortcuts

    handleAuthUserMismatch :: Effect () () ClientState ClientAction
    handleAuthUserMismatch = do
        st <- get
        let mPrevUid :: Maybe UserId
            mPrevUid = currentUserId st
        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExportHandle
        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
        releaseSyncLockIfHeld
        modify $ \ s ->
            (resetWorkspaceForUnauthenticated
                emptyAuthFormState
                (Just env.messages.errSessionSwitchedOtherTab)
                Nothing
                s)
                { pendingDeepLinkDocId = Nothing
                }
        io_ $ do
            for_ mPrevUid env.offlineStore.cancelPendingLocalWrites
            env.draftStorage.setActiveDraftContext Nothing
            env.offlineStore.setActiveCursorContext Nothing
            env.sendEditorCmd CmdResetEditor
            env.sendEditorCmd (CmdSetShortcutRecording False)
        syncDisplaySettingsToDomAndEditor
        syncEditorShortcuts
        syncBrowserUrl HistoryReplace RouteHome

    authedApiClient :: ClientState -> ApiClient
    authedApiClient st = withExpectedUserId (currentUserId st) env.apiClient

    withAuthedApi :: (ApiClient -> IO ClientAction) -> Effect () () ClientState ClientAction
    withAuthedApi runCall = do
        stCur <- get
        io (runCall (authedApiClient stCur))

    guardAuthResponse ::
           Int
        -> Either ApiClientError a
        -> Effect () () ClientState ClientAction
        -> Effect () () ClientState ClientAction
    guardAuthResponse seqNo eRes onAuthorized = do
        st <- get
        case st.authState of
            AuthAuthenticated{}
                | seqNo == st.authSessionSeq -> case eRes of
                    Left err | isUnauthorizedError err -> handleSessionExpired
                    Left err | isAuthMismatchError err -> handleAuthUserMismatch
                    _                                  -> onAuthorized
            _ -> pure ()

    updateAuthFormField :: (AuthFormState -> AuthFormState) -> Effect () () ClientState ClientAction
    updateAuthFormField fn =
        modify $ \ st -> case st.authState of
            AuthUnauthenticated form -> st { authState = AuthUnauthenticated (fn form) }
            _                        -> st

    isOfflineLogoutContext :: ClientState -> Bool
    isOfflineLogoutContext st =
        st.networkStatus == NetworkOffline
            || case st.authState of
                AuthOfflineCached{} -> True
                _                   -> False

    determineServerVersionState :: ClientState -> ServerVersionLoadState
    determineServerVersionState st
        | st.networkStatus == NetworkOffline = ServerVersionOffline
        | otherwise = case st.authState of
            AuthAuthenticated{} -> ServerVersionLoading
            AuthOfflineCached{} -> ServerVersionOffline
            _                   -> ServerVersionUnauthenticated

    closeVersionInfoState :: VersionInfoModalState -> VersionInfoModalState
    closeVersionInfoState vi = vi
        { modalOpen              = False
        , isCheckingSw           = False
        , confirmingCacheRebuild = False
        , isRebuildingCache      = False
        , fetchSeq               = vi.fetchSeq + 1
        }

    closeVersionInfoIfIdle :: VersionInfoModalState -> VersionInfoModalState
    closeVersionInfoIfIdle vi
        | vi.isRebuildingCache = vi
        | otherwise            = closeVersionInfoState vi

    closeBackupZipIfIdle :: BackupZipModalState -> BackupZipModalState
    closeBackupZipIfIdle bz
        | bz.isZipExporting || bz.isRestoring = bz
        | otherwise                           = bz { backupModalOpen = False }

    finalizeLocalLogout :: Maybe UserId -> NoticePersistence -> Text -> Effect () () ClientState ClientAction
    finalizeLocalLogout mPrevUid persist noticeMsg = do
        stCur <- get
        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) stCur.bulkExportHandle
        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) stCur.backupZip.zipExportHandle
        releaseSyncLockIfHeld
        modify $ \ s ->
            (resetWorkspaceForUnauthenticated
                emptyAuthFormState
                Nothing
                (Just (persist, noticeMsg))
                s)
                { pendingDeepLinkDocId = Nothing
                }
        io_ $ do
            env.draftStorage.setActiveDraftContext Nothing
            env.offlineStore.setActiveCursorContext Nothing
            maybe
                env.offlineStore.deleteCachedAuthProfile
                env.offlineStore.clearUserOfflineData
                mPrevUid
            env.offlineStore.broadcastTabEvent (TabAuthStateChanged Nothing)
            env.sendEditorCmd CmdResetEditor
            env.sendEditorCmd (CmdSetShortcutRecording False)
        syncDisplaySettingsToDomAndEditor
        syncEditorShortcuts
        syncBrowserUrl HistoryReplace RouteHome

    executeLogout :: Effect () () ClientState ClientAction
    executeLogout = do
        st <- get
        case st.authState of
            AuthAuthenticated session
                | not st.isLoggingOut ->
                    if st.networkStatus == NetworkOffline
                        then modify (\ s -> s { pendingNavigation = Just NavLogout })
                        else do
                            modify $ \ s -> s
                                { isLoggingOut = True
                                , lastError    = Nothing
                                , statusNotice = Nothing
                                }
                            withAuthedApi (\ api -> LoggedOut st.authSessionSeq <$> logoutUser api session.csrfToken)
            AuthOfflineCached{}
                | not st.isLoggingOut ->
                    modify (\ s -> s { pendingNavigation = Just NavLogout })
            _ -> pure ()

    executeNavigation :: PendingNavigation -> Effect () () ClientState ClientAction
    executeNavigation nav = case nav of
        NavOpenDocument docId -> do
            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
            openDocumentWithMode (Just HistoryPush) False docId
        NavCreateDocument -> do
            st <- get
            case st.authState of
                AuthAuthenticated session
                    | st.networkStatus == NetworkOnline -> do
                        let fromTrash :: Bool
                            fromTrash = st.filterState.status == StatusTrashed

                            initialReq :: CreateDocumentRequest
                            initialReq = buildCreateRequestFromFilter st.filterState
                        modify $ \ s -> s
                            { isCreatingDocument           = True
                            , pendingListReloadAfterCreate = fromTrash
                            , lastError                    = Nothing
                            , statusNotice                 = Nothing
                            }
                        withAuthedApi (\ api -> DocumentCreated st.authSessionSeq <$> createDocument api session.csrfToken initialReq)
                    | otherwise ->
                        createLocalOfflineDocument
                AuthOfflineCached{} ->
                    createLocalOfflineDocument
                _ -> pure ()
        NavSwitchStatus nextStatus -> do
            flushSelectedCursorPosition
            modify $ \ s -> clearDirtyFlags s
                { filterState          = setFilterStatus nextStatus s.filterState
                , openingDocumentId    = Nothing
                , autoOpeningDraftId   = Nothing
                , openingHistoryMode   = Nothing
                , openingFromDeepLink  = False
                , pendingDeepLinkDocId = Nothing
                , selectedDocument     = Nothing
                , draft              = emptyEditorDraft
                , draftSyncState     = DraftSyncIdle
                , restoredDraftDocId = Nothing
                , staleDraftPrompt   = Nothing
                , editorStats        = emptyEditorStats
                , canUndo             = False
                , canRedo             = False
                , revisionHistory     = resetRevisionHistory s.revisionHistory
                , extensionsPanelOpen = False
                , commandPaletteOpen  = False
                , commandPaletteQuery = ""
                , exportModalOpen     = False
                , diffBeforeSave      = closeDiffBeforeSaveState s.diffBeforeSave
                , mobilePane          = PaneList
                }
                & clearAutoDismissNotice
            resetEditorForDocumentLeave
            syncBrowserUrl HistoryPush RouteHome
            reloadDocumentsForCurrentFilter
            stAfterStatus <- get
            when (stAfterStatus.networkStatus == NetworkOnline && isJust (currentAuthSession stAfterStatus))
                reloadTagsAndFolders
        NavDuplicateDocument docId ->
            executeDuplicateDocument docId
        NavReturnToList -> do
            flushSelectedCursorPosition
            modify $ \ s ->
                let resetDraft :: EditorDraft
                    resetDraft = maybe emptyEditorDraft draftFromDocument s.selectedDocument
                in  clearAutoDismissNotice $ clearDirtyFlags s
                        { draft                = resetDraft
                        , draftSyncState       = DraftSyncIdle
                        , restoredDraftDocId   = Nothing
                        , staleDraftPrompt     = Nothing
                        , editorSyncVersion    = s.editorSyncVersion + 1
                        , editorStats          = computeTextStats (toText resetDraft.body)
                        , canUndo              = False
                        , canRedo              = False
                        , commandPaletteOpen   = False
                        , commandPaletteQuery  = ""
                        , exportModalOpen      = False
                        , diffBeforeSave       = closeDiffBeforeSaveState s.diffBeforeSave
                        , pendingDeepLinkDocId = Nothing
                        , mobilePane           = PaneList
                        }
            syncBrowserUrl HistoryPush RouteHome
            syncEditorFromCurrentState True
        NavImportDocument ->
            io (ImportFilePicked <$> env.fileTransfer.pickImportFile)
        NavRecoverOrphanedDraft docId -> do
            st <- get
            case (currentAuthSession st, Map.lookup docId st.orphanedDrafts) of
                (Just session, Just sd)
                    | not st.isCreatingDocument && not st.isImportingDocument ->
                        case buildRecoveryRequestFromStoredDraft sd of
                            Left vErr ->
                                modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                            Right createReq -> do
                                let fromTrash :: Bool
                                    fromTrash = st.filterState.status == StatusTrashed
                                modify $ \ s -> s
                                    { isCreatingDocument           = True
                                    , pendingListReloadAfterCreate = fromTrash
                                    , lastError                    = Nothing
                                    , statusNotice                 = Nothing
                                    }
                                withAuthedApi (\ api -> OrphanDraftRecovered st.authSessionSeq sd.docId <$> createDocument api session.csrfToken createReq)
                _ -> pure ()
        NavApplyConflictLocal docId -> do
            st <- get
            case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
                (Just _, Just conflict)
                    | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash ->
                        if st.networkStatus == NetworkOnline
                            then withAuthedApi (\ api -> ConflictLocalApplyLoaded st.authSessionSeq docId <$> getDocument api docId)
                            else case fmap (.document) (Map.lookup docId st.cachedDocuments) of
                                Just cachedDoc
                                    | isTrashed cachedDoc -> markConflictInTrash docId conflict
                                    | otherwise           -> applyConflictToEditor cachedDoc conflict
                                Nothing ->
                                    case st.selectedDocument of
                                        Just selDoc
                                            | selDoc.id == docId ->
                                                if isTrashed selDoc
                                                    then markConflictInTrash docId conflict
                                                    else applyConflictToEditor selDoc conflict
                                        _ -> pure ()
                _ -> pure ()
        NavRecoverConflictAsNew docId -> do
            st <- get
            case (currentAuthSession st, Map.lookup docId st.syncConflicts) of
                (Just session, Just conflict)
                    | not st.isCreatingDocument && not st.isImportingDocument ->
                        case buildConflictRecoveryRequest env.messages.conflictTitleSuffix conflict of
                            Left vErr ->
                                modify (\ s -> s { lastError = Just (formatValidationError env.messages vErr) })
                            Right createReq -> do
                                let fromTrash :: Bool
                                    fromTrash = st.filterState.status == StatusTrashed
                                modify $ \ s -> s
                                    { isCreatingDocument           = True
                                    , pendingListReloadAfterCreate = fromTrash
                                    , lastError                    = Nothing
                                    , statusNotice                 = Nothing
                                    }
                                withAuthedApi (\ api -> ConflictRecoveredAsNew st.authSessionSeq docId <$> createDocument api session.csrfToken createReq)
                _ -> pure ()
        NavLogout ->
            executeLogout
        NavPopStateRoute targetRoute -> do
            modify (\ s -> s { pendingDeepLinkDocId = Nothing })
            case targetRoute of
                RouteHome -> do
                    flushSelectedCursorPosition
                    modify $ \ s -> (clearSelectedDocumentState s)
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , openingHistoryMode  = Nothing
                        , openingFromDeepLink = False
                        , mobilePane          = PaneList
                        }
                    resetEditorForDocumentLeave
                    syncBrowserUrl HistoryReplace RouteHome
                RouteDocument docId ->
                    openDocumentWithMode (Just HistoryReplace) True docId

    syncLocalDraftForCurrentState :: Effect () () ClientState ClientAction
    syncLocalDraftForCurrentState = syncLocalDraftWith False

    -- | タイトル・形式・フォルダ・タグ等のメタデータ入力時は、5 MiB 本文の毎打鍵 JSON 化を避けて
    -- 軽量メタデータパッチ ('scheduleSaveDraftMeta') のみを JS ドラフトブリッジへ送る。
    syncLocalDraftMetaForCurrentState :: Effect () () ClientState ClientAction
    syncLocalDraftMetaForCurrentState = syncLocalDraftWith True

    syncLocalDraftWith :: Bool -> Effect () () ClientState ClientAction
    syncLocalDraftWith isMetaOnly = do
        st <- get
        case (currentUserId st, st.selectedDocument) of
            (Just uid, Just doc) | not (isTrashed doc) ->
                if st.draftBodyDirty || st.draftMetaDirty
                    then do
                        let provisional :: StoredDraft
                            provisional = toStoredDraft uid doc st.draft doc.updatedAt
                        modify $ \ s -> s
                            { storedDrafts     = Map.insert doc.id provisional s.storedDrafts
                            , draftSyncState   = DraftSyncPending
                            , staleDraftPrompt = Nothing
                            }
                        io_ $ do
                            now <- env.getCurrentUtcTime
                            let sd = toStoredDraft uid doc st.draft now
                            if isMetaOnly
                                then env.draftStorage.scheduleSaveDraftMeta sd
                                else env.draftStorage.scheduleSaveDraft sd
                    else do
                        modify $ \ s -> s
                            { storedDrafts       = Map.delete doc.id s.storedDrafts
                            , draftSyncState     = DraftSyncIdle
                            , restoredDraftDocId = Nothing
                            }
                        io_ (env.draftStorage.deleteStoredDraft uid doc.id)
            _ -> pure ()

    triggerSaveCurrentDocument :: Effect () () ClientState ClientAction
    triggerSaveCurrentDocument = do
        st <- get
        case (currentUserProfile st, st.selectedDocument) of
            (Just _, Just doc)
                | not (isTrashed doc)
                    && ( isCurrentDocumentDirty st
                            || isDraftDirty doc st.draft
                            || ( st.networkStatus == NetworkOnline
                                    && isJust (currentAuthSession st)
                                    && (isLocalDocumentId doc.id || Map.member doc.id st.pendingSaves)
                               )
                       )
                    && isNothing st.savingDocument
                    && isNothing st.restoringRevisionDoc
                    && isNothing st.conflictMerge
                    && st.syncingDocId /= Just doc.id ->
                    case validateEditorDraft st.draft of
                        Left vErr ->
                            modify (\ s -> s { pendingNavAfterSave = Nothing, lastError = Just (formatValidationError env.messages vErr) })
                        Right updateReq ->
                            case currentAuthSession st of
                                Just session | st.networkStatus == NetworkOnline -> do
                                    let isLocalNew :: Bool
                                        isLocalNew =
                                            isLocalDocumentId doc.id
                                                || maybe False (.isLocalCreate) (Map.lookup doc.id st.pendingSaves)
                                    modify $ \ s -> s
                                        { savingDocument     = Just (doc.id, st.draft)
                                        , savingBaseDocument = Just doc
                                        , lastError          = Nothing
                                        , statusNotice       = Nothing
                                        }
                                    if isLocalNew
                                        then
                                            let createReq :: CreateDocumentRequest
                                                createReq = CreateDocumentRequest
                                                    { title    = updateReq.title
                                                    , body     = updateReq.body
                                                    , format   = updateReq.format
                                                    , folder   = updateReq.folder
                                                    , tags     = updateReq.tags
                                                    , isPinned = doc.isPinned
                                                    }
                                            in  withAuthedApi (\ api -> DocumentSaved st.authSessionSeq doc.id <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText doc.id)) createReq)
                                        else
                                            let expectedRev :: RevisionNumber
                                                expectedRev = case Map.lookup doc.id st.pendingSaves of
                                                    Just prev -> prev.baseRevision
                                                    Nothing   -> doc.revision

                                                expectedUpdatedAt :: Maybe UTCTime
                                                expectedUpdatedAt = case Map.lookup doc.id st.pendingSaves of
                                                    Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                                    Nothing   -> Just doc.updatedAt

                                                reqWithRev :: UpdateDocumentRequest
                                                reqWithRev = UpdateDocumentRequest
                                                    { title         = updateReq.title
                                                    , body          = updateReq.body
                                                    , format        = updateReq.format
                                                    , folder        = updateReq.folder
                                                    , tags          = updateReq.tags
                                                    , isPinned      = Map.lookup doc.id st.pendingSaves >>= (.isPinned)
                                                    , baseRevision  = Just expectedRev
                                                    , baseUpdatedAt = expectedUpdatedAt
                                                    }
                                            in  withAuthedApi (\ api -> DocumentSaved st.authSessionSeq doc.id <$> updateDocument api session.csrfToken doc.id reqWithRev)
                                _ -> queueOfflineDraftSave doc.id (Just doc) st.draft
            _ -> modify (\ s -> s { pendingNavAfterSave = Nothing })

    cacheDocumentLocally :: Document -> Effect () () ClientState ClientAction
    cacheDocumentLocally doc = do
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
                CachedDocWriteChecked st.authSessionSeq <$> env.offlineStore.putCachedDocument CachedDocument
                    { ownerId  = provisional.ownerId
                    , document = provisional.document
                    , cachedAt = now
                    }

    markConflictInTrash :: DocumentId -> SyncConflict -> Effect () () ClientState ClientAction
    markConflictInTrash docId conflict = do
        st <- get
        let updatedConflict :: SyncConflict
            updatedConflict = conflict
                { kind   = ConflictInTrash
                , reason = env.messages.errSyncInTrashReason
                }
        modify $ \ s -> s
            { conflictMerge = case s.conflictMerge of
                Just (MergeLoading _ mid) | mid == docId      -> Nothing
                Just (MergeReady ms)      | ms.docId == docId -> Nothing
                other                                         -> other
            , syncConflicts        = Map.insert docId updatedConflict s.syncConflicts
            , pendingOfflineWrites = s.pendingOfflineWrites + 1
            , lastError            = Just env.messages.errSyncInTrashReason
            }
        io $ do
            eWrite <- env.offlineStore.putSyncConflict updatedConflict
            when (isRight eWrite) $
                for_ (currentUserId st) (env.offlineStore.broadcastTabEvent . TabPendingUpdated)
            pure (OfflineWriteChecked st.authSessionSeq (Just docId) eWrite)

    applyConflictToEditor :: Document -> SyncConflict -> Effect () () ClientState ClientAction
    applyConflictToEditor baseDoc conflict = do
        let localDraft :: EditorDraft
            localDraft = draftFromPendingSave conflict.localSave
        modify $ \ s -> syncAllDirtyFlags s
            { openingDocumentId    = Nothing
            , autoOpeningDraftId   = Nothing
            , openingHistoryMode   = Nothing
            , openingFromDeepLink  = False
            , pendingDeepLinkDocId = Nothing
            , selectedDocument     = Just baseDoc
            , draft                = localDraft
            , restoredDraftDocId   = Nothing
            , staleDraftPrompt     = Nothing
            , editorSyncVersion    = s.editorSyncVersion + 1
            , editorStats          = computeTextStats (toText localDraft.body)
            , editorViewMode       = normalizeViewMode localDraft.format s.editorViewMode
            , canUndo              = False
            , canRedo              = False
            , revisionHistory      = resetRevisionHistory s.revisionHistory
            , extensionsPanelOpen  = False
            , commandPaletteOpen   = False
            , commandPaletteQuery  = ""
            , exportModalOpen      = False
            , diffBeforeSave       = closeDiffBeforeSaveState s.diffBeforeSave
            , mobilePane           = PaneEditor
            , lastError            = Nothing
            }
        syncBrowserUrl HistoryPush (RouteDocument baseDoc.id)
        syncEditorFromCurrentState True
        syncLocalDraftForCurrentState

    resolveDocumentForOfflineOp :: DocumentId -> Maybe Document -> ClientState -> Maybe Document
    resolveDocumentForOfflineOp docId mFallbackDoc st =
        case st.selectedDocument of
            Just selDoc | selDoc.id == docId -> Just selDoc
            _ -> case fmap (.document) (Map.lookup docId st.cachedDocuments) of
                Just cachedDoc -> Just cachedDoc
                Nothing        -> case mFallbackDoc of
                    Just fbDoc | fbDoc.id == docId -> Just fbDoc
                    _                              -> Nothing

    queueOfflineDraftSave :: DocumentId -> Maybe Document -> EditorDraft -> Effect () () ClientState ClientAction
    queueOfflineDraftSave docId mFallbackDoc targetDraft = do
        st <- get
        case (currentUserId st, resolveDocumentForOfflineOp docId mFallbackDoc st) of
            (Just uid, Just doc) ->
                case validateEditorDraft targetDraft of
                    Left vErr ->
                        modify (\ s -> s { pendingNavAfterSave = Nothing, lastError = Just (formatValidationError env.messages vErr) })
                    Right validReq -> do
                        let baseRev :: RevisionNumber
                            baseRev = case Map.lookup doc.id st.pendingSaves of
                                Just prev -> prev.baseRevision
                                Nothing   -> doc.revision

                            baseUpdAt :: Maybe UTCTime
                            baseUpdAt = case Map.lookup doc.id st.pendingSaves of
                                Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                Nothing   -> Just doc.updatedAt

                            baseMeta :: Maybe BaseMetadataSnapshot
                            baseMeta = mergeBaseMetadata
                                (Map.lookup doc.id st.pendingSaves >>= (.baseMetadata))
                                (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

                            pendingItem :: PendingSyncSave
                            pendingItem = PendingSyncSave
                                { docId         = doc.id
                                , ownerId       = uid
                                , title         = validReq.title
                                , body          = validReq.body
                                , format        = validReq.format
                                , folder        = validReq.folder
                                , tags          = validReq.tags
                                , isPinned      = Map.lookup doc.id st.pendingSaves >>= (.isPinned)
                                , baseRevision  = baseRev
                                , baseUpdatedAt = baseUpdAt
                                , baseMetadata  = baseMeta
                                , isLocalCreate =
                                    isLocalDocumentId doc.id
                                        || maybe False (.isLocalCreate) (Map.lookup doc.id st.pendingSaves)
                                , queuedAt      = doc.updatedAt
                                }

                            -- ローカル表示とオフラインキャッシュを更新しつつ、サーバ確定リビジョン番号は維持する
                            localDoc :: Document
                            localDoc = Document
                                { id        = doc.id
                                , title     = validReq.title
                                , body      = validReq.body
                                , format    = validReq.format
                                , folder    = validReq.folder
                                , tags      = validReq.tags
                                , isPinned  = doc.isPinned
                                , revision  = doc.revision
                                , createdAt = doc.createdAt
                                , updatedAt = doc.updatedAt
                                , deletedAt = doc.deletedAt
                                }

                            isSameSelected :: Bool
                            isSameSelected = fmap (.id) st.selectedDocument == Just doc.id

                            mergedDraft :: EditorDraft
                            mergedDraft =
                                if isSameSelected
                                    then mergeDraftAfterSave targetDraft (draftFromDocument localDoc) st.draft
                                    else st.draft

                            stillDirty :: Bool
                            stillDirty = isSameSelected && isDraftDirty localDoc mergedDraft

                            summary :: DocumentSummary
                            summary = toDocumentSummary localDoc

                            nextSummaries :: [DocumentSummary]
                            nextSummaries = case st.filterState.status of
                                StatusTrashed -> st.documentSummaries
                                _             ->
                                    if any (\ item -> item.id == doc.id) st.documentSummaries
                                        then sortDocumentSummaries st.filterState.sortOrder
                                            (summary : filter (\ item -> item.id /= doc.id) st.documentSummaries)
                                        else st.documentSummaries

                            nextCached :: CachedDocument
                            nextCached = CachedDocument
                                { ownerId  = uid
                                , document = localDoc
                                , cachedAt = doc.updatedAt
                                }

                            nextQueue :: Map DocumentId PendingSyncSave
                            nextQueue = enqueuePendingSave pendingItem st.pendingSaves
                        let prevPending :: Maybe PendingSyncSave
                            prevPending = Map.lookup doc.id st.pendingSaves
                        modify $ \ s ->
                            let withCache :: ClientState
                                withCache = insertCachedDocWithLru nextCached $ (if isSameSelected then syncDirtyFlagsKeepPending else id) s
                                    { selectedDocument     = if isSameSelected then Just localDoc else s.selectedDocument
                                    , draft                = mergedDraft
                                    , documentSummaries    = nextSummaries
                                    , pendingSaves         = nextQueue
                                    , pendingOfflineWrites = s.pendingOfflineWrites + 1
                                    , pendingSaveRollbacks = Map.insertWith (\ _ old -> old) doc.id (doc, prevPending) s.pendingSaveRollbacks
                                    , syncSkippedDocIds    = Set.delete doc.id s.syncSkippedDocIds
                                    , storedDrafts         = if stillDirty then s.storedDrafts else Map.delete doc.id s.storedDrafts
                                    , draftSyncState       = if not isSameSelected then s.draftSyncState else if stillDirty then DraftSyncPending else DraftSyncIdle
                                    , restoredDraftDocId   = if not isSameSelected || stillDirty then s.restoredDraftDocId else Nothing
                                    , staleDraftPrompt     = if isSameSelected then Nothing else s.staleDraftPrompt
                                    , diffBeforeSave       = if isSameSelected then closeDiffBeforeSaveState s.diffBeforeSave else s.diffBeforeSave
                                    , lastError            = Nothing
                                    }
                                    & setAutoDismissNotice env.messages.noticeSavedOffline
                                cachedFolderRes :: FolderListResponse
                                cachedFolderRes = collectFolderListFromSummaries uid withCache.filterState.status withCache.cachedDocSummaries
                            in  if withCache.isServingOfflineCache || withCache.networkStatus == NetworkOffline || isNothing (currentAuthSession withCache)
                                    then withCache
                                        { availableFolders     = cachedFolderRes.folders
                                        , folderCountsResponse = cachedFolderRes
                                        }
                                    else withCache
                        io $ do
                            now <- env.getCurrentUtcTime
                            let storedPending :: PendingSyncSave
                                storedPending = pendingItem { queuedAt = now }
                            eWrite <- env.offlineStore.putPendingSave storedPending
                            eCache <- env.offlineStore.putCachedDocument CachedDocument
                                { ownerId  = nextCached.ownerId
                                , document = nextCached.document
                                , cachedAt = now
                                }
                            when (isRight eWrite && not stillDirty) (env.draftStorage.deleteStoredDraft uid doc.id)
                            when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated uid))
                            pure (PendingSavePersisted st.authSessionSeq doc.id now eWrite eCache)
                        when stillDirty syncLocalDraftForCurrentState
            _ -> modify (\ s -> s { pendingNavAfterSave = Nothing })

    stashSaveConflictFromDraft :: DocumentId -> Maybe Document -> EditorDraft -> ConflictKind -> Text -> Effect () () ClientState ClientAction
    stashSaveConflictFromDraft docId mFallbackDoc targetDraft conflictKind reasonText = do
        st <- get
        case (currentUserId st, resolveDocumentForOfflineOp docId mFallbackDoc st) of
            (Just uid, Just doc) ->
                case validateEditorDraft targetDraft of
                    Left _ -> pure ()
                    Right validReq -> do
                        let baseRev :: RevisionNumber
                            baseRev = case Map.lookup doc.id st.pendingSaves of
                                Just prev -> prev.baseRevision
                                Nothing   -> doc.revision

                            baseUpdAt :: Maybe UTCTime
                            baseUpdAt = case Map.lookup doc.id st.pendingSaves of
                                Just prev -> prev.baseUpdatedAt <|> Just doc.updatedAt
                                Nothing   -> Just doc.updatedAt

                            baseMeta :: Maybe BaseMetadataSnapshot
                            baseMeta = mergeBaseMetadata
                                (Map.lookup doc.id st.pendingSaves >>= (.baseMetadata))
                                (Just (BaseMetadataSnapshot doc.folder doc.tags (Just doc.isPinned)))

                            localItem :: PendingSyncSave
                            localItem = PendingSyncSave
                                { docId         = doc.id
                                , ownerId       = uid
                                , title         = validReq.title
                                , body          = validReq.body
                                , format        = validReq.format
                                , folder        = validReq.folder
                                , tags          = validReq.tags
                                , isPinned      = Map.lookup doc.id st.pendingSaves >>= (.isPinned)
                                , baseRevision  = baseRev
                                , baseUpdatedAt = baseUpdAt
                                , baseMetadata  = baseMeta
                                , isLocalCreate = False
                                , queuedAt      = doc.updatedAt
                                }

                            conflict :: SyncConflict
                            conflict = SyncConflict
                                { docId      = doc.id
                                , ownerId    = uid
                                , localSave  = localItem
                                , detectedAt = doc.updatedAt
                                , reason     = reasonText
                                , kind       = conflictKind
                                }
                        modify $ \ s -> s
                            { pendingSaves           = Map.delete doc.id s.pendingSaves
                            , syncConflicts          = Map.insert doc.id conflict s.syncConflicts
                            , conflictWriteRollbacks = Map.insertWith (\ _ old -> old) doc.id (Map.lookup doc.id s.pendingSaves, Map.lookup doc.id s.syncConflicts) s.conflictWriteRollbacks
                            , pendingOfflineWrites   = s.pendingOfflineWrites + 1
                            , lastError              = Nothing
                            }
                        io $ do
                            now <- env.getCurrentUtcTime
                            eWrite <- env.offlineStore.putSyncConflict conflict { detectedAt = now }
                            when (isRight eWrite) $ do
                                env.offlineStore.deletePendingSave uid doc.id
                                env.offlineStore.broadcastTabEvent (TabPendingUpdated uid)
                            pure (SyncConflictPersisted st.authSessionSeq doc.id eWrite)
            _ -> pure ()

    runOfflineLocalImport ::
           UserId
        -> Int
        -> Bool
        -> Maybe FolderPath
        -> TagSet
        -> [ImportedFile]
        -> [Text]
        -> Effect () () ClientState ClientAction
    runOfflineLocalImport uid seqNo fromTrash targetFolder targetTags importedFiles readErrors = do
        st <- get
        let startSeq :: Int
            startSeq = st.localDocSeq

            fileCount :: Int
            fileCount = length importedFiles
        modify $ \ s -> s
            { isImportingDocument          = True
            , pendingListReloadAfterImport = fromTrash
            , localDocSeq                  = startSeq + fileCount
            , lastError                    = Nothing
            , statusNotice                 = Nothing
            }
        io $ do
            now <- env.getCurrentUtcTime
            let stepFile ::
                       (Int, [(Document, PendingSyncSave, CachedDocument)], Int, Maybe Text)
                    -> ImportedFile
                    -> (Int, [(Document, PendingSyncSave, CachedDocument)], Int, Maybe Text)
                stepFile (seqIdx, accDocs, accFail, accErr) imported =
                    case prepareImportedDocumentRequest imported targetFolder targetTags of
                        Left importErr ->
                            let msg :: Text
                                msg = formatFileImportError env.messages importErr
                            in  (seqIdx + 1, accDocs, accFail + 1, accErr <|> Just msg)
                        Right createReq ->
                            case mkLocalDocumentId now seqIdx of
                                Left _ ->
                                    (seqIdx + 1, accDocs, accFail + 1, accErr <|> Just env.messages.errImportFailedPrefix)
                                Right localId ->
                                    let localDoc :: Document
                                        localDoc = Document
                                            { id        = localId
                                            , title     = createReq.title
                                            , body      = createReq.body
                                            , format    = createReq.format
                                            , folder    = createReq.folder
                                            , tags      = createReq.tags
                                            , isPinned  = False
                                            , revision  = initialRevisionNumber
                                            , createdAt = now
                                            , updatedAt = now
                                            , deletedAt = Nothing
                                            }

                                        pendingItem :: PendingSyncSave
                                        pendingItem = PendingSyncSave
                                            { docId         = localId
                                            , ownerId       = uid
                                            , title         = createReq.title
                                            , body          = createReq.body
                                            , format        = createReq.format
                                            , folder        = createReq.folder
                                            , tags          = createReq.tags
                                            , isPinned      = Nothing
                                            , baseRevision  = initialRevisionNumber
                                            , baseUpdatedAt = Just now
                                            , baseMetadata  = Just (BaseMetadataSnapshot createReq.folder createReq.tags (Just False))
                                            , isLocalCreate = True
                                            , queuedAt      = now
                                            }

                                        cachedRec :: CachedDocument
                                        cachedRec = CachedDocument
                                            { ownerId  = uid
                                            , document = localDoc
                                            , cachedAt = now
                                            }
                                    in  (seqIdx + 1, (localDoc, pendingItem, cachedRec) : accDocs, accFail, accErr)

                initReadErr :: Maybe Text
                initReadErr = case readErrors of
                    (e : _) -> Just e
                    []      -> Nothing

                (_, createdTuplesRev, totalFails, mFirstErr) =
                    foldl' stepFile (startSeq + 1, [], length readErrors, initReadErr) importedFiles
            pure (OfflineImportCreated seqNo (reverse createdTuplesRev) totalFails mFirstErr)

    draftFromPendingSave :: PendingSyncSave -> EditorDraft
    draftFromPendingSave ps = EditorDraft
        { titleInput  = toText ps.title
        , body        = ps.body
        , format      = ps.format
        , folderInput = maybe "" toText ps.folder
        , tagsInput   = formatTagsInput ps.tags
        }

    releaseSyncLockIfHeld :: Effect () () ClientState ClientAction
    releaseSyncLockIfHeld = do
        st <- get
        when (st.syncLockHeld || st.syncLockRequesting) $ do
            modify (\ s -> s { syncLockHeld = False, syncLockRequesting = False })
            io_ $ do
                env.offlineStore.releaseSyncLock
                for_ (currentUserId st) (env.offlineStore.broadcastTabEvent . TabSyncLockReleased)

    triggerSyncNext :: Effect () () ClientState ClientAction
    triggerSyncNext = do
        st <- get
        case st.authState of
            AuthAuthenticated session
                | st.networkStatus == NetworkOnline
                    && not st.offlineStoreLoading
                    && not st.draftsLoading
                    && not st.cursorPositionsLoading
                    && isNothing st.syncingDocId
                    && isNothing st.savingDocument ->
                    case nextPendingSyncSaveExcluding st.syncSkippedDocIds st.pendingSaves of
                        Nothing -> releaseSyncLockIfHeld
                        Just _
                            | st.syncLockHeld -> executeSyncNextItem
                            | not st.syncLockRequesting -> do
                                modify (\ s -> s { syncLockRequesting = True })
                                io (SyncLockAcquired st.authSessionSeq <$> env.offlineStore.acquireSyncLock session.user.id)
                            | otherwise -> pure ()
            AuthOfflineCached{}
                | st.networkStatus == NetworkOnline ->
                    triggerRevalidateOfflineAuth False
            _ -> releaseSyncLockIfHeld

    executeSyncNextItem :: Effect () () ClientState ClientAction
    executeSyncNextItem = do
        st <- get
        case st.authState of
            AuthAuthenticated session
                | st.networkStatus == NetworkOnline
                    && not st.offlineStoreLoading
                    && not st.draftsLoading
                    && not st.cursorPositionsLoading
                    && isNothing st.syncingDocId
                    && isNothing st.savingDocument ->
                    case nextPendingSyncSaveExcluding st.syncSkippedDocIds st.pendingSaves of
                        Nothing -> releaseSyncLockIfHeld
                        Just item -> do
                            modify $ \ s -> s
                                { syncingDocId = Just item.docId
                                , syncingItem  = Just item
                                }
                            if item.isLocalCreate || isLocalDocumentId item.docId
                                then withAuthedApi (\ api -> SyncItemCompleted st.authSessionSeq item.docId <$> createDocumentWithIdempotencyKey api session.csrfToken (Just (toText item.docId)) (buildSyncCreateRequest item))
                                else withAuthedApi (\ api -> SyncItemCompleted st.authSessionSeq item.docId <$> updateDocument api session.csrfToken item.docId (buildSyncUpdateRequest item))
            _ -> releaseSyncLockIfHeld

    startBulkExportBodyFetch :: Int -> Int -> [DocumentSummary] -> Effect () () ClientState ClientAction
    startBulkExportBodyFetch seqNo exportSeq summaries = do
        st <- get
        let deduped :: [DocumentSummary]
            deduped = go Set.empty summaries
              where
                go :: Set DocumentId -> [DocumentSummary] -> [DocumentSummary]
                go _ [] = []
                go seen (x : xs)
                    | Set.member x.id seen = go seen xs
                    | otherwise            = x : go (Set.insert x.id seen) xs

            seenServerIds :: Set DocumentId
            seenServerIds = Set.fromList (map (.id) deduped)

            localOnlyPending :: [PendingSyncSave]
            localOnlyPending = case currentUserId st of
                Nothing  -> []
                Just uid ->
                    [ ps
                    | ps <- Map.elems st.pendingSaves
                    , ps.ownerId == uid
                    , not (Set.member ps.docId seenServerIds)
                    ]

            totalCnt :: Int
            totalCnt = length deduped + length localOnlyPending
        if totalCnt == 0
            then io (pure (BulkExportFinished seqNo (Right (Right 0))))
            else do
                modify (\ s -> s { bulkExportProgress = Just (0, totalCnt) })
                io $ do
                    now <- env.getCurrentUtcTime
                    eHandle <- env.fileTransfer.beginBulkExport now
                    pure (BulkExportStreamStarted seqNo exportSeq deduped localOnlyPending eHandle)

    stepBulkExportBodyFetch ::
           Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> [DocumentSummary]
        -> [PendingSyncSave]
        -> Effect () () ClientState ClientAction
    stepBulkExportBodyFetch seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending = do
        st <- get
        when (st.isBulkExporting && st.bulkExportSeq == exportSeq) $
            case remaining of
                [] -> do
                    modify (\ s -> s { bulkExportProgress = Just (totalCnt, totalCnt) })
                    io $ do
                        eRest <- appendPendingDocs handle localOnlyPending
                        case eRest of
                            Left err -> do
                                env.fileTransfer.abortBulkExport handle
                                pure (BulkExportFinished seqNo (Right (Left err)))
                            Right () -> do
                                eFinish <- env.fileTransfer.finishBulkExport handle totalCnt
                                pure $ BulkExportFinished seqNo $ Right $ case eFinish of
                                    Left err -> Left err
                                    Right () -> Right totalCnt
                (summary : rest) -> do
                    modify (\ s -> s { bulkExportProgress = Just (doneCnt, totalCnt) })
                    let uidMay :: Maybe UserId
                        uidMay = currentUserId st

                        mPending :: Maybe PendingSyncSave
                        mPending = uidMay >>= \ uid -> findOwnedPendingSave uid summary.id st.pendingSaves
                    case Map.lookup summary.id st.cachedDocuments of
                        Just cd
                            | cd.document.revision == summary.revision
                                && cd.document.updatedAt == summary.updatedAt
                                && cd.document.deletedAt == summary.deletedAt ->
                                let effectiveDoc :: Document
                                    effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending
                                in  io (BulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt rest localOnlyPending <$> env.fileTransfer.appendBulkExportDoc handle effectiveDoc)
                        _ ->
                            withAuthedApi (\ api -> BulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending <$> getDocument api summary.id)
      where
        appendPendingDocs :: Int -> [PendingSyncSave] -> IO (Either Text ())
        appendPendingDocs _ [] = pure (Right ())
        appendPendingDocs h (ps : pss) = do
            eRes <- env.fileTransfer.appendBulkExportDoc h (pendingSaveToDocument ps)
            case eRes of
                Left err -> pure (Left err)
                Right () -> appendPendingDocs h pss

    stepOfflineBulkExport ::
           Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> [DocumentId]
        -> [PendingSyncSave]
        -> Effect () () ClientState ClientAction
    stepOfflineBulkExport seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending = do
        st <- get
        when (st.isBulkExporting && st.bulkExportSeq == exportSeq) $
            case remaining of
                [] -> do
                    modify (\ s -> s { bulkExportProgress = Just (totalCnt, totalCnt) })
                    io $ do
                        eRest <- appendPendingDocs handle localOnlyPending
                        case eRest of
                            Left err -> do
                                env.fileTransfer.abortBulkExport handle
                                pure (BulkExportFinished seqNo (Right (Left err)))
                            Right () -> do
                                eFinish <- env.fileTransfer.finishBulkExport handle totalCnt
                                pure $ BulkExportFinished seqNo $ Right $ case eFinish of
                                    Left err -> Left err
                                    Right () -> Right totalCnt
                (targetId : rest) -> do
                    modify (\ s -> s { bulkExportProgress = Just (doneCnt, totalCnt) })
                    let uidMay :: Maybe UserId
                        uidMay = currentUserId st

                        mPending :: Maybe PendingSyncSave
                        mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves
                    case (uidMay, Map.lookup targetId st.cachedDocuments) of
                        (Just uid, Just cd) | cd.ownerId == uid && not (isTrashed cd.document) ->
                            let effectiveDoc :: Document
                                effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending
                            in  io (OfflineBulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt rest localOnlyPending <$> env.fileTransfer.appendBulkExportDoc handle effectiveDoc)
                        (Just uid, _) ->
                            io (OfflineBulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt targetId rest localOnlyPending <$> env.offlineStore.getCachedDocument uid targetId)
                        (Nothing, _) ->
                            io_ (env.fileTransfer.abortBulkExport handle)
      where
        appendPendingDocs :: Int -> [PendingSyncSave] -> IO (Either Text ())
        appendPendingDocs _ [] = pure (Right ())
        appendPendingDocs h (ps : pss) = do
            eRes <- env.fileTransfer.appendBulkExportDoc h (pendingSaveToDocument ps)
            case eRes of
                Left err -> pure (Left err)
                Right () -> appendPendingDocs h pss

    buildZipListQuery :: ZipExportScope -> FilterState -> ListOffset -> DocumentListQuery
    buildZipListQuery ZipScopeAllActive _ off = defaultDocumentListQuery
        { status = StatusActive
        , limit  = fromRight defaultListLimitValue (mkListLimit 100)
        , offset = off
        }
    buildZipListQuery ZipScopeCurrentFilter flt off =
        let baseQuery :: DocumentListQuery
            baseQuery = case buildListQueryFromFilter (setFilterStatus StatusActive flt) of
                Right q -> q
                Left _  -> defaultDocumentListQuery
        in  baseQuery
                { status = StatusActive
                , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                , offset = off
                }

    filterPendingSavesForZipScope :: UserId -> ZipExportScope -> FilterState -> [PendingSyncSave] -> [PendingSyncSave]
    filterPendingSavesForZipScope _ ZipScopeAllActive _ pss = pss
    filterPendingSavesForZipScope uid ZipScopeCurrentFilter flt pss =
        let folderFlt :: FolderFilter
            folderFlt = filterStateToFolderFilter flt

            matchedIds :: Set DocumentId
            matchedIds = Set.fromList $ map (.id) $ filterCachedDocumentsWithFilter
                uid
                StatusActive
                flt.searchInput
                flt.selectedTag
                folderFlt
                flt.sortOrder
                [ CachedDocument uid (pendingSaveToDocument ps) ps.queuedAt | ps <- pss ]
        in  filter (\ ps -> Set.member ps.docId matchedIds) pss

    selectOfflineZipTargets ::
           UserId
        -> ZipExportScope
        -> Maybe (Set DocumentId)
        -> ClientState
        -> [CachedDocumentSummary]
        -> ([DocumentId], [PendingSyncSave], [Maybe FolderPath])
    selectOfflineZipTargets uid effectiveScope mBodyMatchIds st storedSummaries =
        let memActive :: Map DocumentId Document
            memActive = Map.fromList
                [ (cd.document.id, effectiveDoc)
                | cd <- Map.elems st.cachedDocuments
                , cd.ownerId == uid
                , not (isTrashed cd.document)
                , let effectiveDoc = case findOwnedPendingSave uid cd.document.id st.pendingSaves of
                          Just ps -> overlayPendingSaveOnDocument ps cd.document
                          Nothing -> cd.document
                ]

            storedActive :: Map DocumentId DocumentSummary
            storedActive = Map.fromList
                [ (cs.summary.id, effectiveSummary)
                | cs <- storedSummaries
                , cs.ownerId == uid
                , not (isSummaryTrashed cs.summary)
                , let effectiveSummary = case findOwnedPendingSave uid cs.summary.id st.pendingSaves of
                          Just ps ->
                              DocumentSummary
                                  { id        = cs.summary.id
                                  , title     = ps.title
                                  , format    = ps.format
                                  , folder    = ps.folder
                                  , tags      = ps.tags
                                  , isPinned  = fromMaybe cs.summary.isPinned ps.isPinned
                                  , revision  = cs.summary.revision
                                  , createdAt = cs.summary.createdAt
                                  , updatedAt = ps.queuedAt
                                  , deletedAt = cs.summary.deletedAt
                                  }
                          Nothing -> cs.summary
                ]

            allCachedIdSet :: Set DocumentId
            allCachedIdSet = Set.union (Map.keysSet memActive) (Map.keysSet storedActive)

            rawLocalOnly :: [PendingSyncSave]
            rawLocalOnly =
                [ ps
                | ps <- Map.elems st.pendingSaves
                , ps.ownerId == uid
                , not (Set.member ps.docId allCachedIdSet)
                ]

            (selectedCachedIds, selectedLocalOnly) = case effectiveScope of
                ZipScopeAllActive ->
                    (Set.toList allCachedIdSet, rawLocalOnly)
                ZipScopeCurrentFilter ->
                    let folderFlt :: FolderFilter
                        folderFlt = filterStateToFolderFilter st.filterState

                        memMatched :: [DocumentSummary]
                        memMatched = filterCachedDocumentsWithFilter
                            uid
                            StatusActive
                            st.filterState.searchInput
                            st.filterState.selectedTag
                            folderFlt
                            st.filterState.sortOrder
                            [ CachedDocument uid doc doc.updatedAt | doc <- Map.elems memActive ]

                        summaryOnly :: [CachedDocumentSummary]
                        summaryOnly =
                            [ CachedDocumentSummary uid sm sm.updatedAt
                            | (did, sm) <- Map.toList storedActive
                            , not (Map.member did memActive)
                            ]

                        metaMatched :: [DocumentSummary]
                        metaMatched = filterCachedSummariesWithFilter
                            uid
                            StatusActive
                            st.filterState.searchInput
                            st.filterState.selectedTag
                            folderFlt
                            st.filterState.sortOrder
                            summaryOnly

                        -- IndexedDB 本文検索で一致したサマリもフォルダ・タグ条件を満たす限り対象へ含める
                        bodyOnlyMatched :: [DocumentSummary]
                        bodyOnlyMatched = case mBodyMatchIds of
                            Nothing -> []
                            Just bodyIdSet ->
                                let bodySummaries :: [CachedDocumentSummary]
                                    bodySummaries =
                                        [ cs
                                        | cs <- summaryOnly
                                        , Set.member cs.summary.id bodyIdSet
                                        ]
                                in  filterCachedSummariesWithFilter
                                        uid
                                        StatusActive
                                        ""
                                        st.filterState.selectedTag
                                        folderFlt
                                        st.filterState.sortOrder
                                        bodySummaries

                        matchedCachedIdSet :: Set DocumentId
                        matchedCachedIdSet = Set.fromList (map (.id) (memMatched <> metaMatched <> bodyOnlyMatched))
                    in  (Set.toList matchedCachedIdSet, filterPendingSavesForZipScope uid ZipScopeCurrentFilter st.filterState rawLocalOnly)

            cachedFolders :: [Maybe FolderPath]
            cachedFolders =
                [ case Map.lookup did memActive of
                    Just d  -> d.folder
                    Nothing -> Map.lookup did storedActive >>= (.folder)
                | did <- selectedCachedIds
                ]

            localFolders :: [Maybe FolderPath]
            localFolders = map (.folder) selectedLocalOnly
        in  (selectedCachedIds, selectedLocalOnly, cachedFolders <> localFolders)

    startZipExportBodyFetch ::
           Int
        -> Int
        -> ZipExportScope
        -> [DocumentSummary]
        -> Effect () () ClientState ClientAction
    startZipExportBodyFetch seqNo zipSeq effectiveScope summaries = do
        st <- get
        let deduped :: [DocumentSummary]
            deduped = go Set.empty summaries
              where
                go :: Set DocumentId -> [DocumentSummary] -> [DocumentSummary]
                go _ [] = []
                go seen (x : xs)
                    | Set.member x.id seen = go seen xs
                    | otherwise            = x : go (Set.insert x.id seen) xs

            seenServerIds :: Set DocumentId
            seenServerIds = Set.fromList (map (.id) deduped)

            localOnlyPending :: [PendingSyncSave]
            localOnlyPending = case currentUserId st of
                Nothing  -> []
                Just uid ->
                    let rawLocal :: [PendingSyncSave]
                        rawLocal =
                            [ ps
                            | ps <- Map.elems st.pendingSaves
                            , ps.ownerId == uid
                            , not (Set.member ps.docId seenServerIds)
                            ]
                    in  filterPendingSavesForZipScope uid effectiveScope st.filterState rawLocal

            totalCnt :: Int
            totalCnt = length deduped + length localOnlyPending
        if totalCnt == 0
            then io (pure (ZipExportFinished seqNo zipSeq (Right (Right 0))))
            else do
                let effectiveSummaryFolders :: [Maybe FolderPath]
                    effectiveSummaryFolders =
                        [ case currentUserId st >>= \ uid -> findOwnedPendingSave uid sm.id st.pendingSaves of
                            Just ps -> ps.folder
                            Nothing -> sm.folder
                        | sm <- deduped
                        ]

                    usedSeed :: Set Text
                    usedSeed = collectZipDirectoryPaths (effectiveSummaryFolders <> map (.folder) localOnlyPending)
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (0, totalCnt) } })
                io $ do
                    now <- env.getCurrentUtcTime
                    eHandle <- env.fileTransfer.beginZipExport now
                    pure (ZipExportStreamStarted seqNo zipSeq deduped localOnlyPending usedSeed eHandle)

    stepZipExportBodyFetch ::
           Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> Set Text
        -> [DocumentSummary]
        -> [PendingSyncSave]
        -> Effect () () ClientState ClientAction
    stepZipExportBodyFetch seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending = do
        st <- get
        when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
            case remaining of
                [] -> do
                    modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (totalCnt, totalCnt) } })
                    io $ do
                        eRest <- appendPendingZipDocs handle usedPaths localOnlyPending
                        case eRest of
                            Left err -> do
                                env.fileTransfer.abortZipExport handle
                                pure (ZipExportFinished seqNo zipSeq (Right (Left err)))
                            Right () -> do
                                eFinish <- env.fileTransfer.finishZipExport handle
                                pure $ ZipExportFinished seqNo zipSeq $ Right $ case eFinish of
                                    Left err -> Left err
                                    Right () -> Right totalCnt
                (summary : rest) -> do
                    modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (doneCnt, totalCnt) } })
                    let uidMay :: Maybe UserId
                        uidMay = currentUserId st

                        mPending :: Maybe PendingSyncSave
                        mPending = uidMay >>= \ uid -> findOwnedPendingSave uid summary.id st.pendingSaves
                    case Map.lookup summary.id st.cachedDocuments of
                        Just cd
                            | Just cd.ownerId == uidMay
                                && cd.document.revision == summary.revision
                                && cd.document.updatedAt == summary.updatedAt
                                && cd.document.deletedAt == summary.deletedAt ->
                                let pinSyncedDoc :: Document
                                    pinSyncedDoc = Document
                                        { id        = cd.document.id
                                        , title     = cd.document.title
                                        , body      = cd.document.body
                                        , format    = cd.document.format
                                        , folder    = cd.document.folder
                                        , tags      = cd.document.tags
                                        , isPinned  = summary.isPinned
                                        , revision  = cd.document.revision
                                        , createdAt = cd.document.createdAt
                                        , updatedAt = cd.document.updatedAt
                                        , deletedAt = cd.document.deletedAt
                                        }

                                    effectiveDoc :: Document
                                    effectiveDoc = maybe pinSyncedDoc (`overlayPendingSaveOnDocument` pinSyncedDoc) mPending

                                    (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                                in  io (ZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                        _ ->
                            withAuthedApi (\ api -> ZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending <$> getDocument api summary.id)

    stepOfflineZipExport ::
           Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> Set Text
        -> [DocumentId]
        -> [PendingSyncSave]
        -> Effect () () ClientState ClientAction
    stepOfflineZipExport seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending = do
        st <- get
        when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
            case remaining of
                [] ->
                    if totalCnt == 0
                        then do
                            io_ (env.fileTransfer.abortZipExport handle)
                            io (pure (ZipExportFinished seqNo zipSeq (Right (Right 0))))
                        else do
                            modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (totalCnt, totalCnt) } })
                            io $ do
                                eRest <- appendPendingZipDocs handle usedPaths localOnlyPending
                                case eRest of
                                    Left err -> do
                                        env.fileTransfer.abortZipExport handle
                                        pure (ZipExportFinished seqNo zipSeq (Right (Left err)))
                                    Right () -> do
                                        eFinish <- env.fileTransfer.finishZipExport handle
                                        pure $ ZipExportFinished seqNo zipSeq $ Right $ case eFinish of
                                            Left err -> Left err
                                            Right () -> Right totalCnt
                (targetId : rest) -> do
                    modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (doneCnt, totalCnt) } })
                    let uidMay :: Maybe UserId
                        uidMay = currentUserId st

                        mPending :: Maybe PendingSyncSave
                        mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves
                    case (uidMay, Map.lookup targetId st.cachedDocuments) of
                        (Just uid, Just cd) | cd.ownerId == uid && not (isTrashed cd.document) ->
                            let effectiveDoc :: Document
                                effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending

                                (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                            in  io (OfflineZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                        (Just uid, _) ->
                            io (OfflineZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths targetId rest localOnlyPending <$> env.offlineStore.getCachedDocument uid targetId)
                        (Nothing, _) ->
                            io_ (env.fileTransfer.abortZipExport handle)

    appendPendingZipDocs :: Int -> Set Text -> [PendingSyncSave] -> IO (Either Text ())
    appendPendingZipDocs _ _ [] = pure (Right ())
    appendPendingZipDocs h used (ps : pss) = do
        let (entrySpec, nextUsed) = prepareZipEntry used (pendingSaveToDocument ps)
        eRes <- env.fileTransfer.appendZipExportEntry h entrySpec
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendPendingZipDocs h nextUsed pss

    applyPickedBackupFile :: Int -> ImportedFile -> Effect () () ClientState ClientAction
    applyPickedBackupFile seqNo imported =
        case parseBackupBundleJson imported.content of
            Left parseErr ->
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { selectedFileName   = Just imported.fileName
                        , parsedBundle       = Nothing
                        , parseError         = Just (formatBackupParseError env.messages.backupZipUi parseErr)
                        , existingSummaries  = Nothing
                        , isLoadingExisting  = False
                        , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
                        , restoreFirstError  = Nothing
                        , restoreReport      = Nothing
                        }
                    }
            Right bundle -> do
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { selectedFileName  = Just imported.fileName
                        , parsedBundle      = Just bundle
                        , parseError        = Nothing
                        , restoreFirstError = Nothing
                        , restoreReport     = Nothing
                        }
                    }
                refreshBackupRestoreExistingSummaries seqNo

    refreshBackupRestoreExistingSummaries :: Int -> Effect () () ClientState ClientAction
    refreshBackupRestoreExistingSummaries seqNo = do
        st <- get
        let nextExistingSeq :: Int
            nextExistingSeq = st.backupZip.restoreExistingSeq + 1
        modify $ \ s -> s
            { backupZip = s.backupZip
                { existingSummaries  = Nothing
                , isLoadingExisting  = True
                , restoreExistingSeq = nextExistingSeq
                }
            }
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline ->
                let firstQuery :: DocumentListQuery
                    firstQuery = defaultDocumentListQuery
                        { status = StatusActive
                        , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = defaultListOffsetValue
                        }
                in  withAuthedApi (\ api -> BackupRestoreExistingPageLoaded seqNo nextExistingSeq [] <$> listDocuments api firstQuery)
            _ ->
                io (BackupRestoreExistingOfflineLoaded seqNo nextExistingSeq <$> env.offlineStore.listCachedDocumentSummaries)

    formatBackupRestoreQuotaDetail :: ApiClientError -> Maybe Text
    formatBackupRestoreQuotaDetail (ClientApiError _ apiErr)
        | not (Txt.null (Txt.strip apiErr.message)) = Just apiErr.message
        | otherwise                                 = Nothing
    formatBackupRestoreQuotaDetail (ClientHttpError _ detail)
        | not (Txt.null (Txt.strip detail)) = Just detail
        | otherwise                         = Nothing
    formatBackupRestoreQuotaDetail _ = Nothing

    reconcileCancelledRestoreReport :: Int -> Int -> Maybe BackupRestoreReport -> Maybe BackupRestoreReport
    reconcileCancelledRestoreReport curRestoreSeq itemRestoreSeq mReport
        | curRestoreSeq == itemRestoreSeq + 1
        , Just rep <- mReport
        , rep.wasCancelled =
            Just BackupRestoreReport
                { createdCount   = rep.createdCount + 1
                , skippedCount   = rep.skippedCount
                , failedCount    = rep.failedCount
                , remainingCount = max 0 (rep.remainingCount - 1)
                , stoppedByQuota = rep.stoppedByQuota
                , wasCancelled   = rep.wasCancelled
                , stoppedOffline = rep.stoppedOffline
                , firstError     = rep.firstError
                }
        | otherwise = mReport

    overlayLocalPendingSummaries :: Maybe UserId -> Map DocumentId PendingSyncSave -> [DocumentSummary] -> [DocumentSummary]
    overlayLocalPendingSummaries Nothing _ baseSums = baseSums
    overlayLocalPendingSummaries (Just uid) pendingMap baseSums =
        let baseMap :: Map DocumentId DocumentSummary
            baseMap = Map.fromList [(sm.id, sm) | sm <- baseSums, not (isSummaryTrashed sm)]

            applyPending :: Map DocumentId DocumentSummary -> PendingSyncSave -> Map DocumentId DocumentSummary
            applyPending acc ps
                | ps.ownerId /= uid = acc
                | otherwise = case Map.lookup ps.docId acc of
                    Just existing -> Map.insert ps.docId
                        DocumentSummary
                            { id        = existing.id
                            , title     = ps.title
                            , format    = ps.format
                            , folder    = ps.folder
                            , tags      = ps.tags
                            , isPinned  = fromMaybe existing.isPinned ps.isPinned
                            , revision  = existing.revision
                            , createdAt = existing.createdAt
                            , updatedAt = ps.queuedAt
                            , deletedAt = existing.deletedAt
                            }
                        acc
                    Nothing ->
                        Map.insert ps.docId (toDocumentSummary (pendingSaveToDocument ps)) acc
        in  Map.elems (foldl' applyPending baseMap (Map.elems pendingMap))

    isBackupRestoreNetworkError :: ApiClientError -> Bool
    isBackupRestoreNetworkError ClientNetworkError{} = True
    isBackupRestoreNetworkError _                    = False

    stepBackupRestore ::
           Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> Int
        -> Maybe Text
        -> [BackupDocumentEntry]
        -> Effect () () ClientState ClientAction
    stepBackupRestore seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr entries = do
        st <- get
        when (st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq) $
            case entries of
                [] ->
                    finishBackupRestore BackupRestoreReport
                        { createdCount   = createdCnt
                        , skippedCount   = skippedCnt
                        , failedCount    = failedCnt
                        , remainingCount = 0
                        , stoppedByQuota = False
                        , wasCancelled   = False
                        , stoppedOffline = False
                        , firstError     = mFirstErr
                        }
                (entry : rest) ->
                    case st.authState of
                        AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                            let req :: CreateDocumentRequest
                                req = backupEntryToCreateRequest entry
                            in  withAuthedApi (\ api -> BackupRestoreItemCompleted seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest <$> createDocument api session.csrfToken req)
                        _ -> case currentUserId st of
                            Nothing -> pure ()
                            Just uid -> do
                                let nextSeq :: Int
                                    nextSeq = st.localDocSeq + 1
                                modify (\ s -> s { localDocSeq = nextSeq })
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    case mkLocalDocumentId now nextSeq of
                                        Left _ ->
                                            pure (BackupRestoreOfflineItemSaved seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest (Left env.messages.errImportFailedPrefix))
                                        Right localId -> do
                                            let localDoc :: Document
                                                localDoc = Document
                                                    { id        = localId
                                                    , title     = entry.title
                                                    , body      = entry.body
                                                    , format    = entry.format
                                                    , folder    = entry.folder
                                                    , tags      = entry.tags
                                                    , isPinned  = entry.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = now
                                                    , updatedAt = now
                                                    , deletedAt = Nothing
                                                    }

                                                pendingItem :: PendingSyncSave
                                                pendingItem = PendingSyncSave
                                                    { docId         = localId
                                                    , ownerId       = uid
                                                    , title         = entry.title
                                                    , body          = entry.body
                                                    , format        = entry.format
                                                    , folder        = entry.folder
                                                    , tags          = entry.tags
                                                    , isPinned      = Just entry.isPinned
                                                    , baseRevision  = initialRevisionNumber
                                                    , baseUpdatedAt = Just now
                                                    , baseMetadata  = Just (BaseMetadataSnapshot entry.folder entry.tags (Just entry.isPinned))
                                                    , isLocalCreate = True
                                                    , queuedAt      = now
                                                    }

                                                cachedRec :: CachedDocument
                                                cachedRec = CachedDocument
                                                    { ownerId  = uid
                                                    , document = localDoc
                                                    , cachedAt = now
                                                    }
                                            eCache <- env.offlineStore.putCachedDocument cachedRec
                                            eRes <- case eCache of
                                                Left err -> pure (Left err)
                                                Right () -> do
                                                    ePend <- env.offlineStore.putPendingSave pendingItem
                                                    case ePend of
                                                        Left err -> do
                                                            -- pending_saves 書込失敗時は直前の cached_docs 仮文書をロールバックして孤立文書を防ぐ
                                                            _ <- env.offlineStore.deleteCachedDocument uid localId
                                                            pure (Left err)
                                                        Right () -> pure (Right (localDoc, pendingItem, cachedRec))
                                            pure (BackupRestoreOfflineItemSaved seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eRes)

    finishBackupRestore :: BackupRestoreReport -> Effect () () ClientState ClientAction
    finishBackupRestore report = do
        let bUi :: BackupZipUiMessages
            bUi = env.messages.backupZipUi

            isPartial :: Bool
            isPartial = report.stoppedByQuota || report.stoppedOffline || report.wasCancelled || report.failedCount > 0

            noticeTuple :: Maybe (NoticePersistence, Text)
            noticeTuple
                | report.createdCount > 0 && isPartial =
                    Just (NoticeSticky, bUi.noticeRestoreDonePrefix <> Txt.pack (show report.createdCount) <> bUi.noticeRestorePartialSuffix)
                | report.createdCount > 0 =
                    Just (NoticeAutoDismiss, bUi.noticeRestoreDonePrefix <> Txt.pack (show report.createdCount) <> bUi.noticeRestoreDoneSuffix)
                | otherwise = Nothing
        modify $ \ s ->
            setMaybeNotice noticeTuple s
                { backupZip = s.backupZip
                    { isRestoring       = False
                    , restoreProgress   = Nothing
                    , restoreFirstError = Nothing
                    , restoreReport     = Just report
                    }
                }
        refreshAfterBackupRestore (report.createdCount > 0)

    refreshAfterBackupRestore :: Bool -> Effect () () ClientState ClientAction
    refreshAfterBackupRestore hasCreated = when hasCreated $ do
        st <- get
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                reloadDocumentsForCurrentFilter
                reloadTagsAndFolders
            _ ->
                for_ (currentUserId st) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)

    refreshOfflineSummariesInState :: ClientState -> ClientState
    refreshOfflineSummariesInState base = case currentUserId base of
        Nothing  -> base
        Just uid ->
            let useOfflineView :: Bool
                useOfflineView = base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)

                (cachedTags, _) = collectCachedTagsAndFolders uid base.cachedDocSummaries
                cachedFolderRes :: FolderListResponse
                cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
                activeSummaries :: [DocumentSummary]
                activeSummaries = filterOfflineSummariesForState uid base
            in  if useOfflineView
                    then base
                        { availableTags         = cachedTags
                        , availableFolders      = cachedFolderRes.folders
                        , folderCountsResponse  = cachedFolderRes
                        , documentSummaries     = activeSummaries
                        , totalDocuments        = length activeSummaries
                        , isServingOfflineCache = True
                        }
                    else base

    executeSoftDelete :: DocumentId -> Effect () () ClientState ClientAction
    executeSoftDelete docId = do
        st <- get
        if isLocalDocumentId docId && isJust (currentUserProfile st)
            then when (isNothing st.savingDocument && st.syncingDocId /= Just docId) $
                discardLocalUnsyncedDocument docId
            else case currentAuthSession st of
                Just session
                    | st.networkStatus == NetworkOnline
                        && isNothing st.mutatingDocumentId
                        && isNothing st.savingDocument
                        && isNothing st.restoringRevisionDoc
                        && st.syncingDocId /= Just docId -> do
                        modify $ \ s -> s
                            { mutatingDocumentId = Just docId
                            , lastError          = Nothing
                            }
                        withAuthedApi (\ api -> DocumentSoftDeleted st.authSessionSeq docId <$> softDeleteDocument api session.csrfToken docId)
                _ -> pure ()

    startBulkTrashOperation :: Bool -> Effect () () ClientState ClientAction
    startBulkTrashOperation isEmptyTrash = do
        st <- get
        case currentAuthSession st of
            Just _
                | st.networkStatus == NetworkOnline
                    && not st.isBulkTrashMutating
                    && isNothing st.savingDocument
                    && isNothing st.mutatingDocumentId
                    && isNothing st.restoringRevisionDoc ->
                    case buildListQueryFromFilter (setFilterStatus StatusTrashed st.filterState) of
                        Left vErr ->
                            modify (\ s -> s { confirmEmptyTrash = False, lastError = Just (formatValidationError env.messages vErr) })
                        Right baseQuery -> do
                            let seqNo :: Int
                                seqNo = st.authSessionSeq
                                nextTrashSeq :: Int
                                nextTrashSeq = st.bulkTrashSeq + 1
                            modify $ \ s -> s
                                { isBulkTrashMutating = True
                                , bulkTrashSeq        = nextTrashSeq
                                , bulkTrashProgress   = Just (0, 0)
                                , confirmEmptyTrash   = False
                                , lastError           = Nothing
                                , statusNotice        = Nothing
                                }
                            withAuthedApi (\ api -> BulkTrashTargetsLoaded seqNo nextTrashSeq isEmptyTrash <$> collectAllFilteredDocumentIds api baseQuery)
            _ -> modify (\ s -> s { confirmEmptyTrash = False })

    stepBulkTrashOperation ::
           Int
        -> Int
        -> Bool
        -> Int
        -> [DocumentId]
        -> [DocumentId]
        -> Int
        -> Effect () () ClientState ClientAction
    stepBulkTrashOperation seqNo trashSeq isEmptyTrash totalCnt remaining okAcc failCnt = do
        st <- get
        when (st.isBulkTrashMutating && st.bulkTrashSeq == trashSeq) $
            case remaining of
                [] -> do
                    modify (\ s -> s { bulkTrashProgress = Just (totalCnt, totalCnt) })
                    let finalRes = Right (reverse okAcc, failCnt)
                    if isEmptyTrash
                        then io (pure (BulkEmptyTrashFinished seqNo finalRes))
                        else io (pure (BulkRestoreAllTrashFinished seqNo finalRes))
                (docId : rest) -> do
                    let doneCnt :: Int
                        doneCnt = length okAcc + failCnt
                    modify (\ s -> s { bulkTrashProgress = Just (doneCnt, totalCnt) })
                    case currentAuthSession st of
                        Nothing ->
                            modify (\ s -> s { isBulkTrashMutating = False, bulkTrashProgress = Nothing })
                        Just session ->
                            if isEmptyTrash
                                then withAuthedApi $ \ api -> do
                                    eRes <- permanentDeleteDocument api session.csrfToken docId
                                    pure (BulkTrashStepCompleted seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt (docId <$ eRes))
                                else withAuthedApi $ \ api -> do
                                    eRes <- restoreDocument api session.csrfToken docId
                                    pure (BulkTrashStepCompleted seqNo trashSeq isEmptyTrash totalCnt rest okAcc failCnt (docId <$ eRes))

    syncEditorFromCurrentState :: Bool -> Effect () () ClientState ClientAction
    syncEditorFromCurrentState shouldResetHistory =
        syncEditorWithSelection shouldResetHistory Nothing

    syncEditorForOpen :: Bool -> Effect () () ClientState ClientAction
    syncEditorForOpen shouldResetHistory = do
        st <- get
        case buildEditorSyncPayloadForOpen env.messages shouldResetHistory st of
            Nothing      -> pure ()
            Just payload -> io_ (env.sendEditorCmd (CmdSyncDocument payload))

    syncEditorWithSelection :: Bool -> Maybe (Int, Int) -> Effect () () ClientState ClientAction
    syncEditorWithSelection shouldResetHistory mSel = do
        st <- get
        case buildEditorSyncPayloadWithSelection env.messages shouldResetHistory mSel st of
            Nothing      -> pure ()
            Just payload -> io_ (env.sendEditorCmd (CmdSyncDocument payload))

    flushSelectedCursorPosition :: Effect () () ClientState ClientAction
    flushSelectedCursorPosition = do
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
        flushDirtyCursorsToServer

    loadRevisionListForDocument :: DocumentId -> Bool -> Effect () () ClientState ClientAction
    loadRevisionListForDocument docId isAppend = do
        st <- get
        case currentAuthSession st of
            Nothing -> pure ()
            Just _ -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextListSeq :: Int
                    nextListSeq = st.revisionHistory.listRequestSeq + 1

                    mOffset :: Maybe ListOffset
                    mOffset =
                        if isAppend
                            then either (const Nothing) Just (mkListOffset (length st.revisionHistory.revisions))
                            else Nothing
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { documentId     = Just docId
                        , listRequestSeq = nextListSeq
                        , isLoadingList  = not isAppend
                        , isLoadingMore  = isAppend
                        }
                    }
                withAuthedApi (\ api -> RevisionListLoaded authSeq nextListSeq docId isAppend <$> listDocumentRevisions api docId Nothing mOffset)

    loadRevisionDetailForDocument :: DocumentId -> RevisionNumber -> Effect () () ClientState ClientAction
    loadRevisionDetailForDocument docId revNo = do
        st <- get
        case currentAuthSession st of
            Nothing -> pure ()
            Just _ -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextDetailSeq :: Int
                    nextDetailSeq = st.revisionHistory.detailRequestSeq + 1
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { documentId       = Just docId
                        , selectedRevision = Just revNo
                        , detailRequestSeq = nextDetailSeq
                        , isLoadingDetail  = True
                        }
                    }
                withAuthedApi (\ api -> RevisionDetailLoaded authSeq nextDetailSeq docId revNo <$> getDocumentRevision api docId revNo)

    loadRevisionCompare :: DocumentId -> RevisionNumber -> RevisionNumber -> Effect () () ClientState ClientAction
    loadRevisionCompare docId fromRev toRev = do
        st <- get
        case currentAuthSession st of
            Nothing -> pure ()
            Just _ -> do
                let authSeq :: Int
                    authSeq = st.authSessionSeq

                    nextCmpSeq :: Int
                    nextCmpSeq = st.revisionHistory.compareRequestSeq + 1

                    ctxLines :: Int
                    ctxLines = st.revisionHistory.compareContextLines

                    mContextParam :: Maybe Int
                    mContextParam
                        | ctxLines == defaultContextLines = Nothing
                        | otherwise                       = Just ctxLines
                modify $ \ s -> s
                    { revisionHistory = s.revisionHistory
                        { documentId        = Just docId
                        , compareFromRev    = Just fromRev
                        , compareToRev      = Just toRev
                        , compareRequestSeq = nextCmpSeq
                        , isLoadingCompare  = True
                        }
                    , lastError = Nothing
                    }
                withAuthedApi (\ api -> RevisionsCompared authSeq nextCmpSeq docId <$> compareDocumentRevisionsWithContext api docId fromRev toRev mContextParam)

    defaultComparePair ::
           Maybe RevisionNumber
        -> [RevisionSummary]
        -> (Maybe RevisionNumber, Maybe RevisionNumber)
    defaultComparePair mSelected revs = case revs of
        []      -> (Nothing, Nothing)
        [only]  -> (Just only.revision, Just only.revision)
        newest : second : _ ->
            let fromCandidate :: RevisionNumber
                fromCandidate = case mSelected of
                    Just sel | sel /= newest.revision -> sel
                    _                                 -> second.revision
            in  (Just fromCandidate, Just newest.revision)

    dispatchCurrentSearch :: Effect () () ClientState ClientAction
    dispatchCurrentSearch = do
        st <- get
        let sp :: SearchPanelState
            sp = st.searchPanel
        if sp.isOpen
            then io_ $ env.sendEditorCmd $ CmdApplySearch EditorSearchParams
                { query         = sp.query
                , replacement   = sp.replacement
                , caseSensitive = sp.caseSensitive
                , wholeWord     = sp.wholeWord
                , useRegex      = sp.useRegex
                }
            else io_ (env.sendEditorCmd CmdClearSearch)

-- | オフライン起動時にキャッシュ済みユーザープロフィールからローカルワークスペースを初期化する。
-- CSRF トークンを持たない 'AuthOfflineCached' 状態とし、オフラインキャッシュ一覧表示モードを有効化する。
resetWorkspaceForOfflineCached ::
       UserProfile
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForOfflineCached profile mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthOfflineCached profile
    , authSessionSeq               = state.authSessionSeq + 1
    , displaySettings              =
        case currentUserId state of
            Just prevUid | prevUid /= profile.id ->
                resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            _ -> state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , networkStatus                = NetworkOffline
    , mobilePane                   = PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = state.listRequestSeq + 1
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , isBulkExporting              = False
    , bulkExportSeq                = state.bulkExportSeq + 1
    , bulkExportProgress           = Nothing
    , bulkExportHandle             = Nothing
    , isBulkTrashMutating          = False
    , bulkTrashSeq                 = state.bulkTrashSeq + 1
    , bulkTrashProgress            = Nothing
    , confirmEmptyTrash            = False
    , confirmSoftDelete            = Nothing
    , accountSettings              = emptyAccountSettingsState
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = state.selectedRefreshSeq + 1
    , autoOpeningDraftId           = Nothing
    , openingHistoryMode           = Nothing
    , openingFromDeepLink          = False
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewDebounceSeq           = state.previewDebounceSeq + 1
    , hasCachedPreview             = False
    , cachedPreviewSource          = ""
    , cachedPreviewBlocks          = []
    , previewRenderLimit           = defaultPreviewRenderLimit
    , outlinePanelOpen             = False
    , hasCachedOutline             = False
    , cachedOutlineSource          = ""
    , cachedOutlineHeadings        = []
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = True
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = state.mergeRequestSeq + 1
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingGoals                 = Map.empty
    , statsPopoverOpen             = False
    , goalInput                    = ""
    , goalInputError               = Nothing
    , cachedWritingStatsSource     = ""
    , cachedWritingStats           = emptyWritingStats
    , canUndo                      = False
    , canRedo                      = False
    , metadataPanelOpen            = False
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extensionsPanelOpen          = False
    , headerMenuOpen               = False
    , toolbarMenuOpen              = False
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , enabledExtensions            = defaultEnabledExtensions state.extensionCatalog
    , extensionParams              = Map.empty
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , userPrefsMutationSeq         = state.userPrefsMutationSeq + 1
    , prefsVersion                 = 0
    , prefsDirty                   = False
    , prefsLastSyncedPayload       = Nothing
    , prefsLocalLoaded             = False
    , prefsLocalLoading            = False
    , prefsLocalBasePayload        = Nothing
    , prefsPreEditDisplay          = Nothing
    , prefsUserDisplayLoadedOrEdited = False
    , prefsServerLoaded            = False
    , prefsPendingServerResp       = Nothing
    , prefsPushInFlight            = False
    , prefsNeedPullAfterPush       = False
    , prefsConflictRetries         = 0
    , prefsSyncStatus              = PrefsSyncIdle
    , commandPaletteOpen           = False
    , commandPaletteQuery          = ""
    , paletteMode                  = PaletteModeCommands
    , paletteActiveIndex           = 0
    , recentDocIds                 = []
    , recentCmdKeys                = []
    , exportModalOpen              = False
    , shortcutsModalOpen           = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = state.pendingRouteError
    , pendingRouteError            = Nothing
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = state.versionInfo.fetchSeq + 1 }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    }

resetWorkspaceForAuthenticated ::
       AuthSessionResponse
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForAuthenticated session mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthAuthenticated session
    , authSessionSeq               = state.authSessionSeq + 1
    , displaySettings              =
        case currentUserId state of
            Just prevUid | prevUid /= session.user.id ->
                resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            _ -> state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , mobilePane                   = PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = state.listRequestSeq + 1
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , isBulkExporting              = False
    , bulkExportSeq                = state.bulkExportSeq + 1
    , bulkExportProgress           = Nothing
    , bulkExportHandle             = Nothing
    , isBulkTrashMutating          = False
    , bulkTrashSeq                 = state.bulkTrashSeq + 1
    , bulkTrashProgress            = Nothing
    , confirmEmptyTrash            = False
    , confirmSoftDelete            = Nothing
    , accountSettings              = emptyAccountSettingsState
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = state.selectedRefreshSeq + 1
    , autoOpeningDraftId           = Nothing
    , openingHistoryMode           = Nothing
    , openingFromDeepLink          = False
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewDebounceSeq           = state.previewDebounceSeq + 1
    , hasCachedPreview             = False
    , cachedPreviewSource          = ""
    , cachedPreviewBlocks          = []
    , previewRenderLimit           = defaultPreviewRenderLimit
    , outlinePanelOpen             = False
    , hasCachedOutline             = False
    , cachedOutlineSource          = ""
    , cachedOutlineHeadings        = []
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = False
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = state.mergeRequestSeq + 1
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingGoals                 = Map.empty
    , statsPopoverOpen             = False
    , goalInput                    = ""
    , goalInputError               = Nothing
    , cachedWritingStatsSource     = ""
    , cachedWritingStats           = emptyWritingStats
    , canUndo                      = False
    , canRedo                      = False
    , metadataPanelOpen            = False
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extensionsPanelOpen          = False
    , headerMenuOpen               = False
    , toolbarMenuOpen              = False
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , enabledExtensions            = defaultEnabledExtensions state.extensionCatalog
    , extensionParams              = Map.empty
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , userPrefsMutationSeq         = state.userPrefsMutationSeq + 1
    , prefsVersion                 = 0
    , prefsDirty                   = False
    , prefsLastSyncedPayload       = Nothing
    , prefsLocalLoaded             = False
    , prefsLocalLoading            = False
    , prefsLocalBasePayload        = Nothing
    , prefsPreEditDisplay          = Nothing
    , prefsUserDisplayLoadedOrEdited = False
    , prefsServerLoaded            = False
    , prefsPendingServerResp       = Nothing
    , prefsPushInFlight            = False
    , prefsNeedPullAfterPush       = False
    , prefsConflictRetries         = 0
    , prefsSyncStatus              = PrefsSyncIdle
    , commandPaletteOpen           = False
    , commandPaletteQuery          = ""
    , paletteMode                  = PaletteModeCommands
    , paletteActiveIndex           = 0
    , recentDocIds                 = []
    , recentCmdKeys                = []
    , exportModalOpen              = False
    , shortcutsModalOpen           = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = state.pendingRouteError
    , pendingRouteError            = Nothing
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = state.versionInfo.fetchSeq + 1 }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    }

filterDraftsForOwner :: UserId -> [StoredDraft] -> [StoredDraft]
filterDraftsForOwner uid = filter (\ sd -> sd.ownerId == Just uid)

buildCreateRequestFromFilter :: FilterState -> CreateDocumentRequest
buildCreateRequestFromFilter flt
    | flt.status == StatusTrashed = defaultCreateDocumentRequest
    | otherwise =
        let initialTags :: TagSet
            initialTags = case flt.selectedTag of
                Nothing -> emptyTagSet
                Just t  -> fromRight emptyTagSet (mkTagSetFromTexts [toText t])
        in  CreateDocumentRequest
                { title    = defaultCreateDocumentRequest.title
                , body     = defaultCreateDocumentRequest.body
                , format   = defaultCreateDocumentRequest.format
                , folder   = selectedFolderPath flt
                , tags     = initialTags
                , isPinned = False
                }

setDraftTitle :: Text -> EditorDraft -> EditorDraft
setDraftTitle nextTitle d = EditorDraft
    { titleInput  = nextTitle
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

setDraftBody :: DocumentBody -> EditorDraft -> EditorDraft
setDraftBody nextBody d = EditorDraft
    { titleInput  = d.titleInput
    , body        = nextBody
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

setDraftFormat :: DocumentFormat -> EditorDraft -> EditorDraft
setDraftFormat nextFmt d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = nextFmt
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

setDraftFolder :: Text -> EditorDraft -> EditorDraft
setDraftFolder nextFolder d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = nextFolder
    , tagsInput   = d.tagsInput
    }

setDraftTags :: Text -> EditorDraft -> EditorDraft
setDraftTags nextTags d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = nextTags
    }

setFilterStatus :: DocumentStatusFilter -> FilterState -> FilterState
setFilterStatus nextStatus flt = FilterState
    { status            = nextStatus
    , searchInput       = flt.searchInput
    , selectedTag       = flt.selectedTag
    , folderSelection   = flt.folderSelection
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = flt.sortOrder
    }

setFilterIncludeSubfolders :: Bool -> FilterState -> FilterState
setFilterIncludeSubfolders inc flt = FilterState
    { status            = flt.status
    , searchInput       = flt.searchInput
    , selectedTag       = flt.selectedTag
    , folderSelection   = flt.folderSelection
    , includeSubfolders = inc
    , sortOrder         = flt.sortOrder
    }

setSearchQueryText :: Text -> SearchPanelState -> SearchPanelState
setSearchQueryText nextQuery sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = nextQuery
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

setSearchReplaceText :: Text -> SearchPanelState -> SearchPanelState
setSearchReplaceText nextReplace sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = nextReplace
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

toggleSearchCase :: SearchPanelState -> SearchPanelState
toggleSearchCase sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = not sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

toggleSearchWholeWord :: SearchPanelState -> SearchPanelState
toggleSearchWholeWord sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = not sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

toggleSearchRegexMode :: SearchPanelState -> SearchPanelState
toggleSearchRegexMode sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = not sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

setSearchStatus :: EditorSearchStatus -> SearchPanelState -> SearchPanelState
setSearchStatus st sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = st.matchCount
    , activeMatch   = st.activeMatch
    , matchCapped   = st.matchCapped
    , regexError    = st.regexError
    }

normalizeViewMode :: DocumentFormat -> EditorViewMode -> EditorViewMode
normalizeViewMode FormatPlainText _    = ModeEdit
normalizeViewMode FormatMarkdown  mode = mode

clearSelectedDocumentState :: ClientState -> ClientState
clearSelectedDocumentState s = clearDirtyFlags s
    { selectedDocument         = Nothing
    , draft                    = emptyEditorDraft
    , editorStats              = emptyEditorStats
    , canUndo                  = False
    , canRedo                  = False
    , draftSyncState           = DraftSyncIdle
    , restoredDraftDocId       = Nothing
    , staleDraftPrompt         = Nothing
    , revisionHistory          = resetRevisionHistory s.revisionHistory
    , extensionsPanelOpen      = False
    , commandPaletteOpen       = False
    , commandPaletteQuery      = ""
    , exportModalOpen          = False
    , diffBeforeSave           = closeDiffBeforeSaveState s.diffBeforeSave
    , searchPanel              = emptySearchPanelState
    , statsPopoverOpen         = False
    , goalInput                = ""
    , goalInputError           = Nothing
    , cachedWritingStatsSource = ""
    , cachedWritingStats       = emptyWritingStats
    }

-- | 一覧取得・オフラインキャッシュ反映時に上書き消去すべきでないルーティング／ディープリンク由来エラーかを判定する。
isStickyRouteError :: UiMessages -> Maybe Text -> Bool
isStickyRouteError msgs mErr =
    mErr == Just msgs.errInvalidDocumentUrl
        || mErr == Just msgs.errDeepLinkUnavailable
        || mErr == Just msgs.errDeepLinkOfflineUnavailable

-- | 所有者一致の未同期保存キューエントリを検索する。
findOwnedPendingSave :: UserId -> DocumentId -> Map DocumentId PendingSyncSave -> Maybe PendingSyncSave
findOwnedPendingSave uid targetId pendingMap =
    case Map.lookup targetId pendingMap of
        Just ps | ps.ownerId == uid -> Just ps
        _                           -> Nothing

-- | 未同期保存キュー ('PendingSyncSave') の最新内容を既存 'Document' へ上書き合成する。
overlayPendingSaveOnDocument :: PendingSyncSave -> Document -> Document
overlayPendingSaveOnDocument ps doc = Document
    { id        = doc.id
    , title     = ps.title
    , body      = ps.body
    , format    = ps.format
    , folder    = ps.folder
    , tags      = ps.tags
    , isPinned  = fromMaybe doc.isPinned ps.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = ps.queuedAt
    , deletedAt = doc.deletedAt
    }

-- | サーバ未同期のローカル新規文書 ('PendingSyncSave') をエクスポート用 'Document' へ変換する。
pendingSaveToDocument :: PendingSyncSave -> Document
pendingSaveToDocument ps = Document
    { id        = ps.docId
    , title     = ps.title
    , body      = ps.body
    , format    = ps.format
    , folder    = ps.folder
    , tags      = ps.tags
    , isPinned  = fromMaybe False ps.isPinned
    , revision  = ps.baseRevision
    , createdAt = ps.queuedAt
    , updatedAt = ps.queuedAt
    , deletedAt = Nothing
    }

-- | 一括エクスポート対象文書一覧へ、該当ユーザーの未同期保存キュー ('pendingSaves') を
-- 上書き合成およびローカル新規文書の追加として反映する。
applyPendingSavesToBulkDocs :: UserId -> Map DocumentId PendingSyncSave -> [Document] -> [Document]
applyPendingSavesToBulkDocs uid pendingMap baseDocs =
    let baseMap :: Map DocumentId Document
        baseMap = Map.fromList [(d.id, d) | d <- baseDocs]

        ownedPending :: [PendingSyncSave]
        ownedPending = [ps | ps <- Map.elems pendingMap, ps.ownerId == uid]

        mergedMap :: Map DocumentId Document
        mergedMap = foldl' applyOne baseMap ownedPending
    in  Map.elems mergedMap
  where
    applyOne :: Map DocumentId Document -> PendingSyncSave -> Map DocumentId Document
    applyOne acc ps = case Map.lookup ps.docId acc of
        Just existing -> Map.insert ps.docId (overlayPendingSaveOnDocument ps existing) acc
        Nothing       -> Map.insert ps.docId (pendingSaveToDocument ps) acc

runMultiImport ::
       UiMessages
    -> ApiClient
    -> CsrfToken
    -> Maybe FolderPath
    -> TagSet
    -> [ImportedFile]
    -> [FileImportError]
    -> IO (Either ApiClientError ([Document], Int, Maybe Text))
runMultiImport msgs client csrf folder tags files initialErrors =
    let initFailCount :: Int
        initFailCount = length initialErrors

        initFirstErr :: Maybe Text
        initFirstErr = case initialErrors of
            (e : _) -> Just (formatFileImportError msgs e)
            []      -> Nothing
    in  go files [] initFailCount initFirstErr
  where
    go ::
           [ImportedFile]
        -> [Document]
        -> Int
        -> Maybe Text
        -> IO (Either ApiClientError ([Document], Int, Maybe Text))
    go [] acc failCnt mErr = pure (Right (reverse acc, failCnt, mErr))
    go (imported : rest) acc failCnt mErr =
        case prepareImportedDocumentRequest imported folder tags of
            Left importErr ->
                let nextErr :: Maybe Text
                    nextErr = mErr <|> Just (formatFileImportError msgs importErr)
                in  go rest acc (failCnt + 1) nextErr
            Right createReq -> do
                eCreated <- createDocument client csrf createReq
                case eCreated of
                    Left apiErr
                        | isUnauthorizedError apiErr || isAuthMismatchError apiErr -> pure (Left apiErr)
                        | otherwise ->
                            let nextErr :: Maybe Text
                                nextErr = mErr <|> Just (formatApiClientError msgs apiErr)
                            in  go rest acc (failCnt + 1) nextErr
                    Right doc ->
                        go rest (doc : acc) failCnt mErr

collectAllFilteredDocumentIds ::
       ApiClient
    -> DocumentListQuery
    -> IO (Either ApiClientError [DocumentId])
collectAllFilteredDocumentIds client baseQuery = go 0 Set.empty []
  where
    go :: Int -> Set DocumentId -> [DocumentId] -> IO (Either ApiClientError [DocumentId])
    go offset seen acc =
        case mkListOffset offset of
            Left _ -> pure (Right (reverse acc))
            Right off -> do
                let query :: DocumentListQuery
                    query = baseQuery
                        { limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = off
                        }
                ePage <- listDocuments client query
                case ePage of
                    Left err -> pure (Left err)
                    Right page ->
                        let freshIds :: [DocumentId]
                            freshIds = [s.id | s <- page.documents, not (Set.member s.id seen)]

                            nextSeen :: Set DocumentId
                            nextSeen = foldr Set.insert seen freshIds

                            nextAcc :: [DocumentId]
                            nextAcc = reverse freshIds <> acc

                            nextOffset :: Int
                            nextOffset = offset + length page.documents
                        in  if null page.documents || nextOffset >= page.total
                                then pure (Right (reverse nextAcc))
                                else go nextOffset nextSeen nextAcc

-- | ビュー関数と依存環境を束ねてトップレベル Miso 'App' コンポーネントを構築する。
-- マウント直後に 'Initialize' を発火し、CodeMirror 6 ブリッジおよび IndexedDB ストレージブリッジのイベント購読を登録する。
mkClientComponent ::
       ClientEnv
    -> (UiMessages -> ClientState -> View () () ClientState ClientAction)
    -> App ClientState ClientAction
mkClientComponent env renderView =
    (component (initialClientStateWithBase env.router.appBasePath env.extensions) (updateClient env) (renderView env.messages))
        { mount = Just Initialize
        , subs  =
            [ editorEventsSub EditorEventReceived
            , draftStorageEventsSub DraftStorageEventReceived
            , networkStatusSub NetworkStatusChanged
            , tabSyncEventsSub TabEventReceived
            , tabVisibleSub TabBecameVisible
            , tabHiddenSub TabBecameHidden
            , viewportNarrowSub ViewportNarrowChanged
            , viewportCompactSub ViewportCompactChanged
            , coarsePointerSub CoarsePointerChanged
            , popStateSub BrowserPopState
            , Ffi.noticeEventsSub NoticeAutoDismissExpired
            ]
        }

-- | 'ClientState.statusNotice' の遷移に応じて自動消去トーストタイマーを同期する。
syncNoticeTimerForTransition ::
       NoticeTimerClient
    -> Maybe StatusNotice
    -> Maybe StatusNotice
    -> Effect () () ClientState ClientAction
syncNoticeTimerForTransition timerClient mPrev mNext = case (mPrev, mNext) of
    (_, Just nextN)
        | nextN.persistence == NoticeAutoDismiss ->
            case mPrev of
                Just prevN
                    | prevN.persistence == NoticeAutoDismiss
                    , prevN.noticeSeq == nextN.noticeSeq ->
                    if not prevN.isPaused && nextN.isPaused
                        then io_ (timerClient.pauseTimer nextN.noticeSeq)
                        else when (prevN.isPaused && not nextN.isPaused) $
                            io_ (timerClient.resumeTimer nextN.noticeSeq)
                _ ->
                    if nextN.isPaused
                        then io_ timerClient.cancelTimer
                        else io_ (timerClient.startTimer nextN.noticeSeq defaultNoticeAutoDismissMs)
    (Just prevN, _)
        | prevN.persistence == NoticeAutoDismiss ->
            io_ timerClient.cancelTimer
    _ ->
        pure ()
