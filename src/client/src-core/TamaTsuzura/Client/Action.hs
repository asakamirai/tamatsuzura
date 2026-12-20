{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Action
    ( ClientAction(..)
    , SwrBootPayload(..)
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

import           Data.Map.Strict                 (Map)
import           Data.Maybe                      (isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.Action.SubActions
    ( AccountSettingsAction(..)
    , BackupZipAction(..)
    , DraftCenterMergeAction(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    , VersionInfoAction(..)
    , accountSettingsMayAffectDocLinkCandidates
    , accountSettingsMayAffectWorkspace
    , accountSettingsShouldCloseOverflowMenus
    , backupZipMayAffectDocLinkCandidates
    , backupZipMayAffectWorkspace
    , backupZipShouldCloseOverflowMenus
    , draftCenterMergeMayAffectDocLinkCandidates
    , draftCenterMergeMayAffectWorkspace
    , draftCenterMergeRequiresPendingBodyFlush
    , draftCenterMergeShouldCloseOverflowMenus
    , exportModalRequiresPendingBodyFlush
    , exportModalShouldCloseOverflowMenus
    , macroShouldCloseOverflowMenus
    , revisionDiffMayAffectDocLinkCandidates
    , revisionDiffMayAffectWorkspace
    , revisionDiffRequiresPendingBodyFlush
    , revisionDiffShouldCloseOverflowMenus
    , shareActionMayAffectWorkspace
    , shareActionShouldCloseOverflowMenus
    , templateActionMayChangeSelectedDocument
    , templateActionRequiresPendingBodyFlush
    , templateActionShouldCloseOverflowMenus
    , versionInfoMayAffectWorkspace
    , versionInfoRequiresPendingBodyFlush
    , versionInfoShouldCloseOverflowMenus
    )
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorageEvent(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , PendingEditorBody(..)
    , TableEditOp(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( FileDropEvent(..)
    , FilePickResult(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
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
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , LocalProtectedDataSummary(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineBodySearchResult(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UiLocale(..)
    , UserExtensionPrefs(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandCategory(..)
    , AppCommandId(..)
    , EffectivePaletteInput(..)
    , MacroBasicCommand(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , macroBasicCommandKey
    , rankQuickCommandCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , ShortcutPlatform(..)
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection
    , CreateDocumentRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , WorkspaceBootstrapResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , HealthStatus(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    )
import           TamaTsuzura.Common.DocLink      (BacklinksResponse)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , Tag
    , TagSet
    , isTrashed
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , UserPreferencesResponse(..)
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateId
    , TemplateListResponse(..)
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , isMarkdownOnlyScope
    )

import           TamaTsuzura.Client.State
    ( AuthFormMode(..)
    , SettingsTab(..)
    , InspectorTab(..)
    , currentAuthSession
    , currentUserProfile
    , EditorViewMode(..)
    , EditorDraft(..)
    , RevisionHistoryState(..)
    , DiffBeforeSaveState(..)
    , ExtensionCatalogEntry(..)
    , ShortcutEditorOp(..)
    , MacroUiState(..)
    , BackupZipModalState(..)
    , BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , TemplateAction(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , DocumentShareModalState(..)
    , ShareAction(..)
    , ClientState(..)
    , BulkTrashState(..)
    , DraftCenterState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    , PaletteCandidatesCache(..)
    , ViewCacheState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , hasBlockingModalOpen
    , isSwrPending
    , resolveStateLocale
    )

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
      -- ^ 端末共通表示設定 (12 項目) のマルチ端末サーバ同期 ON/OFF を切り替える (端末固有設定)
    | ToggleDisplaySettings
      -- ^ 統合設定モーダル（表示・執筆タブ）を開閉する
    | OpenSettingsModal !SettingsTab
      -- ^ 統合設定モーダルを指定タブで開く (M78 RF-UI-01)
    | SwitchSettingsTab !SettingsTab
      -- ^ 統合設定モーダル内のアクティブタブを切り替える (M78 RF-UI-01)
    | CloseSettingsModal
      -- ^ 統合設定モーダルを閉じる (M78 RF-UI-01)
    | CycleThemeMode
      -- ^ ヘッダのクイックボタンから配色テーマを循環切替する (M78 RF-UI-01)
    | ToggleInspector
      -- ^ 共通文書インスペクタドロワーを開閉する (M78 RF-UI-03)
    | OpenInspectorTab !InspectorTab
      -- ^ 共通文書インスペクタドロワーを指定タブで開く／切り替える (M78 RF-UI-03)
    | CloseInspector
      -- ^ 共通文書インスペクタドロワーを閉じる (M78 RF-UI-03)
    | ToggleHeaderMenu
      -- ^ モバイルヘッダのオーバーフローメニュー開閉
    | ToggleListBottomMenu
      -- ^ モバイル文書一覧下部操作バーの上向きメニュー開閉 (M70 Phase 1)
    | ToggleToolbarMenu
      -- ^ モバイルエディタツールバーの「その他」メニュー開閉
    | CloseOverflowMenus
      -- ^ ヘッダ・ツールバー・サイドバー文書行のオーバーフローメニューを閉じる
    | ToggleDocRowMenu !DocumentId
      -- ^ サイドバー文書一覧の指定行「…」アクションメニューを開閉する
    | CloseDocRowMenu
      -- ^ サイドバー文書一覧の行アクションメニューを閉じる
    | ViewportNarrowChanged !Bool
      -- ^ ビューポート幅のモバイル狭幅 (@max-width: 899px@) 変化通知
    | ViewportCompactChanged !Bool
      -- ^ ビューポート幅の小型スマートフォン幅 (@max-width: 600px@) 変化通知
    | CoarsePointerChanged !Bool
      -- ^ 主入力装置の粗ポインタ (@pointer: coarse@) 変化通知
    | PlatformDetected !ShortcutPlatform
      -- ^ 起動時のショートカット表記プラットフォーム判定結果通知
    | BrowserLocaleDetected !ResolvedLocale
      -- ^ 起動時のブラウザ言語設定検出結果通知 (M70 Phase 3)
    | SetThemeMode !ThemeMode
      -- ^ 配色テーマの変更
    | SetUiLocale !UiLocale
      -- ^ UI 表示言語 (自動 / 日本語 / 英語) の変更 (M70 Phase 3)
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
    | SetRememberDocViewMode !Bool
      -- ^ 文書ごとの表示モード記憶 (端末ローカル設定) の ON/OFF 切替
    | SetMarkdownGfmBreaks !Bool
      -- ^ Markdown 段落内単一改行の @\<br\>@ 反映 (GFM breaks) の ON/OFF 切替 (M67 Phase 1)
    | SetVerticalParagraphIndent !Bool
      -- ^ 縦書きプレビュー時の段落先頭 1 字下げオプションの ON/OFF 切替 (M67 Phase 2)
    | SetReadingSpeedCpm !Int
      -- ^ 執筆統計の推定読了時間算出に用いる読了速度 (200〜1200 字/分) を変更する (端末ローカル保存, M67 Phase 3)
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
      -- ^ 文書一覧サイドバーの詳細フィルタ・フォルダ階層ツリー領域の展開・折りたたみ切替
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
    | ToggleTaskDone
      -- ^ 選択行のタスクリスト完了状態 (@[ ]@ ↔ @[x]@) をトグルする (M67 Phase 2)
    | InsertMarkdownTable
      -- ^ カーソル位置へ GFM Markdown テーブル雛形 (3 列 × 2 行) を挿入する (M67 Phase 2)
    | ApplyTableEdit !TableEditOp
      -- ^ カーソル位置の GFM Markdown テーブルに対して行・列編集を実行する (M67 Phase 2)
    | RenumberOrderedList
      -- ^ カーソル位置の番号付きリストを 1 から順に自動リナンバリングする (M67 Phase 2)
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
    | TagsLoaded !Int !DocumentStatusFilter !(Either ApiClientError TagListResponse)
      -- ^ @GET /api/tags?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
    | FoldersLoaded !Int !DocumentStatusFilter !(Either ApiClientError FolderListResponse)
      -- ^ @GET /api/folders?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
    | RequestStatusFilter !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱タブの切替要求 (未保存変更があれば確認ダイアログ)
    | UpdateListSearchInput !Text
      -- ^ 文書一覧の検索入力欄の変更 (デバウンス後に自動再検索)
    | ListSearchDebounceFired !Int !Int
      -- ^ サイドバー検索デバウンスタイマ発火 (認証セッション世代番号, 検索デバウンス世代番号)
    | SubmitListSearch
      -- ^ 文書一覧の即時検索実行
    | SelectFilterTag !(Maybe Tag)
      -- ^ 単一タグセレクトの変更 ('Nothing' で全タグ解除、'Just t' でタグ指定＋タグなし解除)
    | AddFilterTag !Tag
      -- ^ 複数タグ絞り込みへタグを 1 件追加する
    | RemoveFilterTag !Tag
      -- ^ 複数タグ絞り込みから指定タグを 1 件解除する
    | SetFilterTagMode !TagFilterMode
      -- ^ 複数タグ絞り込みの結合モード (AND / OR) を切り替える
    | ToggleFilterUntagged
      -- ^ タグなし文書のみ (@untagged=true@) 絞り込みを切り替える
    | SelectFilterFormat !(Maybe DocumentFormat)
      -- ^ 文書フォーマット絞り込み (すべて / Markdown / テキスト) を切り替える
    | ToggleFilterPinned
      -- ^ ピン留め文書のみ (@pinned=true@) 絞り込みを切り替える
    | SelectFilterFolder !FolderSelection
      -- ^ フォルダフィルタの変更 (すべて / 未分類ルート / 指定フォルダ)
    | ToggleFolderTreeExpand !FolderPath
      -- ^ フォルダ階層ツリーの指定親フォルダの折りたたみ／展開を切り替える
    | ToggleIncludeSubfolders !Bool
      -- ^ サブフォルダ含むオプションの変更
    | ClearFilters
      -- ^ 検索・タグ・フォルダフィルタの一括解除
    | ToggleSavedSearchForm
      -- ^ 保存済み検索の作成入力フォームを開閉する
    | UpdateSavedSearchName !Text
      -- ^ 保存済み検索の名前入力欄を更新する
    | SaveCurrentSearch
      -- ^ 現在のフィルタ・検索条件を保存済み検索（スマートビュー）として登録する
    | ApplySavedSearch !Text
      -- ^ 指定 ID の保存済み検索を 1 クリックでフィルタへ適用する
    | DeleteSavedSearch !Text
      -- ^ 指定 ID の保存済み検索を削除する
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
    | RequestOpenSearchResult !DocumentId
      -- ^ サイドバー検索結果クリック経由で文書を開き、エディタ内検索連携と先頭一致行ジャンプを行う要求
    | DocumentLoaded !Int !DocumentId !(Either ApiClientError Document)
      -- ^ @GET /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | SelectedDocumentRefreshed !Int !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 同一文書再オープン・手動更新時の選択中文書再取得結果受信 (認証セッション世代番号, リフレッシュ世代番号, 文書 ID, 結果)
    | RequestCreateDocument
      -- ^ 新規文書作成要求 (未保存変更があれば確認ダイアログ)
    | RequestCreateDocumentInFolder !FolderPath
      -- ^ 指定フォルダ配下への新規文書作成要求 (未保存変更があれば確認ダイアログ)
    | BulkOrganizeAct !BulkOrganizeAction
      -- ^ 複数選択一括操作・フォルダ管理・タグ管理の UI 操作 (M66)
    | BulkActionFinished !Int !DocumentBatchAction !(Either ApiClientError DocumentBatchResponse)
      -- ^ @POST /api/documents/batch@ の完了結果 (認証セッション世代番号, 実行アクション, 結果)
    | FolderMutationFinished !Int !(Maybe (FolderPath, FolderPath)) !(Maybe FolderPath) !Bool !(Either ApiClientError FolderMutationResponse)
      -- ^ フォルダリネーム／削除 API の完了結果 (認証世代, リネーム (from, to), 削除対象パス, ゴミ箱移動フラグ, 結果)
    | TagMutationFinished !Int !Tag !(Maybe Tag) !(Either ApiClientError TagMutationResponse)
      -- ^ タグリネーム／削除 API の完了結果 (認証世代, 元タグ, 変更先タグ (Nothing=削除), 結果)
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
      -- ^ 分割プレビューおよび編集モードアウトラインのデバウンス完了通知 (世代番号)
    | FlushWritingStats !Int
      -- ^ 目標文字数設定中の非表示執筆統計デバウンス完了通知 (世代番号)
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
    | TogglePinQuickBarCommand !ExtensionId !CommandId
      -- ^ 指定した拡張コマンドのクイックバーピン留めをトグルする (M69 Phase 1)
    | MovePinQuickBarCommand !ExtensionId !CommandId !Int
      -- ^ ピン留め済みクイックバーコマンドの表示順を移動する (@-1@: 前へ, @+1@: 後へ、M69 Phase 1)
    | ResetQuickBarCommands
      -- ^ クイックバー配置を既定（各有効拡張の先頭 1 件）へ戻す (M69 Phase 1)
    | ToggleSaveHookCommand !ExtensionId !CommandId
      -- ^ 指定した拡張コマンドの保存前自動実行 (Format on Save) フックをトグルする (M69 Phase 2)
    | OpenExtensionParamPrompt !ExtensionId !CommandId
      -- ^ パラメータ付き拡張コマンドの実行時対話入力モーダルを開く (M69 Phase 2)
    | UpdateExtensionParamPromptValue !Text !Text
      -- ^ 対話パラメータモーダル内の入力値を更新する (キー, 値) (M69 Phase 2)
    | ConfirmExtensionParamPrompt
      -- ^ 対話パラメータモーダルの入力値を保存して対象コマンドを実行する (M69 Phase 2)
    | CancelExtensionParamPrompt
      -- ^ 対話パラメータモーダルを実行せずに閉じる (M69 Phase 2)
    | ToggleLintPanel
      -- ^ 校正・診断結果パネルの開閉を切り替える (M69 Phase 2)
    | ClearLintDiagnostics
      -- ^ 校正・診断結果およびエディタ波線をクリアしてパネルを閉じる (M69 Phase 2)
    | JumpToDiagnostic !Int
      -- ^ 指定インデックスの診断箇所へエディタのカーソル・選択範囲を移動する (M69 Phase 2)
    | ApplyDiagnosticQuickFix !Int
      -- ^ 指定インデックスの診断が持つ自動修正 (Quick Fix) を適用する (M69 Phase 2)
    | ApplyAllDiagnosticQuickFixes
      -- ^ 現在の診断一覧に含まれる自動修正 (Quick Fix) を一括適用する (M69 Phase 2)
    | RerunLastLintCommand
      -- ^ 直近に実行した校正・診断コマンドを再実行して診断一覧を更新する (M69 Phase 2)
    | ToggleCommandPalette
      -- ^ 拡張コマンドパレットモーダルの開閉
    | OpenQuickSwitcher
      -- ^ 文書クイックスイッチャーモーダルの開閉
    | OpenGoToLinePalette
      -- ^ パレットを @:@ 行番号ジャンプモードで開く (ステータスバーの行・列表示クリック等)
    | SetPaletteMode !PaletteMode
      -- ^ パレットモード (文書切替 / コマンド) の切替
    | CloseCommandPalette
      -- ^ 拡張コマンドパレット／文書クイックスイッチャーモーダルを閉じる
    | UpdateCommandPaletteQuery !Text
      -- ^ パレットの検索クエリを更新し選択インデックスを先頭へリセットする
    | QuickSwitcherSearchDebounceFired !Int !Int
      -- ^ クイックスイッチャー検索入力のデバウンス発火 (認証世代番号, デバウンス世代番号)
    | QuickSwitcherDocsLoaded !Int !Int !Text !(Either ApiClientError DocumentListResponse)
      -- ^ クイックスイッチャー全件検索の API 応答 (認証世代番号, リクエスト世代番号, クエリ文字列, 結果)
    | JumpToLineNumber !Int
      -- ^ 指定 1 始まり行番号へエディタ／プレビューをジャンプする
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
      -- ^ IndexedDB (@user_ext_prefs@) からユーザー別の拡張機能・ショートカット設定を読み込んだ結果 (認証世代, ローカル変更世代, 所有者, 結果)
    | CachedTemplatesLoaded !Int !UserId !(Either Text [DocumentTemplate])
      -- ^ IndexedDB (@cached_templates@) からユーザー別のテンプレートキャッシュを読み込んだ結果 (認証世代, 所有者, 結果)
    | RecentDocIdsLoaded !Int !UserId !(Either Text [DocumentId])
      -- ^ IndexedDB (@user_local_state@) からユーザー別の最近開いた文書 ID 履歴を読み込んだ結果 (認証世代, 所有者, 結果)
    | MultiImportFinished !Int !(Either ApiClientError ([Document], Int, Maybe Text))
      -- ^ 複数ファイル一括インポートの完了結果 (セッション世代番号, 認証エラー / (作成文書一覧, 失敗件数, 先頭エラー))
    | MultiImportFileRead !Int !Int !Int !Int !Int !(Maybe FolderPath) !TagSet !Bool !FilePickResult
      -- ^ 複数ファイル逐次インポートの 1 ファイル読込結果 (認証世代, 逐次世代, JSハンドル, 次添字, 総件数, フォルダ, タグ, Frontmatter解析, 読込結果)
    | MultiImportItemCompleted !Int !Int !Int !Int !Int !Text !(Maybe FolderPath) !TagSet !Bool !(Either ApiClientError Document)
      -- ^ オンライン複数ファイル逐次インポートの 1 件作成完了応答
    | MultiImportOfflineItemSaved !Int !Int !Int !Int !Int !Text !(Maybe FolderPath) !TagSet !Bool !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン複数ファイル逐次インポートの 1 件永続化応答
    | CancelMultiImport
      -- ^ 進行中の複数ファイル逐次インポートをキャンセルする
    | FileDropped !FileDropEvent
      -- ^ ワークスペースへのドラッグ＆ドロップ取り込みイベント受信
    | DropImportConfirmed !FilePickResult ![Text]
      -- ^ 未保存確認ダイアログ経由で承認されたドラッグ＆ドロップテキストファイルの取り込み実行
    | RequestRestoreAllTrash
      -- ^ ゴミ箱内の文書をすべて復元する
    | CancelBulkTrash
      -- ^ 実行中のゴミ箱一括操作を中断する
    | BulkTrashTargetsLoaded !Int !Int !Bool !(Either ApiClientError [DocumentId])
      -- ^ ゴミ箱一括操作の対象 ID 一覧取得結果 (認証世代, 操作世代, isEmptyTrash, 結果)
    | BulkTrashStepCompleted !Int !Int !Bool !Int !Int ![DocumentId] ![DocumentId] !Int !(Either ApiClientError DocumentBatchResponse)
      -- ^ ゴミ箱一括操作の 1 チャンク完了応答 (認証世代, 操作世代, isEmptyTrash, 総件数, 今回チャンク件数, 残 ID, 成功 ID, 失敗数, 結果)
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
    | PrintCurrentDocument
      -- ^ 現在の文書を印刷する (Markdown プレビュー／分割表示時は 250 ブロック制限を全展開してから印刷)
    | CopyPreviewCode !Text
      -- ^ Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
    | PreviewCodeCopied !(Either Text ())
      -- ^ プレビューコードブロックのクリップボードコピー結果
    | TogglePreviewTaskCheckbox !Int
      -- ^ プレビュー上のタスクリストチェックボックスをクリックし、元 Markdown の指定 1 始まり行の @[ ]@ / @[x]@ を直接トグルする (M67 Phase 1)
    | OpenInternalDocumentLink !DocumentId
      -- ^ プレビュー内リンクまたはバックリンク一覧から対象文書へ SPA 遷移する (M67 Phase 3)
    | OpenWikiLinkTitle !Text
      -- ^ プレビュー内の @[[文書タイトル]]@ リンクを開く (一致文書へ遷移、未一致時は通知表示, M67 Phase 3)
    | RefreshDocumentBacklinks
      -- ^ 現在選択中文書のバックリンク一覧を再取得／再算出する (M67 Phase 3)
    | BacklinksLoaded !Int !Int !DocumentId !(Either ApiClientError BacklinksResponse)
      -- ^ @GET /api/documents/{id}/backlinks@ の結果受信 (認証世代, バックリンク世代, 対象文書 ID, 結果, M67 Phase 3)
    | RequestImportDocument
      -- ^ ローカルファイルからのインポート開始要求 (未保存変更があれば確認ダイアログ)
    | ImportFilePicked !FilePickResult
      -- ^ ファイル選択ダイアログからの読み込み結果受信
    | DocumentImported !Int !Text !(Either ApiClientError Document)
      -- ^ インポートに伴う @POST /api/documents@ の結果受信 (認証セッション世代番号, 元ファイル名, 結果)
    | NetworkStatusChanged !NetworkStatus
      -- ^ ブラウザのオンライン / オフライン状態変化通知
    | OfflineStoreLoaded !Int !(Either Text [CachedDocument]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ IndexedDB オフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | OfflineSummariesLoaded !Int !(Either Text [CachedDocumentSummary]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | CursorPositionsLoaded !Int !UserId !(Either Text [DocumentCursorPosition])
      -- ^ 起動時のユーザー別カーソル・スクロール位置一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
    | DocViewModesLoaded !Int !UserId !(Either Text [DocumentViewMode])
      -- ^ 起動時のユーザー別 Markdown 表示モード記憶一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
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
    | OfflineBodySearchFinished !Int !Int !(Either Text OfflineBodySearchResult)
      -- ^ オフライン検索時に IndexedDB カーソル走査で見つかった本文一致文書 ID 一覧とスニペットマップ (認証世代, 一覧世代, 結果)
    | StoredDraftProbed !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 起動時の複数孤立ドラフト検出用バックグラウンド GET 応答 (認証世代, 文書 ID, 結果)
    | SyncConflictPersisted !Int !DocumentId !(Either Text ())
      -- ^ 競合退避レコードの IndexedDB 書き込み完了応答 (失敗時ロールバック用)
    | OfflineImportCreated !Int ![(Document, PendingSyncSave, CachedDocument)] !Int !(Maybe Text)
      -- ^ オフラインインポート (@local-*@) の作成・永続化完了応答 (認証世代, 作成レコード群, 失敗件数, 先頭エラー)
    | SyncItemCompleted !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 未同期保存キュー 1 件分の @PUT /api/documents/{id}@ 結果受信 (認証世代, 文書 ID, 結果)
    | SyncRetryTimerFired !Int !Int !Int
      -- ^ 一時通信エラー／5xx／429 後の指数バックオフ自動再試行タイマー発火 (認証世代, リトライ世代, 試行回数)
    | SyncReconnectProbed !Int !Int !Int !(Either ApiClientError HealthStatus)
      -- ^ 一時通信エラー後の再接続ヘルスプローブ応答 (認証世代, リトライ世代, 試行回数, 結果)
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
    | ExpandPreviewBlocks !Bool
      -- ^ 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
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
    | WorkspaceBootstrapLoaded !Int !Int !Int !UserId !DocumentStatusFilter !(Set BootstrapSection) !UTCTime !(Either ApiClientError WorkspaceBootstrapResponse)
      -- ^ @GET /api/workspace/bootstrap@ 統合ブートストラップ応答受信 (認証世代, 一覧世代, テンプレート世代, ユーザー ID, ステータス絞込, 要求セクション集合, 取得 UTC 時刻, 結果)
    | TriggerSyncPreferencesNow
      -- ^ ユーザー設定・カーソル位置のサーバ同期を手動トリガする
    | BootCachedAuthScrubChecked !Int !(Maybe UserId) !(Maybe DocumentId)
      -- ^ 起動時 401 または別ユーザー認証時の前回キャッシュ所有者検知および PWA 最終閲覧文書読取結果 (認証世代, 前回キャッシュ所有者, PWA 復元対象文書 ID)
    | PwaStandaloneDetected !Bool
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) の起動時判定結果 (M73 Phase 2)
    | PwaRestoreTargetLoaded !Int !(Maybe DocumentId)
      -- ^ オフラインキャッシュ認証等の起動時 PWA スタンドアロン最終閲覧文書 ID 読込結果 (認証世代, 対象文書 ID)
    | SwrBootProbeLoaded !Int !Int !(Maybe DocumentId) !(Maybe SwrBootPayload)
      -- ^ キャッシュ即時表示 (SWR) 起動プローブ結果 (認証世代, 設定変更世代, PWA 復元対象文書 ID, 先行表示ペイロード)
    | SwrDocumentRevalidated !Int !DocumentId !(Either ApiClientError Document)
      -- ^ SWR 先行表示後に同一ユーザー昇格して実施した @GET /api/documents/\<id\>@ 最新版再検証応答 (認証世代, 文書 ID, 結果)
    | DocumentLocalBootstrapLoaded !Int !Int !DocumentId !(Either Text DocumentLocalBootstrap)
      -- ^ 文書ダイレクト起動時の対象文書 1 件ポイント IDB 読込結果 (認証世代, ローカル設定変更世代, 対象文書 ID, 結果)
    | PostOpenIdleHydrationFired !Int
      -- ^ 文書ダイレクト起動後のアイドル／バックグラウンド補完タイマー満了 (認証世代)
    | LogoutProtectedDataChecked !Int !(Either Text LocalProtectedDataSummary)
      -- ^ 全オフラインストア未読込時のログアウト前保護データ件数確認結果 (認証世代, 結果)
    | BackgroundProtectedDataChecked !Int !(Either Text LocalProtectedDataSummary)
      -- ^ 文書ダイレクト起動後アイドル時の軽量保護データ件数確認結果 (認証世代, 結果)
    | WikiLinkLookupLoaded !Int !Int !Text !(Either ApiClientError DocumentListResponse)
      -- ^ 一覧未読込時の @[[文書タイトル]]@ オンデマンド解決検索結果 (認証世代, 検索世代, 生タイトル, 結果)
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
    | ShortcutsJsonExported !Int !(Either Text ())
      -- ^ ショートカット定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
    | ShortcutsJsonFilePicked !Int !FilePickResult
      -- ^ ショートカット定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
    | TemplateAct !TemplateAction
      -- ^ 文書テンプレート管理・新規作成モーダルの UI 操作 (M66 Phase 3)
    | TemplatePreviewTimeLoaded !Int !UTCTime
      -- ^ テンプレートモーダル展開プレビュー用の現在 UTC 時刻取得完了 (認証セッション世代番号, 現在時刻)
    | TemplatesLoaded !Int !Int !(Either ApiClientError TemplateListResponse)
      -- ^ @GET /api/templates@ の結果受信 (認証セッション世代番号, テンプレート取得世代番号, 結果)
    | TemplateSaved !Int !Bool !(Either ApiClientError DocumentTemplate)
      -- ^ @POST /api/templates@ または @PUT /api/templates/{id}@ の結果受信 (認証世代, 更新か, 結果)
    | TemplateDeleted !Int !TemplateId !(Either ApiClientError ())
      -- ^ @DELETE /api/templates/{id}@ の結果受信 (認証世代, 削除対象テンプレート ID, 結果)
    | TemplateDocReadyToCreate !Int !CreateDocumentRequest
      -- ^ 変数展開済みのテンプレート新規文書リクエスト準備完了 (認証世代, 作成リクエスト)
    -- M68 Phase 2: ドラフトセンター・3-way マージ UI 強化・アイドル自動保存・完全バックアップ選択肢
    | SetIdleAutoSaveInterval !IdleAutoSaveInterval
      -- ^ オプトインのアイドル自動保存間隔を設定する（端末ローカル永続化・既定オフ）
    | IdleAutoSaveTimerFired !Int !Int !DocumentId
      -- ^ アイドル自動保存タイマー満了通知 (認証世代, アイドルタイマー世代, 対象文書 ID)
    | ShareAct !ShareAction
      -- ^ 読み取り専用公開リンク共有モーダル・公開閲覧ビューの操作 (M71 Phase 3)
    | VersionInfoAct !VersionInfoAction
      -- ^ バージョン情報・SW 診断・キャッシュ再構築モーダル操作 (M38 / M72 Phase 3)
    | ExportModalAct !ExportModalAction
      -- ^ 形式変換エクスポートモーダル・コピー・単体エクスポート操作 (M46 / M49 / M67 / M72 Phase 3)
    | AccountSettingsAct !AccountSettingsAction
      -- ^ アカウント設定モーダル（プロフィール・パスワード・ストレージ・ゴミ箱・セッション・退会）操作 (M13 / M71 / M72 Phase 3)
    | MacroAct !MacroAction
      -- ^ キーボードマクロ録画・再生・繰り返し・スロット管理・JSON 入出力操作 (M43 / M54 / M69 / M72 Phase 3)
    | BackupZipAct !BackupZipAction
      -- ^ 全文書 JSON バックアップ・ZIP エクスポートおよび JSON/ZIP 復元操作 (M52 / M66 / M68 / M72 Phase 3)
    | RevisionDiffAct !RevisionDiffAction
      -- ^ リビジョン履歴・2 版比較・保存前差分確認・メタデータ編集・複製操作 (M4 / M7 / M53 / M68 / M72 Phase 3)
    | DraftCenterMergeAct !DraftCenterMergeAction
      -- ^ ドラフトセンターおよび 3-way 競合マージモーダル操作 (M7 / M68 / M72 Phase 3)
    deriving (Eq)

-- | SWR キャッシュ先行表示プローブが返す所有者検証済みローカル起動ペイロード (M73 Phase 2)。
data SwrBootPayload = SwrBootPayload
    { cachedProfile  :: !CachedAuthProfile
      -- ^ 有効期限内のローカルキャッシュ認証プロフィール
    , targetDocId    :: !DocumentId
      -- ^ 先行表示対象の文書 ID (明示 URL または PWA スタンドアロン最終閲覧文書)
    , fromPwaRestore :: !Bool
      -- ^ PWA スタンドアロンモードのルート (@/@) 復元由来か
    , bootstrap      :: !DocumentLocalBootstrap
      -- ^ 単一トランザクションで読み込んだ対象文書 1 件のローカル起動状態
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show SwrBootPayload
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
                , action       = ExecutePaletteAppCommand cmdId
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
                , action       = ExecutePaletteExtensionCommand extId cmdId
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
                      , action       = ExecutePaletteMacroSlot slot.slotId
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
    PalKeyApp cmdId           -> ExecutePaletteAppCommand cmdId
    PalKeyExt extId cmdId     -> ExecutePaletteExtensionCommand extId cmdId
    PalKeyMacroToggleRecord   -> ExecutePaletteMacroBasic MacroBasicToggleRecord
    PalKeyMacroPlayActive     -> ExecutePaletteMacroBasic MacroBasicPlayActive
    PalKeyMacroPlayRepeat     -> ExecutePaletteMacroBasic MacroBasicPlayRepeat
    PalKeyMacroOpenManager    -> ExecutePaletteMacroBasic MacroBasicOpenManager
    PalKeyMacroRunSlot slotId -> ExecutePaletteMacroSlot slotId
    PalKeyTemplateCreate tid  -> TemplateAct (TplActRequestCreateDoc tid)

-- | パレットを開いたまま実行しても候補一覧（文書・コマンド・見出し）に影響しない高頻度アクションかを判定する。
-- 上下キー移動 ('PaletteMoveSelection') や通知タイマー等で候補再生成・再ソートを抑止する (RF-CLH-07)。
isPaletteCandidateInvariantAction :: ClientAction -> Bool
isPaletteCandidateInvariantAction action = case action of
    PaletteMoveSelection{}                         -> True
    EditorEventReceived (EvtPaletteKeyNav "next")  -> True
    EditorEventReceived (EvtPaletteKeyNav "prev")  -> True
    EditorEventReceived EvtCursorMoved{}           -> False
    DismissError                                   -> True
    DismissNotice                                  -> True
    NoticeAutoDismissExpired{}                     -> True
    PauseNoticeAutoDismiss                         -> True
    ResumeNoticeAutoDismiss                        -> True
    QuickSwitcherSearchDebounceFired{}             -> True
    _                                              -> False

-- | 文書一覧サマリ行のタイムスタンプ整形結果に影響し得るアクションかを判定する (安全側デフォルト @True@)。
-- 毎打鍵・カーソル移動・パレット選択移動等の高頻度操作で O(N) のサマリ走査を完全に回避する (RF-CLH-07)。
mayAffectDocTimestamps :: ClientAction -> Bool
mayAffectDocTimestamps action = case action of
    EditorEventReceived EvtBodyChanged{}           -> False
    EditorEventReceived EvtBodyDirty{}             -> False
    EditorEventReceived EvtCursorMoved{}           -> False
    EditorEventReceived EvtCursorPositionChanged{} -> False
    EditorEventReceived EvtHistoryState{}          -> False
    EditorEventReceived EvtSearchStatus{}          -> False
    EditorEventReceived EvtPaletteKeyNav{}         -> False
    EditorEventReceived EvtSplitRatioChanged{}     -> False
    FlushSplitPreview{}                            -> False
    FlushWritingStats{}                            -> False
    UpdateDraftTitle{}                             -> False
    UpdateDraftFormat{}                            -> False
    UpdateDraftFolder{}                            -> False
    UpdateDraftTags{}                              -> False
    SelectDraftFolderSuggestion{}                  -> False
    ToggleDraftTagSuggestion{}                     -> False
    UpdateListSearchInput q                        -> Txt.null (Txt.strip q)
    ListSearchDebounceFired{}                      -> True
    UpdateCommandPaletteQuery{}                    -> False
    PaletteMoveSelection{}                         -> False
    SetPaletteMode{}                               -> False
    ToggleCommandPalette                           -> False
    OpenQuickSwitcher                              -> False
    OpenGoToLinePalette                            -> False
    CloseCommandPalette                            -> False
    ToggleHeaderMenu                               -> False
    ToggleListBottomMenu                           -> False
    ToggleToolbarMenu                              -> False
    CloseOverflowMenus                             -> False
    ToggleDocRowMenu{}                             -> False
    CloseDocRowMenu                                -> False
    ToggleDisplaySettings                          -> False
    OpenSettingsModal{}                            -> False
    SwitchSettingsTab{}                            -> False
    CloseSettingsModal                             -> False
    CycleThemeMode                                 -> False
    ToggleInspector                                -> False
    OpenInspectorTab{}                             -> False
    CloseInspector                                 -> False
    ToggleMetadataPanel                            -> False
    ToggleOutlinePanel                             -> False
    CloseOutlinePanel                              -> False
    JumpToOutlineHeading{}                         -> False
    ToggleSearchPanel{}                            -> False
    ToggleReplaceRow                               -> False
    CloseSearchPanel                               -> False
    UpdateSearchQuery{}                            -> False
    UpdateReplaceText{}                            -> False
    ToggleSearchCaseSensitive                      -> False
    ToggleSearchWholeWord                          -> False
    ToggleSearchRegex                              -> False
    FindNextMatch                                  -> False
    FindPrevMatch                                  -> False
    DismissError                                   -> False
    DismissNotice                                  -> False
    NoticeAutoDismissExpired{}                     -> False
    PauseNoticeAutoDismiss                         -> False
    ResumeNoticeAutoDismiss                        -> False
    ToggleStatsPopover                             -> False
    CloseStatsPopover                              -> False
    ExportModalAct{}                               -> False
    MacroAct{}                                     -> False
    _                                              -> True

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

-- | CodeMirror 6 側でデバウンス待ちの未同期本文を、実行前に同期回収すべきアクションかを判定する。
requiresPendingBodyFlush :: ClientAction -> Bool
requiresPendingBodyFlush action = case action of
    Initialize                                     -> False
    InitialRouteLoaded{}                           -> False
    BrowserPopState{}                              -> True
    ClientPreferencesLoaded{}                      -> False
    GuestDisplaySettingsLoaded{}                   -> False
    SetSyncDisplaySettings{}                       -> False
    ToggleDisplaySettings                          -> False
    OpenSettingsModal{}                            -> False
    SwitchSettingsTab{}                            -> False
    CloseSettingsModal                             -> False
    CycleThemeMode                                 -> False
    ToggleInspector                                -> True
    OpenInspectorTab{}                             -> True
    CloseInspector                                 -> False
    ToggleHeaderMenu                               -> False
    ToggleListBottomMenu                           -> False
    ToggleToolbarMenu                              -> False
    CloseOverflowMenus                             -> False
    ToggleDocRowMenu{}                             -> False
    CloseDocRowMenu                                -> False
    ViewportNarrowChanged{}                        -> False
    ViewportCompactChanged{}                       -> False
    CoarsePointerChanged{}                         -> False
    PlatformDetected{}                             -> False
    BrowserLocaleDetected{}                        -> False
    SetThemeMode{}                                 -> False
    SetUiLocale{}                                  -> False
    SetEditorFontSize{}                            -> False
    SetLayoutDensity{}                             -> False
    SetMobileToolbarPosition{}                     -> False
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
    SetRememberDocViewMode{}                       -> False
    SetMarkdownGfmBreaks{}                         -> False
    SetVerticalParagraphIndent{}                   -> False
    SetReadingSpeedCpm{}                           -> False
    ToggleZenMode                                  -> False
    ExitZenMode                                    -> False
    FoldAllEditor                                  -> False
    UnfoldAllEditor                                -> False
    ToggleOutlinePanel                             -> True
    CloseOutlinePanel                              -> False
    JumpToOutlineHeading{}                         -> False
    ToggleMdHelperBar                              -> False
    ToggleExtQuickBar                              -> False
    ToggleListFilters                              -> False
    ApplyMarkdownSnippet{}                         -> False
    ToggleInlineFormat{}                           -> False
    SetHeadingLevel{}                              -> False
    ToggleListFormat{}                             -> False
    ToggleBlockquote                               -> False
    ToggleTaskDone                                 -> False
    InsertMarkdownTable                            -> False
    ApplyTableEdit{}                               -> False
    RenumberOrderedList                            -> False
    InsertLinkSnippet                              -> False
    ToggleShortcutsModal                           -> False
    CloseShortcutsModal                            -> False
    ShortcutEditorAct{}                            -> False
    ApplyRubySnippet{}                             -> False
    EditorIndentMore                               -> False
    EditorIndentLess                               -> False
    RefreshAll                                     -> False
    HealthChecked{}                                -> False
    AuthSessionChecked{}                           -> False
    OfflineAuthProfileLoaded{}                     -> False
    AuthSessionRevalidated{}                       -> False
    SwitchAuthMode{}                               -> False
    UpdateAuthUsername{}                           -> False
    UpdateAuthDisplayName{}                        -> False
    UpdateAuthPassword{}                           -> False
    UpdateAuthPasswordConfirm{}                    -> False
    ToggleAuthPasswordVisibility                   -> False
    ToggleAuthPasswordConfirmVisibility            -> False
    SubmitAuthForm                                 -> False
    AuthSubmitted{}                                -> False
    RequestLogout                                  -> True
    LoggedOut{}                                    -> False
    DocumentsLoaded{}                              -> False
    LoadMoreDocuments                              -> False
    MoreDocumentsLoaded{}                          -> False
    SelectSortOrder{}                              -> False
    TagsLoaded{}                                   -> False
    FoldersLoaded{}                                -> False
    RequestStatusFilter{}                          -> True
    UpdateListSearchInput{}                        -> False
    ListSearchDebounceFired{}                      -> False
    SubmitListSearch                               -> False
    SelectFilterTag{}                              -> False
    AddFilterTag{}                                 -> False
    RemoveFilterTag{}                              -> False
    SetFilterTagMode{}                             -> False
    ToggleFilterUntagged                           -> False
    SelectFilterFormat{}                           -> False
    ToggleFilterPinned                             -> False
    SelectFilterFolder{}                           -> False
    ToggleFolderTreeExpand{}                       -> False
    ToggleIncludeSubfolders{}                      -> False
    ClearFilters                                   -> False
    ToggleSavedSearchForm                          -> False
    UpdateSavedSearchName{}                        -> False
    SaveCurrentSearch                              -> False
    ApplySavedSearch{}                             -> False
    DeleteSavedSearch{}                            -> False
    TogglePinDocument{}                            -> False
    DocumentPinToggled{}                           -> False
    OfflinePinSourceLoaded{}                       -> False
    DuplicateDocument{}                            -> True
    DuplicateSourceLoaded{}                        -> False
    DocumentDuplicated{}                           -> False
    OfflineDuplicateSourceLoaded{}                 -> False
    LocalDocumentDuplicated{}                      -> False
    RequestOpenDocument{}                          -> True
    RequestOpenSearchResult{}                      -> True
    DocumentLoaded{}                               -> False
    SelectedDocumentRefreshed{}                    -> False
    RequestCreateDocument                          -> True
    RequestCreateDocumentInFolder{}                -> True
    BulkOrganizeAct{}                              -> False
    BulkActionFinished{}                           -> False
    FolderMutationFinished{}                       -> False
    TagMutationFinished{}                          -> False
    DocumentCreated{}                              -> False
    LocalDocumentCreated{}                         -> False
    ReturnToList                                   -> True
    ConfirmDiscardNavigation                       -> False
    ConfirmSaveAndNavigate                         -> True
    CancelPendingNavigation                        -> False
    UpdateDraftTitle{}                             -> False
    UpdateDraftFormat{}                            -> True
    UpdateDraftFolder{}                            -> False
    SelectDraftFolderSuggestion{}                  -> False
    UpdateDraftTags{}                              -> False
    ToggleDraftTagSuggestion{}                     -> False
    ToggleMetadataPanel                            -> True
    SetEditorViewMode ModeEdit                     -> False
    SetEditorViewMode ModePreview                  -> True
    SetEditorViewMode ModeSplit                    -> True
    SaveCurrentDocument                            -> True
    DocumentSaved{}                                -> False
    EditorUndoClicked                              -> False
    EditorRedoClicked                              -> False
    EditorEventReceived EvtRunExtensionShortcut{}  -> True
    EditorEventReceived EvtMacroPlaySlotShortcut{} -> True
    EditorEventReceived (EvtBuiltinShortcut scId)  -> case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScShortcutsHelp     -> False
        ScToggleZenMode     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        _                   -> True
    EditorEventReceived{}                          -> False
    PendingBodySynced{}                            -> False
    FlushSplitPreview{}                            -> False
    FlushWritingStats{}                            -> False
    ToggleSearchPanel{}                            -> False
    ToggleReplaceRow                               -> False
    CloseSearchPanel                               -> False
    UpdateSearchQuery{}                            -> False
    UpdateReplaceText{}                            -> False
    ToggleSearchCaseSensitive                      -> False
    ToggleSearchWholeWord                          -> False
    ToggleSearchRegex                              -> False
    FindNextMatch                                  -> False
    FindPrevMatch                                  -> False
    ReplaceCurrentMatch                            -> False
    ReplaceAllMatches                              -> False
    SoftDeleteDocument{}                           -> False
    ConfirmSoftDeleteDocument{}                    -> False
    CancelSoftDeleteDocument                       -> False
    DocumentSoftDeleted{}                          -> False
    RestoreDocument{}                              -> False
    DocumentRestored{}                             -> False
    RequestPermanentDelete{}                       -> False
    CancelPermanentDelete                          -> False
    ConfirmPermanentDelete{}                       -> False
    DocumentPermanentlyDeleted{}                   -> False
    ToggleExtensionsPanel                          -> False
    ToggleExtensionEnabled{}                       -> False
    UpdateExtensionParam{}                         -> False
    TogglePinQuickBarCommand{}                     -> False
    MovePinQuickBarCommand{}                       -> False
    ResetQuickBarCommands                          -> False
    ToggleSaveHookCommand{}                        -> False
    OpenExtensionParamPrompt{}                     -> False
    UpdateExtensionParamPromptValue{}              -> False
    ConfirmExtensionParamPrompt                    -> True
    CancelExtensionParamPrompt                     -> False
    ToggleLintPanel                                -> True
    ClearLintDiagnostics                           -> False
    JumpToDiagnostic{}                             -> True
    ApplyDiagnosticQuickFix{}                      -> True
    ApplyAllDiagnosticQuickFixes                   -> True
    RerunLastLintCommand                           -> True
    ToggleCommandPalette                           -> False
    OpenQuickSwitcher                              -> False
    OpenGoToLinePalette                            -> False
    SetPaletteMode{}                               -> False
    CloseCommandPalette                            -> False
    UpdateCommandPaletteQuery{}                    -> False
    QuickSwitcherSearchDebounceFired{}             -> False
    QuickSwitcherDocsLoaded{}                      -> False
    JumpToLineNumber{}                             -> False
    PaletteMoveSelection{}                         -> False
    PaletteConfirmSelection                        -> False
    SelectQuickSwitcherDocument{}                  -> False
    ExecutePaletteAppCommand{}                     -> False
    ExecutePaletteExtensionCommand{}               -> False
    ExecutePaletteMacroBasic{}                     -> False
    ExecutePaletteMacroSlot{}                      -> False
    UserExtensionPrefsLoaded{}                     -> False
    CachedTemplatesLoaded{}                        -> False
    RecentDocIdsLoaded{}                           -> False
    MultiImportFinished{}                          -> False
    MultiImportFileRead{}                          -> False
    MultiImportItemCompleted{}                     -> False
    MultiImportOfflineItemSaved{}                  -> False
    CancelMultiImport                              -> False
    FileDropped{}                                  -> False
    DropImportConfirmed{}                          -> False
    RequestRestoreAllTrash                         -> False
    CancelBulkTrash                                -> False
    BulkTrashTargetsLoaded{}                       -> False
    BulkTrashStepCompleted{}                       -> False
    BulkRestoreAllTrashFinished{}                  -> False
    RequestEmptyTrash                              -> False
    CancelEmptyTrash                               -> False
    ConfirmEmptyTrash                              -> False
    BulkEmptyTrashFinished{}                       -> False
    RunExtensionCommand{}                          -> True
    DraftsLoaded{}                                 -> False
    DraftStorageEventReceived{}                    -> False
    ApplyStaleDraft                                -> False
    DiscardCurrentDraft                            -> False
    RecoverOrphanedDraft{}                         -> True
    OrphanDraftRecovered{}                         -> False
    DiscardOrphanedDraft{}                         -> False
    PrintCurrentDocument                           -> True
    CopyPreviewCode{}                              -> False
    PreviewCodeCopied{}                            -> False
    TogglePreviewTaskCheckbox{}                    -> True
    OpenInternalDocumentLink{}                     -> True
    OpenWikiLinkTitle{}                            -> True
    RefreshDocumentBacklinks                       -> False
    BacklinksLoaded{}                              -> False
    RequestImportDocument                          -> True
    ImportFilePicked{}                             -> False
    DocumentImported{}                             -> False
    NetworkStatusChanged{}                         -> False
    OfflineStoreLoaded{}                           -> False
    OfflineSummariesLoaded{}                       -> False
    CursorPositionsLoaded{}                        -> False
    DocViewModesLoaded{}                           -> False
    CachedDocumentLoaded{}                         -> False
    OfflineWriteChecked{}                          -> False
    PendingSavePersisted{}                         -> False
    CachedDocWriteChecked{}                        -> False
    TriggerSyncQueue                               -> False
    SyncLockAcquired{}                             -> False
    TabEventReceived{}                             -> False
    TabDocReloaded{}                               -> False
    TabPendingReloaded{}                           -> False
    OfflineBodySearchFinished{}                    -> False
    StoredDraftProbed{}                            -> False
    SyncConflictPersisted{}                        -> False
    OfflineImportCreated{}                         -> False
    SyncItemCompleted{}                            -> False
    SyncRetryTimerFired{}                          -> False
    SyncReconnectProbed{}                          -> False
    ApplyConflictLocalCopy{}                       -> True
    ConflictLocalApplyLoaded{}                     -> False
    RecoverConflictAsNewDocument{}                 -> True
    ConflictRecoveredAsNew{}                       -> False
    DismissSyncConflict{}                          -> False
    ExpandPreviewBlocks{}                          -> False
    TabBecameVisible                               -> False
    TabBecameHidden                                -> False
    ServerUserPreferencesLoaded{}                  -> False
    ServerUserPreferencesSaved{}                   -> False
    ServerCursorPositionsLoaded{}                  -> False
    ServerCursorPositionsSaved{}                   -> False
    WorkspaceBootstrapLoaded{}                     -> False
    TriggerSyncPreferencesNow                      -> False
    BootCachedAuthScrubChecked{}                   -> False
    PwaStandaloneDetected{}                        -> False
    PwaRestoreTargetLoaded{}                       -> False
    SwrBootProbeLoaded{}                           -> False
    SwrDocumentRevalidated{}                       -> True
    DocumentLocalBootstrapLoaded{}                 -> False
    PostOpenIdleHydrationFired{}                   -> False
    LogoutProtectedDataChecked{}                   -> False
    BackgroundProtectedDataChecked{}               -> False
    WikiLinkLookupLoaded{}                         -> False
    CursorPositionTimestamped{}                    -> False
    VisibilityAuthChecked{}                        -> False
    DismissError                                   -> False
    DismissNotice                                  -> False
    NoticeAutoDismissExpired{}                     -> False
    PauseNoticeAutoDismiss                         -> False
    ResumeNoticeAutoDismiss                        -> False
    ToggleStatsPopover                             -> True
    CloseStatsPopover                              -> False
    UpdateWritingGoalInput{}                       -> False
    ApplyWritingGoal                               -> False
    SetWritingGoalPreset{}                         -> False
    ClearWritingGoal                               -> False
    ShortcutsJsonExported{}                        -> False
    ShortcutsJsonFilePicked{}                      -> False
    TemplateAct sub                                -> templateActionRequiresPendingBodyFlush sub
    TemplatePreviewTimeLoaded{}                    -> False
    TemplatesLoaded{}                              -> False
    TemplateSaved{}                                -> False
    TemplateDeleted{}                              -> False
    TemplateDocReadyToCreate{}                     -> False
    SetIdleAutoSaveInterval{}                      -> False
    IdleAutoSaveTimerFired{}                       -> True
    ShareAct{}                                     -> False
    VersionInfoAct sub                             -> versionInfoRequiresPendingBodyFlush sub
    ExportModalAct sub                             -> exportModalRequiresPendingBodyFlush sub
    AccountSettingsAct{}                           -> False
    MacroAct{}                                     -> False
    BackupZipAct{}                                 -> False
    RevisionDiffAct sub                            -> revisionDiffRequiresPendingBodyFlush sub
    DraftCenterMergeAct sub                        -> draftCenterMergeRequiresPendingBodyFlush sub

-- | プレビューキャッシュの再同期が必要なアクションかを判定する。
-- カーソル移動・検索語変更・パネル開閉など本文や表示モードに影響しないアクションでは
-- @cachedPreviewSource == rawBody@ の全文比較すら実行しない。
mayAffectPreview :: ClientAction -> Bool
mayAffectPreview action = case action of
    Initialize                                          -> True
    InitialRouteLoaded{}                                -> False
    BrowserPopState{}                                   -> True
    ClientPreferencesLoaded{}                           -> True
    GuestDisplaySettingsLoaded{}                        -> False
    SetSyncDisplaySettings{}                            -> False
    ToggleDisplaySettings                               -> False
    OpenSettingsModal{}                                 -> False
    SwitchSettingsTab{}                                 -> False
    CloseSettingsModal                                  -> False
    CycleThemeMode                                      -> False
    ToggleInspector                                     -> True
    OpenInspectorTab{}                                  -> True
    CloseInspector                                      -> False
    ToggleHeaderMenu                                    -> False
    ToggleListBottomMenu                                -> False
    ToggleToolbarMenu                                   -> False
    CloseOverflowMenus                                  -> False
    ToggleDocRowMenu{}                                  -> False
    CloseDocRowMenu                                     -> False
    ViewportNarrowChanged{}                             -> True
    ViewportCompactChanged{}                            -> True
    CoarsePointerChanged{}                              -> False
    PlatformDetected{}                                  -> False
    BrowserLocaleDetected{}                             -> False
    SetThemeMode{}                                      -> False
    SetUiLocale{}                                       -> False
    SetEditorFontSize{}                                 -> False
    SetLayoutDensity{}                                  -> False
    SetMobileToolbarPosition{}                          -> False
    SetShowInvisibles{}                                 -> False
    SetEditorFontFamily{}                               -> False
    SetEditorLineHeight{}                               -> False
    SetEditorContentWidth{}                             -> False
    SetShowLineNumbers{}                                -> False
    SetLineWrapping{}                                   -> False
    SetTypewriterScroll{}                               -> False
    ToggleDesktopSidebar                                -> False
    SetSplitRatioPercent{}                              -> False
    ResetSplitRatio                                     -> False
    SetScrollSyncEnabled{}                              -> False
    SetPreviewWritingDirection{}                        -> False
    SetRememberDocViewMode{}                            -> False
    SetMarkdownGfmBreaks{}                              -> False
    SetVerticalParagraphIndent{}                        -> False
    SetReadingSpeedCpm{}                                -> False
    ToggleZenMode                                       -> False
    ExitZenMode                                         -> False
    FoldAllEditor                                       -> False
    UnfoldAllEditor                                     -> False
    ToggleOutlinePanel                                  -> True
    CloseOutlinePanel                                   -> False
    JumpToOutlineHeading{}                              -> False
    ToggleMdHelperBar                                   -> False
    ToggleExtQuickBar                                   -> False
    ToggleListFilters                                   -> False
    ApplyMarkdownSnippet{}                              -> True
    ToggleInlineFormat{}                                -> False
    SetHeadingLevel{}                                   -> False
    ToggleListFormat{}                                  -> False
    ToggleBlockquote                                    -> False
    ToggleTaskDone                                      -> False
    InsertMarkdownTable                                 -> False
    ApplyTableEdit{}                                    -> False
    RenumberOrderedList                                 -> False
    InsertLinkSnippet                                   -> False
    ToggleShortcutsModal                                -> False
    CloseShortcutsModal                                 -> False
    ShortcutEditorAct{}                                 -> False
    ApplyRubySnippet{}                                  -> True
    EditorIndentMore                                    -> True
    EditorIndentLess                                    -> True
    RefreshAll                                          -> True
    HealthChecked{}                                     -> True
    AuthSessionChecked{}                                -> True
    OfflineAuthProfileLoaded{}                          -> True
    AuthSessionRevalidated{}                            -> True
    SwitchAuthMode{}                                    -> True
    UpdateAuthUsername{}                                -> True
    UpdateAuthDisplayName{}                             -> True
    UpdateAuthPassword{}                                -> True
    UpdateAuthPasswordConfirm{}                         -> True
    ToggleAuthPasswordVisibility                        -> True
    ToggleAuthPasswordConfirmVisibility                 -> True
    SubmitAuthForm                                      -> True
    AuthSubmitted{}                                     -> True
    RequestLogout                                       -> True
    LoggedOut{}                                         -> True
    DocumentsLoaded{}                                   -> True
    LoadMoreDocuments                                   -> True
    MoreDocumentsLoaded{}                               -> True
    SelectSortOrder{}                                   -> True
    TagsLoaded{}                                        -> True
    FoldersLoaded{}                                     -> True
    RequestStatusFilter{}                               -> True
    UpdateListSearchInput{}                             -> False
    ListSearchDebounceFired{}                           -> True
    SubmitListSearch                                    -> True
    SelectFilterTag{}                                   -> True
    AddFilterTag{}                                      -> True
    RemoveFilterTag{}                                   -> True
    SetFilterTagMode{}                                  -> True
    ToggleFilterUntagged                                -> True
    SelectFilterFormat{}                                -> True
    ToggleFilterPinned                                  -> True
    SelectFilterFolder{}                                -> True
    ToggleFolderTreeExpand{}                            -> True
    ToggleIncludeSubfolders{}                           -> True
    ClearFilters                                        -> True
    ToggleSavedSearchForm                               -> False
    UpdateSavedSearchName{}                             -> False
    SaveCurrentSearch                                   -> False
    ApplySavedSearch{}                                  -> False
    DeleteSavedSearch{}                                 -> False
    TogglePinDocument{}                                 -> True
    DocumentPinToggled{}                                -> True
    OfflinePinSourceLoaded{}                            -> True
    DuplicateDocument{}                                 -> True
    DuplicateSourceLoaded{}                             -> True
    DocumentDuplicated{}                                -> True
    OfflineDuplicateSourceLoaded{}                      -> True
    LocalDocumentDuplicated{}                           -> True
    RequestOpenDocument{}                               -> True
    RequestOpenSearchResult{}                           -> True
    DocumentLoaded{}                                    -> True
    SelectedDocumentRefreshed{}                         -> True
    RequestCreateDocument                               -> True
    RequestCreateDocumentInFolder{}                     -> True
    BulkOrganizeAct{}                                   -> False
    BulkActionFinished{}                                -> True
    FolderMutationFinished{}                            -> True
    TagMutationFinished{}                               -> True
    DocumentCreated{}                                   -> True
    LocalDocumentCreated{}                              -> True
    ReturnToList                                        -> True
    ConfirmDiscardNavigation                            -> True
    ConfirmSaveAndNavigate                              -> True
    CancelPendingNavigation                             -> True
    UpdateDraftTitle{}                                  -> False
    UpdateDraftFormat{}                                 -> True
    UpdateDraftFolder{}                                 -> False
    SelectDraftFolderSuggestion{}                       -> False
    UpdateDraftTags{}                                   -> False
    ToggleDraftTagSuggestion{}                          -> False
    ToggleMetadataPanel                                 -> True
    SetEditorViewMode{}                                 -> True
    SaveCurrentDocument                                 -> True
    DocumentSaved{}                                     -> True
    EditorUndoClicked                                   -> True
    EditorRedoClicked                                   -> True
    EditorEventReceived EvtCursorMoved{}                -> False
    EditorEventReceived EvtCursorPositionChanged{}      -> False
    EditorEventReceived EvtHistoryState{}               -> False
    EditorEventReceived EvtSearchStatus{}               -> False
    EditorEventReceived EvtBodyDirty{}                  -> False
    EditorEventReceived EvtOpenSearch{}                 -> False
    EditorEventReceived EvtCloseSearch                  -> False
    EditorEventReceived EvtPreviewFindStep{}            -> False
    EditorEventReceived EvtPaletteKeyNav{}              -> False
    EditorEventReceived EvtShortcutKeyRecorded{}        -> False
    EditorEventReceived EvtShortcutRecordCancelled      -> False
    EditorEventReceived EvtShortcutRecordUnsupported{}  -> False
    EditorEventReceived EvtMacroPlaySlotShortcut{}      -> False
    EditorEventReceived EvtHardwareKeyboardDetected     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    EditorEventReceived EvtSplitRatioChanged{}          -> False
    EditorEventReceived (EvtBuiltinShortcut scId)       -> case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScShortcutsHelp     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        ScToggleZenMode     -> False
        _                   -> True
    EditorEventReceived{}                               -> True
    PendingBodySynced{}                                 -> True
    FlushSplitPreview{}                                 -> False
    FlushWritingStats{}                                 -> False
    ToggleSearchPanel{}                                 -> False
    ToggleReplaceRow                                    -> False
    CloseSearchPanel                                    -> False
    UpdateSearchQuery{}                                 -> False
    UpdateReplaceText{}                                 -> False
    ToggleSearchCaseSensitive                           -> False
    ToggleSearchWholeWord                               -> False
    ToggleSearchRegex                                   -> False
    FindNextMatch                                       -> False
    FindPrevMatch                                       -> False
    ReplaceCurrentMatch                                 -> True
    ReplaceAllMatches                                   -> True
    SoftDeleteDocument{}                                -> True
    ConfirmSoftDeleteDocument{}                         -> True
    CancelSoftDeleteDocument                            -> True
    DocumentSoftDeleted{}                               -> True
    RestoreDocument{}                                   -> True
    DocumentRestored{}                                  -> True
    RequestPermanentDelete{}                            -> True
    CancelPermanentDelete                               -> True
    ConfirmPermanentDelete{}                            -> True
    DocumentPermanentlyDeleted{}                        -> True
    ToggleExtensionsPanel                               -> False
    ToggleExtensionEnabled{}                            -> True
    UpdateExtensionParam{}                              -> False
    TogglePinQuickBarCommand{}                          -> False
    MovePinQuickBarCommand{}                            -> False
    ResetQuickBarCommands                               -> False
    ToggleSaveHookCommand{}                             -> False
    OpenExtensionParamPrompt{}                          -> False
    UpdateExtensionParamPromptValue{}                   -> False
    ConfirmExtensionParamPrompt                         -> True
    CancelExtensionParamPrompt                          -> False
    ToggleLintPanel                                     -> True
    ClearLintDiagnostics                                -> False
    JumpToDiagnostic{}                                  -> False
    ApplyDiagnosticQuickFix{}                           -> True
    ApplyAllDiagnosticQuickFixes                        -> True
    RerunLastLintCommand                                -> False
    ToggleCommandPalette                                -> False
    OpenQuickSwitcher                                   -> False
    OpenGoToLinePalette                                 -> False
    SetPaletteMode{}                                    -> False
    CloseCommandPalette                                 -> False
    UpdateCommandPaletteQuery{}                         -> False
    QuickSwitcherSearchDebounceFired{}                  -> False
    QuickSwitcherDocsLoaded{}                           -> True
    JumpToLineNumber{}                                  -> False
    PaletteMoveSelection{}                              -> False
    PaletteConfirmSelection                             -> True
    SelectQuickSwitcherDocument{}                       -> True
    ExecutePaletteAppCommand{}                          -> True
    ExecutePaletteExtensionCommand{}                    -> True
    ExecutePaletteMacroBasic{}                          -> True
    ExecutePaletteMacroSlot{}                           -> True
    UserExtensionPrefsLoaded{}                          -> True
    CachedTemplatesLoaded{}                             -> False
    RecentDocIdsLoaded{}                                -> False
    MultiImportFinished{}                               -> True
    MultiImportFileRead{}                               -> True
    MultiImportItemCompleted{}                          -> True
    MultiImportOfflineItemSaved{}                       -> True
    CancelMultiImport                                   -> True
    FileDropped{}                                       -> False
    DropImportConfirmed{}                               -> False
    RequestRestoreAllTrash                              -> True
    CancelBulkTrash                                     -> True
    BulkTrashTargetsLoaded{}                            -> True
    BulkTrashStepCompleted{}                            -> True
    BulkRestoreAllTrashFinished{}                       -> True
    RequestEmptyTrash                                   -> True
    CancelEmptyTrash                                    -> True
    ConfirmEmptyTrash                                   -> True
    BulkEmptyTrashFinished{}                            -> True
    RunExtensionCommand{}                               -> True
    DraftsLoaded{}                                      -> True
    DraftStorageEventReceived{}                         -> False
    ApplyStaleDraft                                     -> True
    DiscardCurrentDraft                                 -> True
    RecoverOrphanedDraft{}                              -> True
    OrphanDraftRecovered{}                              -> True
    DiscardOrphanedDraft{}                              -> True
    PrintCurrentDocument                                -> False
    CopyPreviewCode{}                                   -> False
    PreviewCodeCopied{}                                 -> False
    TogglePreviewTaskCheckbox{}                         -> True
    OpenInternalDocumentLink{}                          -> True
    OpenWikiLinkTitle{}                                 -> True
    RefreshDocumentBacklinks                            -> False
    BacklinksLoaded{}                                   -> True
    RequestImportDocument                               -> True
    ImportFilePicked{}                                  -> True
    DocumentImported{}                                  -> True
    NetworkStatusChanged{}                              -> True
    OfflineStoreLoaded{}                                -> True
    OfflineSummariesLoaded{}                            -> True
    CursorPositionsLoaded{}                             -> True
    DocViewModesLoaded{}                                -> True
    CachedDocumentLoaded{}                              -> True
    OfflineWriteChecked{}                               -> True
    PendingSavePersisted{}                              -> True
    CachedDocWriteChecked{}                             -> True
    TriggerSyncQueue                                    -> True
    SyncLockAcquired{}                                  -> True
    TabEventReceived{}                                  -> True
    TabDocReloaded{}                                    -> True
    TabPendingReloaded{}                                -> True
    OfflineBodySearchFinished{}                         -> False
    StoredDraftProbed{}                                 -> False
    SyncConflictPersisted{}                             -> False
    OfflineImportCreated{}                              -> True
    SyncItemCompleted{}                                 -> True
    SyncRetryTimerFired{}                               -> False
    SyncReconnectProbed{}                               -> False
    ApplyConflictLocalCopy{}                            -> True
    ConflictLocalApplyLoaded{}                          -> True
    RecoverConflictAsNewDocument{}                      -> True
    ConflictRecoveredAsNew{}                            -> True
    DismissSyncConflict{}                               -> True
    ExpandPreviewBlocks{}                               -> False
    TabBecameVisible                                    -> False
    TabBecameHidden                                     -> False
    ServerUserPreferencesLoaded{}                       -> True
    ServerUserPreferencesSaved{}                        -> True
    ServerCursorPositionsLoaded{}                       -> True
    ServerCursorPositionsSaved{}                        -> True
    WorkspaceBootstrapLoaded{}                          -> True
    TriggerSyncPreferencesNow                           -> False
    BootCachedAuthScrubChecked{}                        -> False
    PwaStandaloneDetected{}                             -> False
    PwaRestoreTargetLoaded{}                            -> False
    SwrBootProbeLoaded{}                                -> True
    SwrDocumentRevalidated{}                            -> True
    DocumentLocalBootstrapLoaded{}                      -> True
    PostOpenIdleHydrationFired{}                        -> False
    LogoutProtectedDataChecked{}                        -> False
    BackgroundProtectedDataChecked{}                    -> False
    WikiLinkLookupLoaded{}                              -> True
    CursorPositionTimestamped{}                         -> False
    VisibilityAuthChecked{}                             -> False
    DismissError                                        -> False
    DismissNotice                                       -> False
    NoticeAutoDismissExpired{}                          -> False
    PauseNoticeAutoDismiss                              -> False
    ResumeNoticeAutoDismiss                             -> False
    ToggleStatsPopover                                  -> False
    CloseStatsPopover                                   -> False
    UpdateWritingGoalInput{}                            -> False
    ApplyWritingGoal                                    -> False
    SetWritingGoalPreset{}                              -> False
    ClearWritingGoal                                    -> False
    ShortcutsJsonExported{}                             -> False
    ShortcutsJsonFilePicked{}                           -> False
    TemplateAct{}                                       -> False
    TemplatePreviewTimeLoaded{}                         -> False
    TemplatesLoaded{}                                   -> True
    TemplateSaved{}                                     -> True
    TemplateDeleted{}                                   -> True
    TemplateDocReadyToCreate{}                          -> True
    SetIdleAutoSaveInterval{}                           -> False
    IdleAutoSaveTimerFired{}                            -> True
    ShareAct sub                                        -> shareActionMayAffectWorkspace sub
    VersionInfoAct sub                                  -> versionInfoMayAffectWorkspace sub
    ExportModalAct{}                                    -> False
    AccountSettingsAct sub                              -> accountSettingsMayAffectWorkspace sub
    MacroAct{}                                          -> False
    BackupZipAct sub                                    -> backupZipMayAffectWorkspace sub
    RevisionDiffAct sub                                 -> revisionDiffMayAffectWorkspace sub
    DraftCenterMergeAct sub                             -> draftCenterMergeMayAffectWorkspace sub

-- | 執筆統計キャッシュの再計算が必要なアクションかを判定する。
-- カーソル移動・デバウンス前ダーティ通知・検索ステータス・メタデータ入力などでは
-- 詳細統計算出（ルビ除去・原稿用紙換算）を一切走らせない。
mayAffectWritingStats :: ClientAction -> Bool
mayAffectWritingStats action = case action of
    Initialize                                      -> True
    InitialRouteLoaded{}                            -> True
    BrowserPopState{}                               -> True
    ClientPreferencesLoaded{}                       -> True
    GuestDisplaySettingsLoaded{}                    -> True
    SetSyncDisplaySettings{}                        -> True
    ToggleDisplaySettings                           -> True
    OpenSettingsModal{}                             -> True
    SwitchSettingsTab{}                             -> False
    CloseSettingsModal                              -> False
    CycleThemeMode                                  -> False
    ToggleInspector                                 -> True
    OpenInspectorTab{}                              -> True
    CloseInspector                                  -> False
    ToggleHeaderMenu                                -> False
    ToggleListBottomMenu                            -> False
    ToggleToolbarMenu                               -> False
    CloseOverflowMenus                              -> False
    ToggleDocRowMenu{}                              -> False
    CloseDocRowMenu                                 -> False
    ViewportNarrowChanged{}                         -> True
    ViewportCompactChanged{}                        -> True
    CoarsePointerChanged{}                          -> True
    PlatformDetected{}                              -> True
    BrowserLocaleDetected{}                         -> True
    SetThemeMode{}                                  -> True
    SetUiLocale{}                                   -> True
    SetEditorFontSize{}                             -> True
    SetLayoutDensity{}                              -> True
    SetMobileToolbarPosition{}                      -> True
    SetShowInvisibles{}                             -> False
    SetEditorFontFamily{}                           -> False
    SetEditorLineHeight{}                           -> False
    SetEditorContentWidth{}                         -> False
    SetShowLineNumbers{}                            -> False
    SetLineWrapping{}                               -> False
    SetTypewriterScroll{}                           -> False
    ToggleDesktopSidebar                            -> False
    SetSplitRatioPercent{}                          -> False
    ResetSplitRatio                                 -> False
    SetScrollSyncEnabled{}                          -> False
    SetPreviewWritingDirection{}                    -> False
    SetRememberDocViewMode{}                        -> False
    SetMarkdownGfmBreaks{}                          -> False
    SetVerticalParagraphIndent{}                    -> False
    SetReadingSpeedCpm{}                            -> True
    ToggleZenMode                                   -> False
    ExitZenMode                                     -> False
    FoldAllEditor                                   -> False
    UnfoldAllEditor                                 -> False
    ToggleOutlinePanel                              -> False
    CloseOutlinePanel                               -> False
    JumpToOutlineHeading{}                          -> False
    ToggleMdHelperBar                               -> True
    ToggleExtQuickBar                               -> True
    ToggleListFilters                               -> True
    ApplyMarkdownSnippet{}                          -> True
    ToggleInlineFormat{}                            -> True
    SetHeadingLevel{}                               -> True
    ToggleListFormat{}                              -> True
    ToggleBlockquote                                -> True
    ToggleTaskDone                                  -> True
    InsertMarkdownTable                             -> True
    ApplyTableEdit{}                                -> True
    RenumberOrderedList                             -> True
    InsertLinkSnippet                               -> True
    ToggleShortcutsModal                            -> True
    CloseShortcutsModal                             -> True
    ShortcutEditorAct{}                             -> True
    ApplyRubySnippet{}                              -> True
    EditorIndentMore                                -> True
    EditorIndentLess                                -> True
    RefreshAll                                      -> True
    HealthChecked{}                                 -> True
    AuthSessionChecked{}                            -> True
    OfflineAuthProfileLoaded{}                      -> True
    AuthSessionRevalidated{}                        -> True
    SwitchAuthMode{}                                -> True
    UpdateAuthUsername{}                            -> True
    UpdateAuthDisplayName{}                         -> True
    UpdateAuthPassword{}                            -> True
    UpdateAuthPasswordConfirm{}                     -> True
    ToggleAuthPasswordVisibility                    -> True
    ToggleAuthPasswordConfirmVisibility             -> True
    SubmitAuthForm                                  -> True
    AuthSubmitted{}                                 -> True
    RequestLogout                                   -> True
    LoggedOut{}                                     -> True
    DocumentsLoaded{}                               -> True
    LoadMoreDocuments                               -> True
    MoreDocumentsLoaded{}                           -> True
    SelectSortOrder{}                               -> True
    TagsLoaded{}                                    -> True
    FoldersLoaded{}                                 -> True
    RequestStatusFilter{}                           -> True
    UpdateListSearchInput{}                         -> False
    ListSearchDebounceFired{}                       -> True
    SubmitListSearch                                -> True
    SelectFilterTag{}                               -> True
    AddFilterTag{}                                  -> True
    RemoveFilterTag{}                               -> True
    SetFilterTagMode{}                              -> True
    ToggleFilterUntagged                            -> True
    SelectFilterFormat{}                            -> True
    ToggleFilterPinned                              -> True
    SelectFilterFolder{}                            -> True
    ToggleFolderTreeExpand{}                        -> True
    ToggleIncludeSubfolders{}                       -> True
    ClearFilters                                    -> True
    ToggleSavedSearchForm                           -> True
    UpdateSavedSearchName{}                         -> True
    SaveCurrentSearch                               -> True
    ApplySavedSearch{}                              -> True
    DeleteSavedSearch{}                             -> True
    TogglePinDocument{}                             -> True
    DocumentPinToggled{}                            -> True
    OfflinePinSourceLoaded{}                        -> True
    DuplicateDocument{}                             -> True
    DuplicateSourceLoaded{}                         -> True
    DocumentDuplicated{}                            -> True
    OfflineDuplicateSourceLoaded{}                  -> True
    LocalDocumentDuplicated{}                       -> True
    RequestOpenDocument{}                           -> True
    RequestOpenSearchResult{}                       -> True
    DocumentLoaded{}                                -> True
    SelectedDocumentRefreshed{}                     -> True
    RequestCreateDocument                           -> True
    RequestCreateDocumentInFolder{}                 -> True
    BulkOrganizeAct{}                               -> False
    BulkActionFinished{}                            -> True
    FolderMutationFinished{}                        -> True
    TagMutationFinished{}                           -> True
    DocumentCreated{}                               -> True
    LocalDocumentCreated{}                          -> True
    ReturnToList                                    -> True
    ConfirmDiscardNavigation                        -> True
    ConfirmSaveAndNavigate                          -> True
    CancelPendingNavigation                         -> True
    UpdateDraftTitle{}                              -> False
    UpdateDraftFormat{}                             -> True
    UpdateDraftFolder{}                             -> False
    SelectDraftFolderSuggestion{}                   -> False
    UpdateDraftTags{}                               -> False
    ToggleDraftTagSuggestion{}                      -> False
    ToggleMetadataPanel                             -> True
    SetEditorViewMode{}                             -> True
    SaveCurrentDocument                             -> True
    DocumentSaved{}                                 -> True
    EditorUndoClicked                               -> True
    EditorRedoClicked                               -> True
    EditorEventReceived EvtCursorMoved{}            -> False
    EditorEventReceived EvtCursorPositionChanged{}  -> False
    EditorEventReceived EvtBodyDirty{}              -> False
    EditorEventReceived EvtHistoryState{}           -> False
    EditorEventReceived EvtSearchStatus{}           -> False
    EditorEventReceived EvtOpenSearch{}             -> False
    EditorEventReceived EvtCloseSearch              -> False
    EditorEventReceived (EvtBuiltinShortcut scId)   -> case scId of
        ScToggleOutline  -> False
        ScToggleZenMode  -> False
        ScCommandPalette -> False
        ScQuickSwitcher  -> False
        _                -> True
    EditorEventReceived EvtPaletteKeyNav{}          -> False
    EditorEventReceived EvtSplitRatioChanged{}      -> False
    EditorEventReceived EvtHardwareKeyboardDetected -> False
    EditorEventReceived{}                           -> True
    PendingBodySynced{}                             -> True
    FlushSplitPreview{}                             -> False
    FlushWritingStats{}                             -> False
    ToggleSearchPanel{}                             -> True
    ToggleReplaceRow                                -> True
    CloseSearchPanel                                -> True
    UpdateSearchQuery{}                             -> True
    UpdateReplaceText{}                             -> True
    ToggleSearchCaseSensitive                       -> True
    ToggleSearchWholeWord                           -> True
    ToggleSearchRegex                               -> True
    FindNextMatch                                   -> True
    FindPrevMatch                                   -> True
    ReplaceCurrentMatch                             -> True
    ReplaceAllMatches                               -> True
    SoftDeleteDocument{}                            -> True
    ConfirmSoftDeleteDocument{}                     -> True
    CancelSoftDeleteDocument                        -> True
    DocumentSoftDeleted{}                           -> True
    RestoreDocument{}                               -> True
    DocumentRestored{}                              -> True
    RequestPermanentDelete{}                        -> True
    CancelPermanentDelete                           -> True
    ConfirmPermanentDelete{}                        -> True
    DocumentPermanentlyDeleted{}                    -> True
    ToggleExtensionsPanel                           -> True
    ToggleExtensionEnabled{}                        -> True
    UpdateExtensionParam{}                          -> True
    TogglePinQuickBarCommand{}                      -> True
    MovePinQuickBarCommand{}                        -> True
    ResetQuickBarCommands                           -> True
    ToggleSaveHookCommand{}                         -> False
    OpenExtensionParamPrompt{}                      -> False
    UpdateExtensionParamPromptValue{}               -> False
    ConfirmExtensionParamPrompt                     -> True
    CancelExtensionParamPrompt                      -> False
    ToggleLintPanel                                 -> False
    ClearLintDiagnostics                            -> False
    JumpToDiagnostic{}                              -> False
    ApplyDiagnosticQuickFix{}                       -> True
    ApplyAllDiagnosticQuickFixes                    -> True
    RerunLastLintCommand                            -> False
    ToggleCommandPalette                            -> False
    OpenQuickSwitcher                               -> False
    OpenGoToLinePalette                             -> False
    SetPaletteMode{}                                -> False
    CloseCommandPalette                             -> False
    UpdateCommandPaletteQuery{}                     -> False
    QuickSwitcherSearchDebounceFired{}              -> False
    QuickSwitcherDocsLoaded{}                       -> True
    JumpToLineNumber{}                              -> False
    PaletteMoveSelection{}                          -> False
    PaletteConfirmSelection                         -> True
    SelectQuickSwitcherDocument{}                   -> True
    ExecutePaletteAppCommand{}                      -> True
    ExecutePaletteExtensionCommand{}                -> True
    ExecutePaletteMacroBasic{}                      -> True
    ExecutePaletteMacroSlot{}                       -> True
    UserExtensionPrefsLoaded{}                      -> True
    CachedTemplatesLoaded{}                         -> False
    RecentDocIdsLoaded{}                            -> False
    MultiImportFinished{}                           -> True
    MultiImportFileRead{}                           -> True
    MultiImportItemCompleted{}                      -> True
    MultiImportOfflineItemSaved{}                   -> True
    CancelMultiImport                               -> True
    FileDropped{}                                   -> False
    DropImportConfirmed{}                           -> False
    RequestRestoreAllTrash                          -> True
    CancelBulkTrash                                 -> True
    BulkTrashTargetsLoaded{}                        -> True
    BulkTrashStepCompleted{}                        -> True
    BulkRestoreAllTrashFinished{}                   -> True
    RequestEmptyTrash                               -> True
    CancelEmptyTrash                                -> True
    ConfirmEmptyTrash                               -> True
    BulkEmptyTrashFinished{}                        -> True
    RunExtensionCommand{}                           -> True
    DraftsLoaded{}                                  -> True
    DraftStorageEventReceived{}                     -> True
    ApplyStaleDraft                                 -> True
    DiscardCurrentDraft                             -> True
    RecoverOrphanedDraft{}                          -> True
    OrphanDraftRecovered{}                          -> True
    DiscardOrphanedDraft{}                          -> True
    PrintCurrentDocument                            -> False
    CopyPreviewCode{}                               -> False
    PreviewCodeCopied{}                             -> False
    TogglePreviewTaskCheckbox{}                     -> True
    OpenInternalDocumentLink{}                      -> True
    OpenWikiLinkTitle{}                             -> True
    RefreshDocumentBacklinks                        -> False
    BacklinksLoaded{}                               -> True
    RequestImportDocument                           -> True
    ImportFilePicked{}                              -> True
    DocumentImported{}                              -> True
    NetworkStatusChanged{}                          -> True
    OfflineStoreLoaded{}                            -> True
    OfflineSummariesLoaded{}                        -> True
    CursorPositionsLoaded{}                         -> True
    DocViewModesLoaded{}                            -> False
    CachedDocumentLoaded{}                          -> True
    OfflineWriteChecked{}                           -> True
    PendingSavePersisted{}                          -> True
    CachedDocWriteChecked{}                         -> True
    TriggerSyncQueue                                -> True
    SyncLockAcquired{}                              -> True
    TabEventReceived{}                              -> True
    TabDocReloaded{}                                -> True
    TabPendingReloaded{}                            -> True
    OfflineBodySearchFinished{}                     -> True
    StoredDraftProbed{}                             -> True
    SyncConflictPersisted{}                         -> True
    OfflineImportCreated{}                          -> True
    SyncItemCompleted{}                             -> True
    SyncRetryTimerFired{}                           -> False
    SyncReconnectProbed{}                           -> False
    ApplyConflictLocalCopy{}                        -> True
    ConflictLocalApplyLoaded{}                      -> True
    RecoverConflictAsNewDocument{}                  -> True
    ConflictRecoveredAsNew{}                        -> True
    DismissSyncConflict{}                           -> True
    ExpandPreviewBlocks{}                           -> True
    TabBecameVisible                                -> True
    TabBecameHidden                                 -> True
    ServerUserPreferencesLoaded{}                   -> True
    ServerUserPreferencesSaved{}                    -> True
    ServerCursorPositionsLoaded{}                   -> True
    ServerCursorPositionsSaved{}                    -> True
    WorkspaceBootstrapLoaded{}                      -> True
    TriggerSyncPreferencesNow                       -> True
    BootCachedAuthScrubChecked{}                    -> True
    PwaStandaloneDetected{}                         -> False
    PwaRestoreTargetLoaded{}                        -> False
    SwrBootProbeLoaded{}                            -> True
    SwrDocumentRevalidated{}                        -> True
    DocumentLocalBootstrapLoaded{}                  -> True
    PostOpenIdleHydrationFired{}                    -> False
    LogoutProtectedDataChecked{}                    -> False
    BackgroundProtectedDataChecked{}                -> False
    WikiLinkLookupLoaded{}                          -> True
    CursorPositionTimestamped{}                     -> True
    VisibilityAuthChecked{}                         -> True
    DismissError                                    -> False
    DismissNotice                                   -> False
    NoticeAutoDismissExpired{}                      -> False
    PauseNoticeAutoDismiss                          -> False
    ResumeNoticeAutoDismiss                         -> False
    ToggleStatsPopover                              -> True
    CloseStatsPopover                               -> False
    UpdateWritingGoalInput{}                        -> False
    ApplyWritingGoal                                -> True
    SetWritingGoalPreset{}                          -> True
    ClearWritingGoal                                -> True
    ShortcutsJsonExported{}                         -> False
    ShortcutsJsonFilePicked{}                       -> False
    TemplateAct{}                                   -> False
    TemplatePreviewTimeLoaded{}                     -> False
    TemplatesLoaded{}                               -> True
    TemplateSaved{}                                 -> True
    TemplateDeleted{}                               -> True
    TemplateDocReadyToCreate{}                      -> True
    SetIdleAutoSaveInterval{}                       -> False
    IdleAutoSaveTimerFired{}                        -> True
    ShareAct sub                                    -> shareActionMayAffectWorkspace sub
    VersionInfoAct sub                              -> versionInfoMayAffectWorkspace sub
    ExportModalAct{}                                -> False
    AccountSettingsAct sub                          -> accountSettingsMayAffectWorkspace sub
    MacroAct{}                                      -> False
    BackupZipAct sub                                -> backupZipMayAffectWorkspace sub
    RevisionDiffAct sub                             -> revisionDiffMayAffectWorkspace sub
    DraftCenterMergeAct sub                         -> draftCenterMergeMayAffectWorkspace sub

-- | アクション発火時にヘッダー／ツールバー／サイドバー文書行のオーバーフローメニューを自動で閉じるべきか判定する。
shouldCloseOverflowMenus :: ClientAction -> Bool
shouldCloseOverflowMenus action = case action of
    Initialize                                      -> False
    InitialRouteLoaded{}                            -> False
    BrowserPopState{}                               -> True
    ClientPreferencesLoaded{}                       -> False
    GuestDisplaySettingsLoaded{}                    -> False
    SetSyncDisplaySettings{}                        -> False
    ToggleDisplaySettings                           -> False
    OpenSettingsModal{}                             -> False
    SwitchSettingsTab{}                             -> False
    CloseSettingsModal                              -> False
    CycleThemeMode                                  -> False
    ToggleInspector                                 -> True
    OpenInspectorTab{}                              -> True
    CloseInspector                                  -> False
    ToggleHeaderMenu                                -> False
    ToggleListBottomMenu                            -> False
    ToggleToolbarMenu                               -> False
    CloseOverflowMenus                              -> False
    ToggleDocRowMenu{}                              -> False
    CloseDocRowMenu                                 -> False
    ViewportNarrowChanged{}                         -> False
    ViewportCompactChanged{}                        -> False
    CoarsePointerChanged{}                          -> False
    PlatformDetected{}                              -> False
    BrowserLocaleDetected{}                         -> False
    SetThemeMode{}                                  -> False
    SetUiLocale{}                                   -> False
    SetEditorFontSize{}                             -> False
    SetLayoutDensity{}                              -> False
    SetMobileToolbarPosition{}                      -> False
    SetShowInvisibles{}                             -> False
    SetEditorFontFamily{}                           -> False
    SetEditorLineHeight{}                           -> False
    SetEditorContentWidth{}                         -> False
    SetShowLineNumbers{}                            -> False
    SetLineWrapping{}                               -> False
    SetTypewriterScroll{}                           -> False
    ToggleDesktopSidebar                            -> False
    SetSplitRatioPercent{}                          -> False
    ResetSplitRatio                                 -> False
    SetScrollSyncEnabled{}                          -> False
    SetPreviewWritingDirection{}                    -> False
    SetRememberDocViewMode{}                        -> False
    SetMarkdownGfmBreaks{}                          -> False
    SetVerticalParagraphIndent{}                    -> False
    SetReadingSpeedCpm{}                            -> False
    ToggleZenMode                                   -> True
    ExitZenMode                                     -> False
    FoldAllEditor                                   -> True
    UnfoldAllEditor                                 -> True
    ToggleOutlinePanel                              -> True
    CloseOutlinePanel                               -> False
    JumpToOutlineHeading{}                          -> False
    ToggleMdHelperBar                               -> False
    ToggleExtQuickBar                               -> False
    ToggleListFilters                               -> True
    ApplyMarkdownSnippet{}                          -> True
    ToggleInlineFormat{}                            -> True
    SetHeadingLevel{}                               -> True
    ToggleListFormat{}                              -> True
    ToggleBlockquote                                -> True
    ToggleTaskDone                                  -> True
    InsertMarkdownTable                             -> True
    ApplyTableEdit{}                                -> True
    RenumberOrderedList                             -> True
    InsertLinkSnippet                               -> True
    ToggleShortcutsModal                            -> True
    CloseShortcutsModal                             -> False
    ShortcutEditorAct{}                             -> False
    ApplyRubySnippet{}                              -> True
    EditorIndentMore                                -> False
    EditorIndentLess                                -> False
    RefreshAll                                      -> True
    HealthChecked{}                                 -> False
    AuthSessionChecked{}                            -> False
    OfflineAuthProfileLoaded{}                      -> False
    AuthSessionRevalidated{}                        -> False
    SwitchAuthMode{}                                -> False
    UpdateAuthUsername{}                            -> False
    UpdateAuthDisplayName{}                         -> False
    UpdateAuthPassword{}                            -> False
    UpdateAuthPasswordConfirm{}                     -> False
    ToggleAuthPasswordVisibility                    -> False
    ToggleAuthPasswordConfirmVisibility             -> False
    SubmitAuthForm                                  -> False
    AuthSubmitted{}                                 -> False
    RequestLogout                                   -> True
    LoggedOut{}                                     -> False
    DocumentsLoaded{}                               -> False
    LoadMoreDocuments                               -> False
    MoreDocumentsLoaded{}                           -> False
    SelectSortOrder{}                               -> True
    TagsLoaded{}                                    -> False
    FoldersLoaded{}                                 -> False
    RequestStatusFilter{}                           -> True
    UpdateListSearchInput{}                         -> False
    ListSearchDebounceFired{}                       -> False
    SubmitListSearch                                -> True
    SelectFilterTag{}                               -> True
    AddFilterTag{}                                  -> True
    RemoveFilterTag{}                               -> True
    SetFilterTagMode{}                              -> True
    ToggleFilterUntagged                            -> True
    SelectFilterFormat{}                            -> True
    ToggleFilterPinned                              -> True
    SelectFilterFolder{}                            -> True
    ToggleFolderTreeExpand{}                        -> False
    ToggleIncludeSubfolders{}                       -> False
    ClearFilters                                    -> True
    ToggleSavedSearchForm                           -> False
    UpdateSavedSearchName{}                         -> False
    SaveCurrentSearch                               -> False
    ApplySavedSearch{}                              -> True
    DeleteSavedSearch{}                             -> False
    TogglePinDocument{}                             -> True
    DocumentPinToggled{}                            -> False
    OfflinePinSourceLoaded{}                        -> False
    DuplicateDocument{}                             -> True
    DuplicateSourceLoaded{}                         -> False
    DocumentDuplicated{}                            -> False
    OfflineDuplicateSourceLoaded{}                  -> False
    LocalDocumentDuplicated{}                       -> False
    RequestOpenDocument{}                           -> True
    RequestOpenSearchResult{}                       -> True
    DocumentLoaded{}                                -> False
    SelectedDocumentRefreshed{}                     -> False
    RequestCreateDocument                           -> True
    RequestCreateDocumentInFolder{}                 -> True
    BulkOrganizeAct{}                               -> True
    BulkActionFinished{}                            -> False
    FolderMutationFinished{}                        -> False
    TagMutationFinished{}                           -> False
    DocumentCreated{}                               -> False
    LocalDocumentCreated{}                          -> False
    ReturnToList                                    -> True
    ConfirmDiscardNavigation                        -> False
    ConfirmSaveAndNavigate                          -> False
    CancelPendingNavigation                         -> False
    UpdateDraftTitle{}                              -> False
    UpdateDraftFormat{}                             -> False
    UpdateDraftFolder{}                             -> False
    SelectDraftFolderSuggestion{}                   -> False
    UpdateDraftTags{}                               -> False
    ToggleDraftTagSuggestion{}                      -> False
    ToggleMetadataPanel                             -> True
    SetEditorViewMode{}                             -> False
    SaveCurrentDocument                             -> True
    DocumentSaved{}                                 -> False
    EditorUndoClicked                               -> True
    EditorRedoClicked                               -> True
    EditorEventReceived (EvtBuiltinShortcut scId)   -> case scId of
        ScSave              -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        _                   -> True
    EditorEventReceived{}                           -> False
    PendingBodySynced{}                             -> False
    FlushSplitPreview{}                             -> False
    FlushWritingStats{}                             -> False
    ToggleSearchPanel{}                             -> True
    ToggleReplaceRow                                -> False
    CloseSearchPanel                                -> False
    UpdateSearchQuery{}                             -> False
    UpdateReplaceText{}                             -> False
    ToggleSearchCaseSensitive                       -> False
    ToggleSearchWholeWord                           -> False
    ToggleSearchRegex                               -> False
    FindNextMatch                                   -> False
    FindPrevMatch                                   -> False
    ReplaceCurrentMatch                             -> False
    ReplaceAllMatches                               -> False
    SoftDeleteDocument{}                            -> True
    ConfirmSoftDeleteDocument{}                     -> False
    CancelSoftDeleteDocument                        -> False
    DocumentSoftDeleted{}                           -> False
    RestoreDocument{}                               -> False
    DocumentRestored{}                              -> False
    RequestPermanentDelete{}                        -> True
    CancelPermanentDelete                           -> False
    ConfirmPermanentDelete{}                        -> False
    DocumentPermanentlyDeleted{}                    -> False
    ToggleExtensionsPanel                           -> True
    ToggleExtensionEnabled{}                        -> False
    UpdateExtensionParam{}                          -> False
    TogglePinQuickBarCommand{}                      -> False
    MovePinQuickBarCommand{}                        -> False
    ResetQuickBarCommands                           -> False
    ToggleSaveHookCommand{}                         -> False
    OpenExtensionParamPrompt{}                      -> False
    UpdateExtensionParamPromptValue{}               -> False
    ConfirmExtensionParamPrompt                     -> False
    CancelExtensionParamPrompt                      -> False
    ToggleLintPanel                                 -> True
    ClearLintDiagnostics                            -> False
    JumpToDiagnostic{}                              -> False
    ApplyDiagnosticQuickFix{}                       -> False
    ApplyAllDiagnosticQuickFixes                    -> False
    RerunLastLintCommand                            -> False
    ToggleCommandPalette                            -> True
    OpenQuickSwitcher                               -> True
    OpenGoToLinePalette                             -> True
    SetPaletteMode{}                                -> False
    CloseCommandPalette                             -> False
    UpdateCommandPaletteQuery{}                     -> False
    QuickSwitcherSearchDebounceFired{}              -> False
    QuickSwitcherDocsLoaded{}                       -> True
    JumpToLineNumber{}                              -> False
    PaletteMoveSelection{}                          -> False
    PaletteConfirmSelection                         -> False
    SelectQuickSwitcherDocument{}                   -> False
    ExecutePaletteAppCommand{}                      -> False
    ExecutePaletteExtensionCommand{}                -> False
    ExecutePaletteMacroBasic{}                      -> False
    ExecutePaletteMacroSlot{}                       -> False
    UserExtensionPrefsLoaded{}                      -> False
    CachedTemplatesLoaded{}                         -> False
    RecentDocIdsLoaded{}                            -> False
    MultiImportFinished{}                           -> False
    MultiImportFileRead{}                           -> False
    MultiImportItemCompleted{}                      -> False
    MultiImportOfflineItemSaved{}                   -> False
    CancelMultiImport                               -> False
    FileDropped{}                                   -> True
    DropImportConfirmed{}                           -> False
    RequestRestoreAllTrash                          -> False
    CancelBulkTrash                                 -> False
    BulkTrashTargetsLoaded{}                        -> False
    BulkTrashStepCompleted{}                        -> False
    BulkRestoreAllTrashFinished{}                   -> False
    RequestEmptyTrash                               -> False
    CancelEmptyTrash                                -> False
    ConfirmEmptyTrash                               -> False
    BulkEmptyTrashFinished{}                        -> False
    RunExtensionCommand{}                           -> False
    DraftsLoaded{}                                  -> False
    DraftStorageEventReceived{}                     -> False
    ApplyStaleDraft                                 -> False
    DiscardCurrentDraft                             -> False
    RecoverOrphanedDraft{}                          -> False
    OrphanDraftRecovered{}                          -> False
    DiscardOrphanedDraft{}                          -> False
    PrintCurrentDocument                            -> True
    CopyPreviewCode{}                               -> False
    PreviewCodeCopied{}                             -> False
    TogglePreviewTaskCheckbox{}                     -> False
    OpenInternalDocumentLink{}                      -> True
    OpenWikiLinkTitle{}                             -> True
    RefreshDocumentBacklinks                        -> False
    BacklinksLoaded{}                               -> True
    RequestImportDocument                           -> True
    ImportFilePicked{}                              -> False
    DocumentImported{}                              -> False
    NetworkStatusChanged{}                          -> False
    OfflineStoreLoaded{}                            -> False
    OfflineSummariesLoaded{}                        -> False
    CursorPositionsLoaded{}                         -> False
    DocViewModesLoaded{}                            -> False
    CachedDocumentLoaded{}                          -> False
    OfflineWriteChecked{}                           -> False
    PendingSavePersisted{}                          -> False
    CachedDocWriteChecked{}                         -> False
    TriggerSyncQueue                                -> False
    SyncLockAcquired{}                              -> False
    TabEventReceived{}                              -> False
    TabDocReloaded{}                                -> False
    TabPendingReloaded{}                            -> False
    OfflineBodySearchFinished{}                     -> False
    StoredDraftProbed{}                             -> False
    SyncConflictPersisted{}                         -> False
    OfflineImportCreated{}                          -> False
    SyncItemCompleted{}                             -> False
    SyncRetryTimerFired{}                           -> False
    SyncReconnectProbed{}                           -> False
    ApplyConflictLocalCopy{}                        -> False
    ConflictLocalApplyLoaded{}                      -> False
    RecoverConflictAsNewDocument{}                  -> False
    ConflictRecoveredAsNew{}                        -> False
    DismissSyncConflict{}                           -> False
    ExpandPreviewBlocks{}                           -> False
    TabBecameVisible                                -> False
    TabBecameHidden                                 -> False
    ServerUserPreferencesLoaded{}                   -> False
    ServerUserPreferencesSaved{}                    -> False
    ServerCursorPositionsLoaded{}                   -> False
    ServerCursorPositionsSaved{}                    -> False
    WorkspaceBootstrapLoaded{}                      -> False
    TriggerSyncPreferencesNow                       -> False
    BootCachedAuthScrubChecked{}                    -> False
    PwaStandaloneDetected{}                         -> False
    PwaRestoreTargetLoaded{}                        -> False
    SwrBootProbeLoaded{}                            -> False
    SwrDocumentRevalidated{}                        -> False
    DocumentLocalBootstrapLoaded{}                  -> False
    PostOpenIdleHydrationFired{}                    -> False
    LogoutProtectedDataChecked{}                    -> False
    BackgroundProtectedDataChecked{}                -> False
    WikiLinkLookupLoaded{}                          -> False
    CursorPositionTimestamped{}                     -> False
    VisibilityAuthChecked{}                         -> False
    DismissError                                    -> False
    DismissNotice                                   -> False
    NoticeAutoDismissExpired{}                      -> False
    PauseNoticeAutoDismiss                          -> False
    ResumeNoticeAutoDismiss                         -> False
    ToggleStatsPopover                              -> False
    CloseStatsPopover                               -> False
    UpdateWritingGoalInput{}                        -> False
    ApplyWritingGoal                                -> False
    SetWritingGoalPreset{}                          -> False
    ClearWritingGoal                                -> False
    ShortcutsJsonExported{}                         -> False
    ShortcutsJsonFilePicked{}                       -> False
    TemplateAct sub                                 -> templateActionShouldCloseOverflowMenus sub
    TemplatePreviewTimeLoaded{}                     -> False
    TemplatesLoaded{}                               -> False
    TemplateSaved{}                                 -> False
    TemplateDeleted{}                               -> False
    TemplateDocReadyToCreate{}                      -> False
    SetIdleAutoSaveInterval{}                       -> False
    IdleAutoSaveTimerFired{}                        -> False
    ShareAct sub                                    -> shareActionShouldCloseOverflowMenus sub
    VersionInfoAct sub                              -> versionInfoShouldCloseOverflowMenus sub
    ExportModalAct sub                              -> exportModalShouldCloseOverflowMenus sub
    AccountSettingsAct sub                          -> accountSettingsShouldCloseOverflowMenus sub
    MacroAct sub                                    -> macroShouldCloseOverflowMenus sub
    BackupZipAct sub                                -> backupZipShouldCloseOverflowMenus sub
    RevisionDiffAct sub                             -> revisionDiffShouldCloseOverflowMenus sub
    DraftCenterMergeAct sub                         -> draftCenterMergeShouldCloseOverflowMenus sub

-- | @selectedDocument@ を変更し得るアクションかを判定する (安全側デフォルト @True@)。
-- 毎打鍵・カーソル移動・検索語入力などの高頻度アクションで最大 5 MiB の @Eq Document@ 比較を避けるために用いる。
mayChangeSelectedDocument :: ClientAction -> Bool
mayChangeSelectedDocument action = case action of
    Initialize                                          -> True
    InitialRouteLoaded{}                                -> True
    BrowserPopState{}                                   -> True
    ClientPreferencesLoaded{}                           -> True
    GuestDisplaySettingsLoaded{}                        -> False
    SetSyncDisplaySettings{}                            -> False
    ToggleDisplaySettings                               -> False
    OpenSettingsModal{}                                 -> False
    SwitchSettingsTab{}                                 -> False
    CloseSettingsModal                                  -> False
    CycleThemeMode                                      -> False
    ToggleInspector                                     -> False
    OpenInspectorTab{}                                  -> False
    CloseInspector                                      -> False
    ToggleHeaderMenu                                    -> False
    ToggleListBottomMenu                                -> False
    ToggleToolbarMenu                                   -> False
    CloseOverflowMenus                                  -> False
    ToggleDocRowMenu{}                                  -> False
    CloseDocRowMenu                                     -> False
    ViewportNarrowChanged{}                             -> False
    ViewportCompactChanged{}                            -> False
    CoarsePointerChanged{}                              -> False
    PlatformDetected{}                                  -> False
    BrowserLocaleDetected{}                             -> False
    SetThemeMode{}                                      -> False
    SetUiLocale{}                                       -> False
    SetEditorFontSize{}                                 -> False
    SetLayoutDensity{}                                  -> False
    SetMobileToolbarPosition{}                          -> False
    SetShowInvisibles{}                                 -> False
    SetEditorFontFamily{}                               -> False
    SetEditorLineHeight{}                               -> False
    SetEditorContentWidth{}                             -> False
    SetShowLineNumbers{}                                -> False
    SetLineWrapping{}                                   -> False
    SetTypewriterScroll{}                               -> False
    ToggleDesktopSidebar                                -> False
    SetSplitRatioPercent{}                              -> False
    ResetSplitRatio                                     -> False
    SetScrollSyncEnabled{}                              -> False
    SetPreviewWritingDirection{}                        -> False
    SetRememberDocViewMode{}                            -> False
    SetMarkdownGfmBreaks{}                              -> False
    SetVerticalParagraphIndent{}                        -> False
    SetReadingSpeedCpm{}                                -> False
    ToggleZenMode                                       -> False
    ExitZenMode                                         -> False
    FoldAllEditor                                       -> False
    UnfoldAllEditor                                     -> False
    ToggleOutlinePanel                                  -> False
    CloseOutlinePanel                                   -> False
    JumpToOutlineHeading{}                              -> False
    ToggleMdHelperBar                                   -> False
    ToggleExtQuickBar                                   -> False
    ToggleListFilters                                   -> False
    ApplyMarkdownSnippet{}                              -> True
    ToggleInlineFormat{}                                -> False
    SetHeadingLevel{}                                   -> False
    ToggleListFormat{}                                  -> False
    ToggleBlockquote                                    -> False
    ToggleTaskDone                                      -> False
    InsertMarkdownTable                                 -> False
    ApplyTableEdit{}                                    -> False
    RenumberOrderedList                                 -> False
    InsertLinkSnippet                                   -> False
    ToggleShortcutsModal                                -> False
    CloseShortcutsModal                                 -> False
    ShortcutEditorAct{}                                 -> False
    ApplyRubySnippet{}                                  -> True
    EditorIndentMore                                    -> True
    EditorIndentLess                                    -> True
    RefreshAll                                          -> True
    HealthChecked{}                                     -> True
    AuthSessionChecked{}                                -> True
    OfflineAuthProfileLoaded{}                          -> True
    AuthSessionRevalidated{}                            -> True
    SwitchAuthMode{}                                    -> True
    UpdateAuthUsername{}                                -> True
    UpdateAuthDisplayName{}                             -> True
    UpdateAuthPassword{}                                -> True
    UpdateAuthPasswordConfirm{}                         -> True
    ToggleAuthPasswordVisibility                        -> True
    ToggleAuthPasswordConfirmVisibility                 -> True
    SubmitAuthForm                                      -> True
    AuthSubmitted{}                                     -> True
    RequestLogout                                       -> True
    LoggedOut{}                                         -> True
    DocumentsLoaded{}                                   -> True
    LoadMoreDocuments                                   -> True
    MoreDocumentsLoaded{}                               -> True
    SelectSortOrder{}                                   -> True
    TagsLoaded{}                                        -> True
    FoldersLoaded{}                                     -> True
    RequestStatusFilter{}                               -> True
    UpdateListSearchInput{}                             -> False
    ListSearchDebounceFired{}                           -> False
    SubmitListSearch                                    -> True
    SelectFilterTag{}                                   -> False
    AddFilterTag{}                                      -> False
    RemoveFilterTag{}                                   -> False
    SetFilterTagMode{}                                  -> False
    ToggleFilterUntagged                                -> False
    SelectFilterFormat{}                                -> False
    ToggleFilterPinned                                  -> False
    SelectFilterFolder{}                                -> True
    ToggleFolderTreeExpand{}                            -> True
    ToggleIncludeSubfolders{}                           -> True
    ClearFilters                                        -> True
    ToggleSavedSearchForm                               -> False
    UpdateSavedSearchName{}                             -> False
    SaveCurrentSearch                                   -> False
    ApplySavedSearch{}                                  -> False
    DeleteSavedSearch{}                                 -> False
    TogglePinDocument{}                                 -> True
    DocumentPinToggled{}                                -> True
    OfflinePinSourceLoaded{}                            -> True
    DuplicateDocument{}                                 -> True
    DuplicateSourceLoaded{}                             -> True
    DocumentDuplicated{}                                -> True
    OfflineDuplicateSourceLoaded{}                      -> True
    LocalDocumentDuplicated{}                           -> True
    RequestOpenDocument{}                               -> True
    RequestOpenSearchResult{}                           -> True
    DocumentLoaded{}                                    -> True
    SelectedDocumentRefreshed{}                         -> False
    RequestCreateDocument                               -> True
    RequestCreateDocumentInFolder{}                     -> True
    BulkOrganizeAct{}                                   -> False
    BulkActionFinished{}                                -> True
    FolderMutationFinished{}                            -> True
    TagMutationFinished{}                               -> True
    DocumentCreated{}                                   -> True
    LocalDocumentCreated{}                              -> True
    ReturnToList                                        -> True
    ConfirmDiscardNavigation                            -> True
    ConfirmSaveAndNavigate                              -> True
    CancelPendingNavigation                             -> True
    UpdateDraftTitle{}                                  -> False
    UpdateDraftFormat{}                                 -> False
    UpdateDraftFolder{}                                 -> False
    SelectDraftFolderSuggestion{}                       -> False
    UpdateDraftTags{}                                   -> False
    ToggleDraftTagSuggestion{}                          -> False
    ToggleMetadataPanel                                 -> False
    SetEditorViewMode{}                                 -> True
    SaveCurrentDocument                                 -> True
    DocumentSaved{}                                     -> True
    EditorUndoClicked                                   -> True
    EditorRedoClicked                                   -> True
    EditorEventReceived EvtCursorMoved{}                -> False
    EditorEventReceived EvtCursorPositionChanged{}      -> False
    EditorEventReceived EvtBodyDirty{}                  -> False
    EditorEventReceived EvtBodyChanged{}                -> False
    EditorEventReceived EvtHistoryState{}               -> False
    EditorEventReceived EvtSearchStatus{}               -> False
    EditorEventReceived EvtOpenSearch{}                 -> False
    EditorEventReceived EvtCloseSearch                  -> False
    EditorEventReceived EvtPaletteKeyNav{}              -> False
    EditorEventReceived EvtSplitRatioChanged{}          -> False
    EditorEventReceived EvtShortcutKeyRecorded{}        -> False
    EditorEventReceived EvtShortcutRecordCancelled      -> False
    EditorEventReceived EvtShortcutRecordUnsupported{}  -> False
    EditorEventReceived EvtMacroPlaySlotShortcut{}      -> False
    EditorEventReceived EvtHardwareKeyboardDetected     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    EditorEventReceived EvtPreviewFindStep{}            -> False
    EditorEventReceived (EvtBuiltinShortcut scId)       -> case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScTogglePreview     -> False
        ScToggleOutline     -> False
        ScToggleZenMode     -> False
        ScShortcutsHelp     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        _                   -> True
    EditorEventReceived{}                               -> True
    PendingBodySynced next _                            -> mayChangeSelectedDocument next
    FlushSplitPreview{}                                 -> False
    FlushWritingStats{}                                 -> False
    ToggleSearchPanel{}                                 -> False
    ToggleReplaceRow                                    -> False
    CloseSearchPanel                                    -> False
    UpdateSearchQuery{}                                 -> False
    UpdateReplaceText{}                                 -> False
    ToggleSearchCaseSensitive                           -> False
    ToggleSearchWholeWord                               -> False
    ToggleSearchRegex                                   -> False
    FindNextMatch                                       -> False
    FindPrevMatch                                       -> False
    ReplaceCurrentMatch                                 -> True
    ReplaceAllMatches                                   -> True
    SoftDeleteDocument{}                                -> True
    ConfirmSoftDeleteDocument{}                         -> True
    CancelSoftDeleteDocument                            -> True
    DocumentSoftDeleted{}                               -> True
    RestoreDocument{}                                   -> True
    DocumentRestored{}                                  -> True
    RequestPermanentDelete{}                            -> True
    CancelPermanentDelete                               -> True
    ConfirmPermanentDelete{}                            -> True
    DocumentPermanentlyDeleted{}                        -> True
    ToggleExtensionsPanel                               -> False
    ToggleExtensionEnabled{}                            -> True
    UpdateExtensionParam{}                              -> False
    TogglePinQuickBarCommand{}                          -> False
    MovePinQuickBarCommand{}                            -> False
    ResetQuickBarCommands                               -> False
    ToggleSaveHookCommand{}                             -> False
    OpenExtensionParamPrompt{}                          -> False
    UpdateExtensionParamPromptValue{}                   -> False
    ConfirmExtensionParamPrompt                         -> False
    CancelExtensionParamPrompt                          -> False
    ToggleLintPanel                                     -> False
    ClearLintDiagnostics                                -> False
    JumpToDiagnostic{}                                  -> False
    ApplyDiagnosticQuickFix{}                           -> False
    ApplyAllDiagnosticQuickFixes                        -> False
    RerunLastLintCommand                                -> False
    ToggleCommandPalette                                -> False
    OpenQuickSwitcher                                   -> False
    OpenGoToLinePalette                                 -> False
    SetPaletteMode{}                                    -> False
    CloseCommandPalette                                 -> False
    UpdateCommandPaletteQuery{}                         -> False
    QuickSwitcherSearchDebounceFired{}                  -> False
    QuickSwitcherDocsLoaded{}                           -> True
    JumpToLineNumber{}                                  -> False
    PaletteMoveSelection{}                              -> False
    PaletteConfirmSelection                             -> True
    SelectQuickSwitcherDocument{}                       -> True
    ExecutePaletteAppCommand{}                          -> True
    ExecutePaletteExtensionCommand{}                    -> True
    ExecutePaletteMacroBasic{}                          -> True
    ExecutePaletteMacroSlot{}                           -> True
    UserExtensionPrefsLoaded{}                          -> True
    CachedTemplatesLoaded{}                             -> False
    RecentDocIdsLoaded{}                                -> False
    MultiImportFinished{}                               -> True
    MultiImportFileRead{}                               -> True
    MultiImportItemCompleted{}                          -> True
    MultiImportOfflineItemSaved{}                       -> True
    CancelMultiImport                                   -> True
    FileDropped{}                                       -> False
    DropImportConfirmed{}                               -> False
    RequestRestoreAllTrash                              -> True
    CancelBulkTrash                                     -> True
    BulkTrashTargetsLoaded{}                            -> True
    BulkTrashStepCompleted{}                            -> True
    BulkRestoreAllTrashFinished{}                       -> True
    RequestEmptyTrash                                   -> True
    CancelEmptyTrash                                    -> True
    ConfirmEmptyTrash                                   -> True
    BulkEmptyTrashFinished{}                            -> True
    RunExtensionCommand{}                               -> True
    DraftsLoaded{}                                      -> True
    DraftStorageEventReceived{}                         -> False
    ApplyStaleDraft                                     -> True
    DiscardCurrentDraft                                 -> True
    RecoverOrphanedDraft{}                              -> True
    OrphanDraftRecovered{}                              -> True
    DiscardOrphanedDraft{}                              -> True
    PrintCurrentDocument                                -> False
    CopyPreviewCode{}                                   -> False
    PreviewCodeCopied{}                                 -> False
    TogglePreviewTaskCheckbox{}                         -> True
    OpenInternalDocumentLink{}                          -> True
    OpenWikiLinkTitle{}                                 -> True
    RefreshDocumentBacklinks                            -> False
    BacklinksLoaded{}                                   -> True
    RequestImportDocument                               -> True
    ImportFilePicked{}                                  -> True
    DocumentImported{}                                  -> True
    NetworkStatusChanged{}                              -> True
    OfflineStoreLoaded{}                                -> True
    OfflineSummariesLoaded{}                            -> True
    CursorPositionsLoaded{}                             -> True
    DocViewModesLoaded{}                                -> False
    CachedDocumentLoaded{}                              -> True
    OfflineWriteChecked{}                               -> True
    PendingSavePersisted{}                              -> True
    CachedDocWriteChecked{}                             -> True
    TriggerSyncQueue                                    -> True
    SyncLockAcquired{}                                  -> True
    TabEventReceived{}                                  -> True
    TabDocReloaded{}                                    -> True
    TabPendingReloaded{}                                -> True
    OfflineBodySearchFinished{}                         -> False
    StoredDraftProbed{}                                 -> False
    SyncConflictPersisted{}                             -> True
    OfflineImportCreated{}                              -> True
    SyncItemCompleted{}                                 -> True
    SyncRetryTimerFired{}                               -> False
    SyncReconnectProbed{}                               -> False
    ApplyConflictLocalCopy{}                            -> True
    ConflictLocalApplyLoaded{}                          -> True
    RecoverConflictAsNewDocument{}                      -> True
    ConflictRecoveredAsNew{}                            -> True
    DismissSyncConflict{}                               -> True
    ExpandPreviewBlocks{}                               -> True
    TabBecameVisible                                    -> True
    TabBecameHidden                                     -> False
    ServerUserPreferencesLoaded{}                       -> True
    ServerUserPreferencesSaved{}                        -> True
    ServerCursorPositionsLoaded{}                       -> True
    ServerCursorPositionsSaved{}                        -> True
    WorkspaceBootstrapLoaded{}                          -> True
    TriggerSyncPreferencesNow                           -> False
    BootCachedAuthScrubChecked{}                        -> False
    PwaStandaloneDetected{}                             -> False
    PwaRestoreTargetLoaded{}                            -> False
    SwrBootProbeLoaded{}                                -> True
    SwrDocumentRevalidated{}                            -> True
    DocumentLocalBootstrapLoaded{}                      -> True
    PostOpenIdleHydrationFired{}                        -> False
    LogoutProtectedDataChecked{}                        -> False
    BackgroundProtectedDataChecked{}                    -> False
    WikiLinkLookupLoaded{}                              -> True
    CursorPositionTimestamped{}                         -> False
    VisibilityAuthChecked{}                             -> True
    DismissError                                        -> False
    DismissNotice                                       -> False
    NoticeAutoDismissExpired{}                          -> False
    PauseNoticeAutoDismiss                              -> False
    ResumeNoticeAutoDismiss                             -> False
    ToggleStatsPopover                                  -> False
    CloseStatsPopover                                   -> False
    UpdateWritingGoalInput{}                            -> False
    ApplyWritingGoal                                    -> False
    SetWritingGoalPreset{}                              -> False
    ClearWritingGoal                                    -> False
    ShortcutsJsonExported{}                             -> False
    ShortcutsJsonFilePicked{}                           -> False
    TemplateAct sub                                     -> templateActionMayChangeSelectedDocument sub
    TemplatePreviewTimeLoaded{}                         -> False
    TemplatesLoaded{}                                   -> True
    TemplateSaved{}                                     -> True
    TemplateDeleted{}                                   -> True
    TemplateDocReadyToCreate{}                          -> True
    SetIdleAutoSaveInterval{}                           -> False
    IdleAutoSaveTimerFired{}                            -> False
    ShareAct sub                                        -> shareActionMayAffectWorkspace sub
    VersionInfoAct sub                                  -> versionInfoMayAffectWorkspace sub
    ExportModalAct{}                                    -> False
    AccountSettingsAct sub                              -> accountSettingsMayAffectWorkspace sub
    MacroAct{}                                          -> False
    BackupZipAct sub                                    -> backupZipMayAffectWorkspace sub
    RevisionDiffAct sub                                 -> revisionDiffMayAffectWorkspace sub
    DraftCenterMergeAct sub                             -> draftCenterMergeMayAffectWorkspace sub

-- | 指定の 'ClientAction' が 'TamaTsuzura.Client.State.Helpers.buildDocLinkCandidatesForState' の
-- 入力（認証セッション・文書一覧・軽量キャッシュ・クイックスイッチャー・選択中文書・未同期保存キュー）を
-- 変化させ得るか判定する (M67 Phase 3)。
-- 既定は 'False' とし、文書集合または認証状態に影響するアクションのみ 'CmdSyncDocLinkCandidates' 同期を評価する。
mayAffectDocLinkCandidates :: ClientAction -> Bool
mayAffectDocLinkCandidates action = case action of
    Initialize                          -> False
    InitialRouteLoaded{}                -> False
    BrowserPopState{}                   -> False
    ClientPreferencesLoaded{}           -> False
    GuestDisplaySettingsLoaded{}        -> False
    SetSyncDisplaySettings{}            -> False
    ToggleDisplaySettings               -> False
    OpenSettingsModal{}                 -> False
    SwitchSettingsTab{}                 -> False
    CloseSettingsModal                  -> False
    CycleThemeMode                      -> False
    ToggleInspector                     -> False
    OpenInspectorTab{}                  -> False
    CloseInspector                      -> False
    ToggleHeaderMenu                    -> False
    ToggleListBottomMenu                -> False
    ToggleToolbarMenu                   -> False
    CloseOverflowMenus                  -> False
    ToggleDocRowMenu{}                  -> False
    CloseDocRowMenu                     -> False
    ViewportNarrowChanged{}             -> False
    ViewportCompactChanged{}            -> False
    CoarsePointerChanged{}              -> False
    PlatformDetected{}                  -> False
    BrowserLocaleDetected{}             -> False
    SetThemeMode{}                      -> False
    SetUiLocale{}                       -> False
    SetEditorFontSize{}                 -> False
    SetLayoutDensity{}                  -> False
    SetMobileToolbarPosition{}          -> False
    SetShowInvisibles{}                 -> False
    SetEditorFontFamily{}               -> False
    SetEditorLineHeight{}               -> False
    SetEditorContentWidth{}             -> False
    SetShowLineNumbers{}                -> False
    SetLineWrapping{}                   -> False
    SetTypewriterScroll{}               -> False
    ToggleDesktopSidebar                -> False
    SetSplitRatioPercent{}              -> False
    ResetSplitRatio                     -> False
    SetScrollSyncEnabled{}              -> False
    SetPreviewWritingDirection{}        -> False
    SetRememberDocViewMode{}            -> False
    SetMarkdownGfmBreaks{}              -> False
    SetVerticalParagraphIndent{}        -> False
    SetReadingSpeedCpm{}                -> False
    ToggleZenMode                       -> False
    ExitZenMode                         -> False
    FoldAllEditor                       -> False
    UnfoldAllEditor                     -> False
    ToggleOutlinePanel                  -> False
    CloseOutlinePanel                   -> False
    JumpToOutlineHeading{}              -> False
    ToggleMdHelperBar                   -> False
    ToggleExtQuickBar                   -> False
    ToggleListFilters                   -> False
    ApplyMarkdownSnippet{}              -> False
    ToggleInlineFormat{}                -> False
    SetHeadingLevel{}                   -> False
    ToggleListFormat{}                  -> False
    ToggleBlockquote                    -> False
    ToggleTaskDone                      -> False
    InsertMarkdownTable                 -> False
    ApplyTableEdit{}                    -> False
    RenumberOrderedList                 -> False
    InsertLinkSnippet                   -> False
    ToggleShortcutsModal                -> False
    CloseShortcutsModal                 -> False
    ShortcutEditorAct{}                 -> False
    ApplyRubySnippet{}                  -> False
    EditorIndentMore                    -> False
    EditorIndentLess                    -> False
    RefreshAll                          -> False
    HealthChecked{}                     -> False
    AuthSessionChecked{}                -> True
    OfflineAuthProfileLoaded{}          -> True
    AuthSessionRevalidated{}            -> True
    SwitchAuthMode{}                    -> False
    UpdateAuthUsername{}                -> False
    UpdateAuthDisplayName{}             -> False
    UpdateAuthPassword{}                -> False
    UpdateAuthPasswordConfirm{}         -> False
    ToggleAuthPasswordVisibility        -> False
    ToggleAuthPasswordConfirmVisibility -> False
    SubmitAuthForm                      -> False
    AuthSubmitted{}                     -> True
    RequestLogout                       -> False
    LoggedOut{}                         -> True
    DocumentsLoaded{}                   -> True
    LoadMoreDocuments                   -> False
    MoreDocumentsLoaded{}               -> True
    SelectSortOrder{}                   -> False
    TagsLoaded{}                        -> True
    FoldersLoaded{}                     -> True
    RequestStatusFilter{}               -> False
    UpdateListSearchInput{}             -> False
    ListSearchDebounceFired{}           -> False
    SubmitListSearch                    -> False
    SelectFilterTag{}                   -> False
    AddFilterTag{}                      -> False
    RemoveFilterTag{}                   -> False
    SetFilterTagMode{}                  -> False
    ToggleFilterUntagged                -> False
    SelectFilterFormat{}                -> False
    ToggleFilterPinned                  -> False
    SelectFilterFolder{}                -> False
    ToggleFolderTreeExpand{}            -> False
    ToggleIncludeSubfolders{}           -> False
    ClearFilters                        -> False
    ToggleSavedSearchForm               -> False
    UpdateSavedSearchName{}             -> False
    SaveCurrentSearch                   -> False
    ApplySavedSearch{}                  -> False
    DeleteSavedSearch{}                 -> False
    TogglePinDocument{}                 -> False
    DocumentPinToggled{}                -> True
    OfflinePinSourceLoaded{}            -> False
    DuplicateDocument{}                 -> False
    DuplicateSourceLoaded{}             -> False
    DocumentDuplicated{}                -> True
    OfflineDuplicateSourceLoaded{}      -> False
    LocalDocumentDuplicated{}           -> True
    RequestOpenDocument{}               -> False
    RequestOpenSearchResult{}           -> False
    DocumentLoaded{}                    -> True
    SelectedDocumentRefreshed{}         -> True
    RequestCreateDocument               -> False
    RequestCreateDocumentInFolder{}     -> False
    BulkOrganizeAct{}                   -> False
    BulkActionFinished{}                -> True
    FolderMutationFinished{}            -> True
    TagMutationFinished{}               -> True
    DocumentCreated{}                   -> True
    LocalDocumentCreated{}              -> True
    ReturnToList                        -> False
    ConfirmDiscardNavigation            -> False
    ConfirmSaveAndNavigate              -> False
    CancelPendingNavigation             -> False
    UpdateDraftTitle{}                  -> False
    UpdateDraftFormat{}                 -> False
    UpdateDraftFolder{}                 -> False
    SelectDraftFolderSuggestion{}       -> False
    UpdateDraftTags{}                   -> False
    ToggleDraftTagSuggestion{}          -> False
    ToggleMetadataPanel                 -> False
    SetEditorViewMode{}                 -> False
    SaveCurrentDocument                 -> False
    DocumentSaved{}                     -> True
    EditorUndoClicked                   -> False
    EditorRedoClicked                   -> False
    EditorEventReceived{}               -> False
    PendingBodySynced next _            -> mayAffectDocLinkCandidates next
    FlushSplitPreview{}                 -> False
    FlushWritingStats{}                 -> False
    ToggleSearchPanel{}                 -> False
    ToggleReplaceRow                    -> False
    CloseSearchPanel                    -> False
    UpdateSearchQuery{}                 -> False
    UpdateReplaceText{}                 -> False
    ToggleSearchCaseSensitive           -> False
    ToggleSearchWholeWord               -> False
    ToggleSearchRegex                   -> False
    FindNextMatch                       -> False
    FindPrevMatch                       -> False
    ReplaceCurrentMatch                 -> False
    ReplaceAllMatches                   -> False
    SoftDeleteDocument{}                -> False
    ConfirmSoftDeleteDocument{}         -> False
    CancelSoftDeleteDocument            -> False
    DocumentSoftDeleted{}               -> True
    RestoreDocument{}                   -> False
    DocumentRestored{}                  -> True
    RequestPermanentDelete{}            -> False
    CancelPermanentDelete               -> False
    ConfirmPermanentDelete{}            -> False
    DocumentPermanentlyDeleted{}        -> True
    ToggleExtensionsPanel               -> False
    ToggleExtensionEnabled{}            -> False
    UpdateExtensionParam{}              -> False
    TogglePinQuickBarCommand{}          -> False
    MovePinQuickBarCommand{}            -> False
    ResetQuickBarCommands               -> False
    ToggleSaveHookCommand{}             -> False
    OpenExtensionParamPrompt{}          -> False
    UpdateExtensionParamPromptValue{}   -> False
    ConfirmExtensionParamPrompt         -> False
    CancelExtensionParamPrompt          -> False
    ToggleLintPanel                     -> False
    ClearLintDiagnostics                -> False
    JumpToDiagnostic{}                  -> False
    ApplyDiagnosticQuickFix{}           -> False
    ApplyAllDiagnosticQuickFixes        -> False
    RerunLastLintCommand                -> False
    ToggleCommandPalette                -> False
    OpenQuickSwitcher                   -> False
    OpenGoToLinePalette                 -> False
    SetPaletteMode{}                    -> False
    CloseCommandPalette                 -> False
    UpdateCommandPaletteQuery{}         -> False
    QuickSwitcherSearchDebounceFired{}  -> False
    QuickSwitcherDocsLoaded{}           -> True
    JumpToLineNumber{}                  -> False
    PaletteMoveSelection{}              -> False
    PaletteConfirmSelection             -> False
    SelectQuickSwitcherDocument{}       -> False
    ExecutePaletteAppCommand{}          -> False
    ExecutePaletteExtensionCommand{}    -> False
    ExecutePaletteMacroBasic{}          -> False
    ExecutePaletteMacroSlot{}           -> False
    UserExtensionPrefsLoaded{}          -> False
    CachedTemplatesLoaded{}             -> False
    RecentDocIdsLoaded{}                -> False
    MultiImportFinished{}               -> True
    MultiImportFileRead{}               -> False
    MultiImportItemCompleted{}          -> True
    MultiImportOfflineItemSaved{}       -> True
    CancelMultiImport                   -> False
    FileDropped{}                       -> False
    DropImportConfirmed{}               -> False
    RequestRestoreAllTrash              -> False
    CancelBulkTrash                     -> False
    BulkTrashTargetsLoaded{}            -> True
    BulkTrashStepCompleted{}            -> True
    BulkRestoreAllTrashFinished{}       -> True
    RequestEmptyTrash                   -> False
    CancelEmptyTrash                    -> False
    ConfirmEmptyTrash                   -> False
    BulkEmptyTrashFinished{}            -> True
    RunExtensionCommand{}               -> False
    DraftsLoaded{}                      -> False
    DraftStorageEventReceived{}         -> False
    ApplyStaleDraft                     -> False
    DiscardCurrentDraft                 -> False
    RecoverOrphanedDraft{}              -> False
    OrphanDraftRecovered{}              -> True
    DiscardOrphanedDraft{}              -> False
    PrintCurrentDocument                -> False
    CopyPreviewCode{}                   -> False
    PreviewCodeCopied{}                 -> False
    TogglePreviewTaskCheckbox{}         -> False
    OpenInternalDocumentLink{}          -> False
    OpenWikiLinkTitle{}                 -> False
    RefreshDocumentBacklinks            -> False
    BacklinksLoaded{}                   -> True
    RequestImportDocument               -> False
    ImportFilePicked{}                  -> False
    DocumentImported{}                  -> True
    NetworkStatusChanged{}              -> False
    OfflineStoreLoaded{}                -> True
    OfflineSummariesLoaded{}            -> True
    CursorPositionsLoaded{}             -> False
    DocViewModesLoaded{}                -> False
    CachedDocumentLoaded{}              -> True
    OfflineWriteChecked{}               -> False
    PendingSavePersisted{}              -> True
    CachedDocWriteChecked{}             -> False
    TriggerSyncQueue                    -> False
    SyncLockAcquired{}                  -> False
    TabEventReceived{}                  -> False
    TabDocReloaded{}                    -> True
    TabPendingReloaded{}                -> True
    OfflineBodySearchFinished{}         -> False
    StoredDraftProbed{}                 -> False
    SyncConflictPersisted{}             -> False
    OfflineImportCreated{}              -> True
    SyncItemCompleted{}                 -> True
    SyncRetryTimerFired{}               -> False
    SyncReconnectProbed{}               -> False
    ApplyConflictLocalCopy{}            -> False
    ConflictLocalApplyLoaded{}          -> False
    RecoverConflictAsNewDocument{}      -> False
    ConflictRecoveredAsNew{}            -> True
    DismissSyncConflict{}               -> False
    ExpandPreviewBlocks{}               -> False
    TabBecameVisible                    -> False
    TabBecameHidden                     -> False
    ServerUserPreferencesLoaded{}       -> True
    ServerUserPreferencesSaved{}        -> True
    ServerCursorPositionsLoaded{}       -> True
    ServerCursorPositionsSaved{}        -> True
    WorkspaceBootstrapLoaded{}          -> True
    TriggerSyncPreferencesNow           -> False
    BootCachedAuthScrubChecked{}        -> False
    PwaStandaloneDetected{}             -> False
    PwaRestoreTargetLoaded{}            -> False
    SwrBootProbeLoaded{}                -> True
    SwrDocumentRevalidated{}            -> True
    DocumentLocalBootstrapLoaded{}      -> True
    PostOpenIdleHydrationFired{}        -> False
    LogoutProtectedDataChecked{}        -> False
    BackgroundProtectedDataChecked{}    -> False
    WikiLinkLookupLoaded{}              -> True
    CursorPositionTimestamped{}         -> False
    VisibilityAuthChecked{}             -> True
    DismissError                        -> False
    DismissNotice                       -> False
    NoticeAutoDismissExpired{}          -> False
    PauseNoticeAutoDismiss              -> False
    ResumeNoticeAutoDismiss             -> False
    ToggleStatsPopover                  -> False
    CloseStatsPopover                   -> False
    UpdateWritingGoalInput{}            -> False
    ApplyWritingGoal                    -> False
    SetWritingGoalPreset{}              -> False
    ClearWritingGoal                    -> False
    ShortcutsJsonExported{}             -> False
    ShortcutsJsonFilePicked{}           -> False
    TemplateAct{}                       -> False
    TemplatePreviewTimeLoaded{}         -> False
    TemplatesLoaded{}                   -> True
    TemplateSaved{}                     -> True
    TemplateDeleted{}                   -> True
    TemplateDocReadyToCreate{}          -> False
    SetIdleAutoSaveInterval{}           -> False
    IdleAutoSaveTimerFired{}            -> False
    ShareAct sub                        -> shareActionMayAffectWorkspace sub
    VersionInfoAct sub                  -> versionInfoMayAffectWorkspace sub
    ExportModalAct{}                    -> False
    AccountSettingsAct sub              -> accountSettingsMayAffectDocLinkCandidates sub
    MacroAct{}                          -> False
    BackupZipAct sub                    -> backupZipMayAffectDocLinkCandidates sub
    RevisionDiffAct sub                 -> revisionDiffMayAffectDocLinkCandidates sub
    DraftCenterMergeAct sub             -> draftCenterMergeMayAffectDocLinkCandidates sub
