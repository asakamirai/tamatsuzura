{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | コアドメイン別のサブアクション型と SWR 起動ペイロードを集約するモジュール (M79 RF-CLH-05)。
-- 'TamaTsuzura.Client.Action.ClientAction' のコンストラクタ平坦化を防ぎ、
-- 各ドメインの網羅分類 ('TamaTsuzura.Client.Action.Classify') および更新ハンドラとの 1 対 1 対応を維持する。
module TamaTsuzura.Client.Action.CoreActions
    ( SwrBootPayload(..)
    , LifecycleAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , PaletteAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    ) where

import           Data.Map.Strict                 (Map)
import           Data.Set                        (Set)
import           Data.Text                       (Text)
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.Api          (ApiClientError(..))
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorageEvent(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , TableEditOp(..)
    )
import           TamaTsuzura.Client.FolderTree   (FolderSelection(..))
import           TamaTsuzura.Client.I18n         (ResolvedLocale(..))
import           TamaTsuzura.Client.Ids
    ( BacklinksTag
    , BulkTrashTag
    , DocRefreshTag
    , DocsListTag
    , IdleAutoSaveTag
    , ListSearchDebounceTag
    , NoticeTag
    , PreviewDebounceTag
    , QuickSwitcherDebTag
    , QuickSwitcherReqTag
    , ReqSeq
    , SessionSeq
    , SyncRetryTag
    , TemplatesFetchTag
    , UserPrefsMutationTag
    , WikiLinkLookupTag
    , WritingStatsDebounceTag
    )
import           TamaTsuzura.Client.Macro        (MacroSlotId(..))
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , DocumentLocalBootstrap(..)
    , DocumentViewMode(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , LocalProtectedDataSummary(..)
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
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandId(..)
    , MacroBasicCommand(..)
    , PaletteMode(..)
    )
import           TamaTsuzura.Client.Shortcuts    (ShortcutPlatform(..))
import           TamaTsuzura.Client.State
    ( AuthFormMode(..)
    , EditorViewMode(..)
    , InspectorTab(..)
    , SettingsTab(..)
    )
import           TamaTsuzura.Common.Api
    ( BootstrapSection
    , DocumentBatchAction(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , HealthStatus(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , WorkspaceBootstrapResponse(..)
    )
import           TamaTsuzura.Common.Auth         (AuthSessionResponse(..), UserId)
import           TamaTsuzura.Common.DocLink      (BacklinksResponse)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , Tag
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , UserPreferencesResponse(..)
    )
import           TamaTsuzura.Common.Template     (DocumentTemplate(..))
import           TamaTsuzura.ExtensionApi        (CommandId, ExtensionId)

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

-- | 起動・ルーティング・ビューポート・タブ可視性・PWA・SWR・ワークスペース初期ブートストラップ操作 (M79 RF-CLH-05).
data LifecycleAction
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
    | TabBecameVisible
      -- ^ ブラウザタブがフォアグラウンドへ復帰した (@visibilitychange: visible@)
    | TabBecameHidden
      -- ^ ブラウザタブが非表示または離脱 (@visibilitychange: hidden@ / @pagehide@) になった (カーソルバッチ同期トリガ)
    | PwaStandaloneDetected !Bool
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) の起動時判定結果 (M73 Phase 2)
    | PwaRestoreTargetLoaded !SessionSeq !(Maybe DocumentId)
      -- ^ オフラインキャッシュ認証等の起動時 PWA スタンドアロン最終閲覧文書 ID 読込結果 (認証世代, 対象文書 ID)
    | BootCachedAuthScrubChecked !SessionSeq !(Maybe UserId) !(Maybe DocumentId)
      -- ^ 起動時 401 または別ユーザー認証時の前回キャッシュ所有者検知および PWA 最終閲覧文書読取結果 (認証世代, 前回キャッシュ所有者, PWA 復元対象文書 ID)
    | SwrBootProbeLoaded !SessionSeq !(ReqSeq UserPrefsMutationTag) !(Maybe DocumentId) !(Maybe SwrBootPayload)
      -- ^ キャッシュ即時表示 (SWR) 起動プローブ結果 (認証世代, 設定変更世代, PWA 復元対象文書 ID, 先行表示ペイロード)
    | SwrDocumentRevalidated !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ SWR 先行表示後に同一ユーザー昇格して実施した @GET /api/documents/\<id\>@ 最新版再検証応答 (認証世代, 文書 ID, 結果)
    | DocumentLocalBootstrapLoaded !SessionSeq !(ReqSeq UserPrefsMutationTag) !DocumentId !(Either Text DocumentLocalBootstrap)
      -- ^ 文書ダイレクト起動時の対象文書 1 件ポイント IDB 読込結果 (認証世代, ローカル設定変更世代, 対象文書 ID, 結果)
    | PostOpenIdleHydrationFired !SessionSeq
      -- ^ 文書ダイレクト起動後のアイドル／バックグラウンド補完タイマー満了 (認証世代)
    | LogoutProtectedDataChecked !SessionSeq !(Either Text LocalProtectedDataSummary)
      -- ^ 全オフラインストア未読込時のログアウト前保護データ件数確認結果 (認証世代, 結果)
    | BackgroundProtectedDataChecked !SessionSeq !(Either Text LocalProtectedDataSummary)
      -- ^ 文書ダイレクト起動後アイドル時の軽量保護データ件数確認結果 (認証世代, 結果)
    | WorkspaceBootstrapLoaded !SessionSeq !(ReqSeq DocsListTag) !(ReqSeq TemplatesFetchTag) !UserId !DocumentStatusFilter !(Set BootstrapSection) !UTCTime !(Either ApiClientError WorkspaceBootstrapResponse)
      -- ^ @GET /api/workspace/bootstrap@ 統合ブートストラップ応答受信 (認証世代, 一覧世代, テンプレート世代, ユーザー ID, ステータス絞込, 要求セクション集合, 取得 UTC 時刻, 結果)
    deriving (Eq)

-- | ヘルスチェック・認証セッション確認・ログイン／登録フォーム・ログアウト操作 (M79 RF-CLH-05).
data AuthAction
    = RefreshAll
      -- ^ 認証済み時は一覧・タグ・フォルダ再取得、未認証時は接続・セッション再確認
    | HealthChecked !(Either ApiClientError HealthStatus)
      -- ^ @GET /api/health@ の結果受信
    | AuthSessionChecked !SessionSeq !(Either ApiClientError AuthSessionResponse)
      -- ^ @GET /api/auth/me@ の結果受信 (認証セッション世代番号, 結果)
    | OfflineAuthProfileLoaded !SessionSeq !UTCTime !(Either Text (Maybe CachedAuthProfile))
      -- ^ オフライン起動時の IndexedDB キャッシュ済み認証プロフィール読み込み結果 (世代番号, 検証時刻, 結果)
    | AuthSessionRevalidated !SessionSeq !Bool !(Either ApiClientError AuthSessionResponse)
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
    | AuthSubmitted !SessionSeq !AuthFormMode !(Either ApiClientError AuthSessionResponse)
      -- ^ @POST /api/auth/login@ または @POST /api/auth/register@ の結果受信
    | RequestLogout
      -- ^ ログアウト要求 (未保存変更があれば確認ダイアログ)
    | LoggedOut !SessionSeq !(Either ApiClientError ())
      -- ^ @POST /api/auth/logout@ の結果受信 (認証セッション世代番号, 結果)
    | VisibilityAuthChecked !SessionSeq !(Either ApiClientError AuthSessionResponse)
      -- ^ タブ復帰時の軽量 @GET /api/auth/me@ 認証整合チェック結果 (認証世代, 結果)
    deriving (Eq)

-- | 表示設定・設定モーダル・インスペクタ・オーバーフローメニュー・集中モード・アウトライン・トースト通知操作 (M79 RF-CLH-05).
data DisplayAction
    = SetSyncDisplaySettings !Bool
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
    | ToggleShortcutsModal
      -- ^ キーボードショートカット一覧ヘルプモーダルの開閉を切り替える
    | CloseShortcutsModal
      -- ^ キーボードショートカット一覧ヘルプモーダルを閉じる
    | SetIdleAutoSaveInterval !IdleAutoSaveInterval
      -- ^ オプトインのアイドル自動保存間隔を設定する（端末ローカル永続化・既定オフ）
    | IdleAutoSaveTimerFired !SessionSeq !(ReqSeq IdleAutoSaveTag) !DocumentId
      -- ^ アイドル自動保存タイマー満了通知 (認証世代, アイドルタイマー世代, 対象文書 ID)
    | DismissError
      -- ^ 表示中のエラーバナーを閉じる
    | DismissNotice
      -- ^ 表示中の通知トーストを手動で閉じる
    | NoticeAutoDismissExpired !(ReqSeq NoticeTag)
      -- ^ 自動消去トーストのタイマーが満了した (通知世代番号)
    | PauseNoticeAutoDismiss
      -- ^ 自動消去トーストのタイマーを一時停止する (ブラウザ実行時は JS 側で直接一時停止し、本アクションは純粋 MVU 整合・テスト用)
    | ResumeNoticeAutoDismiss
      -- ^ 自動消去トーストのタイマーを再開する (ブラウザ実行時は JS 側で直接再開し、本アクションは純粋 MVU 整合・テスト用)
    deriving (Eq)

-- | 文書一覧・ページング・検索フィルタ・保存検索・ピン留め・複製・開閉・新規作成・メタデータ編集・保存・ゴミ箱・文書間リンク操作 (M79 RF-CLH-05).
data DocumentsAction
    = DocumentsLoaded !SessionSeq !(ReqSeq DocsListTag) !(Either ApiClientError DocumentListResponse)
      -- ^ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 結果)
    | LoadMoreDocuments
      -- ^ 文書一覧・ゴミ箱の次ページを追加読み込みする (@offset = length documentSummaries@)
    | MoreDocumentsLoaded !SessionSeq !(ReqSeq DocsListTag) !Int !(Either ApiClientError DocumentListResponse)
      -- ^ 次ページ @GET /api/documents@ の結果受信 (認証セッション世代番号, リクエスト世代番号, 要求オフセット, 結果)
    | SelectSortOrder !DocumentSortOrder
      -- ^ 文書一覧のソート順を切り替える
    | TagsLoaded !SessionSeq !DocumentStatusFilter !(Either ApiClientError TagListResponse)
      -- ^ @GET /api/tags?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
    | FoldersLoaded !SessionSeq !DocumentStatusFilter !(Either ApiClientError FolderListResponse)
      -- ^ @GET /api/folders?status=...@ の結果受信 (認証セッション世代番号, 対象ステータス, 結果)
    | RequestStatusFilter !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱タブの切替要求 (未保存変更があれば確認ダイアログ)
    | UpdateListSearchInput !Text
      -- ^ 文書一覧の検索入力欄の変更 (デバウンス後に自動再検索)
    | ListSearchDebounceFired !SessionSeq !(ReqSeq ListSearchDebounceTag)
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
    | DocumentPinToggled !SessionSeq !DocumentId !Bool !(Either ApiClientError DocumentSummary)
      -- ^ @PUT /api/documents/{id}/pin@ の結果受信 (認証セッション世代番号, 文書 ID, 目標状態, 結果)
    | OfflinePinSourceLoaded !SessionSeq !DocumentId !Bool !(Either Text (Maybe CachedDocument))
      -- ^ オフラインピン切替時の IndexedDB 本文キャッシュ取得結果
    | DuplicateDocument !DocumentId
      -- ^ 指定稼働中文書を複製して新規文書として作成する (未保存変更があれば確認ダイアログ)
    | DuplicateSourceLoaded !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ オンライン複製時の元文書 @GET /api/documents/{id}@ 取得結果
    | DocumentDuplicated !SessionSeq !(Either ApiClientError Document)
      -- ^ オンライン複製 @POST /api/documents@ の結果受信
    | OfflineDuplicateSourceLoaded !SessionSeq !DocumentId !(Either Text (Maybe CachedDocument))
      -- ^ オフライン複製時の IndexedDB 本文キャッシュ取得結果
    | LocalDocumentDuplicated !SessionSeq !Document !PendingSyncSave
      -- ^ オフライン複製ローカル文書の確定結果
    | RequestOpenDocument !DocumentId
      -- ^ 文書を開く要求 (未保存変更があれば確認ダイアログ)
    | RequestOpenSearchResult !DocumentId
      -- ^ サイドバー検索結果クリック経由で文書を開き、エディタ内検索連携と先頭一致行ジャンプを行う要求
    | DocumentLoaded !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ @GET /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | SelectedDocumentRefreshed !SessionSeq !(ReqSeq DocRefreshTag) !DocumentId !(Either ApiClientError Document)
      -- ^ 同一文書再オープン・手動更新時の選択中文書再取得結果受信 (認証セッション世代番号, リフレッシュ世代番号, 文書 ID, 結果)
    | RequestCreateDocument
      -- ^ 新規文書作成要求 (未保存変更があれば確認ダイアログ)
    | RequestCreateDocumentInFolder !FolderPath
      -- ^ 指定フォルダ配下への新規文書作成要求 (未保存変更があれば確認ダイアログ)
    | BulkActionFinished !SessionSeq !DocumentBatchAction !(Either ApiClientError DocumentBatchResponse)
      -- ^ @POST /api/documents/batch@ の完了結果 (認証セッション世代番号, 実行アクション, 結果)
    | FolderMutationFinished !SessionSeq !(Maybe (FolderPath, FolderPath)) !(Maybe FolderPath) !Bool !(Either ApiClientError FolderMutationResponse)
      -- ^ フォルダリネーム／削除 API の完了結果 (認証世代, リネーム (from, to), 削除対象パス, ゴミ箱移動フラグ, 結果)
    | TagMutationFinished !SessionSeq !Tag !(Maybe Tag) !(Either ApiClientError TagMutationResponse)
      -- ^ タグリネーム／削除 API の完了結果 (認証世代, 元タグ, 変更先タグ (Nothing=削除), 結果)
    | DocumentCreated !SessionSeq !(Either ApiClientError Document)
      -- ^ @POST /api/documents@ の結果受信 (認証セッション世代番号, 結果)
    | LocalDocumentCreated !SessionSeq !Document !PendingSyncSave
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
    | DocumentSaved !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ @PUT /api/documents/{id}@ の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | SoftDeleteDocument !DocumentId
      -- ^ 文書をゴミ箱へ移動 (@DELETE /api/documents/{id}@; 未保存ドラフトがある場合は確認モーダル経由)
    | ConfirmSoftDeleteDocument !DocumentId
      -- ^ 未保存ドラフト破棄を承認して指定文書をゴミ箱へ移動する
    | CancelSoftDeleteDocument
      -- ^ 未保存ドラフト付き文書のゴミ箱移動確認モーダルを閉じる
    | DocumentSoftDeleted !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 論理削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | RestoreDocument !DocumentId
      -- ^ ゴミ箱内の文書を復元 (@POST /api/documents/{id}/restore@)
    | DocumentRestored !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 復元の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | RequestPermanentDelete !DocumentId
      -- ^ 完全削除の確認ダイアログを表示する
    | CancelPermanentDelete
      -- ^ 完全削除の確認ダイアログを閉じる
    | ConfirmPermanentDelete !DocumentId
      -- ^ 完全削除を確定実行する (@DELETE /api/documents/{id}/permanent@)
    | DocumentPermanentlyDeleted !SessionSeq !DocumentId !(Either ApiClientError ())
      -- ^ 完全削除の結果受信 (認証セッション世代番号, 文書 ID, 結果)
    | RequestRestoreAllTrash
      -- ^ ゴミ箱内の文書をすべて復元する
    | CancelBulkTrash
      -- ^ 実行中のゴミ箱一括操作を中断する
    | BulkTrashTargetsLoaded !SessionSeq !(ReqSeq BulkTrashTag) !Bool !(Either ApiClientError [DocumentId])
      -- ^ ゴミ箱一括操作の対象 ID 一覧取得結果 (認証世代, 操作世代, isEmptyTrash, 結果)
    | BulkTrashStepCompleted !SessionSeq !(ReqSeq BulkTrashTag) !(Either ApiClientError DocumentBatchResponse)
      -- ^ ゴミ箱一括操作の 1 チャンク完了応答 (認証世代, 操作世代, 結果)
    | BulkRestoreAllTrashFinished !SessionSeq !(Either ApiClientError ([DocumentId], Int))
      -- ^ ゴミ箱一括復元の完了結果 (セッション世代番号, 認証エラー / (復元済み ID 一覧, 失敗件数))
    | RequestEmptyTrash
      -- ^ 「ゴミ箱を空にする」確認ダイアログを表示する
    | CancelEmptyTrash
      -- ^ 「ゴミ箱を空にする」確認ダイアログを閉じる
    | ConfirmEmptyTrash
      -- ^ ゴミ箱内のすべての文書を完全削除する
    | BulkEmptyTrashFinished !SessionSeq !(Either ApiClientError ([DocumentId], Int))
      -- ^ ゴミ箱一括完全削除の完了結果 (セッション世代番号, 認証エラー / (削除済み ID 一覧, 失敗件数))
    | OpenInternalDocumentLink !DocumentId
      -- ^ プレビュー内リンクまたはバックリンク一覧から対象文書へ SPA 遷移する (M67 Phase 3)
    | OpenWikiLinkTitle !Text
      -- ^ プレビュー内の @[[文書タイトル]]@ リンクを開く (一致文書へ遷移、未一致時は通知表示, M67 Phase 3)
    | WikiLinkLookupLoaded !SessionSeq !(ReqSeq WikiLinkLookupTag) !Text !(Either ApiClientError DocumentListResponse)
      -- ^ 一覧未読込時の @[[文書タイトル]]@ オンデマンド解決検索結果 (認証世代, 検索世代, 生タイトル, 結果)
    | RefreshDocumentBacklinks
      -- ^ 現在選択中文書のバックリンク一覧を再取得／再算出する (M67 Phase 3)
    | BacklinksLoaded !SessionSeq !(ReqSeq BacklinksTag) !DocumentId !(Either ApiClientError BacklinksResponse)
      -- ^ @GET /api/documents/{id}/backlinks@ の結果受信 (認証世代, バックリンク世代, 対象文書 ID, 結果, M67 Phase 3)
    deriving (Eq)

-- | CodeMirror 6 編集・Undo/Redo・Markdown 整形・エディタ内検索置換・印刷・プレビュー操作・執筆目標統計操作 (M79 RF-CLH-05).
data EditorAction
    = EditorUndoClicked
      -- ^ Undo ボタン押下
    | EditorRedoClicked
      -- ^ Redo ボタン押下
    | EditorEventReceived !EditorEvent
      -- ^ CodeMirror 6 ブリッジからのイベント受信
    | FlushSplitPreview !(ReqSeq PreviewDebounceTag)
      -- ^ 分割プレビューおよび編集モードアウトラインのデバウンス完了通知 (世代番号)
    | FlushWritingStats !(ReqSeq WritingStatsDebounceTag)
      -- ^ 目標文字数設定中の非表示執筆統計デバウンス完了通知 (世代番号)
    | FoldAllEditor
      -- ^ Markdown 見出しセクションおよびフェンスドコードブロックをすべて折りたたむ
    | UnfoldAllEditor
      -- ^ エディタ内の折りたたみをすべて展開する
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
    | ApplyRubySnippet !Text !Text !Text
      -- ^ Markdown 入力補助バーからルビスニペット挿入を実行 (親文字開始記号, 読み開始記号, 読み終了記号)
    | EditorIndentMore
      -- ^ 選択行のインデントを 1 段深くする
    | EditorIndentLess
      -- ^ 選択行のインデントを 1 段浅くする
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
    | PrintCurrentDocument
      -- ^ 現在の文書を印刷する (Markdown プレビュー／分割表示時は 250 ブロック制限を全展開してから印刷)
    | CopyPreviewCode !Text
      -- ^ Markdown プレビュー内コードブロックの本文をクリップボードへコピーする
    | PreviewCodeCopied !(Either Text ())
      -- ^ プレビューコードブロックのクリップボードコピー結果
    | TogglePreviewTaskCheckbox !Int
      -- ^ プレビュー上のタスクリストチェックボックスをクリックし、元 Markdown の指定 1 始まり行の @[ ]@ / @[x]@ を直接トグルする (M67 Phase 1)
    | ExpandPreviewBlocks !Bool
      -- ^ 大容量 Markdown プレビューの描画ブロック上限を拡張する ('True' で全表示)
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
    deriving (Eq)

-- | 拡張機能パネル・有効化・パラメータ設定・クイックバー・保存フック・Lint 診断・コマンド実行操作 (M79 RF-CLH-05).
data ExtensionAction
    = ToggleExtensionsPanel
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
    | RunExtensionCommand !ExtensionId !CommandId
      -- ^ 有効化済み拡張の指定コマンドを現在文書へ実行する
    deriving (Eq)

-- | コマンドパレット・クイックスイッチャー・行ジャンプ操作 (M79 RF-CLH-05).
data PaletteAction
    = ToggleCommandPalette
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
    | QuickSwitcherSearchDebounceFired !SessionSeq !(ReqSeq QuickSwitcherDebTag)
      -- ^ クイックスイッチャー検索入力のデバウンス発火 (認証世代番号, デバウンス世代番号)
    | QuickSwitcherDocsLoaded !SessionSeq !(ReqSeq QuickSwitcherReqTag) !Text !(Either ApiClientError DocumentListResponse)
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
    deriving (Eq)

-- | ネットワーク状態・IndexedDB オフラインキャッシュ・未同期保存キュー・クロスタブ同期・競合復旧・ドラフト復旧操作 (M79 RF-CLH-05).
data OfflineSyncAction
    = NetworkStatusChanged !NetworkStatus
      -- ^ ブラウザのオンライン / オフライン状態変化通知
    | OfflineStoreLoaded !SessionSeq !(Either Text [CachedDocument]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ IndexedDB オフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | OfflineSummariesLoaded !SessionSeq !(Either Text [CachedDocumentSummary]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果 (認証世代, 各結果)
    | CursorPositionsLoaded !SessionSeq !UserId !(Either Text [DocumentCursorPosition])
      -- ^ 起動時のユーザー別カーソル・スクロール位置一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
    | DocViewModesLoaded !SessionSeq !UserId !(Either Text [DocumentViewMode])
      -- ^ 起動時のユーザー別 Markdown 表示モード記憶一覧の読み込み結果 (認証世代, 所有者 ID, 結果)
    | CachedDocumentLoaded !SessionSeq !DocumentId !Bool !(Maybe ApiClientError) !(Either Text (Maybe CachedDocument))
      -- ^ IndexedDB からの単一文書オンデマンド読み込み結果 (認証世代, 文書 ID, 自動復元か, 元ネットワークエラー, 結果)
    | OfflineWriteChecked !SessionSeq !(Maybe DocumentId) !(Either Text ())
      -- ^ IndexedDB への重要データ (pending_saves / sync_conflicts) 書き込み完了・失敗通知 (認証世代, 対象文書 ID, 結果)
    | PendingSavePersisted !SessionSeq !DocumentId !UTCTime !(Either Text ()) !(Either Text ())
      -- ^ オフライン保存キュー項目の IndexedDB 書き込み完了と @queuedAt@ 基準時刻同期 (認証世代, 文書 ID, 確定 queuedAt, pending_saves 結果, cached_docs 結果)
    | CachedDocWriteChecked !SessionSeq !(Either Text ())
      -- ^ @cached_docs@ へのキャッシュ書き込み成否通知 (認証世代, 結果)
    | TriggerSyncQueue
      -- ^ 未同期保存キューの同期を手動または自動で開始する
    | SyncLockAcquired !SessionSeq !Bool
      -- ^ タブ間排他同期ロックの取得結果 (認証世代, 取得成功か)
    | TabEventReceived !TabSyncEvent
      -- ^ 他タブからの @BroadcastChannel@ 同期イベント受信
    | TabDocReloaded !SessionSeq !DocumentId !Bool !(Either ApiClientError Document)
      -- ^ 他タブ通知に伴うクリーン状態文書のバックグラウンド再読込結果 (認証世代, 文書 ID, 削除通知由来か, 結果)
    | TabPendingReloaded !SessionSeq !(Either Text [CachedDocumentSummary]) !(Either Text [PendingSyncSave]) !(Either Text [SyncConflict])
      -- ^ 他タブ通知に伴うキャッシュサマリ・未同期キュー・競合退避の再読込結果 (認証世代, 各結果)
    | OfflineBodySearchFinished !SessionSeq !(ReqSeq DocsListTag) !(Either Text OfflineBodySearchResult)
      -- ^ オフライン検索時に IndexedDB カーソル走査で見つかった本文一致文書 ID 一覧とスニペットマップ (認証世代, 一覧世代, 結果)
    | StoredDraftProbed !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 起動時の複数孤立ドラフト検出用バックグラウンド GET 応答 (認証世代, 文書 ID, 結果)
    | SyncConflictPersisted !SessionSeq !DocumentId !(Either Text ())
      -- ^ 競合退避レコードの IndexedDB 書き込み完了応答 (失敗時ロールバック用)
    | SyncItemCompleted !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 未同期保存キュー 1 件分の @PUT /api/documents/{id}@ 結果受信 (認証世代, 文書 ID, 結果)
    | SyncRetryTimerFired !SessionSeq !(ReqSeq SyncRetryTag) !Int
      -- ^ 一時通信エラー／5xx／429 後の指数バックオフ自動再試行タイマー発火 (認証世代, リトライ世代, 試行回数)
    | SyncReconnectProbed !SessionSeq !(ReqSeq SyncRetryTag) !Int !(Either ApiClientError HealthStatus)
      -- ^ 一時通信エラー後の再接続ヘルスプローブ応答 (認証世代, リトライ世代, 試行回数, 結果)
    | ApplyConflictLocalCopy !DocumentId
      -- ^ 競合退避されたローカル変更をエディタへ反映して確認・編集する
    | ConflictLocalApplyLoaded !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 競合退避反映前の最新サーバ文書取得応答 (認証世代, 文書 ID, 結果)
    | RecoverConflictAsNewDocument !DocumentId
      -- ^ 競合退避されたローカル変更を別名の新規文書としてサーバへ保存する
    | ConflictRecoveredAsNew !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 競合退避からの別文書作成応答 (認証世代, 元文書 ID, 結果)
    | DismissSyncConflict !DocumentId
      -- ^ 競合退避レコードをローカルから破棄する
    | DraftsLoaded !SessionSeq !(Either Text [StoredDraft])
      -- ^ IndexedDB 未保存ドラフト一覧の読み込み結果 (認証セッション世代番号, 結果)
    | DraftStorageEventReceived !DraftStorageEvent
      -- ^ IndexedDB ドラフト自動退避の完了/失敗通知
    | ApplyStaleDraft
      -- ^ サーバ側更新済み文書に対して残存ローカルドラフトを手動適用する
    | DiscardCurrentDraft
      -- ^ 現在文書に紐づくローカル未保存ドラフトを破棄してサーバ版へ戻す
    | RecoverOrphanedDraft !DocumentId
      -- ^ サーバ削除済み文書の孤立ドラフトを新規文書として復元する
    | OrphanDraftRecovered !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 孤立ドラフトからの新規文書作成応答 (認証セッション世代番号, 元文書 ID, 結果)
    | DiscardOrphanedDraft !DocumentId
      -- ^ 孤立ドラフトをローカルから破棄する
    deriving (Eq)

-- | ユーザー設定・テンプレートキャッシュ・最近開いた文書・カーソル位置のローカル／サーバ同期操作 (M79 RF-CLH-05).
data PrefsSyncAction
    = UserExtensionPrefsLoaded !SessionSeq !(ReqSeq UserPrefsMutationTag) !UserId !(Either Text (Maybe UserExtensionPrefs))
      -- ^ IndexedDB (@user_ext_prefs@) からユーザー別の拡張機能・ショートカット設定を読み込んだ結果 (認証世代, ローカル変更世代, 所有者, 結果)
    | CachedTemplatesLoaded !SessionSeq !UserId !(Either Text [DocumentTemplate])
      -- ^ IndexedDB (@cached_templates@) からユーザー別のテンプレートキャッシュを読み込んだ結果 (認証世代, 所有者, 結果)
    | RecentDocIdsLoaded !SessionSeq !UserId !(Either Text [DocumentId])
      -- ^ IndexedDB (@user_local_state@) からユーザー別の最近開いた文書 ID 履歴を読み込んだ結果 (認証世代, 所有者, 結果)
    | ServerUserPreferencesLoaded !SessionSeq !UserId !(Either ApiClientError UserPreferencesResponse)
      -- ^ @GET /api/auth/preferences@ の応答受信 (認証世代, ユーザー ID, 結果)
    | ServerUserPreferencesSaved !SessionSeq !(ReqSeq UserPrefsMutationTag) !UserId !(Either ApiClientError UserPreferencesResponse)
      -- ^ @PUT /api/auth/preferences@ の応答受信 (認証世代, 送信時変更世代, ユーザー ID, 結果)
    | ServerCursorPositionsLoaded !SessionSeq !UserId !(Either ApiClientError CursorPositionsResponse)
      -- ^ @GET /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 結果)
    | ServerCursorPositionsSaved !SessionSeq !UserId !(Map DocumentId (Int, Int, UTCTime)) !(Either ApiClientError BatchUpsertCursorsResponse)
      -- ^ @PUT /api/auth/preferences/cursors@ の応答受信 (認証世代, ユーザー ID, 送信スナップショット, 結果)
    | TriggerSyncPreferencesNow
      -- ^ ユーザー設定・カーソル位置のサーバ同期を手動トリガする
    | CursorPositionTimestamped !SessionSeq !UserId !DocumentId !Int !Int !UTCTime
      -- ^ タイムスタンプ未添付の 'EvtCursorPositionChanged' に対する移動時刻確定通知 (認証世代, 所有者, 文書 ID, オフセット, スクロール, 移動 UTC 日時)
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show SwrBootPayload
deriving instance Show LifecycleAction
deriving instance Show DisplayAction
deriving instance Show DocumentsAction
deriving instance Show EditorAction
deriving instance Show ExtensionAction
deriving instance Show PaletteAction
deriving instance Show OfflineSyncAction
deriving instance Show PrefsSyncAction

instance Show AuthAction where
    show RefreshAll                          = "RefreshAll"
    show (HealthChecked a1)                  = "HealthChecked " <> show a1
    show (AuthSessionChecked a1 a2)          = "AuthSessionChecked " <> show a1 <> " " <> show a2
    show (OfflineAuthProfileLoaded a1 a2 a3) = "OfflineAuthProfileLoaded " <> show a1 <> " " <> show a2 <> " " <> show a3
    show (AuthSessionRevalidated a1 a2 a3)   = "AuthSessionRevalidated " <> show a1 <> " " <> show a2 <> " " <> show a3
    show (SwitchAuthMode a1)                 = "SwitchAuthMode " <> show a1
    show (UpdateAuthUsername a1)             = "UpdateAuthUsername " <> show a1
    show (UpdateAuthDisplayName a1)          = "UpdateAuthDisplayName " <> show a1
    show (UpdateAuthPassword _)              = "UpdateAuthPassword \"<redacted>\""
    show (UpdateAuthPasswordConfirm _)       = "UpdateAuthPasswordConfirm \"<redacted>\""
    show ToggleAuthPasswordVisibility        = "ToggleAuthPasswordVisibility"
    show ToggleAuthPasswordConfirmVisibility = "ToggleAuthPasswordConfirmVisibility"
    show SubmitAuthForm                      = "SubmitAuthForm"
    show (AuthSubmitted a1 a2 a3)            = "AuthSubmitted " <> show a1 <> " " <> show a2 <> " " <> show a3
    show RequestLogout                       = "RequestLogout"
    show (LoggedOut a1 a2)                   = "LoggedOut " <> show a1 <> " " <> show a2
    show (VisibilityAuthChecked a1 a2)       = "VisibilityAuthChecked " <> show a1 <> " " <> show a2
#endif
