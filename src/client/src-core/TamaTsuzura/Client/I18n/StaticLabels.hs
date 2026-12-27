{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | 常時描画されるシェル・文書一覧行・エディタツールバー／補助バー／ステータスバー向けの
-- 事前エンコード済み 'MisoString' ラベルキャッシュ ('StaticUiLabels')。
-- 'jaMessages' / 'enMessages' から 1 度だけ 'ms' 変換した CAF として保持することで、
-- Wasm `.rodata` の文字列重複をゼロに保ちつつ、毎フレームの @Text -> JSString@ JSFFI 変換コストを削減する。
module TamaTsuzura.Client.I18n.StaticLabels
    ( StaticUiLabels(..)
    , jaStaticLabels
    , enStaticLabels
    , resolveStaticLabels
    , staticLabelsFor
    ) where

import           Miso.String                        (MisoString, ms)
import           TamaTsuzura.Client.I18n.Backup     (BackupZipUiMessages(..))
import           TamaTsuzura.Client.I18n.Core       (UiMessages(..))
import           TamaTsuzura.Client.I18n.Documents
    ( OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , ShareUiMessages(..)
    , TemplateUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.Editor
    ( EditorToolsUiMessages(..)
    , MacroUiMessages(..)
    , WritingStatsUiMessages(..)
    )
import           TamaTsuzura.Client.I18n.En         (enMessages)
import           TamaTsuzura.Client.I18n.Ja         (jaMessages)
import           TamaTsuzura.Client.I18n.Revisions  (DiffUiMessages(..))
import           TamaTsuzura.Client.I18n.Settings   (VersionUiMessages(..))
import           TamaTsuzura.Common.Display         (ResolvedLocale(..))

-- | 高頻度 VDOM 描画パスで使用する事前エンコード済み 'MisoString' ラベル群。
-- すべてのフィールドは対応する 'UiMessages' フィールドから 'mkStaticUiLabels' で 1 回のみ生成される。
data StaticUiLabels = StaticUiLabels
    { -- Header / Chrome / Notifications
      lblAppTitle                        :: !MisoString
      -- ^ アプリケーション名 ('appTitle')
    , lblAppSubtitle                     :: !MisoString
      -- ^ ヘッダ副題 ('appSubtitle')
    , lblStatusChecking                  :: !MisoString
      -- ^ 接続確認中バッジ ('statusChecking')
    , lblStatusOnline                    :: !MisoString
      -- ^ オンラインバッジ ('statusOnline')
    , lblStatusOffline                   :: !MisoString
      -- ^ オフラインバッジ ('statusOffline')
    , lblStatusError                     :: !MisoString
      -- ^ 接続エラーバッジ ('statusError')
    , lblActionSyncNow                   :: !MisoString
      -- ^ 今すぐ同期ボタン ('actionSyncNow')
    , lblActionHeaderMenu                :: !MisoString
      -- ^ ヘッダメニューボタン ('actionHeaderMenu')
    , lblActionHeaderMenuCompact         :: !MisoString
      -- ^ ヘッダメニューコンパクト記号 ('actionHeaderMenuCompact')
    , lblActionNewDocument               :: !MisoString
      -- ^ 新規作成ボタン ('actionNewDocument')
    , lblActionNewDocumentCompact        :: !MisoString
      -- ^ 新規作成コンパクト記号 ('actionNewDocumentCompact')
    , lblActionCreating                  :: !MisoString
      -- ^ 作成中ボタン ('actionCreating')
    , lblActionCreatingCompact           :: !MisoString
      -- ^ 作成中コンパクト記号 ('actionCreatingCompact')
    , lblActionSidebarShort              :: !MisoString
      -- ^ サイドバー開閉短縮ラベル ('actionSidebarShort')
    , lblActionCollapseSidebar           :: !MisoString
      -- ^ サイドバー折りたたみラベル ('actionCollapseSidebar')
    , lblActionExpandSidebar             :: !MisoString
      -- ^ サイドバー展開ラベル ('actionExpandSidebar')
    , lblSettingsActionOpen              :: !MisoString
      -- ^ 統合設定ボタン ('settingsActionOpen')
    , lblDisplayThemeSystem              :: !MisoString
      -- ^ 自動テーマラベル ('displayThemeSystem')
    , lblDisplayThemeLight               :: !MisoString
      -- ^ ライトテーマラベル ('displayThemeLight')
    , lblDisplayThemeDark                :: !MisoString
      -- ^ ダークテーマラベル ('displayThemeDark')
    , lblDisplayThemeSepia               :: !MisoString
      -- ^ セピアテーマラベル ('displayThemeSepia')
    , lblDisplayThemeHighContrast        :: !MisoString
      -- ^ ハイコントラストテーマラベル ('displayThemeHighContrast')
    , lblActionUnifiedLauncher           :: !MisoString
      -- ^ 一本化ランチャーラベル ('actionUnifiedLauncher')
    , lblActionUnifiedLauncherAria       :: !MisoString
      -- ^ 一本化ランチャー aria-label ('actionUnifiedLauncherAria')
    , lblActionOpenTemplateModal         :: !MisoString
      -- ^ テンプレートボタン ('actionOpenTemplateModal')
    , lblActionOpenTemplateModalAria     :: !MisoString
      -- ^ テンプレート aria-label ('actionOpenTemplateModalAria')
    , lblActionOpenDraftCenter           :: !MisoString
      -- ^ ドラフトセンターボタン ('actionOpenDraftCenter')
    , lblActionOpenDraftCenterAria       :: !MisoString
      -- ^ ドラフトセンター aria-label ('actionOpenDraftCenterAria')
    , lblActionReload                    :: !MisoString
      -- ^ 再読込ボタン ('actionReload')
    , lblActionLogout                    :: !MisoString
      -- ^ ログアウトボタン ('actionLogout')
    , lblActionLoggingOut                :: !MisoString
      -- ^ ログアウト中ボタン ('actionLoggingOut')
    , lblTooltipLogoutOfflineLocal       :: !MisoString
      -- ^ オフラインログアウトツールチップ ('tooltipLogoutOfflineLocal')
    , lblActionDismissNotice             :: !MisoString
      -- ^ 通知閉じる aria-label ('actionDismissNotice')
    , lblOfflineCacheBanner              :: !MisoString
      -- ^ オフラインキャッシュバナー ('offlineCacheBanner')
    , lblActionCancel                    :: !MisoString
      -- ^ キャンセルボタン ('actionCancel')
    , lblActionOpenVersionInfo           :: !MisoString
      -- ^ バージョン情報ボタン ('actionOpenVersionInfo')
      -- List Pane & Per-Row Labels
    , lblDocumentsHeading                :: !MisoString
      -- ^ 文書一覧見出し ('documentsHeading')
    , lblTabActiveDocuments              :: !MisoString
      -- ^ 稼働中文書タブ ('tabActiveDocuments')
    , lblTabTrashDocuments               :: !MisoString
      -- ^ ゴミ箱タブ ('tabTrashDocuments')
    , lblTablistStatusAria               :: !MisoString
      -- ^ 文書一覧タブリスト aria-label ('tablistStatusAria')
    , lblListBottomBarAria               :: !MisoString
      -- ^ モバイル一覧下部操作バー aria-label ('listBottomBarAria')
    , lblActionQuickSwitcherCompact      :: !MisoString
      -- ^ クイック切替コンパクトラベル ('actionQuickSwitcherCompact')
    , lblActionBackupImportUnified       :: !MisoString
      -- ^ バックアップ・取込ボタン ('actionBackupImportUnified')
    , lblActionOpenBackupZipModalAria    :: !MisoString
      -- ^ バックアップ・ZIP aria-label ('actionOpenBackupZipModalAria')
    , lblActionToggleBulkSelect          :: !MisoString
      -- ^ 複数選択開始ボタン ('actionToggleBulkSelect')
    , lblActionExitBulkSelect            :: !MisoString
      -- ^ 複数選択終了ボタン ('actionExitBulkSelect')
    , lblListSearchPlaceholder           :: !MisoString
      -- ^ 一覧検索プレースホルダー ('listSearchPlaceholder')
    , lblSearchQuerySyntaxHint           :: !MisoString
      -- ^ 一覧検索構文ヒント ('searchQuerySyntaxHint')
    , lblActionSearchRun                 :: !MisoString
      -- ^ 一覧検索実行ボタン ('actionSearchRun')
    , lblActionToggleListFilters         :: !MisoString
      -- ^ 詳細フィルタ開閉ボタン ('actionToggleListFilters')
    , lblFilterIncludeSubfolders         :: !MisoString
      -- ^ サブフォルダ含むラベル ('filterIncludeSubfolders')
    , lblActionClearFilters              :: !MisoString
      -- ^ フィルタ解除ボタン ('actionClearFilters')
    , lblFilterSummaryAriaLabel          :: !MisoString
      -- ^ 適用中フィルタサマリ aria-label ('filterSummaryAriaLabel')
    , lblLoadingDocuments                :: !MisoString
      -- ^ 文書一覧読込中 ('loadingDocuments')
    , lblEmptyDocuments                  :: !MisoString
      -- ^ 文書 0 件案内 ('emptyDocuments')
    , lblEmptyTrashDocuments             :: !MisoString
      -- ^ ゴミ箱空案内 ('emptyTrashDocuments')
    , lblEmptyFilteredDocuments          :: !MisoString
      -- ^ フィルタ一致なし案内 ('emptyFilteredDocuments')
    , lblActionLoadMoreDocuments         :: !MisoString
      -- ^ さらに読み込むボタン ('actionLoadMoreDocuments')
    , lblActionLoadingMoreDocuments      :: !MisoString
      -- ^ 追加読込中ボタン ('actionLoadingMoreDocuments')
    , lblUntitledDocument                :: !MisoString
      -- ^ 無題文書表示名 ('untitledDocument')
    , lblFormatMarkdown                  :: !MisoString
      -- ^ Markdown 形式ラベル ('formatMarkdownLabel')
    , lblFormatPlainText                 :: !MisoString
      -- ^ プレーンテキスト形式ラベル ('formatPlainTextLabel')
    , lblBadgeHasDraft                   :: !MisoString
      -- ^ ドラフトありバッジ ('badgeHasDraft')
    , lblBadgePendingSync                :: !MisoString
      -- ^ 未同期バッジ ('badgePendingSync')
    , lblBadgeLocalUnsynced              :: !MisoString
      -- ^ 未同期ローカルバッジ ('badgeLocalUnsynced')
    , lblBadgeSyncConflict               :: !MisoString
      -- ^ 競合退避バッジ ('badgeSyncConflict')
    , lblActionPinDocument               :: !MisoString
      -- ^ ピン留めボタン ('actionPinDocument')
    , lblActionUnpinDocument             :: !MisoString
      -- ^ ピン解除ボタン ('actionUnpinDocument')
    , lblActionDuplicateDocument         :: !MisoString
      -- ^ 複製ボタン ('actionDuplicateDocument')
    , lblActionDuplicating               :: !MisoString
      -- ^ 複製中ボタン ('actionDuplicating')
    , lblActionDocRowMenuAria            :: !MisoString
      -- ^ 文書行メニュー起動ボタン aria-label ('actionDocRowMenuAria')
    , lblDocRowMenuAria                  :: !MisoString
      -- ^ 文書行メニューパネル aria-label ('docRowMenuAria')
    , lblActionRestore                   :: !MisoString
      -- ^ 復元ボタン ('actionRestore')
    , lblActionPermanentDelete           :: !MisoString
      -- ^ 完全削除ボタン ('actionPermanentDelete')
      -- Editor Pane: Toolbar / Mode Tabs / Helper Bar / Status Bar / Inspector
    , lblLoadingDocumentBody             :: !MisoString
      -- ^ 単一文書読込中 ('loadingDocumentBody')
    , lblEmptyEditorPrompt               :: !MisoString
      -- ^ 文書未選択時案内 ('emptyEditorPrompt')
    , lblTrashReadOnlyBanner             :: !MisoString
      -- ^ ゴミ箱閲覧専用バナー ('trashReadOnlyBanner')
    , lblPreviewEmptyHint                :: !MisoString
      -- ^ プレビュー空本文ヒント ('previewEmptyHint')
    , lblActionBackToList                :: !MisoString
      -- ^ 一覧へ戻るボタン ('actionBackToList')
    , lblActionBackToListCompact         :: !MisoString
      -- ^ 一覧へ戻るコンパクト記号 ('actionBackToListCompact')
    , lblActionUndo                      :: !MisoString
      -- ^ 元に戻すボタン ('actionUndo')
    , lblActionUndoCompact               :: !MisoString
      -- ^ 元に戻すコンパクト記号 ('actionUndoCompact')
    , lblActionRedo                      :: !MisoString
      -- ^ やり直すボタン ('actionRedo')
    , lblActionRedoCompact               :: !MisoString
      -- ^ やり直すコンパクト記号 ('actionRedoCompact')
    , lblActionSave                      :: !MisoString
      -- ^ 保存ボタン ('actionSave')
    , lblActionSaving                    :: !MisoString
      -- ^ 保存中ボタン ('actionSaving')
    , lblActionSaveSwrQueued             :: !MisoString
      -- ^ SWR セッション確認後保存予約ボタン ('actionSaveSwrQueued')
    , lblStateSaved                      :: !MisoString
      -- ^ 保存済みピル ('stateSavedLabel')
    , lblStateUnsaved                    :: !MisoString
      -- ^ 未保存ピル ('stateUnsavedLabel')
    , lblStateSwrVerifying               :: !MisoString
      -- ^ SWR セッション確認中ピル ('stateSwrVerifying')
    , lblTooltipSwrVerifying             :: !MisoString
      -- ^ SWR セッション確認中ツールチップ ('tooltipSwrVerifying')
    , lblStateReadOnly                   :: !MisoString
      -- ^ 閲覧専用ピル ('stateReadOnlyLabel')
    , lblActionRestoreCompact            :: !MisoString
      -- ^ 復元コンパクトラベル ('actionRestoreCompact')
    , lblActionPermanentDeleteCompact    :: !MisoString
      -- ^ 完全削除コンパクトラベル ('actionPermanentDeleteCompact')
    , lblActionSearchToggle              :: !MisoString
      -- ^ 検索・置換ボタン ('actionSearchToggle')
    , lblActionSearchCompact             :: !MisoString
      -- ^ 検索コンパクトラベル ('actionSearchCompact')
    , lblInspectorToggle                 :: !MisoString
      -- ^ インスペクタ開閉ボタン ('inspectorToggleLabel')
    , lblActionToggleZenMode             :: !MisoString
      -- ^ 集中モードボタン ('actionToggleZenMode')
    , lblActionToolbarMore               :: !MisoString
      -- ^ その他メニューボタン ('actionToolbarMore')
    , lblActionToolbarMoreCompact        :: !MisoString
      -- ^ その他メニューコンパクト記号 ('actionToolbarMoreCompact')
    , lblActionToggleMdHelper            :: !MisoString
      -- ^ 入力補助トグル通常ラベル ('actionToggleMdHelper')
    , lblActionToggleMdHelperCompact     :: !MisoString
      -- ^ 入力補助トグルコンパクト記号 ('actionToggleMdHelperCompact')
    , lblActionShowMdHelper              :: !MisoString
      -- ^ 入力補助表示 aria-label ('actionShowMdHelper')
    , lblActionHideMdHelper              :: !MisoString
      -- ^ 入力補助折りたたみ aria-label ('actionHideMdHelper')
    , lblTablistEditorModeAria           :: !MisoString
      -- ^ 表示モード切替タブリスト aria-label ('tablistEditorModeAria')
    , lblModeEdit                        :: !MisoString
      -- ^ 編集タブ ('modeEditLabel')
    , lblModeSplit                       :: !MisoString
      -- ^ 分割タブ ('modeSplitLabel')
    , lblModePreview                     :: !MisoString
      -- ^ プレビュータブ ('modePreviewLabel')
    , lblModePreviewCompact              :: !MisoString
      -- ^ プレビュータブコンパクト短縮ラベル ('modePreviewCompact')
    , lblActionVerticalPreview           :: !MisoString
      -- ^ 縦書きボタン ('actionVerticalPreview')
    , lblActionVerticalPreviewCompact    :: !MisoString
      -- ^ 縦書きコンパクトラベル ('actionVerticalPreviewCompact')
    , lblActionVerticalPreviewAria       :: !MisoString
      -- ^ 縦書き aria-label ('actionVerticalPreviewAria')
    , lblActionScrollSyncShort           :: !MisoString
      -- ^ スクロール同期ボタン ('actionScrollSyncShort')
    , lblActionScrollSyncAria            :: !MisoString
      -- ^ スクロール同期 aria-label ('actionScrollSyncAria')
    , lblActionScrollSyncPausedVertical  :: !MisoString
      -- ^ 縦書き中スクロール同期一時停止案内 ('actionScrollSyncPausedVertical')
    , lblSplitResizerAria                :: !MisoString
      -- ^ 分割リサイザー aria-label ('splitResizerAriaLabel')
    , lblSplitResizerTitle               :: !MisoString
      -- ^ 分割リサイザー title ('splitResizerTitle')
    , lblOverflowCatViewNav              :: !MisoString
      -- ^ その他メニュー見出し: 表示・移動 ('overflowCatViewNav')
    , lblOverflowCatEditTools            :: !MisoString
      -- ^ その他メニュー見出し: 編集・ツール ('overflowCatEditTools')
    , lblOverflowCatMacros               :: !MisoString
      -- ^ その他メニュー見出し: マクロ ('overflowCatMacros')
    , lblOverflowCatExportPrint          :: !MisoString
      -- ^ その他メニュー見出し: 出力・印刷 ('overflowCatExportPrint')
    , lblOverflowCatDocActions           :: !MisoString
      -- ^ その他メニュー見出し: 文書操作 ('overflowCatDocActions')
    , lblInspectorTabOutline             :: !MisoString
      -- ^ インスペクタタブ: アウトライン ('inspectorTabOutline')
    , lblInspectorTabOrganize            :: !MisoString
      -- ^ インスペクタタブ: 整理・リンク ('inspectorTabOrganize')
    , lblInspectorTabDiagnostics         :: !MisoString
      -- ^ インスペクタタブ: 校正 ('inspectorTabDiagnostics')
    , lblActionFoldAll                   :: !MisoString
      -- ^ 全折畳ボタン ('actionFoldAll')
    , lblActionFoldAllTitle              :: !MisoString
      -- ^ 全折畳ツールチップ ('actionFoldAllTitle')
    , lblActionUnfoldAll                 :: !MisoString
      -- ^ 全展開ボタン ('actionUnfoldAll')
    , lblActionUnfoldAllTitle            :: !MisoString
      -- ^ 全展開ツールチップ ('actionUnfoldAllTitle')
    , lblActionOpenDiffBeforeSave        :: !MisoString
      -- ^ 保存前差分確認ボタン ('actionOpenDiffBeforeSave')
    , lblActionOpenDiffBeforeSaveTitle   :: !MisoString
      -- ^ 保存前差分確認ツールチップ ('actionOpenDiffBeforeSaveTitle')
    , lblActionHistoryToggle             :: !MisoString
      -- ^ 履歴ボタン ('actionHistoryToggle')
    , lblActionStartRecord               :: !MisoString
      -- ^ マクロ録画開始ボタン ('actionStartRecord')
    , lblActionStopRecord                :: !MisoString
      -- ^ マクロ録画停止ボタン ('actionStopRecord')
    , lblActionPlayOnce                  :: !MisoString
      -- ^ マクロ 1 回再生ボタン ('actionPlayOnce')
    , lblActionMacroManagerUnified       :: !MisoString
      -- ^ マクロ管理・繰返ボタン ('actionMacroManagerUnified')
    , lblActionExportUnified             :: !MisoString
      -- ^ エクスポート・変換ボタン ('actionExportUnified')
    , lblActionPrintDocument             :: !MisoString
      -- ^ 印刷ボタン ('actionPrintDocument')
    , lblActionOpenShareModal            :: !MisoString
      -- ^ 公開共有リンクボタン ('actionOpenShareModal')
    , lblActionMoveToTrash               :: !MisoString
      -- ^ ゴミ箱へボタン ('actionMoveToTrash')
    , lblActionDeleteLocalDoc            :: !MisoString
      -- ^ ローカル削除ボタン ('actionDeleteLocalDoc')
    , lblFieldTitleLabel                 :: !MisoString
      -- ^ タイトル欄 aria-label ('fieldTitleLabel')
    , lblFieldTitlePlaceholder           :: !MisoString
      -- ^ タイトル欄プレースホルダー ('fieldTitlePlaceholder')
    , lblMdHelperBarAria                 :: !MisoString
      -- ^ Markdown 入力補助バー aria-label ('mdHelperBarAriaLabel')
    , lblMdHelperH1                      :: !MisoString
      -- ^ 見出し 1 補助ボタン ('mdHelperH1')
    , lblMdHelperH2                      :: !MisoString
      -- ^ 見出し 2 補助ボタン ('mdHelperH2')
    , lblMdHelperBold                    :: !MisoString
      -- ^ 太字補助ボタン ('mdHelperBold')
    , lblMdHelperItalic                  :: !MisoString
      -- ^ 斜体補助ボタン ('mdHelperItalic')
    , lblMdHelperBullet                  :: !MisoString
      -- ^ 箇条書き補助ボタン ('mdHelperBullet')
    , lblMdHelperTask                    :: !MisoString
      -- ^ タスク補助ボタン ('mdHelperTask')
    , lblMdHelperCode                    :: !MisoString
      -- ^ コード補助ボタン ('mdHelperCode')
    , lblMdHelperQuote                   :: !MisoString
      -- ^ 引用補助ボタン ('mdHelperQuote')
    , lblMdHelperLink                    :: !MisoString
      -- ^ リンク補助ボタン ('mdHelperLink')
    , lblMdHelperTable                   :: !MisoString
      -- ^ 表補助ボタン ('mdHelperTable')
    , lblCmdInsertTable                  :: !MisoString
      -- ^ 表挿入ツールチップ ('cmdInsertTable')
    , lblMdHelperRuby                    :: !MisoString
      -- ^ ルビ補助ボタン ('mdHelperRuby')
    , lblMdHelperBouten                  :: !MisoString
      -- ^ 傍点補助ボタン ('mdHelperBouten')
    , lblMdHelperIndent                  :: !MisoString
      -- ^ 字下げ補助ボタン ('mdHelperIndent')
    , lblMdHelperOutdent                 :: !MisoString
      -- ^ 字上げ補助ボタン ('mdHelperOutdent')
    , lblKbAccessoryQuickActionsAria     :: !MisoString
      -- ^ キーボードアクセサリ操作群 aria-label ('kbAccessoryQuickActionsAria')
    , lblKbAccessorySearchAria           :: !MisoString
      -- ^ キーボードアクセサリ検索 aria-label ('kbAccessorySearchAria')
    , lblKbAccessoryPreviewAria          :: !MisoString
      -- ^ キーボードアクセサリプレビュー aria-label ('kbAccessoryPreviewAria')
    , lblStatsDetailButtonAria           :: !MisoString
      -- ^ 執筆統計詳細ボタンツールチップ ('statsDetailButtonAria')
    , lblStatsCursorPrefixSpace          :: !MisoString
      -- ^ カーソル位置接頭辞＋空白 (@statsCursorPrefix <> " "@)
    , lblDraftStatePending               :: !MisoString
      -- ^ ドラフト退避中 ('draftStatePending')
    , lblDraftStateSaved                 :: !MisoString
      -- ^ ドラフト退避済み ('draftStateSaved')
    , lblDraftStateFailed                :: !MisoString
      -- ^ ドラフト退避失敗 ('draftStateFailed')
    , lblExtensionsHeading               :: !MisoString
      -- ^ 拡張クイックバー見出し ('extensionsHeading')
    , lblExtensionsHeadingCompact        :: !MisoString
      -- ^ 拡張クイックバーコンパクト見出し ('extensionsHeadingCompact')
    , lblActionShowExtQuickBar           :: !MisoString
      -- ^ 拡張クイックバー展開 aria-label ('actionShowExtQuickBar')
    , lblActionHideExtQuickBar           :: !MisoString
      -- ^ 拡張クイックバー折りたたみ aria-label ('actionHideExtQuickBar')
    , lblExtQuickBarToggleOpenIcon       :: !MisoString
      -- ^ 拡張クイックバー展開記号 ('extQuickBarToggleOpenIcon')
    , lblExtQuickBarToggleClosedIcon     :: !MisoString
      -- ^ 拡張クイックバー折りたたみ記号 ('extQuickBarToggleClosedIcon')
    , lblRecIndicatorLabel               :: !MisoString
      -- ^ マクロ録画中ラベル ('recIndicatorLabel')
    , lblReplayingIndicatorLabel         :: !MisoString
      -- ^ マクロ再生中ラベル ('replayingIndicatorLabel')
    , lblActionCancelReplay              :: !MisoString
      -- ^ マクロ再生中断ボタン ('actionCancelReplay')
    , lblInspectorDrawerAria             :: !MisoString
      -- ^ 文書インスペクタドロワー aria-label ('inspectorDrawerAria')
    , lblInspectorTablistAria            :: !MisoString
      -- ^ 文書インスペクタタブリスト aria-label ('inspectorTablistAria')
    , lblInspectorCloseAria              :: !MisoString
      -- ^ 文書インスペクタ閉じる aria-label ('inspectorCloseAria')
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show StaticUiLabels
#endif

-- | 'UiMessages' カタログから 1 回のみ 'ms' 変換を実行して 'StaticUiLabels' を構築する。
-- インライン展開を抑制して JA / EN 双方の CAF が単一の構築ワーカーを共有するようにする。
{-# NOINLINE mkStaticUiLabels #-}
mkStaticUiLabels :: UiMessages -> StaticUiLabels
mkStaticUiLabels msgs = StaticUiLabels
    { lblAppTitle                        = ms msgs.appTitle
    , lblAppSubtitle                     = ms msgs.appSubtitle
    , lblStatusChecking                  = ms msgs.statusChecking
    , lblStatusOnline                    = ms msgs.statusOnline
    , lblStatusOffline                   = ms msgs.statusOffline
    , lblStatusError                     = ms msgs.statusError
    , lblActionSyncNow                   = ms msgs.actionSyncNow
    , lblActionHeaderMenu                = ms msgs.actionHeaderMenu
    , lblActionHeaderMenuCompact         = ms msgs.actionHeaderMenuCompact
    , lblActionNewDocument               = ms msgs.actionNewDocument
    , lblActionNewDocumentCompact        = ms msgs.actionNewDocumentCompact
    , lblActionCreating                  = ms msgs.actionCreating
    , lblActionCreatingCompact           = ms msgs.actionCreatingCompact
    , lblActionSidebarShort              = ms msgs.editorToolsUi.actionSidebarShort
    , lblActionCollapseSidebar           = ms msgs.editorToolsUi.actionCollapseSidebar
    , lblActionExpandSidebar             = ms msgs.editorToolsUi.actionExpandSidebar
    , lblSettingsActionOpen              = ms msgs.editorToolsUi.settingsActionOpen
    , lblDisplayThemeSystem              = ms msgs.displayThemeSystem
    , lblDisplayThemeLight               = ms msgs.displayThemeLight
    , lblDisplayThemeDark                = ms msgs.displayThemeDark
    , lblDisplayThemeSepia               = ms msgs.editorToolsUi.displayThemeSepia
    , lblDisplayThemeHighContrast        = ms msgs.editorToolsUi.displayThemeHighContrast
    , lblActionUnifiedLauncher           = ms msgs.editorToolsUi.actionUnifiedLauncher
    , lblActionUnifiedLauncherAria       = ms msgs.editorToolsUi.actionUnifiedLauncherAria
    , lblActionOpenTemplateModal         = ms msgs.templateUi.actionOpenTemplateModal
    , lblActionOpenTemplateModalAria     = ms msgs.templateUi.actionOpenTemplateModalAria
    , lblActionOpenDraftCenter           = ms msgs.diffUi.actionOpenDraftCenter
    , lblActionOpenDraftCenterAria       = ms msgs.diffUi.actionOpenDraftCenterAria
    , lblActionReload                    = ms msgs.actionReload
    , lblActionLogout                    = ms msgs.actionLogout
    , lblActionLoggingOut                = ms msgs.actionLoggingOut
    , lblTooltipLogoutOfflineLocal       = ms msgs.tooltipLogoutOfflineLocal
    , lblActionDismissNotice             = ms msgs.actionDismissNotice
    , lblOfflineCacheBanner              = ms msgs.offlineCacheBanner
    , lblActionCancel                    = ms msgs.actionCancel
    , lblActionOpenVersionInfo           = ms msgs.versionUi.actionOpenVersionInfo
    , lblDocumentsHeading                = ms msgs.documentsHeading
    , lblTabActiveDocuments              = ms msgs.tabActiveDocuments
    , lblTabTrashDocuments               = ms msgs.tabTrashDocuments
    , lblTablistStatusAria               = ms msgs.editorToolsUi.tablistStatusAria
    , lblListBottomBarAria               = ms msgs.editorToolsUi.listBottomBarAria
    , lblActionQuickSwitcherCompact      = ms msgs.editorToolsUi.actionQuickSwitcherCompact
    , lblActionBackupImportUnified       = ms msgs.editorToolsUi.actionBackupImportUnified
    , lblActionOpenBackupZipModalAria    = ms msgs.backupZipUi.actionOpenBackupZipModalAria
    , lblActionToggleBulkSelect          = ms msgs.organizeUi.actionToggleBulkSelect
    , lblActionExitBulkSelect            = ms msgs.organizeUi.actionExitBulkSelect
    , lblListSearchPlaceholder           = ms msgs.listSearchPlaceholder
    , lblSearchQuerySyntaxHint           = ms msgs.organizeUi.searchQuerySyntaxHint
    , lblActionSearchRun                 = ms msgs.actionSearchRun
    , lblActionToggleListFilters         = ms msgs.actionToggleListFilters
    , lblFilterIncludeSubfolders         = ms msgs.filterIncludeSubfolders
    , lblActionClearFilters              = ms msgs.actionClearFilters
    , lblFilterSummaryAriaLabel          = ms msgs.filterSummaryAriaLabel
    , lblLoadingDocuments                = ms msgs.loadingDocuments
    , lblEmptyDocuments                  = ms msgs.emptyDocuments
    , lblEmptyTrashDocuments             = ms msgs.emptyTrashDocuments
    , lblEmptyFilteredDocuments          = ms msgs.emptyFilteredDocuments
    , lblActionLoadMoreDocuments         = ms msgs.actionLoadMoreDocuments
    , lblActionLoadingMoreDocuments      = ms msgs.actionLoadingMoreDocuments
    , lblUntitledDocument                = ms msgs.untitledDocument
    , lblFormatMarkdown                  = ms msgs.formatMarkdownLabel
    , lblFormatPlainText                 = ms msgs.formatPlainTextLabel
    , lblBadgeHasDraft                   = ms msgs.badgeHasDraft
    , lblBadgePendingSync                = ms msgs.badgePendingSync
    , lblBadgeLocalUnsynced              = ms msgs.badgeLocalUnsynced
    , lblBadgeSyncConflict               = ms msgs.badgeSyncConflict
    , lblActionPinDocument               = ms msgs.organizeUi.actionPinDocument
    , lblActionUnpinDocument             = ms msgs.organizeUi.actionUnpinDocument
    , lblActionDuplicateDocument         = ms msgs.organizeUi.actionDuplicateDocument
    , lblActionDuplicating               = ms msgs.organizeUi.actionDuplicating
    , lblActionDocRowMenuAria            = ms msgs.organizeUi.actionDocRowMenuAria
    , lblDocRowMenuAria                  = ms msgs.organizeUi.docRowMenuAria
    , lblActionRestore                   = ms msgs.actionRestore
    , lblActionPermanentDelete           = ms msgs.actionPermanentDelete
    , lblLoadingDocumentBody             = ms msgs.loadingDocumentBody
    , lblEmptyEditorPrompt               = ms msgs.emptyEditorPrompt
    , lblTrashReadOnlyBanner             = ms msgs.trashReadOnlyBanner
    , lblPreviewEmptyHint                = ms msgs.previewEmptyHint
    , lblActionBackToList                = ms msgs.actionBackToList
    , lblActionBackToListCompact         = ms msgs.actionBackToListCompact
    , lblActionUndo                      = ms msgs.actionUndo
    , lblActionUndoCompact               = ms msgs.actionUndoCompact
    , lblActionRedo                      = ms msgs.actionRedo
    , lblActionRedoCompact               = ms msgs.actionRedoCompact
    , lblActionSave                      = ms msgs.actionSave
    , lblActionSaving                    = ms msgs.actionSaving
    , lblActionSaveSwrQueued             = ms msgs.editorToolsUi.actionSaveSwrQueued
    , lblStateSaved                      = ms msgs.stateSavedLabel
    , lblStateUnsaved                    = ms msgs.stateUnsavedLabel
    , lblStateSwrVerifying               = ms msgs.editorToolsUi.stateSwrVerifying
    , lblTooltipSwrVerifying             = ms msgs.editorToolsUi.tooltipSwrVerifying
    , lblStateReadOnly                   = ms msgs.stateReadOnlyLabel
    , lblActionRestoreCompact            = ms msgs.actionRestoreCompact
    , lblActionPermanentDeleteCompact    = ms msgs.actionPermanentDeleteCompact
    , lblActionSearchToggle              = ms msgs.actionSearchToggle
    , lblActionSearchCompact             = ms msgs.editorToolsUi.actionSearchCompact
    , lblInspectorToggle                 = ms msgs.editorToolsUi.inspectorToggleLabel
    , lblActionToggleZenMode             = ms msgs.editorToolsUi.actionToggleZenMode
    , lblActionToolbarMore               = ms msgs.actionToolbarMore
    , lblActionToolbarMoreCompact        = ms msgs.actionToolbarMoreCompact
    , lblActionToggleMdHelper            = ms msgs.actionToggleMdHelper
    , lblActionToggleMdHelperCompact     = ms msgs.actionToggleMdHelperCompact
    , lblActionShowMdHelper              = ms msgs.actionShowMdHelper
    , lblActionHideMdHelper              = ms msgs.actionHideMdHelper
    , lblTablistEditorModeAria           = ms msgs.editorToolsUi.tablistEditorModeAria
    , lblModeEdit                        = ms msgs.modeEditLabel
    , lblModeSplit                       = ms msgs.modeSplitLabel
    , lblModePreview                     = ms msgs.modePreviewLabel
    , lblModePreviewCompact              = ms msgs.modePreviewCompact
    , lblActionVerticalPreview           = ms msgs.editorToolsUi.actionVerticalPreview
    , lblActionVerticalPreviewCompact    = ms msgs.editorToolsUi.actionVerticalPreviewCompact
    , lblActionVerticalPreviewAria       = ms msgs.editorToolsUi.actionVerticalPreviewAria
    , lblActionScrollSyncShort           = ms msgs.editorToolsUi.actionScrollSyncShort
    , lblActionScrollSyncAria            = ms msgs.editorToolsUi.actionScrollSyncAria
    , lblActionScrollSyncPausedVertical  = ms msgs.editorToolsUi.actionScrollSyncPausedVertical
    , lblSplitResizerAria                = ms msgs.editorToolsUi.splitResizerAriaLabel
    , lblSplitResizerTitle               = ms msgs.editorToolsUi.splitResizerTitle
    , lblOverflowCatViewNav              = ms msgs.editorToolsUi.overflowCatViewNav
    , lblOverflowCatEditTools            = ms msgs.editorToolsUi.overflowCatEditTools
    , lblOverflowCatMacros               = ms msgs.editorToolsUi.overflowCatMacros
    , lblOverflowCatExportPrint          = ms msgs.editorToolsUi.overflowCatExportPrint
    , lblOverflowCatDocActions           = ms msgs.editorToolsUi.overflowCatDocActions
    , lblInspectorTabOutline             = ms msgs.editorToolsUi.inspectorTabOutline
    , lblInspectorTabOrganize            = ms msgs.editorToolsUi.inspectorTabOrganize
    , lblInspectorTabDiagnostics         = ms msgs.editorToolsUi.inspectorTabDiagnostics
    , lblActionFoldAll                   = ms msgs.editorToolsUi.actionFoldAll
    , lblActionFoldAllTitle              = ms msgs.editorToolsUi.actionFoldAllTitle
    , lblActionUnfoldAll                 = ms msgs.editorToolsUi.actionUnfoldAll
    , lblActionUnfoldAllTitle            = ms msgs.editorToolsUi.actionUnfoldAllTitle
    , lblActionOpenDiffBeforeSave        = ms msgs.diffUi.actionOpenDiffBeforeSave
    , lblActionOpenDiffBeforeSaveTitle   = ms msgs.diffUi.actionOpenDiffBeforeSaveTitle
    , lblActionHistoryToggle             = ms msgs.actionHistoryToggle
    , lblActionStartRecord               = ms msgs.macroUi.actionStartRecord
    , lblActionStopRecord                = ms msgs.macroUi.actionStopRecord
    , lblActionPlayOnce                  = ms msgs.macroUi.actionPlayOnce
    , lblActionMacroManagerUnified       = ms msgs.editorToolsUi.actionMacroManagerUnified
    , lblActionExportUnified             = ms msgs.editorToolsUi.actionExportUnified
    , lblActionPrintDocument             = ms msgs.editorToolsUi.actionPrintDocument
    , lblActionOpenShareModal            = ms msgs.shareUi.actionOpenShareModal
    , lblActionMoveToTrash               = ms msgs.actionMoveToTrash
    , lblActionDeleteLocalDoc            = ms msgs.actionDeleteLocalDoc
    , lblFieldTitleLabel                 = ms msgs.fieldTitleLabel
    , lblFieldTitlePlaceholder           = ms msgs.fieldTitlePlaceholder
    , lblMdHelperBarAria                 = ms msgs.mdHelperBarAriaLabel
    , lblMdHelperH1                      = ms msgs.mdHelperH1
    , lblMdHelperH2                      = ms msgs.mdHelperH2
    , lblMdHelperBold                    = ms msgs.mdHelperBold
    , lblMdHelperItalic                  = ms msgs.mdHelperItalic
    , lblMdHelperBullet                  = ms msgs.mdHelperBullet
    , lblMdHelperTask                    = ms msgs.mdHelperTask
    , lblMdHelperCode                    = ms msgs.mdHelperCode
    , lblMdHelperQuote                   = ms msgs.mdHelperQuote
    , lblMdHelperLink                    = ms msgs.mdHelperLink
    , lblMdHelperTable                   = ms msgs.mdHelperTable
    , lblCmdInsertTable                  = ms msgs.paletteUi.cmdInsertTable
    , lblMdHelperRuby                    = ms msgs.mdHelperRuby
    , lblMdHelperBouten                  = ms msgs.mdHelperBouten
    , lblMdHelperIndent                  = ms msgs.mdHelperIndent
    , lblMdHelperOutdent                 = ms msgs.mdHelperOutdent
    , lblKbAccessoryQuickActionsAria     = ms msgs.editorToolsUi.kbAccessoryQuickActionsAria
    , lblKbAccessorySearchAria           = ms msgs.editorToolsUi.kbAccessorySearchAria
    , lblKbAccessoryPreviewAria          = ms msgs.editorToolsUi.kbAccessoryPreviewAria
    , lblStatsDetailButtonAria           = ms msgs.writingStatsUi.statsDetailButtonAria
    , lblStatsCursorPrefixSpace          = ms (msgs.statsCursorPrefix <> " ")
    , lblDraftStatePending               = ms msgs.draftStatePending
    , lblDraftStateSaved                 = ms msgs.draftStateSaved
    , lblDraftStateFailed                = ms msgs.draftStateFailed
    , lblExtensionsHeading               = ms msgs.extensionsHeading
    , lblExtensionsHeadingCompact        = ms msgs.extensionsHeadingCompact
    , lblActionShowExtQuickBar           = ms msgs.actionShowExtQuickBar
    , lblActionHideExtQuickBar           = ms msgs.actionHideExtQuickBar
    , lblExtQuickBarToggleOpenIcon       = ms msgs.extQuickBarToggleOpenIcon
    , lblExtQuickBarToggleClosedIcon     = ms msgs.extQuickBarToggleClosedIcon
    , lblRecIndicatorLabel               = ms msgs.macroUi.recIndicatorLabel
    , lblReplayingIndicatorLabel         = ms msgs.macroUi.replayingIndicatorLabel
    , lblActionCancelReplay              = ms msgs.macroUi.actionCancelReplay
    , lblInspectorDrawerAria             = ms msgs.editorToolsUi.inspectorDrawerAria
    , lblInspectorTablistAria            = ms msgs.editorToolsUi.inspectorTablistAria
    , lblInspectorCloseAria              = ms msgs.editorToolsUi.inspectorCloseAria
    }

-- | 日本語ロケール用の事前エンコード済みシェルラベル CAF。
jaStaticLabels :: StaticUiLabels
jaStaticLabels = mkStaticUiLabels jaMessages

-- | 英語ロケール用の事前エンコード済みシェルラベル CAF。
enStaticLabels :: StaticUiLabels
enStaticLabels = mkStaticUiLabels enMessages

-- | 解決済みロケールに対応する事前エンコード済み 'StaticUiLabels' を返す。
resolveStaticLabels :: ResolvedLocale -> StaticUiLabels
resolveStaticLabels ResolvedLocaleJa = jaStaticLabels
resolveStaticLabels ResolvedLocaleEn = enStaticLabels

-- | 'UiMessages' の解決済みロケールに対応する事前エンコード済み 'StaticUiLabels' を返す。
staticLabelsFor :: UiMessages -> StaticUiLabels
staticLabelsFor msgs = resolveStaticLabels msgs.uiLocale
