{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Action
    ( ClientAction(..)
    , isAppCommandDisabled
    , isExtensionCommandDisabled
    , isMacroBasicCommandDisabled
    , isMacroSlotCommandDisabled
    , buildPaletteCommands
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
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupRestoreConflictPolicy(..)
    , ZipExportScope(..)
    , ZipImportCandidate(..)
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
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( BackupOrZipPickResult(..)
    , ExportBoutenOption(..)
    , ExportTarget(..)
    , FileDropEvent(..)
    , FilePickResult(..)
    , ZipEntryReadResult(..)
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
    , localizeCommandDescription
    , localizeCommandLabel
    , localizeExtensionName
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
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentViewMode(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , LocalCacheUsage(..)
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
    , macroBasicCommandKey
    , rankQuickCommandCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , ShortcutPlatform(..)
    )
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , HealthStatus(..)
    , SystemVersionInfo(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , RevokeSessionsResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , UserId
    , UserProfile(..)
    )
import           TamaTsuzura.Common.DocLink      (BacklinksResponse)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , isTrashed
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Merge
    ( ConflictChoice(..)
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , UserPreferencesResponse(..)
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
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
    )

import           TamaTsuzura.Client.State
    ( AuthFormMode(..)
    , currentAuthSession
    , currentUserProfile
    , EditorViewMode(..)
    , EditorDraft(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeViewTab(..)
    , MetadataField(..)
    , MetadataChoice(..)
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
    )
import           TamaTsuzura.Client.State.Helpers
    ( hasBlockingModalOpen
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
      -- ^ 端末共通表示設定 (11 項目) のマルチ端末サーバ同期 ON/OFF を切り替える (端末固有設定)
    | ToggleDisplaySettings
      -- ^ 表示設定バー (ダークモード・文字サイズ) の開閉
    | ToggleDisplayAdvancedSettings
      -- ^ 表示設定バー内の詳細執筆設定セクションの開閉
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
      -- ^ 復元対象の JSON / ZIP バックアップファイル選択ダイアログを開く
    | BackupJsonFilePicked !Int !FilePickResult
      -- ^ バックアップ JSON ファイル選択結果 (認証世代, 選択結果、後方互換・テスト用)
    | BackupOrZipFilePicked !Int !BackupOrZipPickResult
      -- ^ バックアップ JSON または ZIP ファイル選択・事前スキャン結果 (認証世代, 結果)
    | ClearBackupRestoreFile
      -- ^ 選択済みのバックアップファイルとプレビューをクリアする
    | SetBackupRestoreConflictPolicy !BackupRestoreConflictPolicy
      -- ^ バックアップ復元時の重複衝突ポリシーを切り替える
    | BackupRestoreExistingPageLoaded !Int !Int ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ 重複スキップ判定用の稼働中文書サマリ一覧取得結果 (オンライン)
    | BackupRestoreExistingOfflineLoaded !Int !Int !(Either Text [CachedDocumentSummary])
      -- ^ 重複スキップ判定用のキャッシュサマリ一覧取得結果 (オフライン)
    | StartBackupRestore
      -- ^ 検証済み JSON / ZIP バックアップからの直列復元インポートを開始する
    | CancelBackupRestore
      -- ^ 進行中のバックアップ復元インポートを中断する
    | BackupRestoreItemCompleted !Int !Int !Int !Int !Int !Int !(Maybe Text) ![BackupDocumentEntry] !(Either ApiClientError Document)
      -- ^ オンライン JSON 復元 1 件完了応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, API結果)
    | BackupRestoreOfflineItemSaved !Int !Int !Int !Int !Int !Int !(Maybe Text) ![BackupDocumentEntry] !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン JSON 復元 1 件永続化応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, 永続化結果)
    | ZipRestoreEntryRead !Int !Int !Int !Int !Int !Int !Int !(Maybe Text) !ZipImportCandidate ![ZipImportCandidate] !ZipEntryReadResult
      -- ^ ZIP 復元 1 件のオンデマンド本文展開結果 (認証世代, 復元世代, JSハンドル, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 対象候補, 残候補, 展開結果)
    | ZipRestoreItemCompleted !Int !Int !Int !Int !Int !Int !Int !(Maybe Text) ![ZipImportCandidate] !(Either ApiClientError Document)
      -- ^ オンライン ZIP 復元 1 件作成完了応答
    | ZipRestoreOfflineItemSaved !Int !Int !Int !Int !Int !Int !Int !(Maybe Text) ![ZipImportCandidate] !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン ZIP 復元 1 件永続化応答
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
    | ToggleImportParseFrontmatter
      -- ^ 通常 @.md@ インポート時の任意 YAML Frontmatter メタデータ復元トグルを切り替える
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
    | ExportCurrentDocument
      -- ^ 現在編集中の文書を Markdown またはプレーンテキストとしてダウンロードする
    | PrintCurrentDocument
      -- ^ 現在の文書を印刷する (Markdown プレビュー／分割表示時は 250 ブロック制限を全展開してから印刷)
    | CopyPreviewCode !Text
      -- ^ Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
    | PreviewCodeCopied !(Either Text ())
      -- ^ プレビューコードブロックのクリップボードコピー結果
    | TogglePreviewTaskCheckbox !Int
      -- ^ プレビュー上のタスクリストチェックボックスをクリックし、元 Markdown の指定 1 始まり行の @[ ]@ / @[x]@ を直接トグルする (M67 Phase 1)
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
    | CopyConvertedRichHtml
      -- ^ 形式変換エクスポートの HTML 出力をリッチテキスト (@text/html@ + プレーンテキスト) としてクリップボードへコピーする (M67 Phase 3)
    | ConvertedRichHtmlCopied !Int !(Either Text ())
      -- ^ リッチテキスト (HTML) のクリップボードコピー完了結果受信 (認証世代番号, 成否, M67 Phase 3)
    | OpenInternalDocumentLink !DocumentId
      -- ^ プレビュー内リンクまたはバックリンク一覧から対象文書へ SPA 遷移する (M67 Phase 3)
    | OpenWikiLinkTitle !Text
      -- ^ プレビュー内の @[[文書タイトル]]@ リンクを開く (一致文書へ遷移、未一致時は通知表示, M67 Phase 3)
    | RefreshDocumentBacklinks
      -- ^ 現在選択中文書のバックリンク一覧を再取得／再算出する (M67 Phase 3)
    | BacklinksLoaded !Int !Int !DocumentId !(Either ApiClientError BacklinksResponse)
      -- ^ @GET /api/documents/{id}/backlinks@ の結果受信 (認証世代, バックリンク世代, 対象文書 ID, 結果, M67 Phase 3)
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
    | SetDiffBeforeSaveNote !Text
      -- ^ 保存前差分確認モーダルのリビジョンメモ入力欄を更新する (M68 Phase 1)
    | SetDiffBeforeSaveLabel !Text
      -- ^ 保存前差分確認モーダルのスナップショットラベル入力欄を更新する (M68 Phase 1)
    | ExpandDiffBeforeSave !Bool
      -- ^ 保存前差分確認モーダルの表示行数上限を拡張する ('True' で全表示)
    | SaveFromDiffBeforeSave
      -- ^ 保存前差分確認モーダルを閉じてそのまま現在のドラフトを保存する
    | ToggleRevisionNamedOnly
      -- ^ 履歴パネルの名前付きスナップショットのみフィルタを切り替える (M68 Phase 1)
    | SetRevisionSearchInput !Text
      -- ^ 履歴パネルのキーワード検索入力欄を更新する (M68 Phase 1)
    | SubmitRevisionSearch
      -- ^ 履歴パネルのキーワード検索を適用して一覧を再取得する (M68 Phase 1)
    | ClearRevisionSearch
      -- ^ 履歴パネルのキーワード検索・フィルタを解除して一覧を再取得する (M68 Phase 1)
    | SetRevisionDetailContextLines !Int
      -- ^ 単一リビジョン詳細 API (@context@) のコンテキスト行数を変更する (M68 Phase 1)
    | SetRevisionDraftDiffContext !DiffBeforeSaveContext
      -- ^ 履歴パネルの編集中ドラフト比較タブのコンテキスト行数を変更する (M68 Phase 1)
    | RefreshRevisionDraftDiff
      -- ^ 履歴パネルの編集中ドラフト比較タブを最新の編集内容から再計算する (M68 Phase 1)
    | StartEditRevisionMeta !RevisionNumber
      -- ^ 選択リビジョンのメモ・スナップショットラベル編集フォームを開く (M68 Phase 1)
    | CancelEditRevisionMeta
      -- ^ リビジョンメモ・スナップショットラベル編集フォームを閉じる (M68 Phase 1)
    | SetEditRevisionNoteInput !Text
      -- ^ リビジョンメモ編集入力欄を更新する (M68 Phase 1)
    | SetEditRevisionLabelInput !Text
      -- ^ スナップショットラベル編集入力欄を更新する (M68 Phase 1)
    | SaveRevisionMeta
      -- ^ 編集中のリビジョンメモ・スナップショットラベルを保存する (M68 Phase 1)
    | RevisionMetaSaved !Int !DocumentId !RevisionNumber !(Either ApiClientError RevisionSummary)
      -- ^ @PUT /api/documents/{id}/revisions/{revision}/metadata@ の結果受信 (M68 Phase 1)
    | ForkFromRevision !RevisionNumber
      -- ^ 選択中の過去リビジョンから別文書を新規作成（フォーク）する (M68 Phase 1)
    | RevisionForked !Int !(Either ApiClientError Document)
      -- ^ 過去版フォーク (@POST /api/documents@) の結果受信 (M68 Phase 1)
    | CopyRevisionBody
      -- ^ 選択中の過去リビジョン本文をクリップボードへコピーする (M68 Phase 1)
    | RevisionBodyCopied !Int !(Either Text ())
      -- ^ 過去リビジョン本文コピーの完了結果受信 (M68 Phase 1)
    | ExportRevisionBody
      -- ^ 選択中の過去リビジョン本文をローカルファイルとしてダウンロードする (M68 Phase 1)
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
    | RefreshStorageUsage
      -- ^ アカウント設定モーダルのストレージ使用量・ローカルキャッシュ使用量を再取得する (M71 Phase 1)
    | StorageUsageLoaded !Int !UTCTime !(Either ApiClientError StorageUsageResponse)
      -- ^ @GET /api/auth/storage-usage@ の応答受信 (認証世代, 取得時刻 UTC, 結果)
    | LocalCacheUsageLoaded !Int !(Either Text LocalCacheUsage)
      -- ^ IndexedDB ローカルキャッシュ使用量集計の応答受信 (認証世代, 結果)
    | RequestClearLocalCache
      -- ^ IndexedDB ローカルキャッシュ手動クリアの二段階確認を開く
    | CancelClearLocalCache
      -- ^ IndexedDB ローカルキャッシュ手動クリアの二段階確認を閉じる
    | ConfirmClearLocalCache
      -- ^ IndexedDB ローカル文書キャッシュのみを安全クリアする (未保存ドラフト・未同期キュー・競合退避は保護)
    | LocalCacheCleared !Int !(Either Text ())
      -- ^ IndexedDB ローカル文書キャッシュクリアの完了結果 (認証世代, 結果)
    | SelectTrashRetentionDays !(Maybe Int)
      -- ^ ゴミ箱自動期限削除の保持日数プリセット選択変更 ('Nothing' は無効)
    | SubmitTrashRetention
      -- ^ @PUT /api/auth/trash-retention@ の送信
    | TrashRetentionSaved !Int !UTCTime !(Either ApiClientError StorageUsageResponse)
      -- ^ @PUT /api/auth/trash-retention@ の応答受信 (認証世代, 保存完了時刻 UTC, 最新使用量サマリ)
    | RefreshActiveSessions
      -- ^ アクティブセッション一覧 (@GET /api/auth/sessions@) を再取得する (M71 Phase 2)
    | ActiveSessionsLoaded !Int !Int !(Either ApiClientError ActiveSessionListResponse)
      -- ^ @GET /api/auth/sessions@ の応答受信 (認証世代, セッション取得世代, 結果)
    | RevokeActiveSession !SessionId
      -- ^ 指定した非現在セッションを個別失効 (@DELETE /api/auth/sessions/{sessionId}@) する
    | ActiveSessionRevoked !Int !SessionId !(Either ApiClientError ())
      -- ^ @DELETE /api/auth/sessions/{sessionId}@ の応答受信 (認証世代, 対象セッション ID, 結果)
    | RequestRevokeOtherSessions
      -- ^ 「現在の端末以外をすべてサインアウト」の二段階確認ステップを開く
    | CancelRevokeOtherSessions
      -- ^ 「現在の端末以外をすべてサインアウト」の確認ステップを閉じる
    | ConfirmRevokeOtherSessions
      -- ^ @POST /api/auth/sessions/revoke-others@ を実行する
    | OtherSessionsRevoked !Int !(Either ApiClientError RevokeSessionsResponse)
      -- ^ @POST /api/auth/sessions/revoke-others@ の応答受信 (認証世代, 結果)
    | InputDeleteAccountPassword !Text
      -- ^ セルフサービスアカウント削除用の現在パスワード入力変更
    | ToggleDeleteAccountPasswordVisibility
      -- ^ セルフサービスアカウント削除用パスワードの表示/非表示切替
    | RequestDeleteAccount
      -- ^ セルフサービスアカウント削除の最終確認ステップを開く (パスワード入力検証後)
    | CancelDeleteAccount
      -- ^ セルフサービスアカウント削除の確認ステップを閉じる
    | ConfirmDeleteAccount
      -- ^ @DELETE /api/auth/account@ を確定実行する
    | AccountDeleted !Int !(Either ApiClientError ())
      -- ^ @DELETE /api/auth/account@ の応答受信 (認証世代, 結果)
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
      -- ^ 指定マクロスロットを削除する (確定実行)
    | RequestDeleteMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットの 2 段階削除確認を表示する (M69 Phase 3)
    | CancelDeleteMacroSlot
      -- ^ マクロスロット削除確認をキャンセルする (M69 Phase 3)
    | DuplicateMacroSlotAct !MacroSlotId
      -- ^ 指定マクロスロットを別名複製する (M69 Phase 3)
    | DeleteMacroStepAct !MacroSlotId !Int
      -- ^ 指定マクロスロットの指定 0 始まりステップを削除する (M69 Phase 3)
    | MoveMacroStepAct !MacroSlotId !Int !Int
      -- ^ 指定マクロスロットの指定ステップを上下移動する (slotId, index, delta) (M69 Phase 3)
    | CancelMacroReplay
      -- ^ 進行中のマクロ再生を明示中断する (M69 Phase 3)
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
    | OpenDraftCenter
      -- ^ 全フォルダ横断ドラフトセンターモーダルを開く
    | CloseDraftCenter
      -- ^ ドラフトセンターモーダルを閉じる
    | DraftCenterOpenDocument !DocumentId
      -- ^ ドラフトセンターから対象文書を開く（未保存変更ガード付き）
    | DraftCenterDiscardDraft !DocumentId
      -- ^ ドラフトセンターから指定文書の未保存ローカルドラフトを破棄する
    | DraftCenterRequestDiscardAllDrafts
      -- ^ ドラフトセンターの未保存ドラフト全件破棄の 2 段階確認を開始する
    | DraftCenterCancelDiscardAllDrafts
      -- ^ ドラフトセンターの未保存ドラフト全件破棄確認をキャンセルする
    | DraftCenterConfirmDiscardAllDrafts
      -- ^ ドラフトセンターの未保存ローカルドラフトを全件破棄する
    | DraftCenterSyncNow
      -- ^ ドラフトセンターから未同期保存キューの一括同期を開始する
    | DraftCenterOpenMerge !DocumentId
      -- ^ ドラフトセンターから対象競合の 3-way マージモーダルを開く
    | DraftCenterRecoverOrphan !DocumentId
      -- ^ ドラフトセンターから孤立ドラフトを別文書として復元する
    | DraftCenterDiscardOrphan !DocumentId
      -- ^ ドラフトセンターから孤立ドラフトを破棄する
    | DraftCenterRecoverConflictAsNew !DocumentId
      -- ^ ドラフトセンターから競合退避変更を別文書として保存する
    | DraftCenterDiscardConflict !DocumentId
      -- ^ ドラフトセンターから競合退避を破棄する
    | SetMergeViewTab !MergeViewTab
      -- ^ 3-way マージモーダルの表示タブ（解決 / 結果プレビュー）を切り替える
    | SetMergeCompareBaseline !MergeCompareBaseline
      -- ^ 3-way マージ競合カードの比較基準（ローカル vs サーバ / Base から対比）を切り替える
    | SetMergePreviewBaseline !MergePreviewBaseline
      -- ^ 3-way マージ結果プレビューの差分比較基準（サーバ最新版 / Base）を切り替える
    | ExpandMergePreviewDiff !Bool
      -- ^ 3-way マージ結果プレビュー差分の表示行数上限を拡張する ('True' で全表示)
    | FocusMergeConflict !Int
      -- ^ 3-way マージ内の指定競合ブロックをキーボード操作対象としてアクティブ化する
    | JumpToMergeConflictStep !Int
      -- ^ 3-way マージ内で次 (+1) または前 (-1) の競合ブロックへ移動しスクロールする
    | InsertConflictCustomTemplate !Int !ConflictChoice
      -- ^ 3-way マージのカスタム手動編集欄へ指定候補（ローカル / サーバ / 両方 / Base）を貼り付ける
    | SaveMergedAsNewDocument
      -- ^ 解決済み 3-way マージ結果を別名の新規文書として保存 (@POST /api/documents@) する
    | MergedSavedAsNew !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ結果の別文書保存 (@POST /api/documents@) 応答 (認証世代, 元競合文書 ID, 結果)
    | SetIdleAutoSaveInterval !IdleAutoSaveInterval
      -- ^ オプトインのアイドル自動保存間隔を設定する（端末ローカル永続化・既定オフ）
    | IdleAutoSaveTimerFired !Int !Int !DocumentId
      -- ^ アイドル自動保存タイマー満了通知 (認証世代, アイドルタイマー世代, 対象文書 ID)
    | ToggleBackupIncludeTrashed
      -- ^ JSON バックアップ出力オプション: ゴミ箱の文書も含める
    | ToggleBackupIncludeRevisions
      -- ^ JSON バックアップ出力オプション: リビジョン履歴も含める（オンライン専用）
    | BulkExportDocRevisionsLoaded !Int !Int !Int !Int !Int !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionSummary] !(Either ApiClientError RevisionListResponse)
      -- ^ 完全 JSON バックアップ用の単一文書リビジョン一覧ページ取得結果
    | BulkExportDocRevisionDetailLoaded !Int !Int !Int !Int !Int !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionDetail] ![RevisionNumber] !(Either ApiClientError RevisionDetail)
      -- ^ 完全 JSON バックアップ用の単一リビジョン詳細取得結果
    | ShareAct !ShareAction
      -- ^ 読み取り専用公開リンク共有モーダル・公開閲覧ビューの操作 (M71 Phase 3)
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
                || state.bulkOrganize.isMutating
        isCreatingOrImporting :: Bool
        isCreatingOrImporting =
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || state.bulkOrganize.isMutating
                || state.isBulkTrashMutating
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
            AppCmdOpenTemplateModal     -> not isAuthed || state.isLoggingOut || (hasBlockingModalOpen state && not state.templateModal.tplModalOpen)
            AppCmdSaveDocument          -> not hasDoc || readOnly || isBusy
            AppCmdOpenDiffBeforeSave    -> not hasDoc || readOnly || isBusy || (hasBlockingModalOpen state && not state.diffBeforeSave.diffModalOpen)
            AppCmdTogglePinDocument     -> not hasDoc || readOnly || isBusy || isPinningSelected || state.isBulkTrashMutating || isSyncingSelected
            AppCmdDuplicateDocument     -> not hasDoc || readOnly || isBusy || isCreatingOrImporting || state.isBulkTrashMutating
            AppCmdMoveToTrash           -> not hasDoc || readOnly || isBusy || (isOffline && not isLocalDoc)
            AppCmdExportOriginal        -> not hasDoc
            AppCmdOpenExportModal       -> not hasDoc
            AppCmdImportDocument        -> not isAuthed || isCreatingOrImporting
            AppCmdOpenBackupZipModal    -> not isAuthed || state.isLoggingOut || isCreatingOrImporting || (hasBlockingModalOpen state && not state.backupZip.backupModalOpen)
            AppCmdOpenDraftCenter       -> not isAuthed || state.isLoggingOut || (hasBlockingModalOpen state && not state.draftCenterOpen)
            AppCmdPrintDocument         -> not hasDoc
            AppCmdToggleSearch          -> not hasDoc || sidePanelOpen
            AppCmdToggleReplace         -> not hasDoc || readOnly || state.editorViewMode == ModePreview || sidePanelOpen
            AppCmdGoToLine              -> not hasDoc || sidePanelOpen
            AppCmdToggleMetadata        -> not hasDoc
            AppCmdToggleHistory         -> not hasDoc || isOffline || isLocalDoc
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
            AppCmdSyncNow               -> not isAuthed || isJust state.savingDocument || isJust state.syncingDocId
            AppCmdOpenShortcutsHelp     -> not isAuthed
            AppCmdOpenAccountSettings   -> not isAuthed || state.isLoggingOut || state.versionInfo.isRebuildingCache
            AppCmdOpenDocumentShare     -> not hasDoc || readOnly || isOffline || isLocalDoc || isBusy || (hasBlockingModalOpen state && not state.shareModal.shareModalOpen)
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

        templateEntries :: [QuickCommandCandidate ClientAction]
        templateEntries =
            let isTemplateCreateDisabled :: Bool
                isTemplateCreateDisabled =
                    isNothing (currentUserProfile state)
                        || state.isCreatingDocument
                        || state.isImportingDocument
                        || isJust state.duplicatingDocId
                        || state.bulkOrganize.isMutating
                        || state.isBulkTrashMutating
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
            effectiveCmdQuery = case resolveEffectivePaletteInput state.paletteMode state.commandPaletteQuery of
                PaletteInputCommands q -> q
                _                      -> state.commandPaletteQuery
        in  rankQuickCommandCandidates
                effectiveCmdQuery
                state.recentCmdKeys
                (appEntries <> templateEntries <> extEntries <> macroBasicEntries <> macroSlotEntries)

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
    EditorEventReceived EvtMacroPlaySlotShortcut{} -> True
    EditorEventReceived EvtBuiltinShortcut{}      -> True
    SetEditorViewMode ModePreview        -> True
    SetEditorViewMode ModeSplit          -> True
    ExportCurrentDocument                -> True
    PrintCurrentDocument                 -> True
    OpenExportModal                      -> True
    OpenDiffBeforeSaveModal              -> True
    SaveFromDiffBeforeSave               -> True
    SetRevisionDetailTab RevTabDraftDiff -> True
    SetRevisionDraftDiffContext{}        -> True
    RefreshRevisionDraftDiff             -> True
    ExecuteConvertedExport               -> True
    CopyConvertedExport                  -> True
    CopyConvertedRichHtml                -> True
    OpenInternalDocumentLink{}           -> True
    OpenWikiLinkTitle{}                  -> True
    RunExtensionCommand{}                -> True
    ConfirmExtensionParamPrompt          -> True
    ApplyDiagnosticQuickFix{}            -> True
    ApplyAllDiagnosticQuickFixes         -> True
    JumpToDiagnostic{}                   -> True
    RerunLastLintCommand                 -> True
    TogglePreviewTaskCheckbox{}          -> True
    UpdateDraftFormat{}                  -> True
    ConfirmSaveAndNavigate               -> True
    RequestOpenDocument{}                -> True
    RequestOpenSearchResult{}            -> True
    RequestCreateDocument                -> True
    RequestCreateDocumentInFolder{}      -> True
    TemplateAct TplActFillFromCurrentDoc -> True
    TemplateAct TplActRequestCreateDoc{} -> True
    DuplicateDocument{}                  -> True
    ForkFromRevision{}                   -> True
    OpenDraftCenter                      -> True
    DraftCenterOpenDocument{}            -> True
    DraftCenterDiscardDraft{}            -> True
    DraftCenterConfirmDiscardAllDrafts   -> True
    DraftCenterRecoverOrphan{}           -> True
    DraftCenterRecoverConflictAsNew{}    -> True
    SaveMergedAsNewDocument              -> True
    IdleAutoSaveTimerFired{}             -> True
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
    EditorEventReceived EvtPreviewFindStep{}           -> False
    EditorEventReceived EvtSaveShortcut                -> True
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
    EditorEventReceived EvtMacroPlaySlotShortcut{}      -> False
    EditorEventReceived EvtHardwareKeyboardDetected     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    FlushSplitPreview{}                   -> False
    FlushWritingStats{}                   -> False
    SyncRetryTimerFired{}                 -> False
    SyncReconnectProbed{}                 -> False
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
    ToggleListBottomMenu                  -> False
    ToggleToolbarMenu                     -> False
    CloseOverflowMenus                    -> False
    ToggleDocRowMenu{}                    -> False
    CloseDocRowMenu                       -> False
    CoarsePointerChanged{}                -> False
    PlatformDetected{}                    -> False
    BrowserLocaleDetected{}               -> False
    SetThemeMode{}                        -> False
    SetUiLocale{}                         -> False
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
    SetRememberDocViewMode{}              -> False
    SetMarkdownGfmBreaks{}                -> False
    SetVerticalParagraphIndent{}          -> False
    SetReadingSpeedCpm{}                  -> False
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
    TogglePinQuickBarCommand{}            -> False
    MovePinQuickBarCommand{}              -> False
    ResetQuickBarCommands                 -> False
    ToggleSaveHookCommand{}               -> False
    OpenExtensionParamPrompt{}            -> False
    UpdateExtensionParamPromptValue{}     -> False
    CancelExtensionParamPrompt            -> False
    ToggleLintPanel                       -> False
    ClearLintDiagnostics                  -> False
    JumpToDiagnostic{}                    -> False
    RerunLastLintCommand                  -> False
    ToggleCommandPalette                  -> False
    OpenQuickSwitcher                     -> False
    OpenGoToLinePalette                   -> False
    SetPaletteMode{}                      -> False
    CloseCommandPalette                   -> False
    UpdateCommandPaletteQuery{}           -> False
    QuickSwitcherSearchDebounceFired{}    -> False
    QuickSwitcherDocsLoaded{}             -> False
    JumpToLineNumber{}                    -> False
    PaletteMoveSelection{}                -> False
    ToggleShortcutsModal                  -> False
    CloseShortcutsModal                   -> False
    ShortcutEditorAct{}                   -> False
    ToggleInlineFormat{}                  -> False
    SetHeadingLevel{}                     -> False
    ToggleListFormat{}                    -> False
    ToggleBlockquote                      -> False
    ToggleTaskDone                        -> False
    InsertMarkdownTable                   -> False
    ApplyTableEdit{}                      -> False
    RenumberOrderedList                   -> False
    InsertLinkSnippet                     -> False
    CopyPreviewCode{}                     -> False
    PreviewCodeCopied{}                   -> False
    TogglePreviewTaskCheckbox{}           -> True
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
    CopyConvertedRichHtml                 -> False
    ConvertedRichHtmlCopied{}             -> False
    RefreshDocumentBacklinks              -> False
    BacklinksLoaded{}                     -> False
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
    BackupOrZipFilePicked{}               -> False
    ClearBackupRestoreFile                -> False
    SetBackupRestoreConflictPolicy{}      -> False
    BackupRestoreExistingPageLoaded{}     -> False
    BackupRestoreExistingOfflineLoaded{}  -> False
    StartBackupRestore                    -> False
    CancelBackupRestore                   -> False
    BackupRestoreItemCompleted{}          -> False
    BackupRestoreOfflineItemSaved{}       -> False
    ZipRestoreEntryRead{}                 -> False
    ZipRestoreItemCompleted{}             -> False
    ZipRestoreOfflineItemSaved{}          -> False
    ToggleImportParseFrontmatter          -> False
    FileDropped{}                         -> False
    DropImportConfirmed{}                 -> False
    TemplateAct{}                         -> False
    TemplatePreviewTimeLoaded{}           -> False
    TemplatesLoaded{}                     -> False
    TemplateSaved{}                       -> False
    TemplateDeleted{}                     -> False
    ShareAct{}                            -> False
    ToggleMergeCleanRegion{}              -> False
    JumpToNextUnresolvedConflict          -> False
    ExpandPreviewBlocks{}                 -> False
    PrintCurrentDocument                  -> False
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
    ToggleSavedSearchForm                 -> False
    UpdateSavedSearchName{}               -> False
    SaveCurrentSearch                     -> False
    ApplySavedSearch{}                    -> False
    DeleteSavedSearch{}                   -> False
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
    SetDiffBeforeSaveNote{}               -> False
    SetDiffBeforeSaveLabel{}              -> False
    ExpandDiffBeforeSave{}                -> False
    ToggleRevisionNamedOnly               -> False
    SetRevisionSearchInput{}              -> False
    SubmitRevisionSearch                  -> False
    ClearRevisionSearch                   -> False
    SetRevisionDetailContextLines{}       -> False
    SetRevisionDraftDiffContext{}         -> False
    RefreshRevisionDraftDiff              -> False
    StartEditRevisionMeta{}               -> False
    CancelEditRevisionMeta                -> False
    SetEditRevisionNoteInput{}            -> False
    SetEditRevisionLabelInput{}           -> False
    SaveRevisionMeta                      -> False
    RevisionMetaSaved{}                   -> False
    ForkFromRevision{}                    -> False
    OpenDraftCenter                       -> False
    CloseDraftCenter                      -> False
    DraftCenterRequestDiscardAllDrafts    -> False
    DraftCenterCancelDiscardAllDrafts     -> False
    DraftCenterSyncNow                    -> False
    DraftCenterOpenMerge{}                -> False
    DraftCenterDiscardOrphan{}            -> False
    DraftCenterDiscardConflict{}          -> False
    SetMergeViewTab{}                     -> False
    SetMergeCompareBaseline{}             -> False
    SetMergePreviewBaseline{}             -> False
    ExpandMergePreviewDiff{}              -> False
    FocusMergeConflict{}                  -> False
    JumpToMergeConflictStep{}             -> False
    InsertConflictCustomTemplate{}        -> False
    SaveMergedAsNewDocument               -> False
    SetIdleAutoSaveInterval{}             -> False
    IdleAutoSaveTimerFired{}              -> True
    ToggleBackupIncludeTrashed            -> False
    ToggleBackupIncludeRevisions          -> False
    BulkExportDocRevisionsLoaded{}        -> False
    BulkExportDocRevisionDetailLoaded{}   -> False
    CopyRevisionBody                      -> False
    RevisionBodyCopied{}                  -> False
    ExportRevisionBody                    -> False
    RequestDeleteMacroSlot{}              -> False
    CancelDeleteMacroSlot                 -> False
    DuplicateMacroSlotAct{}               -> False
    DeleteMacroStepAct{}                  -> False
    MoveMacroStepAct{}                    -> False
    CancelMacroReplay                     -> False
    BulkOrganizeAct{}                     -> False
    RefreshActiveSessions                 -> False
    RevokeActiveSession{}                 -> False
    RequestRevokeOtherSessions            -> False
    CancelRevokeOtherSessions             -> False
    ConfirmRevokeOtherSessions            -> False
    InputDeleteAccountPassword{}          -> False
    ToggleDeleteAccountPasswordVisibility -> False
    RequestDeleteAccount                  -> False
    CancelDeleteAccount                   -> False
    ConfirmDeleteAccount                  -> False
    _                                     -> True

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
    SetRememberDocViewMode{}                       -> False
    SetMarkdownGfmBreaks{}                         -> False
    SetVerticalParagraphIndent{}                   -> False
    DocViewModesLoaded{}                           -> False
    ToggleDisplayAdvancedSettings                  -> False
    ToggleHeaderMenu                               -> False
    ToggleListBottomMenu                           -> False
    ToggleToolbarMenu                              -> False
    CloseOverflowMenus                             -> False
    ToggleDocRowMenu{}                             -> False
    CloseDocRowMenu                                -> False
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
    OpenGoToLinePalette                            -> False
    SetPaletteMode{}                               -> False
    CloseCommandPalette                            -> False
    UpdateCommandPaletteQuery{}                    -> False
    QuickSwitcherSearchDebounceFired{}             -> False
    QuickSwitcherDocsLoaded{}                      -> False
    JumpToLineNumber{}                             -> False
    PaletteMoveSelection{}                         -> False
    EditorEventReceived EvtSplitRatioChanged{}     -> False
    DismissError                                   -> False
    DismissNotice                                  -> False
    NoticeAutoDismissExpired{}                     -> False
    PauseNoticeAutoDismiss                         -> False
    ResumeNoticeAutoDismiss                        -> False
    CopyPreviewCode{}                              -> False
    SyncRetryTimerFired{}                          -> False
    SyncReconnectProbed{}                          -> False
    PreviewCodeCopied{}                            -> False
    TogglePreviewTaskCheckbox{}                    -> True
    OpenExportModal                                -> False
    CloseExportModal                               -> False
    PrintCurrentDocument                           -> False
    SetExportTarget{}                              -> False
    SetExportBoutenOption{}                        -> False
    SetExportHtmlBoutenStyle{}                     -> False
    SetExportHtmlWritingDirection{}                -> False
    ToggleExportStripMarkdown                      -> False
    ExecuteConvertedExport                         -> False
    CopyConvertedExport                            -> False
    ConvertedExportCopied{}                        -> False
    CopyConvertedRichHtml                          -> False
    ConvertedRichHtmlCopied{}                      -> False
    RefreshDocumentBacklinks                       -> False
    BacklinksLoaded{}                              -> False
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
    BackupOrZipFilePicked{}                        -> False
    ClearBackupRestoreFile                         -> False
    SetBackupRestoreConflictPolicy{}               -> False
    BackupRestoreExistingPageLoaded{}              -> False
    BackupRestoreExistingOfflineLoaded{}           -> False
    StartBackupRestore                             -> False
    CancelBackupRestore                            -> False
    BackupRestoreItemCompleted{}                   -> False
    BackupRestoreOfflineItemSaved{}                -> False
    ZipRestoreEntryRead{}                          -> False
    ZipRestoreItemCompleted{}                      -> False
    ZipRestoreOfflineItemSaved{}                   -> False
    ToggleImportParseFrontmatter                   -> False
    FileDropped{}                                  -> False
    DropImportConfirmed{}                          -> False
    SetDiffDisplayMode{}                           -> False
    SetCompareContextLines{}                       -> False
    OpenDiffBeforeSaveModal                        -> False
    CloseDiffBeforeSaveModal                       -> False
    SetDiffBeforeSaveContext{}                     -> False
    SetDiffBeforeSaveNote{}                        -> False
    SetDiffBeforeSaveLabel{}                       -> False
    ExpandDiffBeforeSave{}                         -> False
    ToggleRevisionNamedOnly                        -> False
    SetRevisionSearchInput{}                       -> False
    SubmitRevisionSearch                           -> False
    ClearRevisionSearch                            -> False
    SetRevisionDetailContextLines{}                -> False
    SetRevisionDraftDiffContext{}                  -> False
    RefreshRevisionDraftDiff                       -> False
    StartEditRevisionMeta{}                        -> False
    CancelEditRevisionMeta                         -> False
    SetEditRevisionNoteInput{}                     -> False
    SetEditRevisionLabelInput{}                    -> False
    SaveRevisionMeta                               -> False
    RevisionMetaSaved{}                            -> False
    ForkFromRevision{}                             -> False
    CopyRevisionBody                               -> False
    RevisionBodyCopied{}                           -> False
    ExportRevisionBody                             -> False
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
    FlushWritingStats{}                            -> False
    RequestDeleteMacroSlot{}                       -> False
    CancelDeleteMacroSlot                          -> False
    DuplicateMacroSlotAct{}                        -> False
    DeleteMacroStepAct{}                           -> False
    MoveMacroStepAct{}                             -> False
    CancelMacroReplay                              -> False
    EditorEventReceived EvtHardwareKeyboardDetected -> False
    BulkOrganizeAct{}                              -> False
    TemplateAct{}                                  -> False
    TemplatePreviewTimeLoaded{}                    -> False
    TemplatesLoaded{}                              -> False
    TemplateSaved{}                                -> False
    TemplateDeleted{}                              -> False
    ShareAct{}                                     -> False
    OpenDraftCenter                                -> False
    CloseDraftCenter                               -> False
    DraftCenterRequestDiscardAllDrafts             -> False
    DraftCenterCancelDiscardAllDrafts              -> False
    DraftCenterSyncNow                             -> False
    DraftCenterOpenMerge{}                         -> False
    DraftCenterDiscardOrphan{}                     -> False
    DraftCenterDiscardConflict{}                   -> False
    SetMergeViewTab{}                              -> False
    SetMergeCompareBaseline{}                      -> False
    SetMergePreviewBaseline{}                      -> False
    ExpandMergePreviewDiff{}                       -> False
    FocusMergeConflict{}                           -> False
    JumpToMergeConflictStep{}                      -> False
    InsertConflictCustomTemplate{}                 -> False
    SaveMergedAsNewDocument                        -> False
    ToggleSaveHookCommand{}                        -> False
    OpenExtensionParamPrompt{}                     -> False
    UpdateExtensionParamPromptValue{}              -> False
    CancelExtensionParamPrompt                     -> False
    ToggleLintPanel                                -> False
    ClearLintDiagnostics                           -> False
    JumpToDiagnostic{}                             -> False
    RerunLastLintCommand                           -> False
    SetIdleAutoSaveInterval{}                      -> False
    IdleAutoSaveTimerFired{}                       -> True
    ToggleBackupIncludeTrashed                     -> False
    ToggleBackupIncludeRevisions                   -> False
    BulkExportDocRevisionsLoaded{}                 -> False
    BulkExportDocRevisionDetailLoaded{}            -> False
    RefreshActiveSessions                          -> False
    RevokeActiveSession{}                          -> False
    RequestRevokeOtherSessions                     -> False
    CancelRevokeOtherSessions                      -> False
    ConfirmRevokeOtherSessions                     -> False
    InputDeleteAccountPassword{}                   -> False
    ToggleDeleteAccountPasswordVisibility          -> False
    RequestDeleteAccount                           -> False
    CancelDeleteAccount                            -> False
    ConfirmDeleteAccount                           -> False
    _                                              -> True

-- | アクション発火時にヘッダー／ツールバー／サイドバー文書行のオーバーフローメニューを自動で閉じるべきか判定する。
shouldCloseOverflowMenus :: ClientAction -> Bool
shouldCloseOverflowMenus action = case action of
    ToggleSearchPanel{}                       -> True
    ToggleRevisionHistory                     -> True
    ToggleExtensionsPanel                     -> True
    ToggleCommandPalette                      -> True
    OpenQuickSwitcher                         -> True
    OpenGoToLinePalette                       -> True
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
    EditorEventReceived EvtBuiltinShortcut{}        -> True
    ExportCurrentDocument    -> True
    PrintCurrentDocument     -> True
    OpenExportModal          -> True
    OpenBackupZipModal       -> True
    OpenDraftCenter          -> True
    OpenDiffBeforeSaveModal  -> True
    ForkFromRevision{}       -> True
    SoftDeleteDocument{}     -> True
    TogglePinDocument{}      -> True
    DuplicateDocument{}      -> True
    RequestPermanentDelete{} -> True
    RefreshAll             -> True
    RequestImportDocument  -> True
    FileDropped{}          -> True
    RequestLogout          -> True
    RequestCreateDocument  -> True
    RequestCreateDocumentInFolder{} -> True
    TemplateAct TplActOpenModal     -> True
    TemplateAct TplActRequestCreateDoc{} -> True
    BulkOrganizeAct{}      -> True
    RequestOpenDocument{}  -> True
    RequestOpenSearchResult{} -> True
    OpenInternalDocumentLink{} -> True
    OpenWikiLinkTitle{}    -> True
    ReturnToList           -> True
    SaveCurrentDocument    -> True
    EditorUndoClicked      -> True
    EditorRedoClicked      -> True
    ApplyMarkdownSnippet{} -> True
    ToggleInlineFormat{}   -> True
    SetHeadingLevel{}      -> True
    ToggleListFormat{}     -> True
    ToggleBlockquote       -> True
    ToggleTaskDone         -> True
    InsertMarkdownTable    -> True
    ApplyTableEdit{}       -> True
    RenumberOrderedList    -> True
    InsertLinkSnippet      -> True
    ApplyRubySnippet{}     -> True
    RequestStatusFilter{}  -> True
    SelectFilterFolder{}   -> True
    SelectFilterTag{}      -> True
    AddFilterTag{}         -> True
    RemoveFilterTag{}      -> True
    SetFilterTagMode{}     -> True
    ToggleFilterUntagged   -> True
    SelectFilterFormat{}   -> True
    ToggleFilterPinned     -> True
    SelectSortOrder{}      -> True
    SubmitListSearch       -> True
    ClearFilters           -> True
    ApplySavedSearch{}     -> True
    ToggleListFilters      -> True
    RequestBulkExport      -> True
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
    EditorEventReceived EvtMacroPlaySlotShortcut{}      -> False
    EditorEventReceived EvtHardwareKeyboardDetected     -> False
    EditorEventReceived EvtMacroRecordingStateChanged{} -> False
    EditorEventReceived EvtMacroRecorded{}              -> False
    EditorEventReceived EvtMacroReplayNeedExtension{}   -> False
    EditorEventReceived EvtMacroReplayFinished{}        -> False
    FlushSplitPreview{}                       -> False
    FlushWritingStats{}                       -> False
    SyncRetryTimerFired{}                     -> False
    SyncReconnectProbed{}                     -> False
    UpdateDraftTitle{}                        -> False
    UpdateDraftFormat{}                       -> False
    UpdateDraftFolder{}                       -> False
    SelectDraftFolderSuggestion{}             -> False
    UpdateDraftTags{}                         -> False
    ToggleDraftTagSuggestion{}                -> False
    UpdateListSearchInput{}                   -> False
    ListSearchDebounceFired{}                 -> False
    SelectFilterTag{}                         -> False
    AddFilterTag{}                            -> False
    RemoveFilterTag{}                         -> False
    SetFilterTagMode{}                        -> False
    ToggleFilterUntagged                      -> False
    SelectFilterFormat{}                      -> False
    ToggleFilterPinned                        -> False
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
    ToggleListBottomMenu                      -> False
    ToggleToolbarMenu                         -> False
    CloseOverflowMenus                        -> False
    ToggleDocRowMenu{}                        -> False
    CloseDocRowMenu                           -> False
    ViewportNarrowChanged{}                   -> False
    ViewportCompactChanged{}                  -> False
    CoarsePointerChanged{}                    -> False
    PlatformDetected{}                        -> False
    BrowserLocaleDetected{}                   -> False
    SetThemeMode{}                            -> False
    SetUiLocale{}                             -> False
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
    SetRememberDocViewMode{}                  -> False
    SetMarkdownGfmBreaks{}                    -> False
    SetVerticalParagraphIndent{}              -> False
    SetReadingSpeedCpm{}                      -> False
    SetIdleAutoSaveInterval{}                 -> False
    IdleAutoSaveTimerFired{}                  -> False
    OpenDraftCenter                           -> False
    CloseDraftCenter                          -> False
    DraftCenterDiscardDraft{}                 -> False
    DraftCenterRequestDiscardAllDrafts        -> False
    DraftCenterCancelDiscardAllDrafts         -> False
    DraftCenterConfirmDiscardAllDrafts        -> False
    DraftCenterSyncNow                        -> False
    DraftCenterOpenMerge{}                    -> False
    DraftCenterDiscardOrphan{}                -> False
    DraftCenterDiscardConflict{}              -> False
    SetMergeViewTab{}                         -> False
    SetMergeCompareBaseline{}                 -> False
    SetMergePreviewBaseline{}                 -> False
    ExpandMergePreviewDiff{}                  -> False
    FocusMergeConflict{}                      -> False
    JumpToMergeConflictStep{}                 -> False
    InsertConflictCustomTemplate{}            -> False
    SaveMergedAsNewDocument                   -> False
    ToggleBackupIncludeTrashed                -> False
    ToggleBackupIncludeRevisions              -> False
    BulkExportDocRevisionsLoaded{}            -> False
    BulkExportDocRevisionDetailLoaded{}       -> False
    DocViewModesLoaded{}                      -> False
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
    TogglePinQuickBarCommand{}                -> False
    MovePinQuickBarCommand{}                  -> False
    ResetQuickBarCommands                     -> False
    ToggleSaveHookCommand{}                   -> False
    OpenExtensionParamPrompt{}                -> False
    UpdateExtensionParamPromptValue{}         -> False
    ConfirmExtensionParamPrompt               -> False
    CancelExtensionParamPrompt                -> False
    ToggleLintPanel                           -> False
    ClearLintDiagnostics                      -> False
    JumpToDiagnostic{}                        -> False
    ApplyDiagnosticQuickFix{}                 -> False
    ApplyAllDiagnosticQuickFixes              -> False
    RerunLastLintCommand                      -> False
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
    ToggleTaskDone                            -> False
    InsertMarkdownTable                       -> False
    ApplyTableEdit{}                          -> False
    RenumberOrderedList                       -> False
    InsertLinkSnippet                         -> False
    OpenExportModal                           -> False
    CloseExportModal                          -> False
    PrintCurrentDocument                      -> False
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
    BackupOrZipFilePicked{}                   -> False
    ClearBackupRestoreFile                    -> False
    SetBackupRestoreConflictPolicy{}          -> False
    BackupRestoreExistingPageLoaded{}         -> False
    BackupRestoreExistingOfflineLoaded{}      -> False
    StartBackupRestore                        -> False
    CancelBackupRestore                       -> False
    BackupRestoreItemCompleted{}              -> False
    BackupRestoreOfflineItemSaved{}           -> False
    ZipRestoreEntryRead{}                     -> False
    ZipRestoreItemCompleted{}                 -> False
    ZipRestoreOfflineItemSaved{}              -> False
    ToggleImportParseFrontmatter              -> False
    FileDropped{}                             -> False
    DropImportConfirmed{}                     -> False
    SetDiffDisplayMode{}                      -> False
    SetCompareContextLines{}                  -> False
    OpenDiffBeforeSaveModal                   -> False
    CloseDiffBeforeSaveModal                  -> False
    SetDiffBeforeSaveContext{}                -> False
    SetDiffBeforeSaveNote{}                   -> False
    SetDiffBeforeSaveLabel{}                  -> False
    ExpandDiffBeforeSave{}                    -> False
    ToggleRevisionNamedOnly                   -> False
    SetRevisionSearchInput{}                  -> False
    SubmitRevisionSearch                      -> False
    ClearRevisionSearch                       -> False
    SetRevisionDetailContextLines{}           -> False
    SetRevisionDraftDiffContext{}             -> False
    RefreshRevisionDraftDiff                  -> False
    StartEditRevisionMeta{}                   -> False
    CancelEditRevisionMeta                    -> False
    SetEditRevisionNoteInput{}                -> False
    SetEditRevisionLabelInput{}               -> False
    SaveRevisionMeta                          -> False
    RevisionMetaSaved{}                       -> False
    ForkFromRevision{}                        -> False
    CopyRevisionBody                          -> False
    RevisionBodyCopied{}                      -> False
    ExportRevisionBody                        -> False
    CopyPreviewCode{}                         -> False
    PreviewCodeCopied{}                       -> False
    TogglePreviewTaskCheckbox{}               -> True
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
    CopyConvertedRichHtml                     -> False
    ConvertedRichHtmlCopied{}                 -> False
    RefreshDocumentBacklinks                  -> False
    BacklinksLoaded{}                         -> False
    ExportFinished{}                          -> False
    DraftStorageEventReceived{}               -> False
    OfflineBodySearchFinished{}               -> False
    ToggleSavedSearchForm                     -> False
    UpdateSavedSearchName{}                   -> False
    SaveCurrentSearch                         -> False
    ApplySavedSearch{}                        -> False
    DeleteSavedSearch{}                       -> False
    OpenGoToLinePalette                       -> False
    QuickSwitcherSearchDebounceFired{}        -> False
    QuickSwitcherDocsLoaded{}                 -> False
    JumpToLineNumber{}                        -> False
    EditorEventReceived EvtPreviewFindStep{}  -> False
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
    RequestDeleteMacroSlot{}                  -> False
    CancelDeleteMacroSlot                     -> False
    DuplicateMacroSlotAct{}                   -> False
    DeleteMacroStepAct{}                      -> False
    MoveMacroStepAct{}                        -> False
    CancelMacroReplay                         -> False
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
    BulkOrganizeAct{}                         -> False
    TemplateAct TplActRequestCreateDoc{}      -> True
    TemplateAct{}                             -> False
    TemplatePreviewTimeLoaded{}               -> False
    TemplatesLoaded{}                         -> False
    TemplateSaved{}                           -> False
    TemplateDeleted{}                         -> False
    ShareAct ShareActPublicExit               -> True
    ShareAct{}                                -> False
    RefreshStorageUsage                       -> False
    StorageUsageLoaded{}                      -> False
    LocalCacheUsageLoaded{}                   -> False
    RequestClearLocalCache                    -> False
    CancelClearLocalCache                     -> False
    ConfirmClearLocalCache                    -> False
    LocalCacheCleared{}                       -> False
    SelectTrashRetentionDays{}                -> False
    SubmitTrashRetention                      -> False
    TrashRetentionSaved{}                     -> False
    RefreshActiveSessions                     -> False
    RevokeActiveSession{}                     -> False
    RequestRevokeOtherSessions                -> False
    CancelRevokeOtherSessions                 -> False
    ConfirmRevokeOtherSessions                -> False
    InputDeleteAccountPassword{}              -> False
    ToggleDeleteAccountPasswordVisibility     -> False
    RequestDeleteAccount                      -> False
    CancelDeleteAccount                       -> False
    ConfirmDeleteAccount                      -> False
    PendingBodySynced next _                  -> mayChangeSelectedDocument next
    _                                         -> True

-- | 指定の 'ClientAction' が 'TamaTsuzura.Client.State.Helpers.buildDocLinkCandidatesForState' の
-- 入力（認証セッション・文書一覧・軽量キャッシュ・クイックスイッチャー・選択中文書・未同期保存キュー）を
-- 変化させ得るか判定する (M67 Phase 3)。
-- 既定は 'False' とし、文書集合または認証状態に影響するアクションのみ 'CmdSyncDocLinkCandidates' 同期を評価する。
mayAffectDocLinkCandidates :: ClientAction -> Bool
mayAffectDocLinkCandidates act = case act of
    AuthSessionChecked{}            -> True
    OfflineAuthProfileLoaded{}      -> True
    AuthSessionRevalidated{}        -> True
    AuthSubmitted{}                 -> True
    LoggedOut{}                     -> True
    AllSessionsRevoked{}            -> True
    AccountDeleted{}                -> True
    VisibilityAuthChecked{}         -> True
    DocumentsLoaded{}               -> True
    MoreDocumentsLoaded{}           -> True
    QuickSwitcherDocsLoaded{}       -> True
    DocumentLoaded{}                -> True
    SelectedDocumentRefreshed{}     -> True
    CachedDocumentLoaded{}          -> True
    DocumentCreated{}               -> True
    LocalDocumentCreated{}          -> True
    DocumentSaved{}                 -> True
    PendingSavePersisted{}          -> True
    DocumentDuplicated{}            -> True
    LocalDocumentDuplicated{}       -> True
    DocumentSoftDeleted{}           -> True
    DocumentRestored{}              -> True
    DocumentPermanentlyDeleted{}    -> True
    DocumentImported{}              -> True
    OfflineImportCreated{}          -> True
    MultiImportFinished{}           -> True
    MultiImportItemCompleted{}      -> True
    MultiImportOfflineItemSaved{}   -> True
    BackupRestoreItemCompleted{}    -> True
    BackupRestoreOfflineItemSaved{} -> True
    ZipRestoreItemCompleted{}       -> True
    ZipRestoreOfflineItemSaved{}    -> True
    BulkActionFinished{}            -> True
    BulkRestoreAllTrashFinished{}   -> True
    BulkEmptyTrashFinished{}        -> True
    FolderMutationFinished{}        -> True
    OfflineStoreLoaded{}            -> True
    OfflineSummariesLoaded{}        -> True
    LocalCacheCleared{}             -> True
    TabPendingReloaded{}            -> True
    TabDocReloaded{}                -> True
    SyncItemCompleted{}             -> True
    ConflictRecoveredAsNew{}        -> True
    ConflictMergeSaved{}            -> True
    MergedSavedAsNew{}              -> True
    OrphanDraftRecovered{}          -> True
    RevisionRestored{}              -> True
    RevisionForked{}                -> True
    ShareAct ShareActPublicExit     -> True
    PendingBodySynced next _        -> mayAffectDocLinkCandidates next
    _                               -> False

