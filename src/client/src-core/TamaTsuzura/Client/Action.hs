{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Action
    ( ClientAction(..)
    , SwrBootPayload(..)
    , LifecycleAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , PaletteAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    , ActionEffects(..)
    , noSideEffects
    , docTimestampEffects
    , workspaceMutationEffects
    , workspaceLinkEffects
    , ShortcutEditorAction(..)
    , BulkOrganizeAction(..)
    , TemplateAction(..)
    , ShareAction(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , isAppCommandDisabled
    , isExtensionCommandDisabled
    , isMacroBasicCommandDisabled
    , isMacroSlotCommandDisabled
    , buildPaletteCommands
    , paletteCommandKeyToAction
    , isPaletteCandidateInvariantAction
    , classifyAction
    , mayAffectDocTimestamps
    , syncPaletteCandidatesCache
    , resolvePaletteDocCandidates
    , resolvePaletteCommandCandidates
    , resolvePaletteHeadingCandidates
    , requiresPendingBodyFlush
    , mayAffectPreview
    , mayAffectWritingStats
    , shouldCloseOverflowMenus
    , mayChangeSelectedDocument
    , mayAffectDocLinkCandidates
    , EscapeResolution(..)
    , resolveEscapeModalAction
    , resolveEscapeAction
    , resolveCloseWatcherAction
    , resolveMergeShortcutAction
    , buildUiKeyContext
    ) where

import qualified Data.Map.Strict                       as Map
import           Data.Maybe                            (fromMaybe, isJust, isNothing)
import qualified Data.Set                              as Set
import           Data.Text                             (Text)
import qualified Data.Text                             as Txt
import           TamaTsuzura.Client.Action.Classify
    ( ActionEffects(..)
    , classifyAccountSettings
    , classifyAuth
    , classifyBackupZip
    , classifyBulkOrganize
    , classifyDisplay
    , classifyDocuments
    , classifyDraftCenterMerge
    , classifyEditor
    , classifyExportModal
    , classifyExtension
    , classifyLifecycle
    , classifyMacro
    , classifyOfflineSync
    , classifyPalette
    , classifyPrefsSync
    , classifyRevisionDiff
    , classifyShare
    , classifyShortcutEditor
    , classifyTemplate
    , classifyVersionInfo
    , docTimestampEffects
    , noSideEffects
    , workspaceLinkEffects
    , workspaceMutationEffects
    )
import           TamaTsuzura.Client.Action.CoreActions
    ( AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    , SwrBootPayload(..)
    )
import           TamaTsuzura.Client.Action.SubActions
    ( AccountSettingsAction(..)
    , BackupZipAction(..)
    , BulkOrganizeAction(..)
    , DraftCenterMergeAction(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    , ShareAction(..)
    , ShortcutEditorAction(..)
    , TemplateAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , MenuFocusTarget(..)
    , MergeShortcutKey(..)
    , PendingEditorBody(..)
    , UiKeyContext(..)
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , PaletteUiMessages(..)
    , ResolvedLocale(..)
    , ShareUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , localizeText
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStore(..)
    , findMacroSlot
    , getActiveMacroSlot
    , quickSlotId
    , summarizeMacroStep
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandCategory(..)
    , AppCommandId(..)
    , EffectivePaletteInput(..)
    , MacroBasicCommand(..)
    , PaletteCommandKey(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , macroBasicCommandKey
    , rankQuickCommandCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts          (ShortcutId(..))
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveMenu(..)
    , ActiveModal(..)
    , BackupZipModalState(..)
    , BulkExportState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , ConflictMergeState(..)
    , DeviceState(..)
    , DocumentShareModalState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , MacroUiState(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , PaletteCandidatesCache(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , SessionState(..)
    , PruneRevisionsModalState(..)
    , SettingsTab(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , ViewCacheState(..)
    , WsAccountState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , authModeSession
    , isCommandPaletteOpen
    , isPublicShareSession
    , isWorkspaceSession
    , modifyWorkspace
    , settingsModalTabMaybe
    , withWorkspaceOr
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , hasBlockingModalOpen
    , isEditorPaneVisible
    , isSettingsModalBusy
    , isSettingsTabOpen
    , isSwrPending
    , resolveStateLocale
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , DocumentId
    , isTrashed
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , resolveConflictBlock
    )
import           TamaTsuzura.Common.Quantity           (ConflictIndex, zeroConflictIndex)
import           TamaTsuzura.Common.Template           (DocumentTemplate(..))
import           TamaTsuzura.Common.Text               (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , isMarkdownOnlyScope
    )

-- | クライアント MVU ループで処理するトップレベルアクション (M79 RF-CLH-05)。
-- 各ドメインのサブアクション型へ階層化し、'classifyAction' および 'App.updateClientCore' を
-- 21 枝の完全網羅ルーティングに保つ。
data ClientAction
    = LifecycleAct !LifecycleAction
      -- ^ 起動・ルーティング・ビューポート・タブ可視性・PWA・SWR・ワークスペース初期ブートストラップ操作
    | AuthAct !AuthAction
      -- ^ ヘルスチェック・認証セッション確認・ログイン／登録フォーム・ログアウト操作
    | DisplayAct !DisplayAction
      -- ^ 表示設定・設定モーダル・インスペクタ・メニュー・集中モード・アウトライン・トースト通知操作
    | DocumentsAct !DocumentsAction
      -- ^ 文書一覧・検索フィルタ・保存検索・ピン・複製・開閉・作成・編集メタデータ・保存・ゴミ箱・文書間リンク操作
    | EditorAct !EditorAction
      -- ^ CodeMirror 6 編集・Markdown 整形・検索置換・印刷・プレビュー・執筆目標統計操作
    | ExtensionAct !ExtensionAction
      -- ^ 拡張機能パネル・有効化・パラメータ・クイックバー・保存フック・Lint 診断・コマンド実行操作
    | PaletteAct !PaletteAction
      -- ^ コマンドパレット・クイックスイッチャー・行ジャンプ操作
    | OfflineSyncAct !OfflineSyncAction
      -- ^ ネットワーク状態・IndexedDB オフラインキャッシュ・未同期保存キュー・クロスタブ同期・競合・ドラフト操作
    | PrefsSyncAct !PrefsSyncAction
      -- ^ ユーザー設定・テンプレートキャッシュ・最近開いた文書・カーソル位置の同期操作
    | ShortcutEditorAct !ShortcutEditorAction
      -- ^ ショートカット一覧モーダル内のカスタマイズ編集・録音・リセット・JSON 入出力操作
    | BulkOrganizeAct !BulkOrganizeAction
      -- ^ 複数選択一括操作・フォルダ管理・タグ管理操作 (M66)
    | TemplateAct !TemplateAction
      -- ^ 文書テンプレート管理・新規作成・API 応答操作 (M66 Phase 3)
    | ShareAct !ShareAction
      -- ^ 読み取り専用公開リンク共有モーダル・公開閲覧ビュー操作 (M71 Phase 3)
    | VersionInfoAct !VersionInfoAction
      -- ^ バージョン情報・SW 診断・キャッシュ再構築モーダル操作 (M38 / M72 Phase 3)
    | ExportModalAct !ExportModalAction
      -- ^ 形式変換エクスポートモーダル・コピー・単体エクスポート操作 (M46 / M49 / M67 / M72 Phase 3)
    | AccountSettingsAct !AccountSettingsAction
      -- ^ アカウント設定モーダル操作 (M13 / M71 / M72 Phase 3)
    | MacroAct !MacroAction
      -- ^ キーボードマクロ録画・再生・繰り返し・スロット管理・JSON 入出力操作 (M43 / M54 / M69 / M72 Phase 3)
    | BackupZipAct !BackupZipAction
      -- ^ 全文書バックアップ・ZIP エクスポート・インポート・JSON/ZIP 復元操作 (M52 / M66 / M68 / M72 Phase 3)
    | RevisionDiffAct !RevisionDiffAction
      -- ^ リビジョン履歴・2 版比較・保存前差分確認・メタデータ編集・複製操作 (M4 / M7 / M53 / M68 / M72 Phase 3)
    | DraftCenterMergeAct !DraftCenterMergeAction
      -- ^ ドラフトセンターおよび 3-way 競合マージモーダル操作 (M7 / M68 / M72 Phase 3)
    | PendingBodySynced !ClientAction !(Maybe PendingEditorBody)
      -- ^ CodeMirror 6 側のデバウンス待ち未同期本文を同期回収した後に元アクションを継続実行する内部ラッパ
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show ClientAction
#endif

-- | マクロ録画／再生を実行不可とする編集コンテキストか判定する共通ガード。
cannotRunMacroInPalette :: ClientState -> Bool
cannotRunMacroInPalette = withWorkspaceOr True $ \ ws ->
    let hasDoc :: Bool
        hasDoc = isJust ws.editor.activeEditor
        readOnly :: Bool
        readOnly = maybe True (isTrashed . (.selectedDoc)) ws.editor.activeEditor
        isBusy :: Bool
        isBusy =
            isJust ws.editor.activeSave
                || isJust ws.editor.mutatingDocumentId
                || isJust ws.editor.restoringRevisionDoc
    in  not hasDoc
            || readOnly
            || isBusy
            || ws.editor.editorViewMode == ModePreview
            || ws.tools.revisionHistory.isOpen

-- | 指定したアプリ標準コマンドが現在のクライアント状態で実行不可か判定する。
-- 'buildPaletteCommands' の表示制御と 'ExecutePaletteAppCommand' の実行ガードの単一ソースとして共有する。
isAppCommandDisabled :: ClientState -> AppCommandId -> Bool
isAppCommandDisabled state appCmdId = case state.session of
    SessionWorkspace mode ws ->
        let hasDoc :: Bool
            hasDoc = isJust ws.editor.activeEditor
            mSelectedDocId :: Maybe DocumentId
            mSelectedDocId = fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor
            readOnly :: Bool
            readOnly = maybe True (isTrashed . (.selectedDoc)) ws.editor.activeEditor
            isMarkdown :: Bool
            isMarkdown = maybe False (\ ed -> ed.draft.format == FormatMarkdown) ws.editor.activeEditor
            isBusy :: Bool
            isBusy =
                isJust ws.editor.activeSave
                    || isJust ws.editor.mutatingDocumentId
                    || isJust ws.editor.restoringRevisionDoc
                    || ws.organize.bulkOrganize.isMutating
            isCreatingOrImporting :: Bool
            isCreatingOrImporting =
                ws.list.isCreatingDocument
                    || ws.list.isImportingDocument
                    || isJust ws.organize.duplicatingDocId
                    || ws.organize.bulkOrganize.isMutating
                    || ws.transfer.bulkTrash.isBulkTrashMutating
            isOffline :: Bool
            isOffline = state.device.networkStatus == NetworkOffline || isNothing (authModeSession mode)
            swrPending :: Bool
            swrPending = isSwrPending state
            isLocalDoc :: Bool
            isLocalDoc = maybe False isLocalDocumentId mSelectedDocId
            isPinningSelected :: Bool
            isPinningSelected = maybe False (`Set.member` ws.organize.pinningDocIds) mSelectedDocId
            isSyncingSelected :: Bool
            isSyncingSelected = maybe False (\ did -> ws.sync.syncingDocId == Just did) mSelectedDocId
            sidePanelOpen :: Bool
            sidePanelOpen = ws.tools.revisionHistory.isOpen
        in  case appCmdId of
                AppCmdOpenQuickSwitcher     -> hasBlockingModalOpen state
                AppCmdNewDocument           -> isCreatingOrImporting || swrPending
                AppCmdOpenTemplateModal     -> ws.ui.isLoggingOut || swrPending || (hasBlockingModalOpen state && ws.ui.activeModal /= Just ModalTemplate)
                AppCmdSaveDocument          -> not hasDoc || readOnly || isBusy
                AppCmdOpenDiffBeforeSave    -> not hasDoc || readOnly || isBusy || swrPending || (hasBlockingModalOpen state && ws.ui.activeModal /= Just ModalDiffBeforeSave)
                AppCmdTogglePinDocument     -> not hasDoc || readOnly || isBusy || swrPending || isPinningSelected || ws.transfer.bulkTrash.isBulkTrashMutating || isSyncingSelected
                AppCmdDuplicateDocument     -> not hasDoc || readOnly || isBusy || swrPending || isCreatingOrImporting || ws.transfer.bulkTrash.isBulkTrashMutating
                AppCmdMoveToTrash           -> not hasDoc || readOnly || isBusy || swrPending || (isOffline && not isLocalDoc)
                AppCmdExportOriginal        -> not hasDoc
                AppCmdOpenExportModal       -> not hasDoc
                AppCmdImportDocument        -> isCreatingOrImporting || swrPending
                AppCmdOpenBackupZipModal    -> ws.ui.isLoggingOut || isCreatingOrImporting || swrPending || (hasBlockingModalOpen state && ws.ui.activeModal /= Just ModalBackupZip)
                AppCmdOpenDraftCenter       -> ws.ui.isLoggingOut || swrPending || (hasBlockingModalOpen state && ws.ui.activeModal /= Just ModalDraftCenter)
                AppCmdPrintDocument         -> not hasDoc
                AppCmdToggleSearch          -> not hasDoc || sidePanelOpen
                AppCmdToggleReplace         -> not hasDoc || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdGoToLine              -> not hasDoc || sidePanelOpen
                AppCmdToggleMetadata        -> not hasDoc
                AppCmdToggleHistory         -> not hasDoc || isOffline || isLocalDoc || swrPending
                AppCmdToggleExtensions      -> False
                AppCmdToggleOutline         -> not isMarkdown || sidePanelOpen
                AppCmdFoldAll               -> not isMarkdown || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdUnfoldAll             -> not isMarkdown || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdToggleTaskDone        -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdInsertTable           -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdTableAddRow           -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdTableDeleteRow        -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdTableAddColumn        -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdTableDeleteColumn     -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdRenumberOrderedList   -> not isMarkdown || readOnly || ws.editor.editorViewMode == ModePreview || sidePanelOpen
                AppCmdModeEdit              -> not hasDoc || sidePanelOpen
                AppCmdModeSplit             -> not hasDoc || state.device.isNarrowViewport || sidePanelOpen
                AppCmdModePreview           -> not hasDoc || sidePanelOpen
                AppCmdToggleVerticalPreview -> not hasDoc || sidePanelOpen
                AppCmdToggleZenMode         -> not hasDoc || sidePanelOpen
                AppCmdToggleDesktopSidebar  -> state.device.isNarrowViewport
                AppCmdCycleTheme            -> False
                AppCmdCycleLocale           -> False
                AppCmdCycleLayoutDensity    -> False
                AppCmdToggleDisplaySettings -> False
                AppCmdSyncNow               -> isJust ws.editor.activeSave || isJust ws.sync.syncingDocId || swrPending
                AppCmdOpenShortcutsHelp     -> False
                AppCmdOpenAccountSettings   -> ws.ui.isLoggingOut || state.device.versionInfo.isRebuildingCache || swrPending
                AppCmdOpenDocumentShare     -> not hasDoc || readOnly || isOffline || isLocalDoc || isBusy || swrPending || (hasBlockingModalOpen state && ws.ui.activeModal /= Just ModalShare)
                AppCmdOpenVersionInfo       -> False
    _ -> True

-- | 指定した同梱拡張コマンドが現在のクライアント状態で実行不可か判定する。
isExtensionCommandDisabled :: ClientState -> ExtensionId -> CommandId -> Bool
isExtensionCommandDisabled state extId cmdId = withWorkspaceOr True checkWs state
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws = case ws.editor.activeEditor of
        Nothing -> True
        Just ed ->
            let readOnly :: Bool
                readOnly = isTrashed ed.selectedDoc
                curFmt :: DocumentFormat
                curFmt = ed.draft.format
                isBusy :: Bool
                isBusy =
                    isJust ws.editor.activeSave
                        || isJust ws.editor.mutatingDocumentId
                        || isJust ws.editor.restoringRevisionDoc
                cmdEligible :: Bool
                cmdEligible =
                    Set.member extId ws.tools.extRuntime.enabledExtensions
                        && any
                            (\ entry ->
                                entry.metadata.extensionId == extId
                                    && any
                                        (\ cmd ->
                                            cmd.commandId == cmdId
                                                && (not (isMarkdownOnlyScope cmd.formatScope) || curFmt == FormatMarkdown)
                                        )
                                        entry.commands
                            )
                            state.device.extensionCatalog
            in  readOnly
                    || isBusy
                    || ws.tools.revisionHistory.isOpen
                    || isJust (settingsModalTabMaybe state)
                    || not cmdEligible

-- | 指定したマクロ基本操作が現在のクライアント状態で実行不可か判定する。
isMacroBasicCommandDisabled :: ClientState -> MacroBasicCommand -> Bool
isMacroBasicCommandDisabled state macroCmd = withWorkspaceOr True checkWs state
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        let cannotRun :: Bool
            cannotRun = cannotRunMacroInPalette state
            activeEmpty :: Bool
            activeEmpty = maybe True (null . (.steps)) (getActiveMacroSlot ws.tools.macroStore)
        in  case macroCmd of
                MacroBasicToggleRecord -> not ws.tools.macroUiState.recording && cannotRun
                MacroBasicPlayActive   -> cannotRun || activeEmpty
                MacroBasicPlayRepeat   -> cannotRun
                MacroBasicOpenManager  -> False

-- | 指定した個別マクロスロット実行コマンドが現在のクライアント状態で実行不可か判定する。
isMacroSlotCommandDisabled :: ClientState -> MacroSlotId -> Bool
isMacroSlotCommandDisabled state targetSlotId = withWorkspaceOr True checkWs state
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        cannotRunMacroInPalette state
            || maybe True (null . (.steps)) (findMacroSlot targetSlotId ws.tools.macroStore)

-- | 拡張コマンドパレット向けのランキング済み全コマンド候補一覧を純粋に構築する。
-- アプリ主要操作全般・同梱拡張コマンド・マクロ基本操作・および操作記録済みの個別マクロスロットを統合し、
-- 現在コンテキストでの実行可否判定・複数語／ファジー検索・MRU 優先順位を適用する。
buildPaletteCommands :: UiMessages -> ClientState -> [QuickCommandCandidate ClientAction]
buildPaletteCommands msgs state = case workspaceMaybe state of
    Nothing -> []
    Just ws ->
        let pUi :: PaletteUiMessages
            pUi = msgs.paletteUi

            mUi :: MacroUiMessages
            mUi = msgs.macroUi

            isRecording :: Bool
            isRecording = ws.tools.macroUiState.recording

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
                    , action       = PaletteAct (ExecutePaletteAppCommand cmdId)
                    }

            appEntries :: [QuickCommandCandidate ClientAction]
            appEntries =
                [ mkApp AppCmdOpenQuickSwitcher PalCatDocument pUi.catDocument pUi.cmdOpenQuickSwitcher pUi.cmdOpenQuickSwitcherDesc
                    ["quick", "switch", "open", "doc", "file", "クイック", "切替"] (Just ScQuickSwitcher)
                , mkApp AppCmdNewDocument PalCatDocument pUi.catDocument pUi.cmdNewDocument pUi.cmdNewDocumentDesc
                    ["new", "create", "doc", "新規", "作成"] (Just ScNewDocument)
                , mkApp AppCmdOpenTemplateModal PalCatDocument pUi.catDocument msgs.templateUi.cmdOpenTemplateModal msgs.templateUi.cmdOpenTemplateModalDesc
                    ["template", "new", "create", "snippet", "テンプレート", "雛形", "新規"] Nothing
                , mkApp AppCmdSaveDocument PalCatDocument pUi.catDocument pUi.cmdSaveDocument pUi.cmdSaveDocumentDesc
                    ["save", "保存"] (Just ScSave)
                , mkApp AppCmdOpenDiffBeforeSave PalCatDocument pUi.catDocument msgs.diffUi.cmdOpenDiffBeforeSave msgs.diffUi.cmdOpenDiffBeforeSaveDesc
                    ["diff", "save", "changes", "compare", "preview", "差分", "保存前", "変更"] (Just ScDiffBeforeSave)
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
                , mkApp AppCmdOpenDraftCenter PalCatDocument pUi.catDocument msgs.diffUi.cmdOpenDraftCenter msgs.diffUi.cmdOpenDraftCenterDesc
                    ["draft", "center", "pending", "sync", "conflict", "unsaved", "ドラフト", "下書き", "未保存", "未同期", "競合"] Nothing
                , mkApp AppCmdPrintDocument PalCatDocument pUi.catDocument pUi.cmdPrintDocument pUi.cmdPrintDocumentDesc
                    ["print", "pdf", "印刷"] Nothing
                , mkApp AppCmdToggleSearch PalCatEditor pUi.catEditor pUi.cmdToggleSearch pUi.cmdToggleSearchDesc
                    ["find", "search", "検索"] (Just ScFind)
                , mkApp AppCmdToggleReplace PalCatEditor pUi.catEditor pUi.cmdToggleReplace pUi.cmdToggleReplaceDesc
                    ["replace", "find", "置換", "検索"] (Just ScReplace)
                , mkApp AppCmdGoToLine PalCatEditor pUi.catEditor pUi.cmdGoToLine pUi.cmdGoToLineDesc
                    ["goto", "line", "jump", "row", ":", "行", "ジャンプ", "移動"] Nothing
                , mkApp AppCmdToggleMetadata PalCatEditor pUi.catEditor pUi.cmdToggleMetadata pUi.cmdToggleMetadataDesc
                    ["metadata", "folder", "tag", "整理", "フォルダ", "タグ"] (Just ScToggleMetadata)
                , mkApp AppCmdToggleHistory PalCatEditor pUi.catEditor pUi.cmdToggleHistory pUi.cmdToggleHistoryDesc
                    ["history", "revision", "diff", "履歴", "差分"] (Just ScToggleHistory)
                , mkApp AppCmdToggleExtensions PalCatEditor pUi.catEditor pUi.cmdToggleExtensions pUi.cmdToggleExtensionsDesc
                    ["extensions", "plugin", "拡張"] Nothing
                , mkApp AppCmdFoldAll PalCatEditor pUi.catEditor pUi.cmdFoldAll pUi.cmdFoldAllDesc
                    ["fold", "collapse", "折畳", "折りたたむ"] (Just ScFoldAll)
                , mkApp AppCmdUnfoldAll PalCatEditor pUi.catEditor pUi.cmdUnfoldAll pUi.cmdUnfoldAllDesc
                    ["unfold", "expand", "展開"] (Just ScUnfoldAll)
                , mkApp AppCmdToggleTaskDone PalCatEditor pUi.catEditor pUi.cmdToggleTaskDone pUi.cmdToggleTaskDoneDesc
                    ["task", "todo", "check", "done", "toggle", "タスク", "完了", "チェック"] (Just ScToggleTaskDone)
                , mkApp AppCmdInsertTable PalCatEditor pUi.catEditor pUi.cmdInsertTable pUi.cmdInsertTableDesc
                    ["table", "markdown", "insert", "gfm", "表", "テーブル", "挿入"] Nothing
                , mkApp AppCmdTableAddRow PalCatEditor pUi.catEditor pUi.cmdTableAddRow pUi.cmdTableAddRowDesc
                    ["table", "row", "add", "insert", "表", "テーブル", "行", "追加"] Nothing
                , mkApp AppCmdTableDeleteRow PalCatEditor pUi.catEditor pUi.cmdTableDeleteRow pUi.cmdTableDeleteRowDesc
                    ["table", "row", "delete", "remove", "表", "テーブル", "行", "削除"] Nothing
                , mkApp AppCmdTableAddColumn PalCatEditor pUi.catEditor pUi.cmdTableAddColumn pUi.cmdTableAddColumnDesc
                    ["table", "column", "col", "add", "insert", "表", "テーブル", "列", "追加"] Nothing
                , mkApp AppCmdTableDeleteColumn PalCatEditor pUi.catEditor pUi.cmdTableDeleteColumn pUi.cmdTableDeleteColumnDesc
                    ["table", "column", "col", "delete", "remove", "表", "テーブル", "列", "削除"] Nothing
                , mkApp AppCmdRenumberOrderedList PalCatEditor pUi.catEditor pUi.cmdRenumberOrderedList pUi.cmdRenumberOrderedListDesc
                    ["ordered", "list", "renumber", "number", "番号", "リスト", "連番"] Nothing
                , mkApp AppCmdModeEdit PalCatView pUi.catView pUi.cmdModeEdit pUi.cmdModeEditDesc
                    ["edit", "mode", "編集"] Nothing
                , mkApp AppCmdModeSplit PalCatView pUi.catView pUi.cmdModeSplit pUi.cmdModeSplitDesc
                    ["split", "mode", "分割"] Nothing
                , mkApp AppCmdModePreview PalCatView pUi.catView pUi.cmdModePreview pUi.cmdModePreviewDesc
                    ["preview", "mode", "プレビュー", "閲覧"] (Just ScTogglePreview)
                , mkApp AppCmdToggleOutline PalCatView pUi.catView pUi.cmdToggleOutline pUi.cmdToggleOutlineDesc
                    ["outline", "headings", "toc", "アウトライン", "見出し"] (Just ScToggleOutline)
                , mkApp AppCmdToggleVerticalPreview PalCatView pUi.catView pUi.cmdToggleVerticalPreview pUi.cmdToggleVerticalPreviewDesc
                    ["vertical", "tategaki", "writing", "縦書き", "横書き", "組版"] (Just ScToggleVerticalPreview)
                , mkApp AppCmdToggleZenMode PalCatView pUi.catView pUi.cmdToggleZenMode pUi.cmdToggleZenModeDesc
                    ["zen", "focus", "集中"] (Just ScToggleZenMode)
                , mkApp AppCmdToggleDesktopSidebar PalCatView pUi.catView pUi.cmdToggleDesktopSidebar pUi.cmdToggleDesktopSidebarDesc
                    ["sidebar", "list", "サイドバー", "一覧"] (Just ScToggleSidebar)
                , mkApp AppCmdCycleTheme PalCatView pUi.catView pUi.cmdCycleTheme pUi.cmdCycleThemeDesc
                    ["theme", "dark", "light", "sepia", "contrast", "テーマ", "ダーク", "ライト", "セピア", "ハイコントラスト"] Nothing
                , mkApp AppCmdCycleLocale PalCatView pUi.catView msgs.editorToolsUi.cmdCycleLocale msgs.editorToolsUi.cmdCycleLocaleDesc
                    ["language", "locale", "english", "japanese", "i18n", "言語", "日本語", "英語"] Nothing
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
                , mkApp AppCmdOpenDocumentShare PalCatDocument pUi.catDocument msgs.shareUi.actionOpenShareModal msgs.shareUi.cmdOpenShareModalDesc
                    ["share", "public", "link", "url", "passcode", "共有", "公開", "リンク", "パスコード"] Nothing
                , mkApp AppCmdOpenVersionInfo PalCatSyncAccount pUi.catSyncAccount pUi.cmdOpenVersionInfo pUi.cmdOpenVersionInfoDesc
                    ["version", "about", "sw", "バージョン"] Nothing
                ]

            extEntries :: [QuickCommandCandidate ClientAction]
            extEntries =
                [ QuickCommandCandidate
                    { key          = PalKeyExt extId cmdId
                    , category     = PalCatExtension
                    , categoryName = pUi.catExtension
                    , label        = localizeText msgs cmd.label
                    , description  = extName <> " — " <> localizeText msgs cmd.description
                    , keywords     = [extName, toText extId, toText cmdId]
                    , shortcutId   = Nothing
                    , isDisabled   = isExtensionCommandDisabled state extId cmdId
                    , isRecent     = False
                    , action       = PaletteAct (ExecutePaletteExtensionCommand extId cmdId)
                    }
                | entry <- state.device.extensionCatalog
                , let extId = entry.metadata.extensionId
                , Set.member extId ws.tools.extRuntime.enabledExtensions
                , let extName = localizeText msgs entry.metadata.name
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
                    , action       = PaletteAct (ExecutePaletteMacroBasic MacroBasicToggleRecord)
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
                    , action       = PaletteAct (ExecutePaletteMacroBasic MacroBasicPlayActive)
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
                    , action       = PaletteAct (ExecutePaletteMacroBasic MacroBasicPlayRepeat)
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
                    , action       = PaletteAct (ExecutePaletteMacroBasic MacroBasicOpenManager)
                    }
                ]

            templateEntries :: [QuickCommandCandidate ClientAction]
            templateEntries =
                let isTemplateCreateDisabled :: Bool
                    isTemplateCreateDisabled =
                        ws.list.isCreatingDocument
                            || ws.list.isImportingDocument
                            || isJust ws.organize.duplicatingDocId
                            || ws.organize.bulkOrganize.isMutating
                            || ws.transfer.bulkTrash.isBulkTrashMutating
                in  [ QuickCommandCandidate
                        { key          = PalKeyTemplateCreate tpl.id
                        , category     = PalCatDocument
                        , categoryName = pUi.catDocument
                        , label        = msgs.templateUi.cmdCreateFromTemplatePrefix <> toText tpl.name
                        , description  =
                            let ttlPat :: Text
                                ttlPat = toText tpl.titleTemplate
                            in  if Txt.null ttlPat
                                    then msgs.templateUi.modalLead
                                    else ttlPat
                        , keywords     =
                            [ "template", "new", "create", "テンプレート", "雛形"
                            , toText tpl.name
                            , toText tpl.titleTemplate
                            ] <> maybe [] (\ fp -> [toText fp]) tpl.folder
                        , shortcutId   = Nothing
                        , isDisabled   = isTemplateCreateDisabled
                        , isRecent     = False
                        , action       = TemplateAct (TemplateRequestCreateDoc tpl.id)
                        }
                    | tpl <- ws.tools.templates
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
                          , action       = PaletteAct (ExecutePaletteMacroSlot slot.slotId)
                          }
                | slot <- ws.tools.macroStore.slots
                , not (null slot.steps)
                ]

            effectiveCmdQuery :: Text
            effectiveCmdQuery = case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery of
                PaletteInputCommands q -> q
                _                      -> ws.tools.quickPalette.commandPaletteQuery
        in  rankQuickCommandCandidates
                effectiveCmdQuery
                ws.tools.quickPalette.recentCmdKeys
                (appEntries <> templateEntries <> extEntries <> macroBasicEntries <> macroSlotEntries)

-- | 'PaletteCommandKey' から対応する 'ClientAction' を O(1) で復元する。
-- パレット候補キャッシュ ('PaletteCandidatesCache') が 'ClientAction' に循環依存せず
-- 'PaletteCommandKey' のみを保持できるようにするための純粋全単射写像 (RF-CLH-07)。
paletteCommandKeyToAction :: PaletteCommandKey -> ClientAction
paletteCommandKeyToAction key = case key of
    PalKeyApp cmdId           -> PaletteAct (ExecutePaletteAppCommand cmdId)
    PalKeyExt extId cmdId     -> PaletteAct (ExecutePaletteExtensionCommand extId cmdId)
    PalKeyMacroToggleRecord   -> PaletteAct (ExecutePaletteMacroBasic MacroBasicToggleRecord)
    PalKeyMacroPlayActive     -> PaletteAct (ExecutePaletteMacroBasic MacroBasicPlayActive)
    PalKeyMacroPlayRepeat     -> PaletteAct (ExecutePaletteMacroBasic MacroBasicPlayRepeat)
    PalKeyMacroOpenManager    -> PaletteAct (ExecutePaletteMacroBasic MacroBasicOpenManager)
    PalKeyMacroRunSlot slotId -> PaletteAct (ExecutePaletteMacroSlot slotId)
    PalKeyTemplateCreate tid  -> TemplateAct (TemplateRequestCreateDoc tid)

-- | パレットを開いたまま実行しても候補一覧（文書・コマンド・見出し）に影響しない高頻度アクションかを判定する。
-- 上下キー移動 ('PaletteMoveSelection') や通知タイマー等で候補再生成・再ソートを抑止する (RF-CLH-07)。
isPaletteCandidateInvariantAction :: ClientAction -> Bool
isPaletteCandidateInvariantAction action = case action of
    PaletteAct PaletteMoveSelection{}                         -> True
    EditorAct (EditorEventReceived (EvtPaletteKeyNav "next")) -> True
    EditorAct (EditorEventReceived (EvtPaletteKeyNav "prev")) -> True
    EditorAct (EditorEventReceived EvtCursorMoved{})          -> False
    DisplayAct DismissError                                   -> True
    DisplayAct DismissNotice                                  -> True
    DisplayAct NoticeAutoDismissExpired{}                     -> True
    DisplayAct PauseNoticeAutoDismiss                         -> True
    DisplayAct ResumeNoticeAutoDismiss                        -> True
    PaletteAct QuickSwitcherSearchDebounceFired{}             -> True
    _                                                         -> False


buildPaletteCommandKeys :: UiMessages -> ClientState -> [QuickCommandCandidate PaletteCommandKey]
buildPaletteCommandKeys msgs state =
    map (\ c -> c { action = c.key }) (buildPaletteCommands msgs state)

-- | コマンドパレット／クイックスイッチャー表示中のみ、現在実効モードの候補一覧を状態キャッシュへ同期する (RF-CLH-07)。
syncPaletteCandidatesCache :: UiMessages -> ClientState -> ClientState
syncPaletteCandidatesCache msgs state = modifyWorkspace syncWs state
  where
    loc :: ResolvedLocale
    loc = resolveStateLocale state

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws
        | ws.ui.activeModal /= Just ModalCommandPalette =
            if isNothing ws.account.viewCache.vcPalette
                then ws
                else ws { account = ws.account { viewCache = ws.account.viewCache { vcPalette = Nothing } } }
        | otherwise =
            let effInput :: EffectivePaletteInput
                effInput = resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery

                nextCache :: PaletteCandidatesCache
                nextCache = case effInput of
                    PaletteInputDocs{} ->
                        PaletteCandidatesCache
                            { pccInput    = effInput
                            , pccLocale   = loc
                            , pccDocs     = buildQuickDocCandidates msgs state
                            , pccCommands = []
                            , pccHeadings = []
                            }
                    PaletteInputCommands{} ->
                        PaletteCandidatesCache
                            { pccInput    = effInput
                            , pccLocale   = loc
                            , pccDocs     = []
                            , pccCommands = buildPaletteCommandKeys msgs state
                            , pccHeadings = []
                            }
                    PaletteInputHeadings hq ->
                        PaletteCandidatesCache
                            { pccInput    = effInput
                            , pccLocale   = loc
                            , pccDocs     = []
                            , pccCommands = []
                            , pccHeadings = buildQuickHeadingCandidates state hq
                            }
                    PaletteInputGoToLine{} ->
                        PaletteCandidatesCache
                            { pccInput    = effInput
                            , pccLocale   = loc
                            , pccDocs     = []
                            , pccCommands = []
                            , pccHeadings = []
                            }
            in  ws { account = ws.account { viewCache = ws.account.viewCache { vcPalette = Just nextCache } } }

-- | 文書クイックスイッチャー候補一覧をキャッシュ優先で解決する。
resolvePaletteDocCandidates :: UiMessages -> ClientState -> [QuickDocCandidate]
resolvePaletteDocCandidates msgs state = case workspaceMaybe state of
    Nothing -> []
    Just ws ->
        let effInput :: EffectivePaletteInput
            effInput = resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery
        in  case ws.account.viewCache.vcPalette of
                Just cached
                    | cached.pccInput == effInput && cached.pccLocale == resolveStateLocale state ->
                        cached.pccDocs
                _ -> buildQuickDocCandidates msgs state

-- | コマンドパレット候補一覧をキャッシュ優先で解決する。
resolvePaletteCommandCandidates :: UiMessages -> ClientState -> [QuickCommandCandidate ClientAction]
resolvePaletteCommandCandidates msgs state = case workspaceMaybe state of
    Nothing -> []
    Just ws ->
        let effInput :: EffectivePaletteInput
            effInput = resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery
        in  case ws.account.viewCache.vcPalette of
                Just cached
                    | cached.pccInput == effInput && cached.pccLocale == resolveStateLocale state ->
                        map (\ c -> c { action = paletteCommandKeyToAction c.action }) cached.pccCommands
                _ -> buildPaletteCommands msgs state

-- | パレット @\@@ 見出しジャンプ候補一覧をキャッシュ優先で解決する。
resolvePaletteHeadingCandidates :: ClientState -> Text -> [QuickHeadingCandidate]
resolvePaletteHeadingCandidates state rawHeadingQuery = case workspaceMaybe state of
    Nothing -> []
    Just ws ->
        let effInput :: EffectivePaletteInput
            effInput = resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery
        in  case ws.account.viewCache.vcPalette of
                Just cached
                    | cached.pccInput == effInput && cached.pccLocale == resolveStateLocale state ->
                        cached.pccHeadings
                _ -> buildQuickHeadingCandidates state rawHeadingQuery


-- | 'ClientAction' の全効果（本文回収・プレビュー・執筆統計・オーバーフロー閉鎖・文書切替・リンク候補・日時キャッシュ）を
-- 単一の網羅関数で分類する (M79 RF-CLH-05)。ワイルドカードを用いないため、新規アクション追加時の分類漏れを
-- @-Werror=incomplete-patterns@ で静的に検出できる。
classifyAction :: ClientAction -> ActionEffects
classifyAction action = case action of
    LifecycleAct sub        -> classifyLifecycle sub
    AuthAct sub             -> classifyAuth sub
    DisplayAct sub          -> classifyDisplay sub
    DocumentsAct sub        -> classifyDocuments sub
    EditorAct sub           -> classifyEditor sub
    ExtensionAct sub        -> classifyExtension sub
    PaletteAct sub          -> classifyPalette sub
    OfflineSyncAct sub      -> classifyOfflineSync sub
    PrefsSyncAct sub        -> classifyPrefsSync sub
    ShortcutEditorAct sub   -> classifyShortcutEditor sub
    BulkOrganizeAct sub     -> classifyBulkOrganize sub
    TemplateAct sub         -> classifyTemplate sub
    ShareAct sub            -> classifyShare sub
    VersionInfoAct sub      -> classifyVersionInfo sub
    ExportModalAct sub      -> classifyExportModal sub
    AccountSettingsAct sub  -> classifyAccountSettings sub
    MacroAct sub            -> classifyMacro sub
    BackupZipAct sub        -> classifyBackupZip sub
    RevisionDiffAct sub     -> classifyRevisionDiff sub
    DraftCenterMergeAct sub -> classifyDraftCenterMerge sub
    PendingBodySynced next _ ->
        let nextEff :: ActionEffects
            nextEff = classifyAction next
        in  docTimestampEffects
                { affectPreview        = True
                , affectWritingStats   = True
                , mayChangeDocument    = nextEff.mayChangeDocument
                , affectLinkCandidates = nextEff.affectLinkCandidates
                }

-- | 文書一覧サマリ行のタイムスタンプ整形結果に影響し得るアクションかを判定する (RF-CLH-07 / RF-CLH-05)。
mayAffectDocTimestamps :: ClientAction -> Bool
mayAffectDocTimestamps = (.affectDocTimestamps) . classifyAction

-- | CodeMirror 6 側でデバウンス待ちの未同期本文を、実行前に同期回収すべきアクションかを判定する。
requiresPendingBodyFlush :: ClientAction -> Bool
requiresPendingBodyFlush = (.flushPendingBody) . classifyAction

-- | Markdown プレビューまたはライブアウトラインキャッシュの更新を要し得るアクションかを判定する。
mayAffectPreview :: ClientAction -> Bool
mayAffectPreview = (.affectPreview) . classifyAction

-- | 執筆統計キャッシュの更新を要し得るアクションかを判定する。
mayAffectWritingStats :: ClientAction -> Bool
mayAffectWritingStats = (.affectWritingStats) . classifyAction

-- | アクション発火時にヘッダ・ツールバー・行オーバーフローメニューを閉じるべきかを判定する。
shouldCloseOverflowMenus :: ClientAction -> Bool
shouldCloseOverflowMenus = (.closeOverflowMenus) . classifyAction

-- | 現在選択中の文書または認証セッション構成を切り替え得るアクションかを判定する。
mayChangeSelectedDocument :: ClientAction -> Bool
mayChangeSelectedDocument = (.mayChangeDocument) . classifyAction

-- | 文書間リンク (@[[文書タイトル]]@) 補完候補一覧を変化させ得るアクションかを判定する。
mayAffectDocLinkCandidates :: ClientAction -> Bool
mayAffectDocLinkCandidates = (.affectLinkCandidates) . classifyAction

-- | Escape キー押下時の統一解決結果 (M79 RF-WEB-03)。
-- 従来の JS 側 DOM スクレイピング＋疑似 @.click()@ を廃止し、Miso の単一状態機械で優先順位を決定する。
data EscapeResolution
    = EscapeDispatch !ClientAction
      -- ^ 既存の MVU アクション（モーダル／確認ダイアログ閉鎖・トースト消去・Zen 解除）を実行する
    | EscapeCloseMenu !MenuFocusTarget
      -- ^ 開いているメニュー／統計ポップオーバーを閉鎖し、起動トリガボタンへフォーカスを戻す
    | EscapeCloseSearch !Bool
      -- ^ 検索パネルを閉鎖する（引数は閉鎖後にエディタへフォーカスを戻すか）
    deriving (Eq)

#ifndef WASM
deriving instance Show EscapeResolution
#endif

-- | 最前面の確認ダイアログまたはモーダルが Escape で閉じられる場合、その閉鎖アクションを返す。
-- ビジー状態（保存・復元・削除・アカウント操作実行中等）で閉鎖抑止中の場合は 'Nothing' を返す。
resolveEscapeModalAction :: ClientState -> Maybe ClientAction
resolveEscapeModalAction st = case st.session of
    SessionWorkspace _ ws -> case ws.ui.activeConfirm of
        Just dlg -> Just (confirmCancelAction dlg)
        Nothing  -> case ws.ui.activeModal of
            Nothing -> Nothing
            Just modal -> case modal of
                ModalSettings _
                    | isSettingsModalBusy st -> Nothing
                    | otherwise              -> Just (DisplayAct CloseSettingsModal)
                ModalBackupZip
                    | ws.transfer.backupZip.isZipExporting || ws.transfer.backupZip.isRestoring || ws.transfer.bulkExport.isBulkExporting -> Nothing
                    | otherwise -> Just (BackupZipAct CloseBackupZipModal)
                ModalDiffBeforeSave ->
                    Just (RevisionDiffAct CloseDiffBeforeSaveModal)
                ModalMacroManager ->
                    Just (MacroAct CloseMacroManagerModal)
                ModalConflictMerge ms -> case ms of
                    MergeLoading{} -> Just (DraftCenterMergeAct CloseConflictMerge)
                    MergeReady mSess
                        | mSess.isSavingMerge || mSess.isSavingAsNew -> Nothing
                        | otherwise -> Just (DraftCenterMergeAct CloseConflictMerge)
                ModalCommandPalette ->
                    Just (PaletteAct CloseCommandPalette)
                ModalExport ->
                    Just (ExportModalAct CloseExportModal)
                ModalTemplate
                    | ws.tools.templateModal.saving || isJust ws.tools.templateModal.deletingId -> Nothing
                    | otherwise -> Just (TemplateAct TemplateCloseModal)
                ModalShare
                    | ws.transfer.shareModal.submitting -> Nothing
                    | otherwise -> Just (ShareAct ShareCloseModal)
                ModalDraftCenter ->
                    Just (DraftCenterMergeAct CloseDraftCenter)
                ModalExtensionParamPrompt _ ->
                    Just (ExtensionAct CancelExtensionParamPrompt)
                ModalPruneRevisions ps
                    | ps.isExecuting -> Nothing
                    | otherwise      -> Just (RevisionDiffAct ClosePruneRevisionsModal)
    SessionUnauthenticated _ (Just _) _
        | isSettingsModalBusy st -> Nothing
        | otherwise              -> Just (DisplayAct CloseSettingsModal)
    SessionPublicShare _ _ (Just _)
        | isSettingsModalBusy st -> Nothing
        | otherwise              -> Just (DisplayAct CloseSettingsModal)
    _ -> Nothing
  where
    confirmCancelAction :: ConfirmDialog -> ClientAction
    confirmCancelAction dlg = case dlg of
        DlgPendingNav _        -> DocumentsAct CancelPendingNavigation
        DlgSoftDelete _        -> DocumentsAct CancelSoftDeleteDocument
        DlgPermanentDelete _   -> DocumentsAct CancelPermanentDelete
        DlgRestoreRevision _   -> RevisionDiffAct CancelRestoreRevision
        DlgEmptyTrash          -> DocumentsAct CancelEmptyTrash
        DlgBulkPermanentDelete -> BulkOrganizeAct BulkCancelPermanentDelete

-- | いずれかの確認ダイアログまたはモーダルが画面上に表示中かを判定する（ビジー抑止中を含む）。
hasAnyConfirmOrModalOpen :: ClientState -> Bool
hasAnyConfirmOrModalOpen st = case st.session of
    SessionWorkspace _ ws          -> isJust ws.ui.activeConfirm || isJust ws.ui.activeModal
    SessionUnauthenticated _ mT _  -> isJust mT
    SessionPublicShare _ _ mT      -> isJust mT
    SessionBooting                 -> False

-- | いずれかのメニュー／ポップオーバーが開いていれば、対応するフォーカス復帰ターゲットを返す。
activeMenuFocusTarget :: ClientState -> Maybe MenuFocusTarget
activeMenuFocusTarget st = case st.session of
    SessionWorkspace _ ws -> case ws.ui.activeMenu of
        Just MenuWritingStats  -> Just FocusStatsTrigger
        Just MenuHeader        -> Just FocusHeaderOverflowTrigger
        Just MenuEditorToolbar -> Just FocusEditorOverflowTrigger
        Just MenuListBottom    -> Just FocusListBottomOverflowTrigger
        Just (MenuDocRow did)  -> Just (FocusDocRowMenuTrigger (toText did))
        Nothing                -> Nothing
    SessionUnauthenticated _ _ True ->
        Just FocusHeaderOverflowTrigger
    _ -> Nothing

-- | 画面上に現在可視の共通文書インスペクタドロワーが開いているかを判定する (M85 P-STATE-06)。
isInspectorDrawerVisible :: ClientState -> Bool
isInspectorDrawerVisible st =
    withWorkspaceOr
        False
        (\ ws -> isJust ws.editor.activeEditor && isJust ws.ui.inspectorTab && not ws.tools.revisionHistory.isOpen)
        st
        && isEditorPaneVisible st

-- | 画面上に現在可視の検索パネルが開いているかを判定する。
isSearchPanelVisible :: ClientState -> Bool
isSearchPanelVisible st =
    withWorkspaceOr False (\ ws -> isJust ws.editor.activeEditor && ws.editor.searchPanel.isOpen) st
        && isEditorPaneVisible st

-- | 画面上に現在可視のステータス通知トーストが存在するかを判定する（公開共有画面はトースト非描画）。
hasVisibleNoticeToast :: ClientState -> Bool
hasVisibleNoticeToast st =
    not (isPublicShareSession st) && isJust st.device.statusNotice

-- | Escape キー押下に対する単一優先順位状態機械 (M79 RF-WEB-03)。
-- 優先順:
--   1. フォーカス中のトースト通知
--   2. 最前面の確認ダイアログ／モーダル（ビジー抑止中も背後の要素へフォールスルーしない）
--   3. 執筆統計ポップオーバー／オーバーフロー／文書行メニュー
--   4. 可視のエディタ／プレビュー内検索パネル（検索文脈外でも背後のトースト／Zen へフォールスルーしない）
--   5. 非フォーカスのトースト通知
--   6. 修飾キーなし単独 Escape による集中（Zen）モード解除
resolveEscapeAction :: Bool -> Bool -> Bool -> ClientState -> Maybe EscapeResolution
resolveEscapeAction toastFocused inSearchContext plainEscape st
    | toastFocused && hasVisibleNoticeToast st =
        Just (EscapeDispatch (DisplayAct DismissNotice))
    | hasAnyConfirmOrModalOpen st =
        fmap EscapeDispatch (resolveEscapeModalAction st)
    | Just target <- activeMenuFocusTarget st =
        Just (EscapeCloseMenu target)
    | Just ws <- workspaceMaybe st, isSearchPanelVisible st =
        if inSearchContext
            then Just (EscapeCloseSearch (ws.editor.editorViewMode /= ModePreview))
            else Nothing
    | hasVisibleNoticeToast st =
        Just (EscapeDispatch (DisplayAct DismissNotice))
    | plainEscape, withWorkspaceOr False (.ui.zenModeActive) st =
        Just (EscapeDispatch (DisplayAct ExitZenMode))
    | otherwise =
        Nothing

-- | Android「戻る」ジェスチャ等の @CloseWatcher@ クローズ要求に対する UI 階層優先順位状態機械 (M85 P-STATE-06)。
-- 自動消去通知トーストでは「戻る」を横取りせず、以下の優先順で UI レイヤを 1 段ずつ閉じる:
--   1. 最前面の確認ダイアログ／モーダル（ビジー抑止中は 'Nothing' を返し背後のレイヤへフォールスルーしない）
--   2. 執筆統計ポップオーバー／オーバーフロー／文書行メニュー
--   3. 可視のエディタ／プレビュー内検索パネル（ソフトキーボード再起動を防ぐためエディタ自動フォーカスは行わない）
--   4. 可視の共通文書インスペクタドロワー ('CloseInspector')
--   5. 集中（Zen）モード解除 ('ExitZenMode')
resolveCloseWatcherAction :: ClientState -> Maybe EscapeResolution
resolveCloseWatcherAction st
    | hasAnyConfirmOrModalOpen st =
        fmap EscapeDispatch (resolveEscapeModalAction st)
    | Just target <- activeMenuFocusTarget st =
        Just (EscapeCloseMenu target)
    | isSearchPanelVisible st =
        Just (EscapeCloseSearch False)
    | isInspectorDrawerVisible st =
        Just (EscapeDispatch (DisplayAct CloseInspector))
    | withWorkspaceOr False (.ui.zenModeActive) st =
        Just (EscapeDispatch (DisplayAct ExitZenMode))
    | otherwise =
        Nothing

-- | 3-way 競合マージモーダル内で押下された正規化ショートカットから実行アクションを解決する (M79 RF-WEB-03)。
-- 確認ダイアログが重なっている場合・プレビュータブ表示中・保存ビジー中・競合 0 件時は 'Nothing' を返す。
resolveMergeShortcutAction :: MergeShortcutKey -> ClientState -> Maybe ClientAction
resolveMergeShortcutAction key st = case workspaceMaybe st of
    Just ws
        | isNothing ws.ui.activeConfirm
        , Just (ModalConflictMerge (MergeReady mSess)) <- ws.ui.activeModal
        , mSess.mergeViewTab == MergeTabResolve
        , not (mSess.isSavingMerge || mSess.isSavingAsNew)
        , mSess.mergeOutcome.conflictCount > 0 ->
            let selectActiveChoice :: (ConflictBlock -> ConflictChoice) -> Maybe ClientAction
                selectActiveChoice mkChoice =
                    let targetIdx :: ConflictIndex
                        targetIdx = fromMaybe zeroConflictIndex mSess.activeConflictIdx
                    in  fmap (\ cb -> DraftCenterMergeAct (SelectMergeChoice cb.conflictIndex (mkChoice cb)))
                            (findConflictBlock targetIdx mSess.mergeOutcome.regions)
            in  case key of
                    MergeShortcutNext       -> Just (DraftCenterMergeAct (JumpToMergeConflictStep 1))
                    MergeShortcutPrev       -> Just (DraftCenterMergeAct (JumpToMergeConflictStep (-1)))
                    MergeShortcutOurs       -> selectActiveChoice (const ChooseOurs)
                    MergeShortcutTheirs     -> selectActiveChoice (const ChooseTheirs)
                    MergeShortcutBothOurs   -> selectActiveChoice (const ChooseBothOursFirst)
                    MergeShortcutBothTheirs -> selectActiveChoice (const ChooseBothTheirsFirst)
                    MergeShortcutBase       -> selectActiveChoice (const ChooseBase)
                    MergeShortcutCustom     -> selectActiveChoice $ \ cb ->
                        let initialTxt :: Text
                            initialTxt = case Map.lookup cb.conflictIndex mSess.choices of
                                Just existing -> resolveConflictBlock existing cb
                                Nothing       -> Txt.concat cb.oursLines
                        in  ChooseCustom initialTxt
    _ -> Nothing
  where
    findConflictBlock :: ConflictIndex -> [MergeRegion] -> Maybe ConflictBlock
    findConflictBlock _ [] = Nothing
    findConflictBlock idx (MergeConflict cb : rest)
        | cb.conflictIndex == idx = Just cb
        | otherwise               = findConflictBlock idx rest
    findConflictBlock idx (MergeClean _ : rest) =
        findConflictBlock idx rest

-- | 現在の 'ClientState' から JS キーハンドラへ同期する 'UiKeyContext' スナップショットを構築する (M79 RF-WEB-03)。
buildUiKeyContext :: ClientState -> UiKeyContext
buildUiKeyContext st =
    let hasConfirm :: Bool
        hasConfirm = withWorkspaceOr False (isJust . (.ui.activeConfirm)) st

        hasBase :: Bool
        hasBase = case st.session of
            SessionWorkspace _ ws         -> isJust ws.ui.activeModal
            SessionUnauthenticated _ mT _ -> isJust mT
            SessionPublicShare _ _ mT     -> isJust mT
            SessionBooting                -> False
    in  UiKeyContext
            { isAuthenticated       = isWorkspaceSession st
            , hasActiveModal        = hasConfirm || hasBase
            , hasBaseModal          = hasBase
            , hasConfirmDialog      = hasConfirm
            , hasShortcutsModal     = not hasConfirm && isSettingsTabOpen SettingsTabShortcuts st
            , hasCommandPalette     = not hasConfirm && isCommandPaletteOpen st
            , hasMergeModal         = isJust (resolveMergeShortcutAction MergeShortcutNext st)
            , hasVisibleEditorShell = withWorkspaceOr False (isJust . (.editor.activeEditor)) st && isEditorPaneVisible st
            , isPreviewOnlyMode     = withWorkspaceOr False (\ ws -> isJust ws.editor.activeEditor && ws.editor.editorViewMode == ModePreview) st && isEditorPaneVisible st
            , hasSidePanelOpen      = withWorkspaceOr False (.tools.revisionHistory.isOpen) st
            , hasInspectorOpen      = isInspectorDrawerVisible st
            , hasSearchPanel        = isSearchPanelVisible st
            , hasActiveMenu         = isJust (activeMenuFocusTarget st)
            , hasDismissibleModal   = isJust (resolveEscapeModalAction st)
            , hasDismissibleToast   = hasVisibleNoticeToast st
            , isZenModeActive       = withWorkspaceOr False (.ui.zenModeActive) st
            }
