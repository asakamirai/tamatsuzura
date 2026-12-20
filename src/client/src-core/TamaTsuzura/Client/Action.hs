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
    , ShortcutEditorOp(..)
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
    ) where

import           Data.Maybe                            (isJust, isNothing)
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
    , ShortcutEditorOp(..)
    , TemplateAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , PendingEditorBody(..)
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsMessages(..)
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
    ( BackupZipModalState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , DiffBeforeSaveState(..)
    , DocumentShareModalState(..)
    , DraftCenterState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , MacroUiState(..)
    , PaletteCandidatesCache(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , ViewCacheState(..)
    , currentAuthSession
    , currentUserProfile
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , hasBlockingModalOpen
    , isSwrPending
    , resolveStateLocale
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , isTrashed
    )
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
    | ShortcutEditorAct !ShortcutEditorOp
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
                || state.bulkOrganize.isMutating
        isCreatingOrImporting :: Bool
        isCreatingOrImporting =
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.bulkTrash.isBulkTrashMutating
        isOffline :: Bool
        isOffline = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)
        swrPending :: Bool
        swrPending = isSwrPending state
        isLocalDoc :: Bool
        isLocalDoc = maybe False (isLocalDocumentId . (.id)) state.selectedDocument
        isPinningSelected :: Bool
        isPinningSelected = maybe False (\ d -> Set.member d.id state.pinningDocIds) state.selectedDocument
        isSyncingSelected :: Bool
        isSyncingSelected = maybe False (\ d -> state.syncingDocId == Just d.id) state.selectedDocument
        sidePanelOpen :: Bool
        sidePanelOpen = state.revisionHistory.isHistoryOpen
    in  case appCmdId of
            AppCmdOpenQuickSwitcher     -> not isAuthed || hasBlockingModalOpen state
            AppCmdNewDocument           -> not isAuthed || isCreatingOrImporting || swrPending
            AppCmdOpenTemplateModal     -> not isAuthed || state.isLoggingOut || swrPending || (hasBlockingModalOpen state && not state.templateModal.tplModalOpen)
            AppCmdSaveDocument          -> not hasDoc || readOnly || isBusy
            AppCmdOpenDiffBeforeSave    -> not hasDoc || readOnly || isBusy || swrPending || (hasBlockingModalOpen state && not state.diffBeforeSave.diffModalOpen)
            AppCmdTogglePinDocument     -> not hasDoc || readOnly || isBusy || swrPending || isPinningSelected || state.bulkTrash.isBulkTrashMutating || isSyncingSelected
            AppCmdDuplicateDocument     -> not hasDoc || readOnly || isBusy || swrPending || isCreatingOrImporting || state.bulkTrash.isBulkTrashMutating
            AppCmdMoveToTrash           -> not hasDoc || readOnly || isBusy || swrPending || (isOffline && not isLocalDoc)
            AppCmdExportOriginal        -> not hasDoc
            AppCmdOpenExportModal       -> not hasDoc
            AppCmdImportDocument        -> not isAuthed || isCreatingOrImporting || swrPending
            AppCmdOpenBackupZipModal    -> not isAuthed || state.isLoggingOut || isCreatingOrImporting || swrPending || (hasBlockingModalOpen state && not state.backupZip.backupModalOpen)
            AppCmdOpenDraftCenter       -> not isAuthed || state.isLoggingOut || swrPending || (hasBlockingModalOpen state && not state.draftCenter.draftCenterOpen)
            AppCmdPrintDocument         -> not hasDoc
            AppCmdToggleSearch          -> not hasDoc || sidePanelOpen
            AppCmdToggleReplace         -> not hasDoc || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdGoToLine              -> not hasDoc || sidePanelOpen
            AppCmdToggleMetadata        -> not hasDoc
            AppCmdToggleHistory         -> not hasDoc || isOffline || isLocalDoc || swrPending
            AppCmdToggleExtensions      -> not isAuthed
            AppCmdToggleOutline         -> not isMarkdown || sidePanelOpen
            AppCmdFoldAll               -> not isMarkdown || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdUnfoldAll             -> not isMarkdown || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdToggleTaskDone        -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdInsertTable           -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdTableAddRow           -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdTableDeleteRow        -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdTableAddColumn        -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdTableDeleteColumn     -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdRenumberOrderedList   -> not isMarkdown || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdModeEdit              -> not hasDoc || sidePanelOpen
            AppCmdModeSplit             -> not hasDoc || state.isNarrowViewport || sidePanelOpen
            AppCmdModePreview           -> not hasDoc || sidePanelOpen
            AppCmdToggleVerticalPreview -> not hasDoc || sidePanelOpen
            AppCmdToggleZenMode         -> not hasDoc || sidePanelOpen
            AppCmdToggleDesktopSidebar  -> not isAuthed || state.isNarrowViewport
            AppCmdCycleTheme            -> not isAuthed
            AppCmdCycleLocale           -> not isAuthed
            AppCmdCycleLayoutDensity    -> not isAuthed
            AppCmdToggleDisplaySettings -> not isAuthed
            AppCmdSyncNow               -> not isAuthed || isJust state.savingDocument || isJust state.syncingDocId || swrPending
            AppCmdOpenShortcutsHelp     -> not isAuthed
            AppCmdOpenAccountSettings   -> not isAuthed || state.isLoggingOut || state.versionInfo.isRebuildingCache || swrPending
            AppCmdOpenDocumentShare     -> not hasDoc || readOnly || isOffline || isLocalDoc || isBusy || swrPending || (hasBlockingModalOpen state && not state.shareModal.shareModalOpen)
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
            Set.member extId state.extRuntime.enabledExtensions
                && any
                    (\ entry ->
                        entry.metadata.extensionId == extId
                            && any
                                (\ cmd ->
                                    cmd.commandId == cmdId
                                        && (not (isMarkdownOnlyScope cmd.formatScope) || state.draft.format == FormatMarkdown)
                                )
                                entry.commands
                    )
                    state.extRuntime.extensionCatalog
    in  not hasDoc
            || readOnly
            || isBusy
            || state.revisionHistory.isHistoryOpen
            || isJust state.settingsModalTab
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
            | entry <- state.extRuntime.extensionCatalog
            , let extId = entry.metadata.extensionId
            , Set.member extId state.extRuntime.enabledExtensions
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
                    isNothing (currentUserProfile state)
                        || state.isCreatingDocument
                        || state.isImportingDocument
                        || isJust state.duplicatingDocId
                        || state.bulkOrganize.isMutating
                        || state.bulkTrash.isBulkTrashMutating
            in  [ QuickCommandCandidate
                    { key          = PalKeyTemplateCreate tpl.tplId
                    , category     = PalCatDocument
                    , categoryName = pUi.catDocument
                    , label        = msgs.templateUi.cmdCreateFromTemplatePrefix <> toText tpl.tplName
                    , description  =
                        let ttlPat :: Text
                            ttlPat = toText tpl.tplTitleTemplate
                        in  if Txt.null ttlPat
                                then msgs.templateUi.modalLead
                                else ttlPat
                    , keywords     =
                        [ "template", "new", "create", "テンプレート", "雛形"
                        , toText tpl.tplName
                        , toText tpl.tplTitleTemplate
                        ] <> maybe [] (\ fp -> [toText fp]) tpl.tplFolder
                    , shortcutId   = Nothing
                    , isDisabled   = isTemplateCreateDisabled
                    , isRecent     = False
                    , action       = TemplateAct (TplActRequestCreateDoc tpl.tplId)
                    }
                | tpl <- state.templates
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
            | slot <- state.macroStore.slots
            , not (null slot.steps)
            ]
    in  let effectiveCmdQuery :: Text
            effectiveCmdQuery = case resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery of
                PaletteInputCommands q -> q
                _                      -> state.quickPalette.commandPaletteQuery
        in  rankQuickCommandCandidates
                effectiveCmdQuery
                state.quickPalette.recentCmdKeys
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
    PalKeyTemplateCreate tid  -> TemplateAct (TplActRequestCreateDoc tid)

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
syncPaletteCandidatesCache msgs state
    | not state.quickPalette.commandPaletteOpen =
        if isNothing state.viewCache.vcPalette
            then state
            else state { viewCache = state.viewCache { vcPalette = Nothing } }
    | otherwise =
        let effInput :: EffectivePaletteInput
            effInput = resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery

            loc :: ResolvedLocale
            loc = resolveStateLocale state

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
        in  state { viewCache = state.viewCache { vcPalette = Just nextCache } }

-- | 文書クイックスイッチャー候補一覧をキャッシュ優先で解決する。
resolvePaletteDocCandidates :: UiMessages -> ClientState -> [QuickDocCandidate]
resolvePaletteDocCandidates msgs state =
    let effInput :: EffectivePaletteInput
        effInput = resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery
    in  case state.viewCache.vcPalette of
            Just cached
                | cached.pccInput == effInput && cached.pccLocale == resolveStateLocale state ->
                    cached.pccDocs
            _ -> buildQuickDocCandidates msgs state

-- | コマンドパレット候補一覧をキャッシュ優先で解決する。
resolvePaletteCommandCandidates :: UiMessages -> ClientState -> [QuickCommandCandidate ClientAction]
resolvePaletteCommandCandidates msgs state =
    let effInput :: EffectivePaletteInput
        effInput = resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery
    in  case state.viewCache.vcPalette of
            Just cached
                | cached.pccInput == effInput && cached.pccLocale == resolveStateLocale state ->
                    map (\ c -> c { action = paletteCommandKeyToAction c.action }) cached.pccCommands
            _ -> buildPaletteCommands msgs state

-- | パレット @\@@ 見出しジャンプ候補一覧をキャッシュ優先で解決する。
resolvePaletteHeadingCandidates :: ClientState -> Text -> [QuickHeadingCandidate]
resolvePaletteHeadingCandidates state rawHeadingQuery =
    let effInput :: EffectivePaletteInput
        effInput = resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery
    in  case state.viewCache.vcPalette of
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
