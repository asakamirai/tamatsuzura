{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | セッション切替・ワークスペース初期化・選択文書リセット・スティッキールートエラー判定を担う
-- 純粋ヘルパ群 (M79 RF-CLH-06)。
module TamaTsuzura.Client.State.SessionReset
    ( -- * セッション所有者抽出・ワークスペースリセット
      sessionOrPriorUserId
    , resetWorkspaceForUnauthenticated
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForAuthenticated
      -- * ドラフト所有者絞り込み・選択文書リセット・ルートエラー判定
    , filterDraftsForOwner
    , clearSelectedDocumentState
    , isStickyRouteError
    ) where

import           Control.Applicative                ((<|>))
import qualified Data.Map.Strict                    as Map
import           Data.Maybe                         (fromMaybe, isJust)
import           Data.Text                          (Text)
import           TamaTsuzura.Client.DraftStorage
    ( DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( defaultReadingSpeedCpm
    , emptyWritingStats
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.Ids
    ( nextReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.OfflineSync
    ( DisplaySettings
    , NetworkStatus(..)
    , resetSyncedDisplayToBaseline
    )
import qualified TamaTsuzura.Client.OfflineSync          as OS
    ( SessionUiSnapshot(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveMenu(..)
    , ActiveModal(..)
    , AuthFormState
    , BridgeSyncState(..)
    , ClientState(..)
    , DeviceState(..)
    , DiffRenderSlot(..)
    , EditorViewMode(..)
    , ExtensionRuntimeState(..)
    , NoticePersistence
    , PreviewCacheState(..)
    , PriorSessionAuth(..)
    , QuickPaletteState(..)
    , RoutingState(..)
    , SessionResetCounters
    , SessionState(..)
    , SettingsTab(..)
    , VersionInfoModalState(..)
    , ViewCacheState(..)
    , WorkspaceAuthMode(..)
    , WsAccountState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , advanceResetCountersFrom
    , authModeUserId
    , closeDiffBeforeSaveModal
    , closeDocumentShareModal
    , closeModalIf
    , effectiveCachedDocCap
    , emptySearchPanelState
    , emptyVersionInfoModalState
    , freshWorkspaceState
    , isExtParamPromptModal
    , modifyWorkspace
    , resetBacklinksState
    , resetRevisionHistory
    , resetRoutingTransientState
    )
import           TamaTsuzura.Client.State.UiHelpers (setMaybeNotice)
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document        (DocumentFormat(..))

-- | 現在のワークスペースまたは公開共有遷移前の認証スナップショットから所有者 'UserId' を取り出す。
sessionOrPriorUserId :: SessionState -> Maybe UserId
sessionOrPriorUserId (SessionWorkspace mode _)                 = Just (authModeUserId mode)
sessionOrPriorUserId (SessionPublicShare _ (PriorOnline s) _)  = Just s.user.id
sessionOrPriorUserId (SessionPublicShare _ (PriorOffline u) _) = Just u.id
sessionOrPriorUserId _                                         = Nothing

-- | ワークスペース上の全ユーザーデータを破棄し、未認証状態へ戻すための純粋リセット関数。
-- 'SessionUnauthenticated' へ切り替えることで 'WorkspaceState' 自体を型レベルで破棄し、
-- @authSessionSeq@ および 'SessionResetCounters' を進めて旧セッションの遅延応答による状態汚染を構造的に遮断する。
resetWorkspaceForUnauthenticated ::
       AuthFormState
    -> Maybe Text
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForUnauthenticated nextForm mErr mNotice state =
    let dev :: DeviceState
        dev = state.device

        nextDisplay :: DisplaySettings
        nextDisplay =
            if isJust (sessionOrPriorUserId state.session)
                then resetSyncedDisplayToBaseline dev.guestDisplaySettings dev.displaySettings
                else dev.displaySettings

        nextDev :: DeviceState
        nextDev = dev
            { authSessionSeq          = nextSessionSeq dev.authSessionSeq
            , displaySettings         = nextDisplay
            , routing                 = resetRoutingTransientState dev.routing
            , bridgeSync              = dev.bridgeSync { lastSyncedSessionUi = Nothing }
            , editorSyncVersion       = dev.editorSyncVersion + 1
            , lastError               = mErr <|> dev.routing.pendingRouteError
            , versionInfo             = emptyVersionInfoModalState { fetchSeq = nextReqSeq dev.versionInfo.fetchSeq }
            , storagePersistRequested = False
            , bootSessionUi           = Nothing
            , resetCounters           = advanceResetCountersFrom state
            }
    in  setMaybeNotice mNotice ClientState
            { device  = nextDev
            , session = SessionUnauthenticated nextForm Nothing False
            }

-- | ワークスペース切替（オンライン／オフライン）に共通する 'DeviceState' 初期化と新 'WorkspaceState' 生成。
resetForWorkspaceMode ::
       WorkspaceAuthMode
    -> Maybe NetworkStatus
    -> Bool
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetForWorkspaceMode nextMode mNextNet isOfflineCache mNotice state =
    let dev :: DeviceState
        dev = state.device

        nextUid :: UserId
        nextUid = authModeUserId nextMode

        nextDisplay :: DisplaySettings
        nextDisplay = case sessionOrPriorUserId state.session of
            Just prevUid | prevUid /= nextUid ->
                resetSyncedDisplayToBaseline dev.guestDisplaySettings dev.displaySettings
            _ -> dev.displaySettings

        nextCounters :: SessionResetCounters
        nextCounters = advanceResetCountersFrom state

        nextWs :: WorkspaceState
        nextWs = freshWorkspaceState
            dev.extensionCatalog
            nextCounters
            (isJust dev.routing.pendingDeepLinkDocId)
            isOfflineCache
            (effectiveCachedDocCap dev)

        nextBootSessionUi :: Maybe OS.SessionUiSnapshot
        nextBootSessionUi = case dev.bootSessionUi of
            Just snap | snap.ownerId == nextUid -> Just snap
            _                                   -> Nothing

        nextDev :: DeviceState
        nextDev = dev
            { authSessionSeq          = nextSessionSeq dev.authSessionSeq
            , displaySettings         = nextDisplay
            , networkStatus           = fromMaybe dev.networkStatus mNextNet
            , routing                 = resetRoutingTransientState dev.routing
            , bridgeSync              = dev.bridgeSync { lastSyncedSessionUi = Nothing }
            , editorSyncVersion       = dev.editorSyncVersion + 1
            , lastError               = dev.routing.pendingRouteError
            , versionInfo             = emptyVersionInfoModalState { fetchSeq = nextReqSeq dev.versionInfo.fetchSeq }
            , storagePersistRequested = False
            , bootSessionUi           = nextBootSessionUi
            , resetCounters           = nextCounters
            }
    in  setMaybeNotice mNotice ClientState
            { device  = nextDev
            , session = SessionWorkspace nextMode nextWs
            }

-- | オフライン起動時にキャッシュ済みユーザープロフィールからローカルワークスペースを初期化する。
-- CSRF トークンを持たない 'ModeOffline' 状態とし、オフラインキャッシュ一覧表示モードを有効化する。
resetWorkspaceForOfflineCached ::
       UserProfile
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForOfflineCached profile =
    resetForWorkspaceMode (ModeOffline profile) (Just NetworkOffline) True

-- | 新たな認証セッション確立時にワークスペース上の旧ユーザー状態を初期化し、新セッションの実行準備を整える。
resetWorkspaceForAuthenticated ::
       AuthSessionResponse
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForAuthenticated session =
    resetForWorkspaceMode (ModeOnline session) Nothing False

-- | IndexedDB から読み込んだドラフト一覧を、指定された所有ユーザー ID に一致するものだけに絞り込む。
filterDraftsForOwner :: UserId -> [StoredDraft] -> [StoredDraft]
filterDraftsForOwner uid = filter (\ sd -> sd.ownerId == Just uid)

-- | 現在選択中の文書・編集ドラフト・ダーティフラグ・関連パネル状態をすべてクリアする。
clearSelectedDocumentState :: ClientState -> ClientState
clearSelectedDocumentState =
    closeDocumentShareModal
        . closeDiffBeforeSaveModal
        . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalCommandPalette || m == ModalExport || isExtParamPromptModal m)
        . modifyWorkspace clearWs
  where
    clearWs :: WorkspaceState -> WorkspaceState
    clearWs ws = ws
        { editor  = ws.editor
            { activeEditor            = Nothing
            , editorViewMode          = ModeEdit
            , splitFallbackSuppressed = False
            , searchPanel             = emptySearchPanelState
            , writingStats            = ws.editor.writingStats
            { goalInput                = ""
            , goalInputError           = Nothing
            , cachedWritingStatsSource = ""
            , cachedWritingStatsFormat = FormatMarkdown
            , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
            , cachedWritingStats       = emptyWritingStats
            , writingStatsDebounceSeq  = nextReqSeq ws.editor.writingStats.writingStatsDebounceSeq
            }
            , previewCache            = ws.editor.previewCache { previewDebounceSeq = nextReqSeq ws.editor.previewCache.previewDebounceSeq }
            }
        , drafts  = ws.drafts
            { draftSyncState     = DraftSyncIdle
            , restoredDraftDocId = Nothing
            , staleDraftPrompt   = Nothing
            , backlinksState     = resetBacklinksState ws.drafts.backlinksState
            }
        , ui      = ws.ui
            { inspectorTab = Nothing
            , activeMenu   = if ws.ui.activeMenu == Just MenuWritingStats then Nothing else ws.ui.activeMenu
            }
        , tools   = ws.tools
            { revisionHistory = resetRevisionHistory ws.tools.revisionHistory
            , extRuntime      = ws.tools.extRuntime
            { lintDiagnostics = []
            , lastLintCommand = Nothing
            }
            , quickPalette    = ws.tools.quickPalette
            { commandPaletteQuery = ""
            }
            }
        , account = ws.account
            { viewCache = ws.account.viewCache
            { vcDraftBodySeq = ws.account.viewCache.vcDraftBodySeq + 1
            , vcExportModal  = Nothing
            , vcPalette      = Nothing
            , vcDiffRender   = Map.delete DiffSlotRevDetail
                (Map.delete DiffSlotRevCompare
                    (Map.delete DiffSlotRevDraft
                        (Map.delete DiffSlotSaveDiff ws.account.viewCache.vcDiffRender)))
            }
            }
        }

-- | 一覧取得・オフラインキャッシュ反映時に上書き消去すべきでないルーティング／ディープリンク・一括取込中断由来エラーかを判定する。
isStickyRouteError :: UiMessages -> Maybe Text -> Bool
isStickyRouteError msgs mErr =
    mErr == Just msgs.errInvalidDocumentUrl
        || mErr == Just msgs.errDeepLinkUnavailable
        || mErr == Just msgs.errDeepLinkOfflineUnavailable
        || mErr == Just msgs.backupZipUi.noticeMultiImportQuotaStopped
        || mErr == Just msgs.backupZipUi.noticeMultiImportOfflineStopped
