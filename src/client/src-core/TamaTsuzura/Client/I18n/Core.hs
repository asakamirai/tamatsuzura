{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | クライアント UI メッセージカタログのルート型 ('UiMessages') を定義するモジュール。
module TamaTsuzura.Client.I18n.Core
    ( UiMessages(..)
    ) where

import           Data.Text                          (Text)
import           TamaTsuzura.Client.I18n.Backup     (BackupZipUiMessages)
import           TamaTsuzura.Client.I18n.Documents
    ( OrganizeUiMessages
    , PaletteUiMessages
    , ShareUiMessages
    , TemplateUiMessages
    )
import           TamaTsuzura.Client.I18n.Editor
    ( EditorToolsUiMessages
    , MacroUiMessages
    , ShortcutUiMessages
    , WritingStatsUiMessages
    )
import           TamaTsuzura.Client.I18n.Revisions  (DiffUiMessages)
import           TamaTsuzura.Client.I18n.Settings
    ( AccountStorageUiMessages
    , PrefsSyncUiMessages
    , VersionUiMessages
    )
import           TamaTsuzura.Common.Display         (ResolvedLocale)

-- | クライアント UI の全表示文言を集約するメッセージカタログ。
-- 日英の動的言語切替に対応し、ビューおよび状態管理ロジックへ文字列を直書きせず本型経由で参照する。
data UiMessages = UiMessages
    { uiLocale                   :: !ResolvedLocale
      -- ^ このカタログが表す解決済みロケール (M70 Phase 3)
    , appTitle                   :: !Text
      -- ^ アプリケーション名
    , appSubtitle                :: !Text
      -- ^ ヘッダ副題
    , statusChecking             :: !Text
      -- ^ サーバ接続確認中のバッジ文言
    , statusOnline               :: !Text
      -- ^ サーバ接続正常時のバッジ文言
    , statusOffline              :: !Text
      -- ^ ブラウザオフライン時のバッジ文言
    , statusError                :: !Text
      -- ^ サーバ接続失敗時のバッジ文言
    , actionSyncNow              :: !Text
      -- ^ 未同期変更を手動同期するボタンラベル
    , actionSyncing              :: !Text
      -- ^ 未同期変更を同期中のボタンラベル
    , badgePendingSync           :: !Text
      -- ^ 未同期保存キュー待機中を示すバッジ文言
    , badgeLocalUnsynced         :: !Text
      -- ^ オフライン新規作成されたローカル仮 ID 文書を示すバッジ文言
    , badgeSyncConflict          :: !Text
      -- ^ 競合退避中を示すバッジ文言
    , syncStatusPendingPrefix    :: !Text
      -- ^ ヘッダの未同期件数バッジ接頭辞
    , syncStatusSyncingPrefix    :: !Text
      -- ^ ヘッダの同期中件数バッジ接頭辞
    , syncStatusConflictPrefix   :: !Text
      -- ^ ヘッダの競合件数バッジ接頭辞
    , offlineCacheBanner         :: !Text
      -- ^ オフラインキャッシュから一覧表示中である旨の案内バナー
    , noticeSavedOffline         :: !Text
      -- ^ オフライン未同期保存キューへの保存完了通知
    , noticeCreatedOffline       :: !Text
      -- ^ オフラインでの新規文書作成完了通知
    , noticeOfflineAuthRestored    :: !Text
      -- ^ オフライン起動時にキャッシュ済み認証情報で復元した通知
    , noticeOfflineAuthRevalidated :: !Text
      -- ^ オフライン認証状態からオンライン復帰して再認証に成功した通知
    , noticeLocalDocDiscarded      :: !Text
      -- ^ 未同期ローカル仮 ID 文書をローカルから削除した通知
    , noticeOpenedFromCache      :: !Text
      -- ^ オフラインキャッシュから文書を開いた際の通知
    , noticeSyncCompleted        :: !Text
      -- ^ 未同期変更の自動/手動同期完了通知
    , noticeConflictRecovered    :: !Text
      -- ^ 競合退避した変更を別文書として保存した際の通知
    , noticeConflictDismissed    :: !Text
      -- ^ 競合退避レコードを破棄した際の通知
    , conflictBannerPrefix       :: !Text
      -- ^ 競合退避バナーの案内文接頭辞
    , conflictTitleSuffix        :: !Text
      -- ^ 競合退避内容を別文書保存する際のタイトル接尾辞
    , actionRecoverConflictAsNew :: !Text
      -- ^ 競合退避されたローカル変更を別文書として保存するボタンラベル
    , actionApplyConflictLocal   :: !Text
      -- ^ 競合退避されたローカル変更をエディタへ反映するボタンラベル
    , actionDismissConflict      :: !Text
      -- ^ 競合退避レコードを破棄するボタンラベル
    , errSyncConflictReason      :: !Text
      -- ^ 409 競合退避時の標準理由文言
    , errSyncInTrashReason       :: !Text
      -- ^ ゴミ箱移動済み文書 (DocumentInTrash 409) への保存失敗時の退避理由文言
    , errSyncNotFoundReason      :: !Text
      -- ^ 404 同期失敗による退避時の標準理由文言
    , noticeOtherTabUpdated      :: !Text
      -- ^ 他タブで現在編集中の文書が更新されたことを知らせる注意通知
    , noticeOtherTabDeleted      :: !Text
      -- ^ 他タブで現在開いている文書が削除されたことを知らせる注意通知
    , noticeSwrServerUpdated     :: !Text
      -- ^ キャッシュ即時表示 (SWR) の裏検証でサーバ側に新しい版が見つかり、ローカル入力を保護中である通知 (M73 Phase 2)
    , noticeSwrServerTrashed     :: !Text
      -- ^ キャッシュ即時表示 (SWR) の裏検証でサーバ側のゴミ箱移動を検知し、ローカル入力を保護中である通知 (M73 Phase 2)
    , errSyncPermanentPrefix     :: !Text
      -- ^ 4xx 恒久エラーによる安全退避時の理由接頭辞
    , errOfflinePersistPrefix    :: !Text
      -- ^ IndexedDB 書き込み失敗時のエラー接頭辞
    , actionReload               :: !Text
      -- ^ 再読込ボタンラベル
    , actionNewDocument          :: !Text
      -- ^ 新規作成ボタンラベル
    , actionCreating             :: !Text
      -- ^ 新規作成実行中のボタンラベル
    , actionDismissError         :: !Text
      -- ^ エラー・確認バナーを閉じるボタンラベル
    , actionDismissNotice        :: !Text
      -- ^ 通知トーストを閉じるボタンのアクセシビリティラベル
    , actionBackToList           :: !Text
      -- ^ モバイルで一覧画面へ戻るボタンラベル
    , actionSave                 :: !Text
      -- ^ 明示的保存ボタンラベル
    , actionSaving               :: !Text
      -- ^ 保存中ボタンラベル
    , actionUndo                 :: !Text
      -- ^ 元に戻すボタンラベル
    , actionRedo                 :: !Text
      -- ^ やり直すボタンラベル
    , actionSearchToggle         :: !Text
      -- ^ エディタ内検索/置換パネル切替ボタンラベル
    , actionMetadataToggle       :: !Text
      -- ^ 整理設定 (フォルダ・タグ・形式) 折りたたみ切替ラベル
    , actionHistoryToggle        :: !Text
      -- ^ リビジョン履歴パネル開閉ボタンラベル
    , actionRefreshHistory       :: !Text
      -- ^ リビジョン履歴再読込ボタンラベル
    , actionLoadMoreHistory      :: !Text
      -- ^ リビジョン履歴の追加読み込みボタンラベル
    , actionLoadMoreDocuments    :: !Text
      -- ^ 文書一覧の次ページ追加読み込みボタンラベル
    , actionLoadingMoreDocuments :: !Text
      -- ^ 文書一覧の次ページ読み込み中ラベル
    , filterSortLabel            :: !Text
      -- ^ ソート順セレクトの aria-label
    , sortUpdatedDesc            :: !Text
      -- ^ 更新日時降順ラベル
    , sortUpdatedAsc             :: !Text
      -- ^ 更新日時昇順ラベル
    , sortCreatedDesc            :: !Text
      -- ^ 作成日時降順ラベル
    , sortCreatedAsc             :: !Text
      -- ^ 作成日時昇順ラベル
    , sortTitleAsc               :: !Text
      -- ^ タイトル昇順ラベル
    , sortTitleDesc              :: !Text
      -- ^ タイトル降順ラベル
    , actionCloseHistory         :: !Text
      -- ^ リビジョン履歴パネルを閉じるボタンラベル
    , actionRestoreRevision      :: !Text
      -- ^ 選択リビジョンへ復元するボタンラベル
    , actionRestoringRevision    :: !Text
      -- ^ 過去リビジョン復元実行中のボタンラベル
    , actionConfirmRestoreRev    :: !Text
      -- ^ 過去リビジョン復元を確定するボタンラベル
    , historyHeading             :: !Text
      -- ^ リビジョン履歴パネル見出し
    , historyCurrentBadge        :: !Text
      -- ^ 最新リビジョンを示すバッジ文言
    , historyLoadingList         :: !Text
      -- ^ リビジョン履歴一覧読み込み中メッセージ
    , historyLoadingDetail       :: !Text
      -- ^ リビジョン詳細読み込み中メッセージ
    , historyEmpty               :: !Text
      -- ^ 履歴が空のときのメッセージ
    , historySelectPrompt        :: !Text
      -- ^ リビジョン未選択時の案内メッセージ
    , historyTabBody             :: !Text
      -- ^ リビジョン詳細の本文タブラベル
    , historyTabDiff             :: !Text
      -- ^ リビジョン詳細の差分タブラベル
    , historyTabCompare          :: !Text
      -- ^ 任意 2 リビジョン比較タブラベル
    , historyCompareFromLabel    :: !Text
      -- ^ 比較元リビジョン選択ラベル
    , historyCompareToLabel      :: !Text
      -- ^ 比較先リビジョン選択ラベル
    , actionRunCompare           :: !Text
      -- ^ 比較実行ボタンラベル
    , historyCompareLoading      :: !Text
      -- ^ 比較結果読み込み中メッセージ
    , historyComparePrompt       :: !Text
      -- ^ 比較未実行時の案内メッセージ
    , historyCompareTitleChanged :: !Text
      -- ^ 比較でタイトル変更ありを示すバッジ
    , historyCompareFmtChanged   :: !Text
      -- ^ 比較でフォーマット変更ありを示すバッジ
    , actionOpenConflictMerge    :: !Text
      -- ^ 競合退避バナーの 3-way マージ解決ボタンラベル
    , mergeModalTitle            :: !Text
      -- ^ 3-way マージ解決モーダル見出し
    , mergeLoadingMessage        :: !Text
      -- ^ 3-way マージ用の共通祖先・サーバ最新版取得中メッセージ
    , mergeAutoCleanHint         :: !Text
      -- ^ 競合ゼロで自動マージ可能な旨の案内
    , mergeUnresolvedPrefix      :: !Text
      -- ^ 未解決競合件数表示の接頭辞
    , mergeActionAllOurs         :: !Text
      -- ^ 全競合へローカル採用を一括設定するボタンラベル
    , mergeActionAllTheirs       :: !Text
      -- ^ 全競合へサーバ採用を一括設定するボタンラベル
    , mergeActionNextConflict    :: !Text
      -- ^ 次の未解決競合カードへスクロール移動するボタンラベル
    , mergeCleanFoldedPrefix     :: !Text
      -- ^ 折りたたみ中の無競合行ブロック表示の接頭辞
    , mergeCleanFoldedSuffix     :: !Text
      -- ^ 折りたたみ中の無競合行ブロック表示の接尾辞
    , mergeActionExpandClean     :: !Text
      -- ^ 折りたたみ中の無競合ブロックを展開するボタンラベル
    , mergeActionCollapseClean   :: !Text
      -- ^ 展開済みの無競合ブロックを折りたたむボタンラベル
    , mergeChoiceOurs            :: !Text
      -- ^ 競合ブロックでローカルを採用するボタンラベル
    , mergeChoiceTheirs          :: !Text
      -- ^ 競合ブロックでサーバを採用するボタンラベル
    , mergeChoiceBothOursFirst   :: !Text
      -- ^ 競合ブロックでローカル→サーバの両方を残すボタンラベル
    , mergeChoiceBothTheirsFirst :: !Text
      -- ^ 競合ブロックでサーバ→ローカルの両方を残すボタンラベル
    , mergeChoiceBase            :: !Text
      -- ^ 競合ブロックで共通祖先へ戻すボタンラベル
    , mergeChoiceCustom          :: !Text
      -- ^ 競合ブロックを手動編集して採用するボタンラベル
    , mergeCustomPlaceholder     :: !Text
      -- ^ 手動編集テキストエリアのプレースホルダー
    , mergeMetadataHeading       :: !Text
      -- ^ 3-way マージモーダル内のメタデータ差異セクション見出し
    , mergeMetaTitleLabel        :: !Text
      -- ^ メタデータ競合行のタイトルラベル
    , mergeMetaFormatLabel       :: !Text
      -- ^ メタデータ競合行の形式ラベル
    , mergeMetaFolderLabel       :: !Text
      -- ^ メタデータ競合行のフォルダラベル
    , mergeMetaTagsLabel         :: !Text
      -- ^ メタデータ競合行のタグラベル
    , mergeMetaUnsetHint         :: !Text
      -- ^ フォルダ・タグ未設定時の表示文言
    , mergeLabelBase             :: !Text
      -- ^ 競合カード内の共通祖先ラベル
    , mergeLabelOurs             :: !Text
      -- ^ 競合カード内のローカル変更ラベル
    , mergeLabelTheirs           :: !Text
      -- ^ 競合カード内のサーバ変更ラベル
    , mergeEmptyBlockHint        :: !Text
      -- ^ 該当側が空 (削除/追加なし) である旨の表示
    , actionSaveMerged           :: !Text
      -- ^ マージ結果をサーバへ保存するボタンラベル
    , actionSavingMerged         :: !Text
      -- ^ マージ結果保存中のボタンラベル
    , noticeMergeSaved           :: !Text
      -- ^ 3-way マージ保存完了通知
    , noticeMergeReloaded        :: !Text
      -- ^ マージ保存時の連続 409 を受けて最新版で再マージした際の案内通知
    , errMergeUnresolved         :: !Text
      -- ^ 未解決の競合ブロックが残っている場合のエラー文言
    , historyDiffEmpty           :: !Text
      -- ^ 親リビジョンからの本文差分が空のときの案内文言
    , revBodyTruncatedNotice     :: !Text
      -- ^ 大容量リビジョン本文の先頭表示制限案内
    , diffTruncatedNotice        :: !Text
      -- ^ 大容量差分の表示行数制限案内
    , previewTruncatedNotice     :: !Text
      -- ^ 大容量 Markdown プレビューのブロック表示制限案内
    , actionShowMoreContent      :: !Text
      -- ^ 制限中のコンテンツをさらに表示するボタンラベル
    , actionShowAllContent       :: !Text
      -- ^ 制限中のコンテンツをすべて表示するボタンラベル
    , historyTrashedRestoreHint  :: !Text
      -- ^ ゴミ箱内文書でリビジョン復元が不可である旨の案内
    , historyCurrentVersionHint  :: !Text
      -- ^ 現在表示中の最新リビジョンである旨の案内
    , confirmRestoreRevTitle     :: !Text
      -- ^ 過去リビジョン復元確認モーダル見出し
    , confirmRestoreRevBody      :: !Text
      -- ^ 過去リビジョン復元確認モーダル本文
    , noticeRevisionRestored     :: !Text
      -- ^ 過去リビジョン復元完了通知
    , actionMoveToTrash          :: !Text
      -- ^ ゴミ箱へ移動ボタンラベル
    , actionDeleteLocalDoc       :: !Text
      -- ^ 未同期ローカル文書の完全削除ボタンラベル
    , actionRestore              :: !Text
      -- ^ ゴミ箱から復元ボタンラベル
    , actionPermanentDelete      :: !Text
      -- ^ 完全削除ボタンラベル
    , actionCancel               :: !Text
      -- ^ キャンセルボタンラベル
    , actionClearFilters         :: !Text
      -- ^ フィルタ解除ボタンラベル
    , actionSearchRun            :: !Text
      -- ^ 文書一覧検索実行ボタンラベル
    , actionDiscardAndContinue   :: !Text
      -- ^ 未保存変更を破棄して続行するボタンラベル
    , actionSaveAndContinue      :: !Text
      -- ^ 未保存変更を保存してから移動するボタンラベル
    , actionConfirmPermanentDel  :: !Text
      -- ^ 完全削除を確定するボタンラベル
    , actionImport               :: !Text
      -- ^ ファイルインポートボタンラベル
    , actionImporting            :: !Text
      -- ^ ファイルインポート中ボタンラベル
    , actionExport               :: !Text
      -- ^ ファイルエクスポートボタンラベル
    , actionExportConverted      :: !Text
      -- ^ 形式変換エクスポートモーダルを開くボタン
    , exportModalTitle           :: !Text
      -- ^ 形式変換エクスポートモーダルの見出し
    , exportModalDesc            :: !Text
      -- ^ 形式変換エクスポートモーダルの説明
    , exportTargetLabel          :: !Text
      -- ^ 出力形式選択ラベル
    , exportTargetOriginal       :: !Text
      -- ^ 原本そのまま出力選択肢
    , exportTargetHtml           :: !Text
      -- ^ スタンドアロン HTML 出力選択肢
    , exportTargetNarou          :: !Text
      -- ^ 小説家になろう向け出力選択肢
    , exportTargetKakuyomu       :: !Text
      -- ^ カクヨム向け出力選択肢
    , exportTargetAozora         :: !Text
      -- ^ 青空文庫向け出力選択肢
    , exportTargetPlainNoBouten  :: !Text
      -- ^ 汎用テキスト（傍点非対応）出力選択肢
    , exportBoutenLabel          :: !Text
      -- ^ テキスト出力時の傍点変換モード選択ラベル
    , exportBoutenPreset         :: !Text
      -- ^ 出力先の既定に従う選択肢
    , exportBoutenKakuyomu       :: !Text
      -- ^ カクヨム専用傍点記法選択肢
    , exportBoutenRubyDots       :: !Text
      -- ^ 1 文字ルビ展開選択肢
    , exportBoutenAozoraNote     :: !Text
      -- ^ 青空文庫注記選択肢
    , exportBoutenStrip          :: !Text
      -- ^ 傍点除去選択肢
    , exportHtmlBoutenLabel      :: !Text
      -- ^ HTML 出力時の傍点表現ラベル
    , exportHtmlBoutenCss        :: !Text
      -- ^ CSS 傍点描画選択肢
    , exportHtmlBoutenRubyDots   :: !Text
      -- ^ HTML 1 文字ルビ描画選択肢
    , exportHtmlBoutenStrip      :: !Text
      -- ^ HTML 傍点除去選択肢
    , exportStripMarkdownLabel   :: !Text
      -- ^ Markdown 装飾除去チェックボックスラベル
    , exportStripMarkdownHint    :: !Text
      -- ^ Markdown 装飾除去チェックボックス補足
    , actionExecuteExport        :: !Text
      -- ^ 変換エクスポート実行ボタン
    , actionCopyConvertedExport  :: !Text
      -- ^ 形式変換結果をクリップボードへコピーするボタン
    , actionDiscardDraft         :: !Text
      -- ^ ローカル未保存ドラフト破棄ボタンラベル
    , actionApplyDraft           :: !Text
      -- ^ 更新前ローカルドラフト適用ボタンラベル
    , actionRecoverOrphanDraft   :: !Text
      -- ^ 孤立ドラフトを新規文書として復元するボタンラベル
    , actionLogin                :: !Text
      -- ^ ログイン送信ボタンラベル
    , actionLoggingIn            :: !Text
      -- ^ ログイン処理中のボタンラベル
    , actionRegister             :: !Text
      -- ^ 新規ユーザー登録送信ボタンラベル
    , actionRegistering          :: !Text
      -- ^ 新規ユーザー登録処理中のボタンラベル
    , actionLogout               :: !Text
      -- ^ ログアウトボタンラベル
    , actionLoggingOut           :: !Text
      -- ^ ログアウト処理中のボタンラベル
    , actionDiscardAndLogout     :: !Text
      -- ^ 未保存変更を破棄してログアウトするボタンラベル
    , actionSaveAndLogout        :: !Text
      -- ^ 未保存変更を保存してからログアウトするボタンラベル
    , authCheckingMessage        :: !Text
      -- ^ 起動時のセッション確認中メッセージ
    , authTabLogin               :: !Text
      -- ^ 認証画面のログインタブラベル
    , authTabRegister            :: !Text
      -- ^ 認証画面の新規登録タブラベル
    , authLoginHeading           :: !Text
      -- ^ ログインフォーム見出し
    , authRegisterHeading        :: !Text
      -- ^ 新規登録フォーム見出し
    , authLoginLead              :: !Text
      -- ^ ログインフォーム案内文
    , authRegisterLead           :: !Text
      -- ^ 新規登録フォーム案内文
    , authUsernameLabel          :: !Text
      -- ^ ユーザー名入力欄ラベル
    , authUsernamePlaceholder    :: !Text
      -- ^ ユーザー名入力欄プレースホルダー
    , authUsernameHint           :: !Text
      -- ^ ユーザー名書式ヒント
    , authDisplayNameLabel       :: !Text
      -- ^ 表示名入力欄ラベル
    , authDisplayNamePlaceholder :: !Text
      -- ^ 表示名入力欄プレースホルダー
    , authPasswordLabel          :: !Text
      -- ^ パスワード入力欄ラベル
    , authPasswordPlaceholder    :: !Text
      -- ^ パスワード入力欄プレースホルダー
    , authPasswordHint           :: !Text
      -- ^ 新規登録時パスワード要件ヒント
    , authPasswordConfirmLabel   :: !Text
      -- ^ 確認用パスワード入力欄ラベル
    , authPasswordConfirmPh      :: !Text
      -- ^ 確認用パスワード入力欄プレースホルダー
    , actionShowPassword         :: !Text
      -- ^ パスワード入力欄を平文表示するトグルボタンラベル
    , actionHidePassword         :: !Text
      -- ^ パスワード入力欄をマスク表示へ戻すトグルボタンラベル
    , ariaShowPasswordSuffix     :: !Text
      -- ^ パスワード表示ボタンの aria-label 接尾辞 (対象欄ラベルと連結)
    , ariaHidePasswordSuffix     :: !Text
      -- ^ パスワード非表示ボタンの aria-label 接尾辞 (対象欄ラベルと連結)
    , noticeLoggedIn             :: !Text
      -- ^ ログイン完了通知
    , noticeRegistered           :: !Text
      -- ^ 新規ユーザー登録完了通知
    , noticeLoggedOut            :: !Text
      -- ^ ログアウト完了通知
    , confirmUnsavedLogoutBody   :: !Text
      -- ^ 未保存変更がある状態でログアウトする際の確認ダイアログ本文
    , confirmLogoutPendingTitle  :: !Text
      -- ^ 未同期保存または未解決競合が残っている状態でログアウトする際の確認ダイアログ見出し
    , confirmUnsavedLogoutPendingBody :: !Text
      -- ^ 未保存変更に加えて未同期保存・競合がある状態でログアウトする際の確認ダイアログ本文
    , confirmLogoutPendingOnlyBody    :: !Text
      -- ^ 未保存ドラフト・未同期保存・未解決競合が残っている状態でログアウトする際の確認ダイアログ本文
    , confirmLogoutCleanBody          :: !Text
      -- ^ 未保存・未同期変更がない状態で確認モーダル経由のオンラインログアウトを行う際の本文
    , actionLogoutAnyway         :: !Text
      -- ^ 未同期・競合が残っていてもそのままログアウトする確定ボタンラベル
    , tooltipLogoutOfflineLocal  :: !Text
      -- ^ オフライン中のローカルログアウトボタンのツールチップ
    , confirmOfflineLogoutTitle  :: !Text
      -- ^ オフライン中のローカルログアウト確認ダイアログ見出し
    , confirmOfflineLogoutBody   :: !Text
      -- ^ オフライン中に未同期変更なしでローカルログアウトする際の確認ダイアログ本文
    , confirmOfflineLogoutUnsyncedBody :: !Text
      -- ^ オフライン中に未保存・未同期変更ありでローカルログアウトする際の確認ダイアログ本文
    , actionOfflineLocalLogout   :: !Text
      -- ^ オフラインローカルログアウト確定ボタンラベル
    , noticeOfflineLocalLoggedOut :: !Text
      -- ^ オフラインローカルログアウト完了通知 (サーバ側セッション失効の案内を含む)
    , errOfflineAuthExpired      :: !Text
      -- ^ オフライン認証キャッシュの有効期限超過による自動復元拒否メッセージ
    , noticeSavedRetryImport     :: !Text
      -- ^ 保存後にインポートボタン再押下を案内する通知 (ユーザージェスチャ制限対策)
    , errInvalidCredentials      :: !Text
      -- ^ ログイン時のユーザー名・パスワード不一致エラー
    , errUsernameAlreadyExists   :: !Text
      -- ^ 新規登録時のユーザー名重複エラー
    , errRegistrationDisabled    :: !Text
      -- ^ 新規登録停止・拒否エラー (HTTP 403)
    , errSessionExpired          :: !Text
      -- ^ 認証済み操作中に HTTP 401 を受信した際のセッション期限切れ案内
    , errSessionSwitchedOtherTab :: !Text
      -- ^ 他タブでのログアウト・アカウント切替または応答ユーザー ID 不一致によるリセット案内
    , valUsernameTooShort        :: !Text
      -- ^ ユーザー名最小文字数不足の説明
    , valUsernameTooLong         :: !Text
      -- ^ ユーザー名最大文字数超過の説明
    , valUsernameInvalidFormat   :: !Text
      -- ^ ユーザー名書式違反の説明
    , valDisplayNameTooLong      :: !Text
      -- ^ 表示名最大文字数超過の説明
    , valDisplayNameControlChar  :: !Text
      -- ^ 表示名制御文字エラーの説明
    , valEmptyPassword           :: !Text
      -- ^ パスワード未入力エラーの説明
    , valPasswordTooShort        :: !Text
      -- ^ パスワード最小文字数不足の説明
    , valPasswordTooLong         :: !Text
      -- ^ パスワード最大バイト長超過の説明
    , valPasswordNullChar        :: !Text
      -- ^ パスワード NUL 文字混入エラーの説明
    , valPasswordMismatch        :: !Text
      -- ^ 確認用パスワード不一致の説明
    , badgeHasDraft              :: !Text
      -- ^ 文書一覧に表示する未保存ドラフト保有バッジ文言
    , draftStatePending          :: !Text
      -- ^ ローカルドラフト退避中インジケータ
    , draftStateSaved            :: !Text
      -- ^ ローカルドラフト退避済みインジケータ
    , draftStateFailed           :: !Text
      -- ^ ローカルドラフト退避失敗インジケータ
    , draftRestoredBanner        :: !Text
      -- ^ ローカル未保存ドラフト復元完了バナー文言
    , draftStaleBanner           :: !Text
      -- ^ サーバ側更新済み文書に対する未保存ドラフト存在警告バナー文言
    , draftTrashedBanner         :: !Text
      -- ^ ゴミ箱内文書に対する残存ドラフト案内バナー文言
    , draftOrphanedBanner        :: !Text
      -- ^ サーバ削除済み文書に対する孤立ドラフト救出バナー文言
    , tabActiveDocuments         :: !Text
      -- ^ 稼働中文書タブ文言
    , tabTrashDocuments          :: !Text
      -- ^ ゴミ箱タブ文言
    , modeEditLabel              :: !Text
      -- ^ 編集モードタブ文言
    , modeSplitLabel             :: !Text
      -- ^ 分割モードタブ文言
    , modePreviewLabel           :: !Text
      -- ^ プレビューモードタブ文言
    , documentsHeading           :: !Text
      -- ^ 文書一覧セクションの見出し
    , documentsCountUnit         :: !Text
      -- ^ 文書件数の単位 (例: @"件"@)
    , loadingDocuments           :: !Text
      -- ^ 文書一覧読み込み中メッセージ
    , loadingDocumentBody        :: !Text
      -- ^ 単一文書読み込み中メッセージ
    , emptyDocuments             :: !Text
      -- ^ 稼働中文書が 0 件のときの案内文言
    , emptyTrashDocuments        :: !Text
      -- ^ ゴミ箱が空のときの案内文言
    , emptyFilteredDocuments     :: !Text
      -- ^ フィルタ・検索条件に一致する文書がないときの案内文言
    , emptyEditorPrompt          :: !Text
      -- ^ 文書未選択時のエディタペイン案内文言
    , untitledDocument           :: !Text
      -- ^ タイトル未入力文書の代替表示名
    , formatMarkdownLabel        :: !Text
      -- ^ Markdown フォーマット表示名
    , formatPlainTextLabel       :: !Text
      -- ^ プレーンテキストフォーマット表示名
    , listSearchPlaceholder      :: !Text
      -- ^ 文書一覧検索欄のプレースホルダー
    , filterAllTags              :: !Text
      -- ^ タグフィルタ「すべて」選択肢
    , filterIncludeSubfolders    :: !Text
      -- ^ サブフォルダを含めるチェックボックスラベル
    , filterFolderLabel             :: !Text
      -- ^ フォルダフィルタのラベル（折りたたみ時サマリチップ接頭辞等）
    , filterTagLabel                :: !Text
      -- ^ タグフィルタのラベル
    , filterSummaryAriaLabel        :: !Text
      -- ^ 折りたたみ時の適用中絞り込み条件サマリのアクセシビリティラベル
    , actionToggleListFilters       :: !Text
      -- ^ 詳細フィルタ・フォルダ階層ツリー開閉トグルボタン表記
    , actionExpandListFiltersAria   :: !Text
      -- ^ 詳細フィルタ展開ボタンのアクセシビリティラベル
    , actionCollapseListFiltersAria :: !Text
      -- ^ 詳細フィルタ折りたたみボタンのアクセシビリティラベル
    , filterActiveCountSuffix       :: !Text
      -- ^ 詳細フィルタ適用件数の読み上げ接尾辞 (例: 「件適用中」)
    , fieldTitleLabel            :: !Text
      -- ^ 文書タイトル入力ラベル
    , fieldTitlePlaceholder      :: !Text
      -- ^ 文書タイトル入力プレースホルダー
    , fieldFormatLabel           :: !Text
      -- ^ 形式選択ラベル
    , fieldFolderLabel           :: !Text
      -- ^ フォルダ入力ラベル
    , fieldFolderPlaceholder     :: !Text
      -- ^ フォルダ入力プレースホルダー
    , folderSuggestionsAriaLabel :: !Text
      -- ^ 既存フォルダ候補グループのアクセシビリティラベル
    , fieldTagsLabel             :: !Text
      -- ^ タグ入力ラベル
    , fieldTagsPlaceholder       :: !Text
      -- ^ タグ入力プレースホルダー
    , tagSuggestionsAriaLabel    :: !Text
      -- ^ 既存タグ候補グループのアクセシビリティラベル
    , editorBodyPlaceholder      :: !Text
      -- ^ CodeMirror 6 本文プレースホルダー
    , stateSavedLabel            :: !Text
      -- ^ 保存済みインジケータ文言
    , stateUnsavedLabel          :: !Text
      -- ^ 未保存変更インジケータ文言
    , stateReadOnlyLabel         :: !Text
      -- ^ 読み取り専用インジケータ文言
    , trashReadOnlyBanner        :: !Text
      -- ^ ゴミ箱内文書閲覧時の案内バナー
    , previewEmptyHint           :: !Text
      -- ^ 本文が空のときのプレビュー表示案内
    , searchInputPlaceholder     :: !Text
      -- ^ エディタ内検索語プレースホルダー
    , replaceInputPlaceholder    :: !Text
      -- ^ エディタ内置換語プレースホルダー
    , searchCaseSensitiveLabel   :: !Text
      -- ^ 大文字・小文字を区別するボタンラベル
    , searchWholeWordLabel       :: !Text
      -- ^ 単語単位一致ボタンラベル
    , searchRegexLabel           :: !Text
      -- ^ 正規表現ボタンラベル
    , searchPrevLabel            :: !Text
      -- ^ 前の一致へ移動ラベル
    , searchNextLabel            :: !Text
      -- ^ 次の一致へ移動ラベル
    , searchReplaceLabel         :: !Text
      -- ^ 置換実行ボタンラベル
    , searchReplaceAllLabel      :: !Text
      -- ^ すべて置換ボタンラベル
    , searchToggleReplaceLabel   :: !Text
      -- ^ 置換入力欄の開閉ボタンラベル
    , searchNoMatches            :: !Text
      -- ^ 一致なしのときの表示文言
    , searchInvalidRegex         :: !Text
      -- ^ 正規表現エラー時の表示文言
    , actionDisplaySettings      :: !Text
      -- ^ 表示設定パネル開閉ボタンラベル
    , actionHeaderMenu           :: !Text
      -- ^ モバイルヘッダのオーバーフローメニュー開閉ボタンラベル
    , actionToolbarMore          :: !Text
      -- ^ モバイルエディタツールバーの「その他」メニュー開閉ボタンラベル
    , displayThemeLabel          :: !Text
      -- ^ 配色テーマ設定ラベル
    , displayThemeSystem         :: !Text
      -- ^ システム追従テーマラベル
    , displayThemeLight          :: !Text
      -- ^ ライトテーマラベル
    , displayThemeDark           :: !Text
      -- ^ ダークテーマラベル
    , displayFontSizeLabel       :: !Text
      -- ^ エディタ文字サイズ設定ラベル
    , displayFontSmall           :: !Text
      -- ^ 文字サイズ小ラベル
    , displayFontMedium          :: !Text
      -- ^ 文字サイズ標準ラベル
    , displayFontLarge           :: !Text
      -- ^ 文字サイズ大ラベル
    , displayLayoutDensityLabel  :: !Text
      -- ^ レイアウト密度設定ラベル
    , displayDensityAuto         :: !Text
      -- ^ レイアウト密度「自動」ラベル
    , displayDensityStandard     :: !Text
      -- ^ レイアウト密度「標準」ラベル
    , displayDensityCompact      :: !Text
      -- ^ レイアウト密度「コンパクト」ラベル
    , displayMobileToolbarLabel  :: !Text
      -- ^ スマートフォン操作バー配置設定ラベル
    , displayToolbarTop          :: !Text
      -- ^ 操作バー配置「上部」の短縮ボタンラベル
    , displayToolbarTopFull      :: !Text
      -- ^ 操作バー配置「上部（標準）」の完全名 (aria-label / title)
    , displayToolbarBottomRight  :: !Text
      -- ^ 操作バー配置「下部（右手）」の短縮ボタンラベル
    , displayToolbarBottomRightFull :: !Text
      -- ^ 操作バー配置「下部（右手）」の完全名 (aria-label / title)
    , displayToolbarBottomLeft   :: !Text
      -- ^ 操作バー配置「下部（左手）」の短縮ボタンラベル
    , displayToolbarBottomLeftFull :: !Text
      -- ^ 操作バー配置「下部（左手）」の完全名 (aria-label / title)
    , actionToggleMdHelper       :: !Text
      -- ^ Markdown 入力補助バー開閉ボタンの通常ラベル
    , actionShowMdHelper         :: !Text
      -- ^ Markdown 入力補助バーを表示する操作の aria-label / title
    , actionHideMdHelper         :: !Text
      -- ^ Markdown 入力補助バーを折りたたむ操作の aria-label / title
    , actionToggleMdHelperCompact :: !Text
      -- ^ Markdown 入力補助バー開閉ボタンのコンパクト記号ラベル
    , actionShowExtQuickBar      :: !Text
      -- ^ 拡張クイックバーを表示する操作の aria-label / title
    , actionHideExtQuickBar      :: !Text
      -- ^ 拡張クイックバーを折りたたむ操作の aria-label / title
    , extensionsHeadingCompact   :: !Text
      -- ^ 拡張クイックバートグルのコンパクト短縮ラベル
    , extQuickBarToggleOpenIcon  :: !Text
      -- ^ 拡張クイックバー展開中を示すトグル記号
    , extQuickBarToggleClosedIcon :: !Text
      -- ^ 拡張クイックバー折りたたみ中を示すトグル記号
    , actionNewDocumentCompact   :: !Text
      -- ^ 新規作成ボタンのコンパクト記号ラベル
    , actionCreatingCompact      :: !Text
      -- ^ 新規作成中のコンパクト記号ラベル
    , actionHeaderMenuCompact    :: !Text
      -- ^ ヘッダメニューボタンのコンパクト記号ラベル
    , actionBackToListCompact    :: !Text
      -- ^ 一覧へ戻るボタンのコンパクト記号ラベル
    , actionUndoCompact          :: !Text
      -- ^ 元に戻すボタンのコンパクト記号ラベル
    , actionRedoCompact          :: !Text
      -- ^ やり直すボタンのコンパクト記号ラベル
    , actionToolbarMoreCompact   :: !Text
      -- ^ ツールバー「その他」ボタンのコンパクト記号ラベル
    , modePreviewCompact         :: !Text
      -- ^ プレビュータブのコンパクト短縮ラベル
    , actionRestoreCompact       :: !Text
      -- ^ ゴミ箱文書復元ボタンのコンパクトラベル
    , actionPermanentDeleteCompact :: !Text
      -- ^ ゴミ箱文書完全削除ボタンのコンパクト短縮ラベル
    , mdHelperBarAriaLabel       :: !Text
      -- ^ Markdown 入力補助バーの aria-label
    , mdHelperH1                 :: !Text
      -- ^ 見出し1 入力補助ボタン
    , mdHelperH2                 :: !Text
      -- ^ 見出し2 入力補助ボタン
    , mdHelperBold               :: !Text
      -- ^ 太字 入力補助ボタン
    , mdHelperItalic             :: !Text
      -- ^ 斜体 入力補助ボタン
    , mdHelperBullet             :: !Text
      -- ^ 箇条書き 入力補助ボタン
    , mdHelperTask               :: !Text
      -- ^ チェックボックス 入力補助ボタン
    , mdHelperCode               :: !Text
      -- ^ インラインコード 入力補助ボタン
    , mdHelperQuote              :: !Text
      -- ^ 引用 入力補助ボタン
    , mdHelperLink               :: !Text
      -- ^ リンク 入力補助ボタン
    , mdHelperTable              :: !Text
      -- ^ テーブル 入力補助ボタン
    , mdHelperRuby               :: !Text
      -- ^ ルビ 入力補助ボタン
    , mdHelperBouten             :: !Text
      -- ^ 傍点 入力補助ボタン
    , mdHelperIndent             :: !Text
      -- ^ 字下げ 入力補助ボタン
    , mdHelperOutdent            :: !Text
      -- ^ 字上げ 入力補助ボタン
    , actionBulkExport           :: !Text
      -- ^ 全文書一括エクスポートボタンラベル
    , actionBulkExporting        :: !Text
      -- ^ 一括エクスポート実行中ラベル
    , noticeBulkExportCancelled  :: !Text
      -- ^ 一括エクスポートをキャンセルした際の通知文言
    , noticeBulkTrashCancelled   :: !Text
      -- ^ ゴミ箱一括操作キャンセル完了通知
    , actionCancelBulkTrash      :: !Text
      -- ^ 実行中のゴミ箱一括操作を中断するボタンラベル
    , actionRestoreAllTrash           :: !Text
      -- ^ ゴミ箱内の文書をすべて復元するボタンラベル
    , actionRestoreFilteredTrash      :: !Text
      -- ^ 検索・フィルタ適用中のゴミ箱文書を一括復元するボタンラベル
    , actionEmptyTrash                :: !Text
      -- ^ ゴミ箱を空にするボタンラベル
    , actionEmptyFilteredTrash        :: !Text
      -- ^ 検索・フィルタ適用中のゴミ箱文書を完全削除するボタンラベル
    , confirmEmptyTrashTitle          :: !Text
      -- ^ ゴミ箱を空にする確認ダイアログタイトル
    , confirmEmptyTrashBody           :: !Text
      -- ^ ゴミ箱を空にする確認ダイアログ本文
    , actionConfirmEmptyTrash         :: !Text
      -- ^ ゴミ箱を空にする確定ボタンラベル
    , confirmEmptyFilteredTrashTitle  :: !Text
      -- ^ 絞り込み中のゴミ箱完全削除確認ダイアログタイトル
    , confirmEmptyFilteredTrashBody   :: !Text
      -- ^ 絞り込み中のゴミ箱完全削除確認ダイアログ本文
    , actionConfirmEmptyFilteredTrash :: !Text
      -- ^ 絞り込み中のゴミ箱完全削除確定ボタンラベル
    , actionCopyCode                  :: !Text
      -- ^ プレビュー内コードブロックのコピーボタンラベル
    , actionCopyCodeAria              :: !Text
      -- ^ プレビュー内コードブロックのコピーボタン aria-label
    , noticeCodeCopied                :: !Text
      -- ^ コードブロックのコピー完了通知
    , noticeConvertedExportCopied     :: !Text
      -- ^ 形式変換結果のクリップボードコピー完了通知
    , errCopyFailedPrefix             :: !Text
      -- ^ クリップボードコピー失敗時のエラー接頭辞
    , noticeBulkExportEmpty      :: !Text
      -- ^ 一括エクスポート対象が 0 件のときの通知
    , noticeBulkExportPrefix     :: !Text
      -- ^ 一括エクスポート完了通知の接頭辞
    , noticeBulkExportSuffix     :: !Text
      -- ^ 一括エクスポート完了通知の接尾辞
    , noticeMultiImportSuffix    :: !Text
      -- ^ 複数ファイルインポート完了通知の接尾辞
    , noticeRestoreAllTrash      :: !Text
      -- ^ ゴミ箱一括復元完了通知の接尾辞
    , noticeEmptyTrash           :: !Text
      -- ^ ゴミ箱一括完全削除完了通知の接尾辞
    , noticeBulkFailCountPrefix  :: !Text
      -- ^ 一括操作の部分失敗件数表示の接頭辞
    , noticeBulkFailCountSuffix  :: !Text
      -- ^ 一括操作の部分失敗件数表示の接尾辞
    , noticeBulkFailDetailClose  :: !Text
      -- ^ 一括操作の部分失敗詳細の閉じ括弧
    , statsLinesUnit             :: !Text
      -- ^ ステータスバー行数単位
    , statsCharsUnit             :: !Text
      -- ^ ステータスバー文字数単位
    , statsCursorPrefix          :: !Text
      -- ^ ステータスバーカーソル位置接頭辞
    , extensionsHeading          :: !Text
      -- ^ 登録済み拡張機能ラベル
    , actionCommandPalette       :: !Text
      -- ^ 拡張コマンドパレット起動ボタンラベル
    , commandPaletteTitle        :: !Text
      -- ^ コマンドパレットモーダル見出し
    , commandPalettePlaceholder  :: !Text
      -- ^ コマンドパレット検索欄プレースホルダー
    , commandPaletteEmpty        :: !Text
      -- ^ 一致するコマンドがないときの案内文言
    , diffNoTrailingNewline      :: !Text
      -- ^ 差分ビューで末尾改行なしを示す注記文言
    , actionExtensionsToggle     :: !Text
      -- ^ 拡張機能管理パネル開閉ボタンラベル
    , actionCloseExtensions      :: !Text
      -- ^ 拡張機能管理パネルを閉じるボタンラベル
    , extensionsPanelHeading     :: !Text
      -- ^ 拡張機能管理パネル見出し
    , extensionsEnabledLabel     :: !Text
      -- ^ 拡張機能有効状態のラベル
    , extensionsDisabledLabel    :: !Text
      -- ^ 拡張機能無効状態のラベル
    , extensionsMarkdownOnly     :: !Text
      -- ^ Markdown 専用コマンドを示すバッジ文言
    , extensionsCatFormatting    :: !Text
      -- ^ 書式整形カテゴリ名
    , extensionsCatMarkdown      :: !Text
      -- ^ Markdown カテゴリ名
    , extensionsCatTextTransform :: !Text
      -- ^ テキスト変換カテゴリ名
    , extensionsTrashedHint      :: !Text
      -- ^ ゴミ箱内文書で拡張実行不可である旨の案内
    , extensionsNoDocHint        :: !Text
      -- ^ 文書未選択時に拡張設定パネルを開いた際の案内
    , errExtensionNotEnabled     :: !Text
      -- ^ 無効な拡張を実行しようとしたときのエラー
    , errExtensionUnsupportedFmt :: !Text
      -- ^ Markdown 専用コマンドをテキスト文書で実行しようとしたときのエラー
    , errExtensionNotFound       :: !Text
      -- ^ 拡張コマンドが見つからないときのエラー
    , errExtensionFailedPrefix   :: !Text
      -- ^ 拡張コマンド実行失敗時の接頭辞
    , noticeSaved                :: !Text
      -- ^ 保存完了通知
    , noticeMovedToTrash         :: !Text
      -- ^ ゴミ箱移動完了通知
    , noticeRestored             :: !Text
      -- ^ 復元完了通知
    , noticePermanentlyDeleted   :: !Text
      -- ^ 完全削除完了通知
    , noticeExtensionApplied     :: !Text
      -- ^ 拡張適用完了通知
    , noticeDraftRestored        :: !Text
      -- ^ 未保存ドラフト復元完了通知
    , noticeDraftDiscarded       :: !Text
      -- ^ 未保存ドラフト破棄完了通知
    , noticeExportedPrefix       :: !Text
      -- ^ エクスポート完了通知の接頭辞
    , noticeImportedPrefix       :: !Text
      -- ^ インポート完了通知の接頭辞
    , confirmUnsavedTitle        :: !Text
      -- ^ 未保存変更破棄確認モーダル見出し
    , confirmUnsavedBody         :: !Text
      -- ^ 未保存変更破棄確認モーダル本文
    , confirmPermanentDelTitle   :: !Text
      -- ^ 完全削除確認モーダル見出し
    , confirmSoftDeleteTitle     :: !Text
      -- ^ 未保存変更付き文書のゴミ箱移動確認モーダル見出し
    , confirmSoftDeleteBody      :: !Text
      -- ^ 未保存変更付き文書のゴミ箱移動確認モーダル本文
    , actionConfirmSoftDelete    :: !Text
      -- ^ 未保存変更を破棄してゴミ箱へ移動する確定ボタンラベル
    , confirmLocalDeleteTitle    :: !Text
      -- ^ 未同期ローカル文書の完全削除確認モーダル見出し
    , confirmLocalDeleteBody     :: !Text
      -- ^ 未同期ローカル文書の完全削除確認モーダル本文
    , actionConfirmLocalDelete   :: !Text
      -- ^ 未同期ローカル文書の完全削除確定ボタンラベル
    , confirmPermanentDelBody    :: !Text
      -- ^ 完全削除確認モーダル本文
    , errNetworkPrefix           :: !Text
      -- ^ ネットワークエラーの日本語説明接頭辞
    , errValidationPrefix        :: !Text
      -- ^ 入力検証エラーの日本語説明接頭辞
    , errUnauthorizedMessage     :: !Text
      -- ^ 401 未認証エラーの日本語説明
    , errForbiddenMessage        :: !Text
      -- ^ 403 認可・CSRF エラーの日本語説明
    , errNotFoundMessage            :: !Text
      -- ^ 404 エラーの日本語説明
    , errInvalidDocumentUrl         :: !Text
      -- ^ 不正な文書 URL へ直接アクセスされた際のエラー文言
    , errDeepLinkUnavailable        :: !Text
      -- ^ 指定 URL の文書が見つからないか現在ユーザーに閲覧権限がない際のエラー文言
    , errDeepLinkOfflineUnavailable :: !Text
      -- ^ オフライン状態で指定 URL の文書がローカルキャッシュに存在しない際のエラー文言
    , errConflictMessage         :: !Text
      -- ^ 409 エラーの日本語説明
    , errPayloadTooLarge         :: !Text
      -- ^ 413 エラーの日本語説明
    , errServerPrefix            :: !Text
      -- ^ サーバ・HTTP エラーの日本語説明接頭辞
    , errDecodeMessage           :: !Text
      -- ^ レスポンス解析失敗時の日本語説明
    , errDraftStoragePrefix      :: !Text
      -- ^ IndexedDB ドラフト操作失敗時の接頭辞
    , errExportFailedPrefix      :: !Text
      -- ^ ファイルエクスポート失敗時の接頭辞
    , errImportInvalidUtf8       :: !Text
      -- ^ UTF-8 以外のファイルインポート拒否時の説明
    , errImportFailedPrefix      :: !Text
      -- ^ ファイルインポート失敗時の接頭辞
    , valTitleTooLong            :: !Text
      -- ^ タイトル文字数上限超過の説明
    , valTitleControlChar        :: !Text
      -- ^ タイトル制御文字エラーの説明
    , valEmptyTag                :: !Text
      -- ^ 空タグエラーの説明
    , valTagTooLong              :: !Text
      -- ^ タグ文字数上限超過の説明
    , valTagControlChar          :: !Text
      -- ^ タグ制御文字エラーの説明
    , valTooManyTags             :: !Text
      -- ^ タグ個数上限超過の説明
    , valEmptyFolder             :: !Text
      -- ^ 空フォルダパスエラーの説明
    , valFolderTooLong           :: !Text
      -- ^ フォルダパス文字数上限超過の説明
    , valFolderTooDeep           :: !Text
      -- ^ フォルダ階層深さ上限超過の説明
    , valFolderInvalidSegment    :: !Text
      -- ^ フォルダパス不正セグメントエラーの説明
    , valSearchTooLong           :: !Text
      -- ^ 検索語文字数上限超過の説明
    , valSearchControlChar       :: !Text
      -- ^ 検索語制御文字エラーの説明
    , accountSettingsTitle           :: !Text
      -- ^ アカウント設定モーダル見出し
    , accountProfileSectionTitle     :: !Text
      -- ^ 表示名設定セクション見出し
    , accountSaveProfile             :: !Text
      -- ^ 表示名保存ボタンラベル
    , accountSavingProfile           :: !Text
      -- ^ 表示名保存中ボタンラベル
    , accountPasswordSectionTitle    :: !Text
      -- ^ パスワード変更セクション見出し
    , accountCurrentPasswordLabel    :: !Text
      -- ^ 現在のパスワード入力欄ラベル
    , accountNewPasswordLabel        :: !Text
      -- ^ 新しいパスワード入力欄ラベル
    , accountNewPasswordConfirmLabel :: !Text
      -- ^ 新しいパスワード確認入力欄ラベル
    , accountChangePassword          :: !Text
      -- ^ パスワード変更ボタンラベル
    , accountChangingPassword        :: !Text
      -- ^ パスワード変更中ボタンラベル
    , accountSessionsSectionTitle    :: !Text
      -- ^ セッション管理セクション見出し
    , accountSessionsHint            :: !Text
      -- ^ 全端末ログアウトの注意文言
    , accountRevokeAllSessions       :: !Text
      -- ^ 全端末からログアウトするボタンラベル
    , accountConfirmRevokeAll        :: !Text
      -- ^ 全端末ログアウト確定ボタンラベル
    , accountRevokingSessions        :: !Text
      -- ^ 全端末ログアウト処理中ボタンラベル
    , noticeProfileUpdated           :: !Text
      -- ^ 表示名更新完了通知
    , noticePasswordChanged          :: !Text
      -- ^ パスワード変更完了通知
    , noticeAllSessionsRevoked       :: !Text
      -- ^ 全端末セッション失効完了通知
    , errCurrentPasswordIncorrect    :: !Text
      -- ^ 現在のパスワード不一致エラー
    , errRateLimitedMessage          :: !Text
      -- ^ 429 Too Many Requests レート制限エラー
    , actionShortcutsHelp            :: !Text
      -- ^ ショートカット一覧ヘルプ起動ボタンラベル
    , shortcutsModalTitle            :: !Text
      -- ^ ショートカット一覧モーダル見出し
    , shortcutsModalSubtitle         :: !Text
      -- ^ ショートカット一覧モーダル補足説明
    , shortcutsModalClose            :: !Text
      -- ^ ショートカット一覧モーダルを閉じるボタンラベル
    , shortcutsBrowserReservedNote   :: !Text
      -- ^ ブラウザ予約キーが優先される場合の代替操作案内
    , shortcutsCatGeneral            :: !Text
      -- ^ ショートカットカテゴリ: 基本・検索操作
    , shortcutsCatInline             :: !Text
      -- ^ ショートカットカテゴリ: インライン装飾
    , shortcutsCatBlock              :: !Text
      -- ^ ショートカットカテゴリ: 見出し・段落・リスト
    , shortcutsCatRuby               :: !Text
      -- ^ ショートカットカテゴリ: ルビ・傍点
    , shortcutsCatViewTools          :: !Text
      -- ^ ショートカットカテゴリ: 表示・ツール
    , shortcutLabelSave              :: !Text
      -- ^ ショートカット名: 保存
    , shortcutLabelUndo              :: !Text
      -- ^ ショートカット名: 元に戻す
    , shortcutLabelRedo              :: !Text
      -- ^ ショートカット名: やり直す
    , shortcutLabelFind              :: !Text
      -- ^ ショートカット名: 文書内検索
    , shortcutLabelReplace           :: !Text
      -- ^ ショートカット名: 検索と置換
    , shortcutLabelFindNext          :: !Text
      -- ^ ショートカット名: 次の一致へ移動
    , shortcutLabelFindPrev          :: !Text
      -- ^ ショートカット名: 前の一致へ移動
    , shortcutLabelBold              :: !Text
      -- ^ ショートカット名: 太字
    , shortcutLabelItalic            :: !Text
      -- ^ ショートカット名: 斜体
    , shortcutLabelStrikethrough     :: !Text
      -- ^ ショートカット名: 取り消し線
    , shortcutLabelInlineCode        :: !Text
      -- ^ ショートカット名: インラインコード
    , shortcutLabelLink              :: !Text
      -- ^ ショートカット名: リンクを挿入
    , shortcutLabelNormalText        :: !Text
      -- ^ ショートカット名: 標準テキスト (見出し解除)
    , shortcutLabelHeading1          :: !Text
      -- ^ ショートカット名: 見出し 1
    , shortcutLabelHeading2          :: !Text
      -- ^ ショートカット名: 見出し 2
    , shortcutLabelHeading3          :: !Text
      -- ^ ショートカット名: 見出し 3
    , shortcutLabelHeading4          :: !Text
      -- ^ ショートカット名: 見出し 4
    , shortcutLabelHeading5          :: !Text
      -- ^ ショートカット名: 見出し 5
    , shortcutLabelHeading6          :: !Text
      -- ^ ショートカット名: 見出し 6
    , shortcutLabelOrderedList       :: !Text
      -- ^ ショートカット名: 番号付きリスト
    , shortcutLabelBulletList        :: !Text
      -- ^ ショートカット名: 箇条書きリスト
    , shortcutLabelChecklist         :: !Text
      -- ^ ショートカット名: チェックリスト
    , shortcutLabelToggleTaskDone    :: !Text
      -- ^ ショートカット名: タスク完了状態の切替 ([ ] <-> [x])
    , shortcutLabelBlockquote        :: !Text
      -- ^ ショートカット名: 引用
    , shortcutLabelIndentMore        :: !Text
      -- ^ ショートカット名: 字下げ (インデント増)
    , shortcutLabelIndentLess        :: !Text
      -- ^ ショートカット名: 字上げ (インデント減)
    , shortcutLabelRuby              :: !Text
      -- ^ ショートカット名: ルビを挿入
    , shortcutLabelBouten            :: !Text
      -- ^ ショートカット名: 傍点を切り替え
    , shortcutLabelTogglePreview     :: !Text
      -- ^ ショートカット名: 編集 / プレビュー切替
    , shortcutLabelCommandPalette    :: !Text
      -- ^ ショートカット名: 拡張コマンドパレット
    , shortcutLabelShortcutsHelp     :: !Text
      -- ^ ショートカット名: ショートカット一覧を表示
    , shortcutNoteIndentFallback     :: !Text
      -- ^ 字下げ・字上げショートカットのブラウザ予約キー代替注記
    , shortcutNotePaletteFallback    :: !Text
      -- ^ コマンドパレットショートカットの代替起動注記
    , shortcutUi                     :: !ShortcutUiMessages
      -- ^ ショートカットカスタマイズ UI・プレースホルダー分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , versionUi                      :: !VersionUiMessages
      -- ^ バージョン情報・Service Worker 稼働状態モーダル用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , macroUi                        :: !MacroUiMessages
      -- ^ キーボードマクロ録画・再生・スロット管理 UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , writingStatsUi                 :: !WritingStatsUiMessages
      -- ^ 執筆統計ポップオーバー・選択文字数・目標進捗 UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , editorToolsUi                  :: !EditorToolsUiMessages
      -- ^ 不可視文字可視化・コード折りたたみ・アウトライン UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , paletteUi                      :: !PaletteUiMessages
      -- ^ 文書クイックスイッチャーおよび拡張コマンドパレット用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , organizeUi                     :: !OrganizeUiMessages
      -- ^ ピン留め・折りたたみフォルダ階層ツリー・文書複製 UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , backupZipUi                    :: !BackupZipUiMessages
      -- ^ JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , diffUi                         :: !DiffUiMessages
      -- ^ 保存前差分モーダル・Unified/Side-by-Side 切替・コンテキスト行数切替用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , prefsSyncUi                    :: !PrefsSyncUiMessages
      -- ^ 設定マルチ端末同期ステータス・端末分離トグル・マクロ／ショートカット JSON 入出力 UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , templateUi                     :: !TemplateUiMessages
      -- ^ 文書テンプレート管理・変数展開新規作成 UI 用分割文言 (M66 Phase 3)
    , accountStorageUi               :: !AccountStorageUiMessages
      -- ^ ストレージ使用量・クォータ・ローカルキャッシュ・ゴミ箱自動削除 UI 用分割文言 (M71 Phase 1)
    , shareUi                        :: !ShareUiMessages
      -- ^ 読み取り専用公開リンク共有モーダル・公開閲覧ビュー用分割文言 (M71 Phase 3)
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show UiMessages
#endif
