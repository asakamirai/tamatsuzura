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
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , PendingNavigation(..)
    , extractPendingNavImportHandle
    , FilterState(..)
    , defaultFilterState
    , selectedFirstTag
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , filterStateToSavedSearch
    , applySavedSearchToFilterState
    , doesFilterMatchSavedSearch
    , PendingSearchJump(..)
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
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
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , initialBackupZipModalState
    , resetBackupZipModalState
    , isBackupRestoreQuotaError
    , MultiImportState(..)
    , emptyMultiImportState
    , resetMultiImportState
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , BulkPanelMode(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateAction(..)
    , TemplateModalState(..)
    , emptyTemplateModalState
    , resetTemplateModalState
    , BacklinksState(..)
    , emptyBacklinksState
    , resetBacklinksState
    , ShareExpiryPreset(..)
    , DocumentShareModalState(..)
    , emptyDocumentShareModalState
    , resetDocumentShareModalState
    , PublicShareViewState(..)
    , initialPublicShareViewState
    , notFoundPublicShareViewState
    , ShareAction(..)
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , resetPreviewCacheState
    , OutlineState(..)
    , emptyOutlineState
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , resetBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
    , resetBulkTrashState
    , DraftCenterState(..)
    , emptyDraftCenterState
    , resetDraftCenterState
    , WritingStatsState(..)
    , emptyWritingStatsState
    , resetWritingStatsState
    , setWritingGoals
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , resetPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , resetQuickPaletteState
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
    , resetExtensionRuntimeState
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
    , resetViewCacheState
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
import           TamaTsuzura.Client.Macro
    ( MacroSlotId(..)
    , MacroStore(..)
    , defaultMacroStore
    , quickSlotId
    )
import           TamaTsuzura.Client.State.SubStates
    ( BridgeSyncState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , ExtensionCatalogEntry(..)
    , ExtensionParamPromptState(..)
    , ExtensionRuntimeState(..)
    , OutlineState(..)
    , PendingSearchJump(..)
    , PrefsSyncState(..)
    , PrefsSyncStatus(..)
    , PreviewCacheState(..)
    , QuickPaletteState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , WritingStatsState(..)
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
    , initialWorkspaceLoadState
    , maxPrefsConflictRetries
    , resetBulkExportState
    , resetBulkTrashState
    , resetDraftCenterState
    , resetExtensionRuntimeState
    , resetPrefsSyncState
    , resetPreviewCacheState
    , resetQuickPaletteState
    , resetRoutingTransientState
    , resetWorkspaceLoadForSession
    , resetWritingStatsState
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
    , resetViewCacheState
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , EditorViewMode(..)
    , LocalCacheUsage(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , browserOfflineStore
    , defaultDisplaySettings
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
    , SessionId
    , StorageUsageResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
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
    ( RevisionCompareResponse(..)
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
    , setDocumentTitle   :: !(Text -> IO ())
      -- ^ ブラウザタブタイトル (@document.title@) の更新関数 (テスト時はモック注入可)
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
    , setDocumentTitle   = Ffi.setDocumentTitle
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

-- | 共通文書インスペクタドロワー（M78 RF-UI-03）のタブ識別子。
-- 3 系統の文書コンテキスト補助 UI を単一 @Maybe InspectorTab@ へ排他統合する。
data InspectorTab
    = InspectorOutline
      -- ^ ライブアウトライン（Markdown 見出し一覧・章別文字数・現在位置強調）
    | InspectorOrganize
      -- ^ 整理・バックリンク（形式・フォルダ・タグ候補チップ・バックリンク一覧）
    | InspectorDiagnostics
      -- ^ 校正診断（診断結果一覧・ジャンプ・個別／一括 Quick Fix）
    deriving (Eq, Ord, Enum, Bounded)

-- | アカウント設定タブ (表示名変更・パスワード変更・全端末セッション失効) の状態。
-- モーダル開閉自体は 'ClientState.settingsModalTab' が管理する (M78 RF-UI-01)。
data AccountSettingsState = AccountSettingsState
    { accountDisplayNameInput :: !Text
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
    , isLoadingStorageUsage   :: !Bool
      -- ^ @GET /api/auth/storage-usage@ 取得中か (M71 Phase 1)
    , storageUsage            :: !(Maybe StorageUsageResponse)
      -- ^ 最後に取得したストレージ使用量・クォータ・ゴミ箱保持期間サマリ
    , storageUsageError       :: !(Maybe Text)
      -- ^ ストレージ使用量取得時のエラーメッセージ
    , isLoadingLocalCache     :: !Bool
      -- ^ IndexedDB ローカルキャッシュ使用量集計中か
    , localCacheUsage         :: !(Maybe LocalCacheUsage)
      -- ^ 最後に集計したブラウザローカルキャッシュ使用量サマリ
    , localCacheError         :: !(Maybe Text)
      -- ^ ローカルキャッシュ集計・クリア時のエラーメッセージ
    , confirmClearLocalCache  :: !Bool
      -- ^ ローカルキャッシュ手動クリアの二段階確認表示中か
    , isClearingLocalCache    :: !Bool
      -- ^ IndexedDB ローカルキャッシュクリア実行中か
    , trashRetentionDraft        :: !(Maybe Int)
      -- ^ ゴミ箱自動期限削除設定フォームで選択中の保持日数 ('Nothing' は無効)
    , isSavingTrashRetention     :: !Bool
      -- ^ @PUT /api/auth/trash-retention@ 送信中か
    , isLoadingSessions          :: !Bool
      -- ^ @GET /api/auth/sessions@ 取得中か (M71 Phase 2)
    , sessionsFetchSeq           :: !Int
      -- ^ アクティブセッション取得要求の単調増加世代番号 (古い非同期応答のレース上書きを破棄)
    , activeSessions             :: ![ActiveSessionInfo]
      -- ^ 最後に取得したアクティブセッション一覧
    , sessionsLoaded             :: !Bool
      -- ^ アクティブセッション一覧を 1 回以上取得完了したか
    , sessionsError              :: !(Maybe Text)
      -- ^ アクティブセッション一覧取得・個別失効時のエラーメッセージ
    , revokingSessionId          :: !(Maybe SessionId)
      -- ^ @DELETE /api/auth/sessions/{sessionId}@ 実行中の対象セッション ID
    , confirmRevokeOthers        :: !Bool
      -- ^ 「現在の端末以外をすべてサインアウト」の二段階確認表示中か
    , isRevokingOtherSessions    :: !Bool
      -- ^ @POST /api/auth/sessions/revoke-others@ 送信中か
    , deleteAccountPasswordInput :: !Text
      -- ^ アカウント削除本人確認用の現在パスワード入力値 ('Show' 時は伏せ字)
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

-- Wasm ビルド時は不要な Show 辞書生成を省略し、ネイティブテスト時のパスワードマスク表示のみ維持する。
#ifndef WASM
instance Show AccountSettingsState where
    show acc =
        "AccountSettingsState {accountDisplayNameInput = "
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
            <> ", isLoadingStorageUsage = "
            <> show acc.isLoadingStorageUsage
            <> ", storageUsage = "
            <> show acc.storageUsage
            <> ", storageUsageError = "
            <> show acc.storageUsageError
            <> ", isLoadingLocalCache = "
            <> show acc.isLoadingLocalCache
            <> ", localCacheUsage = "
            <> show acc.localCacheUsage
            <> ", localCacheError = "
            <> show acc.localCacheError
            <> ", confirmClearLocalCache = "
            <> show acc.confirmClearLocalCache
            <> ", isClearingLocalCache = "
            <> show acc.isClearingLocalCache
            <> ", trashRetentionDraft = "
            <> show acc.trashRetentionDraft
            <> ", isSavingTrashRetention = "
            <> show acc.isSavingTrashRetention
            <> ", isLoadingSessions = "
            <> show acc.isLoadingSessions
            <> ", sessionsFetchSeq = "
            <> show acc.sessionsFetchSeq
            <> ", activeSessions = "
            <> show acc.activeSessions
            <> ", sessionsLoaded = "
            <> show acc.sessionsLoaded
            <> ", sessionsError = "
            <> show acc.sessionsError
            <> ", revokingSessionId = "
            <> show acc.revokingSessionId
            <> ", confirmRevokeOthers = "
            <> show acc.confirmRevokeOthers
            <> ", isRevokingOtherSessions = "
            <> show acc.isRevokingOtherSessions
            <> ", deleteAccountPasswordInput = \"<redacted>\""
            <> ", showDeleteAccountPassword = "
            <> show acc.showDeleteAccountPassword
            <> ", confirmDeleteAccount = "
            <> show acc.confirmDeleteAccount
            <> ", isDeletingAccount = "
            <> show acc.isDeletingAccount
            <> ", deleteAccountError = "
            <> show acc.deleteAccountError
            <> ", panelError = "
            <> show acc.panelError
            <> "}"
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
    , isLoadingStorageUsage   = False
    , storageUsage            = Nothing
    , storageUsageError       = Nothing
    , isLoadingLocalCache     = False
    , localCacheUsage         = Nothing
    , localCacheError         = Nothing
    , confirmClearLocalCache  = False
    , isClearingLocalCache    = False
    , trashRetentionDraft        = Nothing
    , isSavingTrashRetention     = False
    , isLoadingSessions          = False
    , sessionsFetchSeq           = 0
    , activeSessions             = []
    , sessionsLoaded             = False
    , sessionsError              = Nothing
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

-- | アプリ情報・Service Worker 診断タブの状態。開閉自体は 'ClientState.settingsModalTab' が管理する (M78 RF-UI-01)。
data VersionInfoModalState = VersionInfoModalState
    { clientBuildInfo        :: !Ffi.ClientBuildInfo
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
    { clientBuildInfo        = Ffi.emptyClientBuildInfo
    , serverState            = ServerVersionIdle
    , swStatus               = Ffi.emptyServiceWorkerStatus
    , isCheckingSw           = False
    , swCheckOutcome         = Nothing
    , confirmingCacheRebuild = False
    , isRebuildingCache      = False
    , cacheRebuildOutcome    = Nothing
    , fetchSeq               = 0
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
    deriving (Eq)

-- | 保留中の 'PendingNavigation' に JS 側マルチファイルインポートセッションハンドルが含まれている場合に取り出す。
extractPendingNavImportHandle :: PendingNavigation -> Maybe Int
extractPendingNavImportHandle (NavDropImport (FilePickSession h _) _) = Just h
extractPendingNavImportHandle _                                       = Nothing

-- | 文書一覧の検索・整理フィルタ状態。
data FilterState = FilterState
    { status            :: !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱 / すべて
    , searchInput       :: !Text
      -- ^ 検索入力欄の現在値 (スペース区切り複数語 AND・@-term@ 除外・引用符フレーズ対応)
    , selectedTags      :: ![Tag]
      -- ^ 絞り込み対象タグ一覧 (重複なし、'untaggedOnly' が 'True' のときは空を維持)
    , tagFilterMode     :: !TagFilterMode
      -- ^ 複数タグ絞り込み時の結合モード ('TagModeAnd' / 'TagModeOr'、既定: 'TagModeAnd')
    , untaggedOnly      :: !Bool
      -- ^ タグなし文書のみへ絞り込むか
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
    , selectedTags      = []
    , tagFilterMode     = defaultTagFilterMode
    , untaggedOnly      = False
    , selectedFormat    = Nothing
    , onlyPinned        = False
    , folderSelection   = FolderSelectAll
    , includeSubfolders = True
    , sortOrder         = defaultDocumentSortOrder
    }

-- | 選択中タグ一覧の先頭タグを返す (単一タグセレクト表示用)。
selectedFirstTag :: FilterState -> Maybe Tag
selectedFirstTag flt = case flt.selectedTags of
    (t : _) -> Just t
    []      -> Nothing

-- | 'FilterState' から API / オフライン検索共通の 'TagFilter' を構築する。
filterStateToTagFilter :: FilterState -> TagFilter
filterStateToTagFilter flt
    | flt.untaggedOnly = TagFilterUntagged
    | otherwise = case flt.selectedTags of
        [] -> TagFilterAll
        ts -> either (const TagFilterAll) (`TagFilterTags` flt.tagFilterMode) (mkTagSet ts)

-- | 'FilterState' からオフライン検索用の複合条件 ('OfflineDocumentFilter') を構築する。
filterStateToOfflineFilter :: FilterState -> OfflineDocumentFilter
filterStateToOfflineFilter flt = OfflineDocumentFilter
    { offlineStatus       = flt.status
    , offlineRawSearch    = flt.searchInput
    , offlineTagFilter    = filterStateToTagFilter flt
    , offlineFolderFilter = filterStateToFolderFilter flt
    , offlineFormatFilter = flt.selectedFormat
    , offlinePinnedOnly   = flt.onlyPinned
    , offlineSortOrder    = flt.sortOrder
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

        tagFlt :: TagFilter
        tagFlt
            | flt.untaggedOnly = TagFilterUntagged
            | otherwise = case mkTagSet (take maxTagsPerDocument flt.selectedTags) of
                Right ts | tagSetSize ts > 0 -> TagFilterTags ts flt.tagFilterMode
                _                            -> TagFilterAll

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
            { ssId           = Txt.take maxSavedSearchIdLength (sanitizeControl sid)
            , ssName         = Txt.take maxSavedSearchNameLength (sanitizeControl sname)
            , ssQuery        = parsedQuery
            , ssTagFilter    = tagFlt
            , ssFolderFilter = folderFlt
            , ssFormat       = flt.selectedFormat
            , ssPinned       = flt.onlyPinned
            , ssSort         = savedSort
            }

-- | 保存済み検索 ('SavedSearch') を現在の 'FilterState' へ適用する。
-- タブ状態 ('status') は維持し、ゴミ箱以外では削除日時ソートを既定ソートへ丸める。
applySavedSearchToFilterState :: SavedSearch -> FilterState -> FilterState
applySavedSearchToFilterState ss curFlt =
    let (parsedTags, tagMode, isUntagged) = case ss.ssTagFilter of
            TagFilterAll            -> ([], defaultTagFilterMode, False)
            TagFilterUntagged       -> ([], defaultTagFilterMode, True)
            TagFilterTags ts mode   -> (tagSetToList ts, mode, False)

        (parsedFolderSel, incSub) = case ss.ssFolderFilter of
            FolderFilterAll              -> (FolderSelectAll, True)
            FolderFilterRoot             -> (FolderSelectRoot, True)
            FolderFilterPath fp inclSub  -> (FolderSelectPath fp, inclSub)

        rawNextSort :: DocumentSortOrder
        rawNextSort = fromMaybe defaultDocumentSortOrder ss.ssSort

        nextSort :: DocumentSortOrder
        nextSort = case (curFlt.status, rawNextSort) of
            (StatusTrashed, ord) -> ord
            (_, SortDeletedDesc) -> defaultDocumentSortOrder
            (_, SortDeletedAsc)  -> defaultDocumentSortOrder
            (_, ord)             -> ord
    in  FilterState
            { status            = curFlt.status
            , searchInput       = maybe "" toText ss.ssQuery
            , selectedTags      = parsedTags
            , tagFilterMode     = tagMode
            , untaggedOnly      = isUntagged
            , selectedFormat    = ss.ssFormat
            , onlyPinned        = ss.ssPinned
            , folderSelection   = parsedFolderSel
            , includeSubfolders = incSub
            , sortOrder         = nextSort
            }

-- | 現在の 'FilterState' が指定した 'SavedSearch' の条件と一致しているか判定する（アクティブチップ強調用）。
doesFilterMatchSavedSearch :: FilterState -> SavedSearch -> Bool
doesFilterMatchSavedSearch flt ss =
    let applied :: FilterState
        applied = applySavedSearchToFilterState ss flt
    in  Txt.strip flt.searchInput == Txt.strip applied.searchInput
            && Set.fromList flt.selectedTags == Set.fromList applied.selectedTags
            && (length flt.selectedTags < 2 || flt.tagFilterMode == applied.tagFilterMode)
            && flt.untaggedOnly == applied.untaggedOnly
            && flt.selectedFormat == applied.selectedFormat
            && flt.onlyPinned == applied.onlyPinned
            && flt.folderSelection == applied.folderSelection
            && (case flt.folderSelection of FolderSelectPath{} -> flt.includeSubfolders == applied.includeSubfolders; _ -> True)
            && flt.sortOrder == applied.sortOrder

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
      -- ^ サーバ側の総リビジョン件数 (フィルタ適用後)
    , namedOnly           :: !Bool
      -- ^ 名前付きスナップショットのみへ絞り込み中か (M68 Phase 1)
    , revSearchInput      :: !Text
      -- ^ 履歴キーワード検索入力欄の現在文字列 (M68 Phase 1)
    , appliedSearchQuery  :: !Text
      -- ^ 現在一覧へ適用済みの履歴検索キーワード (M68 Phase 1)
    , selectedRevision    :: !(Maybe RevisionNumber)
      -- ^ 選択中のリビジョン番号
    , detailRequestSeq    :: !Int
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
    , compareRequestSeq   :: !Int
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
    , confirmRestoreRev   :: !(Maybe RevisionNumber)
      -- ^ 復元確認モーダル表示中の対象リビジョン番号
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
    { isHistoryOpen       = False
    , documentId          = Nothing
    , listRequestSeq      = 0
    , isLoadingList       = False
    , isLoadingMore       = False
    , revisions           = []
    , totalRevisions      = 0
    , namedOnly           = False
    , revSearchInput      = ""
    , appliedSearchQuery  = ""
    , selectedRevision    = Nothing
    , detailRequestSeq    = 0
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
    , compareRequestSeq   = 0
    , isLoadingCompare    = False
    , compareResult       = Nothing
    , editingMetaRev      = Nothing
    , editNoteInput       = ""
    , editLabelInput      = ""
    , editMetaError       = Nothing
    , isSavingMeta        = False
    , isForkingRev        = False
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
    { diffModalOpen          = False
    , saveDiffContext        = SaveDiffContextLines defaultContextLines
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
    = MergeLoading !Int !DocumentId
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
      -- ^ 保留中の重複競合について上書きまたは既定復元を確定する
    | OpCancelConflict
      -- ^ 保留中の重複競合確認をキャンセルする
    | OpDisableTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを無効化 (拡張コマンドは割り当て解除) する
    | OpResetTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを既定値へ戻す (他操作と競合する場合は確認バナーを提示)
    | OpRequestResetAll
      -- ^ 全カスタムショートカットの一括リセット確認バーを表示する
    | OpCancelResetAll
      -- ^ 全カスタムショートカットの一括リセット確認バーを閉じる
    | OpResetAll
      -- ^ すべてのカスタムショートカットを既定値へ一括リセットする
    | OpExportShortcutsJson
      -- ^ カスタムショートカット定義を JSON ファイルへエクスポートする
    | OpImportShortcutsJson
      -- ^ JSON ファイルからカスタムショートカット定義をインポートする
    | OpUpdateSearchQuery !Text
      -- ^ ショートカット一覧の検索クエリを更新する (M69 Phase 3)
    | OpToggleModifiedOnly
      -- ^ 変更済みショートカットのみ表示フィルタを切り替える (M69 Phase 3)
    | OpToggleReverseLookup
      -- ^ 押下キーによる逆引き検索モードの開始／キャンセルを切り替える (M69 Phase 3)
    | OpClearReverseLookup
      -- ^ キー逆引きフィルタを解除する (M69 Phase 3)
    | OpEnableTouchKeyboardCustomize
      -- ^ 狭幅タッチ端末で外部キーボード利用時のカスタマイズを明示有効化する (M69 Phase 3)
    deriving (Eq)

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
    , macroRepeatSlotId     :: !MacroSlotId
      -- ^ マクロ管理モーダル内の繰り返し再生セクションで選択中のスロット ID
    , macroRepeatCountInput :: !Text
      -- ^ 回数入力欄の生文字列
    , macroRepeatUntilEnd   :: !Bool
      -- ^ 「末尾 (最終行) まで繰り返す」チェック状態
    , macroRepeatError      :: !(Maybe Text)
      -- ^ 繰り返し再生フォーム内のバリデーションエラー
    , macroManagerModalOpen :: !Bool
      -- ^ マクロ管理・繰り返し再生モーダルを開いているか
    , macroNewSlotName      :: !Text
      -- ^ 新規名前付きスロット保存欄の入力値
    , macroRenamingSlotId   :: !(Maybe MacroSlotId)
      -- ^ インライン名前変更中のスロット ID
    , macroRenameInput         :: !Text
      -- ^ インライン名前変更欄の入力値
    , macroConfirmDeleteSlotId :: !(Maybe MacroSlotId)
      -- ^ 2 段階削除確認中のスロット ID (M69 Phase 3)
    , macroManagerError        :: !(Maybe Text)
      -- ^ マクロ管理モーダル内のエラーメッセージ
    } deriving (Eq)

-- | キーボードマクロ実行・UI 状態の初期値。
emptyMacroUiState :: MacroUiState
emptyMacroUiState = MacroUiState
    { macroRecording           = False
    , macroStepCount           = 0
    , macroRecordSeq           = 0
    , macroActiveRecordId      = Nothing
    , macroRecordingSlot       = Nothing
    , macroReplaySeq           = 0
    , macroActiveReplayId      = Nothing
    , macroRepeatSlotId        = quickSlotId
    , macroRepeatCountInput    = "1"
    , macroRepeatUntilEnd      = False
    , macroRepeatError         = Nothing
    , macroManagerModalOpen    = False
    , macroNewSlotName         = ""
    , macroRenamingSlotId      = Nothing
    , macroRenameInput         = ""
    , macroConfirmDeleteSlotId = Nothing
    , macroManagerError        = Nothing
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
    { backupModalOpen        = False
    , zipScope               = ZipScopeAllActive
    , isZipExporting         = False
    , zipExportSeq           = 0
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
    , restoreExistingSeq     = 0
    , isRestoring            = False
    , restoreSeq             = 0
    , restoreProgress        = Nothing
    , restoreLiveCounts      = (0, 0, 0)
    , restoreFirstError      = Nothing
    , restoreReport          = Nothing
    , backupIncludeTrashed     = False
    , backupIncludeRevisions   = False
    , zipBatchFetchUnsupported = False
    }

-- | 認証状態切替・ログアウト時に進行中の世代番号をインクリメントして状態を安全初期化する。
resetBackupZipModalState :: BackupZipModalState -> BackupZipModalState
resetBackupZipModalState bz = initialBackupZipModalState
    { zipExportSeq       = bz.zipExportSeq + 1
    , restoreExistingSeq = bz.restoreExistingSeq + 1
    , restoreSeq         = bz.restoreSeq + 1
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
    { multiImportSeq        :: !Int
      -- ^ キャンセル・再実行・セッション切替時の古い非同期応答を棄却する世代番号
    , multiImportHandle     :: !(Maybe Int)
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
    { multiImportSeq        = 0
    , multiImportHandle     = Nothing
    , multiImportProgress   = Nothing
    , multiImportLiveCounts = (0, 0)
    , multiImportLastDoc    = Nothing
    , multiImportErrorsRev  = []
    }

-- | 認証切替・ログアウト時に世代番号を進めて複数ファイル逐次インポート状態を安全初期化する。
resetMultiImportState :: MultiImportState -> MultiImportState
resetMultiImportState mi = emptyMultiImportState
    { multiImportSeq = mi.multiImportSeq + 1
    }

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
    , availableTagCounts           :: !(Map Tag Int)
      -- ^ 各タグの所属文書件数マップ (M66)
    , availableFolders             :: ![FolderPath]
      -- ^ サーバから取得した既存フォルダ一覧
    , folderCountsResponse         :: !FolderListResponse
      -- ^ フォルダ階層ツリー表示用のフォルダ別件数・ルート未分類件数・合計件数
    , bulkOrganize                 :: !BulkOrganizeState
      -- ^ 複数選択一括操作・フォルダ管理・タグ管理の UI 状態 (M66)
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
    , listSearchDebounceSeq        :: !Int
      -- ^ サイドバー検索入力デバウンスの世代番号 (古い遅延タイマ発火の破棄に使用)
    , isLoadingDocuments           :: !Bool
      -- ^ 文書一覧読み込み中フラグ
    , isLoadingMoreDocuments       :: !Bool
      -- ^ 文書一覧の次ページ追加読み込み中フラグ
    , isCreatingDocument           :: !Bool
      -- ^ 新規文書作成中フラグ
    , isImportingDocument          :: !Bool
      -- ^ ローカルファイルインポート中フラグ
    , bulkExport                   :: !BulkExportState
      -- ^ 全文書 JSON 一括エクスポートの進捗・ストリーミングハンドル・オプション状態
    , bulkTrash                    :: !BulkTrashState
      -- ^ ゴミ箱一括操作および削除確認モーダルの状態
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
    , savingRevisionNote           :: !(Maybe RevisionNote)
      -- ^ 保存送信開始時点の任意リビジョンメモ (通信失敗時のオフラインキュー／409 競合退避へ引き継ぐ; M68 Phase 1)
    , savingSnapshotLabel          :: !(Maybe SnapshotLabel)
      -- ^ 保存送信開始時点の任意スナップショット名 (通信失敗時のオフラインキュー／409 競合退避へ引き継ぐ; M68 Phase 1)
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
    , bridgeSync                   :: !BridgeSyncState
      -- ^ ブラウザ側 JSFFI ブリッジとの重複送信抑止用直近同期スナップショット群
    , previewCache                 :: !PreviewCacheState
      -- ^ Markdown／プレーンテキストプレビューのデバウンス・メモ化キャッシュ状態
    , outline                      :: !OutlineState
      -- ^ ライブアウトラインパネルの開閉および見出しキャッシュ状態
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
    , syncRetryAttempt             :: !Int
      -- ^ 一時通信エラー／5xx／429 に対する指数バックオフ自動再試行の現在回数 (0 = 未予約)
    , syncRetrySeq                 :: !Int
      -- ^ 自動再試行タイマーおよび再接続プローブの世代番号 (古い遅延応答の破棄用)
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
    , docViewModesLoading          :: !Bool
      -- ^ 起動時の IndexedDB 文書別表示モード一覧読み込み (@DocViewModesLoaded@) 完了待ちか
    , docViewModes                 :: !(Map DocumentId EditorViewMode)
      -- ^ 現在ログイン中ユーザーの文書別 Markdown 表示モード記憶キャッシュ (端末内 IndexedDB ローカル保存・サーバ非同期)
    , viewModeTouchedDocIds        :: !(Set DocumentId)
      -- ^ 現セッション内でユーザーが明示的に表示モードを切り替えた文書 ID 集合 (@DocViewModesLoaded@ 遅延到着時の上書き防止)
    , splitFallbackSuppressed      :: !Bool
      -- ^ 狭幅ビューポートへの縮小・狭幅オープンにより 'ModeSplit' が一時的に 'ModeEdit' へフォールバック中か (広幅復帰時の再復元用)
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
    , draftCenter                  :: !DraftCenterState
      -- ^ ドラフトセンターモーダルおよびオプトインのアイドル自動保存世代管理状態 (M68 Phase 2)
    , editorSyncVersion            :: !Int
      -- ^ CodeMirror 6 へ外部変更を同期するたびにインクリメントされるバージョン番号
    , editorStats                  :: !EditorStats
      -- ^ エディタの行数・文字数・カーソル位置
    , writingStats                 :: !WritingStatsState
      -- ^ 執筆統計ポップオーバー・文書別目標文字数・遅延メモ化キャッシュ状態
    , canUndo                      :: !Bool
      -- ^ エディタで Undo 可能か
    , canRedo                      :: !Bool
      -- ^ エディタで Redo 可能か
    , inspectorTab                 :: !(Maybe InspectorTab)
      -- ^ 共通文書インスペクタ（アウトライン／整理・バックリンク／校正診断）の現在アクティブタブ ('Nothing' で閉鎖、M78 RF-UI-03)
    , lastInspectorTab             :: !InspectorTab
      -- ^ インスペクタ再オープン時に復元する直近タブ
    , searchPanel                  :: !SearchPanelState
      -- ^ エディタ内検索・置換パネルの状態
    , revisionHistory              :: !RevisionHistoryState
      -- ^ 過去リビジョン履歴閲覧・復元パネルの状態
    , extRuntime                   :: !ExtensionRuntimeState
      -- ^ 拡張機能パネル・有効化／クイックバー設定・保存前フック・校正診断ランタイム状態 (M5 / M69)
    , quickPalette                 :: !QuickPaletteState
      -- ^ 統合コマンドパレット・文書クイックスイッチャーおよび MRU 履歴状態 (M50 / M65)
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
    , tzOffsetMinutes              :: !Int
      -- ^ ブラウザのローカルタイムゾーンの UTC からのオフセット (分、JST は +540)
    , displaySettings              :: !DisplaySettings
      -- ^ テーマ・エディタ文字サイズの表示設定
    , guestDisplaySettings         :: !DisplaySettings
      -- ^ 未ログイン状態でのゲスト基準表示設定 (ログアウト・アカウント切替時の同期設定分離・復元用)
    , settingsModalTab             :: !(Maybe SettingsTab)
      -- ^ 統合設定モーダル（表示・執筆／拡張機能／ショートカット／アカウント・同期／アプリ情報）の現在アクティブタブ ('Nothing' で閉鎖、M78 RF-UI-01)
    , zenModeActive                :: !Bool
      -- ^ 集中（Zen）モード（ヘッダ・サイドバー・ツールバー・ステータスバー非表示）が有効か
    , headerMenuOpen               :: !Bool
      -- ^ モバイルヘッダのオーバーフローメニューを展開中か
    , listBottomMenuOpen           :: !Bool
      -- ^ モバイル文書一覧下部操作バーの上向きメニューを展開中か (M70 Phase 1)
    , toolbarMenuOpen              :: !Bool
      -- ^ モバイルエディタツールバーの「その他」メニューを展開中か
    , openDocRowMenuId             :: !(Maybe DocumentId)
      -- ^ サイドバー文書一覧で「…」行アクションメニューを展開中の文書 ID
    , listFiltersExpandedOverride  :: !(Maybe Bool)
      -- ^ 文書一覧サイドバーの詳細フィルタ＆フォルダ階層ツリー展開状態のセッション内上書き (全画面幅・全密度で未指定時は折りたたみ)
    , isNarrowViewport             :: !Bool
      -- ^ モバイル狭幅 (@max-width: 899px@) か (@ModeSplit@ フォールバック・手動コンパクト判定用)
    , isCompactViewport            :: !Bool
      -- ^ 小型スマートフォン幅 (@max-width: 600px@) か (拡張クイックバー自動折りたたみ判定用)
    , hasCoarsePointer             :: !Bool
      -- ^ 主入力装置がタッチ等の粗ポインタ (@pointer: coarse@) か
    , hasExternalKeyboard          :: !Bool
      -- ^ 狭幅タッチ端末等で外付けキーボード利用が検出または明示有効化されているか (M69 Phase 3) (文書オープン時の自動フォーカス抑止判定用)
    , browserLocale                :: !ResolvedLocale
      -- ^ 起動時にブラウザの優先言語設定から検出したロケール ('LocaleAuto' 解決用; M70 Phase 3)
    , shortcutPlatform             :: !ShortcutPlatform
      -- ^ 実行環境のショートカット表記プラットフォーム (@PlatformStandard@ / @PlatformMac@)
    , customShortcuts              :: !CustomShortcutMap
      -- ^ ユーザー別のカスタムショートカット設定マップ (標準 38 操作 + 拡張コマンド)
    , macroStore                   :: !MacroStore
      -- ^ ユーザー別のキーボードマクロ複数スロット・直前再生設定
    , macroUiState                 :: !MacroUiState
      -- ^ キーボードマクロ録画・再生・モーダルの実行時状態
    , prefsSync                    :: !PrefsSyncState
      -- ^ マルチ端末ユーザー設定同期 (M54) の状態機械および 3-way マージ用ベースライン保持状態
    , registrationEnabled          :: !Bool
      -- ^ サーバの @GET /api/health@ が報告する新規登録可否フラグ (既定 'True')
    , accountSettings              :: !AccountSettingsState
      -- ^ アカウント設定モーダル (表示名・パスワード・ストレージ使用量・ゴミ箱保持期間・全端末セッション管理) の状態
    , trashRetentionDays           :: !(Maybe Int)
      -- ^ 認証済みユーザーのゴミ箱自動期限削除保持日数 (サイドバーの残り日数バッジ表示用、M71 Phase 1)
    , trashNowUtc                  :: !(Maybe UTCTime)
      -- ^ ゴミ箱残り日数表示の基準 UTC 時刻 (ストレージ使用量取得またはゴミ箱タブ遷移時に更新)
    , exportModalOpen              :: !Bool
      -- ^ 形式変換エクスポートモーダルを開いているか
    , shortcutEditor               :: !ShortcutEditorState
      -- ^ ショートカット一覧モーダル内のカスタマイズ編集・キー録音状態
    , shortcutsTransferError       :: !(Maybe Text)
      -- ^ ショートカット定義 JSON エクスポート／インポート時のエラー文言 (モバイルタッチ端末でも表示維持)
    , exportOptions                :: !ExportConversionOptions
      -- ^ 形式変換エクスポートモーダルで選択中の出力オプション
    , routing                      :: !RoutingState
      -- ^ URL ディープリンク・History API 同期・アプリベースパスのルーティング状態
    , workspaceLoad                :: !WorkspaceLoadState
      -- ^ 文書ダイレクト起動時のオンデマンド遅延ロードおよび初期化確定状態 (M73 Phase 1)
    , versionInfo                  :: !VersionInfoModalState
      -- ^ バージョン情報・Service Worker 稼働状態モーダルの状態
    , backupZip                    :: !BackupZipModalState
      -- ^ JSON / ZIP バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダルの状態
    , importParseFrontmatter       :: !Bool
      -- ^ 通常 @.md@ インポート時に先頭 YAML Frontmatter をメタデータ復元するオプトイン設定 (既定 'False')
    , multiImport                  :: !MultiImportState
      -- ^ 複数ファイル逐次インポートの進捗・セッションハンドル・中断管理状態
    , diffViewMode                 :: !DiffDisplayMode
      -- ^ 差分表示の希望レイアウトモード (Unified / Side-by-Side。狭幅・コンパクト時は実効 Unified へフォールバック)
    , diffBeforeSave               :: !DiffBeforeSaveState
      -- ^ 保存前差分確認モーダルの状態
    , savedSearch                  :: !SavedSearchState
      -- ^ サイドバー横断検索のスニペット・ジャンプ保留および保存済み検索（スマートビュー）状態 (M65)
    , templates                    :: ![DocumentTemplate]
      -- ^ ユーザーの文書テンプレート一覧 (サーバ正本＋IndexedDB オフラインキャッシュ, M66 Phase 3)
    , templateModal                :: !TemplateModalState
      -- ^ 文書テンプレート選択・作成・編集モーダルの UI 状態 (M66 Phase 3)
    , backlinksState               :: !BacklinksState
      -- ^ 現在選択中ドキュメントのバックリンク一覧取得・表示状態 (M67 Phase 3)
    , shareModal                   :: !DocumentShareModalState
      -- ^ 読み取り専用公開リンク共有管理モーダルの UI 状態 (M71 Phase 3)
    , publicShareView              :: !(Maybe PublicShareViewState)
      -- ^ @/shared/<token>@ 公開閲覧ルート表示時の読み取り専用ビュー状態 (M71 Phase 3)
    , viewCache                    :: !ViewCacheState
      -- ^ View 層ホットパスの統合メモ化キャッシュ状態 (M75 Phase 3 / RF-CLH-07)
    } deriving (Eq)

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
            , availableTagCounts           = Map.empty
            , availableFolders             = []
            , folderCountsResponse         = emptyFolderListResponse
            , bulkOrganize                 = emptyBulkOrganizeState
            , collapsedFolders             = Set.empty
            , pinningDocIds                = Set.empty
            , duplicatingDocId             = Nothing
            , documentSummaries            = []
            , totalDocuments               = 0
            , serverListOffset             = 0
            , listRequestSeq               = 0
            , listSearchDebounceSeq        = 0
            , isLoadingDocuments           = False
            , isLoadingMoreDocuments       = False
            , isCreatingDocument           = False
            , isImportingDocument          = False
            , bulkExport                   = emptyBulkExportState
            , bulkTrash                    = emptyBulkTrashState
            , pendingListReloadAfterCreate = False
            , pendingListReloadAfterImport = False
            , openingDocumentId            = Nothing
            , selectedRefreshSeq           = 0
            , autoOpeningDraftId           = Nothing
            , savingDocument               = Nothing
            , savingBaseDocument           = Nothing
            , savingRevisionNote           = Nothing
            , savingSnapshotLabel          = Nothing
            , mutatingDocumentId           = Nothing
            , restoringRevisionDoc         = Nothing
            , selectedDocument             = Nothing
            , draft                        = emptyEditorDraft
            , draftBodyDirty               = False
            , draftMetaDirty               = False
            , hasPendingEditorBody         = False
            , bridgeSync                   = emptyBridgeSyncState
            , previewCache                 = emptyPreviewCacheState
            , outline                      = emptyOutlineState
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
            , syncRetryAttempt             = 0
            , syncRetrySeq                 = 0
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
            , docViewModesLoading          = False
            , docViewModes                 = Map.empty
            , viewModeTouchedDocIds        = Set.empty
            , splitFallbackSuppressed      = False
            , pendingOfflineWrites         = 0
            , failedOfflineWriteDocIds     = Set.empty
            , pendingSaveRollbacks         = Map.empty
            , conflictWriteRollbacks       = Map.empty
            , localDocSeq                  = 0
            , conflictMerge                = Nothing
            , mergeRequestSeq              = 0
            , editorSyncVersion            = 0
            , editorStats                  = emptyEditorStats
            , writingStats                 = emptyWritingStatsState
            , canUndo                      = False
            , canRedo                      = False
            , inspectorTab                 = Nothing
            , lastInspectorTab             = InspectorOutline
            , searchPanel                  = emptySearchPanelState
            , revisionHistory              = emptyRevisionHistoryState
            , extRuntime                   = initialExtensionRuntimeState catalog
            , quickPalette                 = emptyQuickPaletteState
            , pendingNavigation            = Nothing
            , pendingNavAfterSave          = Nothing
            , pendingImportDiscardDocId    = Nothing
            , confirmPermanentDelete       = Nothing
            , lastError                    = Nothing
            , statusNotice                 = Nothing
            , noticeSeqCounter             = 0
            , tzOffsetMinutes              = 0
            , displaySettings              = defaultDisplaySettings
            , guestDisplaySettings         = defaultDisplaySettings
            , settingsModalTab             = Nothing
            , zenModeActive                = False
            , headerMenuOpen               = False
            , listBottomMenuOpen           = False
            , toolbarMenuOpen              = False
            , openDocRowMenuId             = Nothing
            , listFiltersExpandedOverride  = Nothing
            , isNarrowViewport             = False
            , isCompactViewport            = False
            , hasCoarsePointer             = False
            , hasExternalKeyboard          = False
            , browserLocale                = ResolvedLocaleJa
            , shortcutPlatform             = PlatformStandard
            , customShortcuts              = Map.empty
            , macroStore                   = defaultMacroStore
            , macroUiState                 = emptyMacroUiState
            , prefsSync                    = emptyPrefsSyncState
            , registrationEnabled          = True
            , accountSettings              = emptyAccountSettingsState
            , trashRetentionDays           = Nothing
            , trashNowUtc                  = Nothing
            , exportModalOpen              = False
            , shortcutEditor               = emptyShortcutEditorState
            , shortcutsTransferError       = Nothing
            , exportOptions                = defaultExportConversionOptions
            , routing                      = initialRoutingState initBasePath
            , workspaceLoad                = initialWorkspaceLoadState
            , versionInfo                  = emptyVersionInfoModalState
            , backupZip                    = initialBackupZipModalState
            , importParseFrontmatter       = False
            , multiImport                  = emptyMultiImportState
            , diffViewMode                 = DiffModeUnified
            , diffBeforeSave               = initialDiffBeforeSaveState
            , savedSearch                  = emptySavedSearchState
            , templates                    = []
            , templateModal                = emptyTemplateModalState
            , backlinksState               = emptyBacklinksState
            , shareModal                   = emptyDocumentShareModalState
            , publicShareView              = Nothing
            , draftCenter                  = emptyDraftCenterState
            , viewCache                    = emptyViewCacheState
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

-- | 複数選択一括操作・フォルダ管理・タグ管理 UI アクションの集約型 (M66)。
-- 'ClientAction' コンストラクタ肥大化を防ぎ Wasm バイナリサイズを抑える。
data BulkOrganizeAction
    = BulkActToggleSelectMode
      -- ^ 複数選択モードの ON/OFF 切替
    | BulkActToggleDoc !DocumentId
      -- ^ 指定文書の選択状態トグル
    | BulkActSelectAllVisible
      -- ^ 現在表示中の一覧文書を上限 (200 件) まで全選択
    | BulkActClearSelection
      -- ^ 選択中文書をすべて解除
    | BulkActSetPanel !BulkPanelMode
      -- ^ 移動／タグ追加／タグ削除インラインパネルの切替
    | BulkActUpdateFolderInput !Text
      -- ^ 一括フォルダ移動先の入力値更新
    | BulkActUpdateTagsInput !Text
      -- ^ 一括タグ追加／削除の入力値更新
    | BulkActSubmitMoveFolder
      -- ^ 入力欄のフォルダへ選択文書を一括移動 (空欄時はルート)
    | BulkActSubmitMoveToRoot
      -- ^ 選択文書をルート (未分類) へ一括移動
    | BulkActSubmitAddTags
      -- ^ 入力欄のタグ群を選択文書へ一括追加
    | BulkActSubmitRemoveTags
      -- ^ 入力欄のタグ群を選択文書から一括削除
    | BulkActSubmitSetPinned !Bool
      -- ^ 選択文書のピン留め状態を一括設定
    | BulkActSubmitSoftDelete
      -- ^ 選択文書を一括ゴミ箱移動
    | BulkActSubmitRestore
      -- ^ 選択したゴミ箱文書を一括復元
    | BulkActRequestPermanentDelete
      -- ^ 選択したゴミ箱文書の一括完全削除確認モーダルを開く
    | BulkActCancelPermanentDelete
      -- ^ 一括完全削除確認モーダルを閉じる
    | BulkActConfirmPermanentDelete
      -- ^ 選択したゴミ箱文書の一括完全削除を確定実行
    | BulkActOpenFolderManage !FolderPath
      -- ^ 指定フォルダの管理インラインパネルを開く
    | BulkActCloseFolderManage
      -- ^ フォルダ管理インラインパネルを閉じる
    | BulkActUpdateFolderRenameInput !Text
      -- ^ フォルダリネーム先の入力値更新
    | BulkActSubmitRenameFolder
      -- ^ フォルダの一括リネームを実行
    | BulkActSubmitDeleteFolderRoot
      -- ^ フォルダ削除 (ルート退避) を実行
    | BulkActRequestDeleteFolderTrash
      -- ^ フォルダ削除 (配下ゴミ箱移動) の確認状態へ遷移
    | BulkActConfirmDeleteFolderTrash
      -- ^ フォルダ削除 (配下ゴミ箱移動) を確定実行
    | BulkActToggleTagManager
      -- ^ タグ一括管理パネルの開閉
    | BulkActSelectManageTag !Tag
      -- ^ 編集・削除対象のタグを選択
    | BulkActCloseManageTag
      -- ^ タグ個別編集パネルを閉じる
    | BulkActUpdateTagRenameInput !Text
      -- ^ タグリネーム／統合先の入力値更新
    | BulkActSubmitRenameTag
      -- ^ タグの一括リネーム／統合を実行
    | BulkActRequestDeleteTag
      -- ^ タグ一括削除の確認状態へ遷移
    | BulkActConfirmDeleteTag
      -- ^ タグ一括削除を確定実行
    deriving (Eq)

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
    , confirmBulkPermanentDelete :: !Bool
      -- ^ 選択文書の一括完全削除確認モーダル表示中フラグ
    , managingFolder           :: !(Maybe FolderPath)
      -- ^ 現在管理パネルを開いているフォルダパス
    , folderRenameInput        :: !Text
      -- ^ フォルダリネーム先パス入力値
    , confirmingFolderTrashDel :: !Bool
      -- ^ フォルダ削除 (配下ゴミ箱移動) の確認ボタン表示中か
    , tagManagerOpen           :: !Bool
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
    , confirmBulkPermanentDelete = False
    , managingFolder           = Nothing
    , folderRenameInput        = ""
    , confirmingFolderTrashDel = False
    , tagManagerOpen           = False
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

-- | 文書テンプレートモーダルおよびパレット操作の集約アクション型 (M66 Phase 3)。
data TemplateAction
    = TplActOpenModal
      -- ^ テンプレートモーダルを開く
    | TplActCloseModal
      -- ^ テンプレートモーダルを閉じる
    | TplActReload
      -- ^ サーバからテンプレート一覧を再取得する
    | TplActUpdateCreateTitle !Text
      -- ^ 新規文書作成時の任意タイトル入力 (@{{title}}@ 変数用) を更新する
    | TplActTogglePreview !TemplateId
      -- ^ 指定テンプレートの変数展開プレビュー表示を切り替える
    | TplActRequestCreateDoc !TemplateId
      -- ^ 指定テンプレートから新規文書作成を要求する (未保存確認対応・オンライン／オフライン両対応)
    | TplActStartCreate
      -- ^ テンプレート編集モードを解除し新規登録フォームへ戻す
    | TplActStartEdit !TemplateId
      -- ^ 指定テンプレートを編集フォームへ読み込む
    | TplActFillFromCurrentDoc
      -- ^ 現在開いている文書のタイトル・本文・形式・フォルダ・タグをフォームへ取り込む
    | TplActUpdateName !Text
      -- ^ フォーム: テンプレート名を更新する
    | TplActUpdateTitlePattern !Text
      -- ^ フォーム: タイトル雛形を更新する
    | TplActUpdateBodyPattern !Text
      -- ^ フォーム: 本文雛形を更新する
    | TplActUpdateFormat !DocumentFormat
      -- ^ フォーム: 記法フォーマットを更新する
    | TplActUpdateFolder !Text
      -- ^ フォーム: 既定フォルダを更新する
    | TplActUpdateTags !Text
      -- ^ フォーム: 既定タグを更新する
    | TplActSubmitForm
      -- ^ フォームの内容を検証してテンプレートを登録または更新する
    | TplActRequestDelete !TemplateId
      -- ^ 指定テンプレートの削除 2 段階確認を開始する
    | TplActCancelDelete
      -- ^ テンプレート削除の確認状態を解除する
    | TplActConfirmDelete !TemplateId
      -- ^ 指定テンプレートの削除を確定実行する
    deriving (Eq)

-- | 文書テンプレートモーダルの UI 状態 (M66 Phase 3)。
data TemplateModalState = TemplateModalState
    { tplModalOpen        :: !Bool
      -- ^ テンプレートモーダルが開いているか
    , tplServerLoaded     :: !Bool
      -- ^ 現認証セッションで @GET /api/templates@ を 1 回以上正常取得済みか (IndexedDB 遅延到着による上書き防止)
    , tplLoading          :: !Bool
      -- ^ テンプレート一覧取得中か
    , tplSaving           :: !Bool
      -- ^ テンプレート登録・更新 API 送信中か
    , tplDeletingId       :: !(Maybe TemplateId)
      -- ^ 削除 API 送信中のテンプレート ID
    , tplConfirmDeleteId  :: !(Maybe TemplateId)
      -- ^ 削除 2 段階確認中のテンプレート ID
    , tplEditingId        :: !(Maybe TemplateId)
      -- ^ 編集中のテンプレート ID ('Nothing' で新規登録モード)
    , tplPreviewId        :: !(Maybe TemplateId)
      -- ^ 変数展開プレビューを開いているテンプレート ID
    , tplPreviewNow       :: !(Maybe UTCTime)
      -- ^ プレビュー描画用の基準 UTC 時刻
    , tplCreateTitleInput :: !Text
      -- ^ 新規作成時の任意タイトル入力値 (@{{title}}@ 変数へ展開)
    , tplNameInput        :: !Text
      -- ^ フォーム: テンプレート名
    , tplTitleInput       :: !Text
      -- ^ フォーム: タイトル雛形
    , tplBodyInput        :: !Text
      -- ^ フォーム: 本文雛形
    , tplFormatInput      :: !DocumentFormat
      -- ^ フォーム: 記法フォーマット
    , tplFolderInput      :: !Text
      -- ^ フォーム: 既定フォルダパス
    , tplTagsInput        :: !Text
      -- ^ フォーム: 既定タグ (カンマ区切り)
    , tplFormError        :: !(Maybe Text)
      -- ^ フォーム検証または API 失敗エラー文言
    , tplRequestSeq       :: !Int
      -- ^ テンプレート一覧取得の世代番号
    , tplPendingCreateReq :: !(Maybe CreateDocumentRequest)
      -- ^ テンプレートからのオンライン作成失敗時オフラインフォールバック用リクエスト保持
    } deriving (Eq)

-- | 初期状態の 'TemplateModalState'。
emptyTemplateModalState :: TemplateModalState
emptyTemplateModalState = TemplateModalState
    { tplModalOpen        = False
    , tplServerLoaded     = False
    , tplLoading          = False
    , tplSaving           = False
    , tplDeletingId       = Nothing
    , tplConfirmDeleteId  = Nothing
    , tplEditingId        = Nothing
    , tplPreviewId        = Nothing
    , tplPreviewNow       = Nothing
    , tplCreateTitleInput = ""
    , tplNameInput        = ""
    , tplTitleInput       = ""
    , tplBodyInput        = ""
    , tplFormatInput      = defaultDocumentFormat
    , tplFolderInput      = ""
    , tplTagsInput        = ""
    , tplFormError        = Nothing
    , tplRequestSeq       = 0
    , tplPendingCreateReq = Nothing
    }

-- | 認証切替・ログアウト時に世代番号を進めて 'TemplateModalState' を安全初期化する。
resetTemplateModalState :: TemplateModalState -> TemplateModalState
resetTemplateModalState tm = emptyTemplateModalState
    { tplRequestSeq = tm.tplRequestSeq + 1
    }

-- | 現在選択中ドキュメントを参照している他文書（バックリンク）の取得・表示状態 (M67 Phase 3)。
data BacklinksState = BacklinksState
    { backlinksDocId     :: !(Maybe DocumentId)
      -- ^ 現在のバックリンク一覧が対応している対象文書 ID
    , backlinksLoading   :: !Bool
      -- ^ @GET /api/documents/{id}/backlinks@ を取得中か
    , backlinksItems     :: ![BacklinkItem]
      -- ^ 取得またはオフラインキャッシュ算出したバックリンク一覧
    , backlinksTotal     :: !Int
      -- ^ バックリンク総件数
    , backlinksFromCache :: !Bool
      -- ^ オフラインキャッシュからローカル算出した結果か
    , backlinksSeq       :: !Int
      -- ^ バックリンク取得リクエスト世代番号 (古い非同期応答の破棄用)
    } deriving (Eq)

-- | 初期状態の 'BacklinksState'。
emptyBacklinksState :: BacklinksState
emptyBacklinksState = BacklinksState
    { backlinksDocId     = Nothing
    , backlinksLoading   = False
    , backlinksItems     = []
    , backlinksTotal     = 0
    , backlinksFromCache = False
    , backlinksSeq       = 0
    }

-- | 文書切替・認証切替時に世代番号を進めて 'BacklinksState' を安全初期化する。
resetBacklinksState :: BacklinksState -> BacklinksState
resetBacklinksState bs = emptyBacklinksState
    { backlinksSeq = bs.backlinksSeq + 1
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
    { shareModalOpen      :: !Bool
      -- ^ 共有管理モーダルが開いているか
    , shareDocId          :: !(Maybe DocumentId)
      -- ^ 対象文書 ID
    , shareDocTitle       :: !Text
      -- ^ 対象文書タイトル (モーダルヘッダ表示用)
    , shareFetchSeq       :: !Int
      -- ^ 非同期応答レース防止用の単調増加世代番号
    , shareLoading        :: !Bool
      -- ^ @GET /api/documents/{id}/share@ 読み込み中か
    , shareSubmitting     :: !Bool
      -- ^ 作成・更新・再発行・停止 API 実行中か
    , shareStatus         :: !(Maybe DocumentShareStatusResponse)
      -- ^ サーバから取得済みの最新共有ステータス
    , shareOriginUrl      :: !Text
      -- ^ ブラウザの @window.location.origin@ (空文字時は同一オリジン相対パス表示)
    , shareExpiryPreset   :: !ShareExpiryPreset
      -- ^ フォームで選択中の有効期限プリセット
    , sharePasscodeInput  :: !Text
      -- ^ 任意パスコードの入力値 (空文字は未変更またはパスコードなし)
    , shareShowPasscode   :: !Bool
      -- ^ パスコード入力欄を平文表示しているか
    , shareClearPasscode  :: !Bool
      -- ^ 既存パスコード保護を解除するチェックボックス状態
    , shareConfirmRotate  :: !Bool
      -- ^ トークン再発行（旧リンク失効）2 段階確認パネル表示中か
    , shareConfirmStop    :: !Bool
      -- ^ 公開停止 2 段階確認パネル表示中か
    , shareModalError     :: !(Maybe Text)
      -- ^ モーダル内インラインエラーメッセージ
    , shareCopiedNotice   :: !Bool
      -- ^ 直近の URL コピー成功インジケータ
    } deriving (Eq)

-- | 初期状態の 'DocumentShareModalState'。
emptyDocumentShareModalState :: DocumentShareModalState
emptyDocumentShareModalState = DocumentShareModalState
    { shareModalOpen      = False
    , shareDocId          = Nothing
    , shareDocTitle       = ""
    , shareFetchSeq       = 0
    , shareLoading        = False
    , shareSubmitting     = False
    , shareStatus         = Nothing
    , shareOriginUrl      = ""
    , shareExpiryPreset   = ShareExpiryNever
    , sharePasscodeInput  = ""
    , shareShowPasscode   = False
    , shareClearPasscode  = False
    , shareConfirmRotate  = False
    , shareConfirmStop    = False
    , shareModalError     = Nothing
    , shareCopiedNotice   = False
    }

-- | モーダル閉鎖・文書切替・認証切替時に世代番号を進めて 'DocumentShareModalState' を安全初期化する。
resetDocumentShareModalState :: DocumentShareModalState -> DocumentShareModalState
resetDocumentShareModalState sm = emptyDocumentShareModalState
    { shareFetchSeq = sm.shareFetchSeq + 1
    }

-- | 未認証公開閲覧ルート (@/shared/<token>@) のスタンドアロン読み取り専用ビュー状態 (M71 Phase 3)。
data PublicShareViewState = PublicShareViewState
    { pubShareToken            :: !(Maybe ShareToken)
      -- ^ URL から解決した公開共有トークン (不正 URL 時は 'Nothing')
    , pubShareFetchSeq         :: !Int
      -- ^ 非同期取得・解除レース防止用の世代番号
    , pubShareLoading          :: !Bool
      -- ^ @GET /api/public/shared/{token}@ 読み込み中か
    , pubShareUnlocking        :: !Bool
      -- ^ @POST /api/public/shared/{token}/unlock@ 送信中か
    , pubSharePasscodeRequired :: !Bool
      -- ^ パスコード入力待ち状態か
    , pubSharePasscodeInput    :: !Text
      -- ^ 閲覧者が入力中のパスコード
    , pubShareShowPasscode     :: !Bool
      -- ^ パスコード入力欄を平文表示しているか
    , pubShareExpiresAt        :: !(Maybe UTCTime)
      -- ^ 共有リンクの有効期限 (UTC)
    , pubShareDocument         :: !(Maybe PublicSharedDocument)
      -- ^ 閲覧許可済みの読み取り専用文書本体
    , pubShareWritingDirection :: !PreviewWritingDirection
      -- ^ 公開閲覧ページの横書き／縦書き表示方向
    , pubShareErrorMessage     :: !(Maybe Text)
      -- ^ ネットワーク障害・通信エラー等の表示文言
    , pubShareNotFound         :: !Bool
      -- ^ トークン無効・停止済み・期限切れ (HTTP 404 または不正 URL) か
    , pubShareUnlockError      :: !(Maybe Text)
      -- ^ パスコード照合失敗・レート制限等のフォーム内インラインエラー
    } deriving (Eq)

-- | 有効な 'ShareToken' で公開閲覧ルートへ遷移した直後の読み込み状態を生成する。
initialPublicShareViewState :: Int -> PreviewWritingDirection -> ShareToken -> PublicShareViewState
initialPublicShareViewState seqNo initDir tok = PublicShareViewState
    { pubShareToken            = Just tok
    , pubShareFetchSeq         = seqNo
    , pubShareLoading          = True
    , pubShareUnlocking        = False
    , pubSharePasscodeRequired = False
    , pubSharePasscodeInput    = ""
    , pubShareShowPasscode     = False
    , pubShareExpiresAt        = Nothing
    , pubShareDocument         = Nothing
    , pubShareWritingDirection = initDir
    , pubShareErrorMessage     = Nothing
    , pubShareNotFound         = False
    , pubShareUnlockError      = Nothing
    }

-- | 不正な @/shared/...@ URL で公開閲覧ルートへ遷移した際の 404 表示状態を生成する。
notFoundPublicShareViewState :: Int -> PreviewWritingDirection -> PublicShareViewState
notFoundPublicShareViewState seqNo initDir = PublicShareViewState
    { pubShareToken            = Nothing
    , pubShareFetchSeq         = seqNo
    , pubShareLoading          = False
    , pubShareUnlocking        = False
    , pubSharePasscodeRequired = False
    , pubSharePasscodeInput    = ""
    , pubShareShowPasscode     = False
    , pubShareExpiresAt        = Nothing
    , pubShareDocument         = Nothing
    , pubShareWritingDirection = initDir
    , pubShareErrorMessage     = Nothing
    , pubShareNotFound         = True
    , pubShareUnlockError      = Nothing
    }

-- | 公開共有リンク管理モーダルおよび公開閲覧ビューのサブアクション型 (M71 Phase 3)。
data ShareAction
    = ShareActOpenModal
      -- ^ 現在選択中の文書の公開共有リンク管理モーダルを開く
    | ShareActCloseModal
      -- ^ 公開共有リンク管理モーダルを閉じる
    | ShareActOriginLoaded !Int !Text
      -- ^ ブラウザの @window.location.origin@ 読み取り完了 (モーダル世代番号, オリジン文字列)
    | ShareActStatusLoaded !Int !Int !DocumentId !(Either ApiClientError DocumentShareStatusResponse)
      -- ^ @GET /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 対象文書 ID, 結果)
    | ShareActSelectExpiry !ShareExpiryPreset
      -- ^ 有効期限プリセットを選択する
    | ShareActInputPasscode !Text
      -- ^ 任意パスコード入力欄の値を更新する
    | ShareActTogglePasscodeVisibility
      -- ^ パスコード入力欄の表示／非表示を切り替える
    | ShareActToggleClearPasscode !Bool
      -- ^ 既存パスコード保護解除チェックボックスを切り替える
    | ShareActSubmit
      -- ^ 公開リンクの新規作成または設定更新 (@POST /api/documents/{id}/share@) を送信する
    | ShareActRequestRotate
      -- ^ トークン再発行（旧リンク失効）2 段階確認パネルを開く
    | ShareActCancelRotate
      -- ^ トークン再発行 2 段階確認をキャンセルする
    | ShareActConfirmRotate
      -- ^ トークン再発行を確定送信 (@rotate_token: true@) する
    | ShareActSaved !Int !Int !DocumentId !Bool !(Either ApiClientError DocumentShareStatusResponse)
      -- ^ @POST /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 文書 ID, 再発行か, 結果)
    | ShareActRequestStop
      -- ^ 公開停止 2 段階確認パネルを開く
    | ShareActCancelStop
      -- ^ 公開停止 2 段階確認をキャンセルする
    | ShareActConfirmStop
      -- ^ 公開停止を確定送信 (@DELETE /api/documents/{id}/share@) する
    | ShareActDeleted !Int !Int !DocumentId !(Either ApiClientError ())
      -- ^ @DELETE /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 文書 ID, 結果)
    | ShareActCopyUrl
      -- ^ 公開共有 URL をクリップボードへコピーする
    | ShareActUrlCopied !Int !(Either Text ())
      -- ^ 公開共有 URL コピー結果 (モーダル世代, 結果)
    | ShareActPublicLoaded !Int !ShareToken !(Either ApiClientError PublicSharedDocumentResponse)
      -- ^ @GET /api/public/shared/{token}@ の応答受信 (ビュー世代, トークン, 結果)
    | ShareActPublicInputPasscode !Text
      -- ^ 公開閲覧ページのパスコード入力欄を更新する
    | ShareActPublicTogglePasscodeVisibility
      -- ^ 公開閲覧ページのパスコード入力欄表示／非表示を切り替える
    | ShareActPublicSubmitUnlock
      -- ^ 公開閲覧ページのパスコード解除 (@POST /api/public/shared/{token}/unlock@) を送信する
    | ShareActPublicUnlocked !Int !ShareToken !(Either ApiClientError PublicSharedDocumentResponse)
      -- ^ @POST /api/public/shared/{token}/unlock@ の応答受信 (ビュー世代, トークン, 結果)
    | ShareActPublicToggleWritingDirection
      -- ^ 公開閲覧ページの横書き／縦書き表示を切り替える
    | ShareActPublicRetry
      -- ^ 公開文書読み込みエラー時の再試行
    | ShareActPublicExit
      -- ^ 公開閲覧ページからアプリ本体 (@RouteHome@) へ戻る
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show NoticePersistence
deriving instance Show StatusNotice
deriving instance Show ConnectionStatus
deriving instance Show AuthFormMode
deriving instance Show SettingsTab
deriving instance Show InspectorTab
deriving instance Show ServerVersionLoadState
deriving instance Show VersionComparison
deriving instance Show VersionInfoModalState
deriving instance Show AuthState
deriving instance Show MobilePane
deriving instance Show PendingNavigation
deriving instance Show FilterState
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
deriving instance Show ShortcutEditorOp
deriving instance Show ShortcutEditorState
deriving instance Show MacroUiState
deriving instance Show BackupRestoreReport
deriving instance Show BackupZipModalState
deriving instance Show MultiImportState
deriving instance Show ClientState
deriving instance Show FolderSuggestionItem
deriving instance Show TagSuggestionItem
deriving instance Show BulkPanelMode
deriving instance Show BulkOrganizeAction
deriving instance Show BulkOrganizeState
deriving instance Show TemplateAction
deriving instance Show TemplateModalState
deriving instance Show BacklinksState
deriving instance Show ShareExpiryPreset

instance Show DocumentShareModalState where
    show st =
        "DocumentShareModalState {shareModalOpen = " <> show st.shareModalOpen
            <> ", shareDocId = " <> show st.shareDocId
            <> ", shareDocTitle = " <> show st.shareDocTitle
            <> ", shareFetchSeq = " <> show st.shareFetchSeq
            <> ", shareLoading = " <> show st.shareLoading
            <> ", shareSubmitting = " <> show st.shareSubmitting
            <> ", shareStatus = " <> show st.shareStatus
            <> ", shareOriginUrl = " <> show st.shareOriginUrl
            <> ", shareExpiryPreset = " <> show st.shareExpiryPreset
            <> ", sharePasscodeInput = " <> (if Txt.null st.sharePasscodeInput then "\"\"" else "\"<redacted>\"")
            <> ", shareShowPasscode = " <> show st.shareShowPasscode
            <> ", shareClearPasscode = " <> show st.shareClearPasscode
            <> ", shareConfirmRotate = " <> show st.shareConfirmRotate
            <> ", shareConfirmStop = " <> show st.shareConfirmStop
            <> ", shareModalError = " <> show st.shareModalError
            <> ", shareCopiedNotice = " <> show st.shareCopiedNotice
            <> "}"

instance Show PublicShareViewState where
    show st =
        "PublicShareViewState {pubShareToken = " <> show st.pubShareToken
            <> ", pubShareFetchSeq = " <> show st.pubShareFetchSeq
            <> ", pubShareLoading = " <> show st.pubShareLoading
            <> ", pubShareUnlocking = " <> show st.pubShareUnlocking
            <> ", pubSharePasscodeRequired = " <> show st.pubSharePasscodeRequired
            <> ", pubSharePasscodeInput = " <> (if Txt.null st.pubSharePasscodeInput then "\"\"" else "\"<redacted>\"")
            <> ", pubShareShowPasscode = " <> show st.pubShareShowPasscode
            <> ", pubShareExpiresAt = " <> show st.pubShareExpiresAt
            <> ", pubShareDocument = " <> show st.pubShareDocument
            <> ", pubShareWritingDirection = " <> show st.pubShareWritingDirection
            <> ", pubShareErrorMessage = " <> show st.pubShareErrorMessage
            <> ", pubShareNotFound = " <> show st.pubShareNotFound
            <> ", pubShareUnlockError = " <> show st.pubShareUnlockError
            <> "}"

instance Show ShareAction where
    show ShareActOpenModal                      = "ShareActOpenModal"
    show ShareActCloseModal                     = "ShareActCloseModal"
    show (ShareActOriginLoaded sq orig)         = "ShareActOriginLoaded " <> show sq <> " " <> show orig
    show (ShareActStatusLoaded a b c d)         = "ShareActStatusLoaded " <> show a <> " " <> show b <> " " <> show c <> " " <> show d
    show (ShareActSelectExpiry p)               = "ShareActSelectExpiry " <> show p
    show (ShareActInputPasscode _)              = "ShareActInputPasscode \"<redacted>\""
    show ShareActTogglePasscodeVisibility       = "ShareActTogglePasscodeVisibility"
    show (ShareActToggleClearPasscode b)        = "ShareActToggleClearPasscode " <> show b
    show ShareActSubmit                         = "ShareActSubmit"
    show ShareActRequestRotate                  = "ShareActRequestRotate"
    show ShareActCancelRotate                   = "ShareActCancelRotate"
    show ShareActConfirmRotate                  = "ShareActConfirmRotate"
    show (ShareActSaved a b c d e)              = "ShareActSaved " <> show a <> " " <> show b <> " " <> show c <> " " <> show d <> " " <> show e
    show ShareActRequestStop                    = "ShareActRequestStop"
    show ShareActCancelStop                     = "ShareActCancelStop"
    show ShareActConfirmStop                    = "ShareActConfirmStop"
    show (ShareActDeleted a b c d)              = "ShareActDeleted " <> show a <> " " <> show b <> " " <> show c <> " " <> show d
    show ShareActCopyUrl                        = "ShareActCopyUrl"
    show (ShareActUrlCopied sq r)               = "ShareActUrlCopied " <> show sq <> " " <> show r
    show (ShareActPublicLoaded sq tok r)        = "ShareActPublicLoaded " <> show sq <> " " <> show tok <> " " <> show r
    show (ShareActPublicInputPasscode _)        = "ShareActPublicInputPasscode \"<redacted>\""
    show ShareActPublicTogglePasscodeVisibility = "ShareActPublicTogglePasscodeVisibility"
    show ShareActPublicSubmitUnlock             = "ShareActPublicSubmitUnlock"
    show (ShareActPublicUnlocked sq tok r)      = "ShareActPublicUnlocked " <> show sq <> " " <> show tok <> " " <> show r
    show ShareActPublicToggleWritingDirection   = "ShareActPublicToggleWritingDirection"
    show ShareActPublicRetry                    = "ShareActPublicRetry"
    show ShareActPublicExit                     = "ShareActPublicExit"
#endif

