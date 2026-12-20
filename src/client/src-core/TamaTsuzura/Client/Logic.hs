-- | クライアント状態の純粋遷移ロジック公開ファサード。
-- 認証・拡張適用・文書／ドラフト／オフライン／エディタイベント・リビジョン履歴の各責務は
-- @TamaTsuzura.Client.Logic.*@ サブモジュールに分割し、本モジュールから既存の公開 API をすべて再エクスポートする。
module TamaTsuzura.Client.Logic
    ( -- * 認証・ヘルスチェック
      applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , applyHealthResult
      -- * 拡張コマンド・保存フック・診断 Quick Fix・マクロリプレイ
    , ExtensionApplyResult(..)
    , applyExtensionCommand
    , applyExtensionCommandFull
    , runSaveHooksBeforeSave
    , applyDiagnosticQuickFixToBody
    , applyAllDiagnosticQuickFixesToBody
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
      -- * 文書一覧・CRUD・ドラフト・オフライン同期・エディタイベント
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyOfflineSummariesLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , setDocPinned
    , applyPinFlagToState
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyEditorEvent
      -- * リビジョン履歴・比較・復元
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    ) where

import TamaTsuzura.Client.Logic.Auth
    ( applyAuthSessionChecked
    , applyAuthSubmitted
    , applyHealthResult
    , applySessionExpired
    )
import TamaTsuzura.Client.Logic.Documents
    ( applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentPermanentlyDeleted
    , applyDocumentPinned
    , applyDocumentRestored
    , applyDocumentSaved
    , applyDocumentSoftDeleted
    , applyDocumentsResult
    , applyDraftStorageEvent
    , applyDraftsLoaded
    , applyEditorEvent
    , applyFoldersResult
    , applyMoreDocumentsResult
    , applyNetworkStatusChanged
    , applyOfflineStoreLoaded
    , applyOfflineSummariesLoaded
    , applyPinFlagToState
    , applyTagsResult
    , setDocPinned
    )
import TamaTsuzura.Client.Logic.Extensions
    ( ExtensionApplyResult(..)
    , applyAllDiagnosticQuickFixesToBody
    , applyDiagnosticQuickFixToBody
    , applyExtensionCommand
    , applyExtensionCommandFull
    , formatMacroReplayFinishNotice
    , runExtensionCommandForMacroReplay
    , runSaveHooksBeforeSave
    )
import TamaTsuzura.Client.Logic.Revisions
    ( applyRevisionCompareLoaded
    , applyRevisionDetailLoaded
    , applyRevisionListLoaded
    , applyRevisionMetaSaved
    , applyRevisionRestored
    )
