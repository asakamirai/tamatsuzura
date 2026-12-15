{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.I18n
    ( ResolvedLocale(..)
    , localeCode
    , parseBrowserLocale
    , isEnglishMessages
    , UiMessages(..)
    , ShortcutUiMessages(..)
    , VersionUiMessages(..)
    , MacroUiMessages(..)
    , WritingStatsMessages(..)
    , EditorToolsMessages(..)
    , PaletteUiMessages(..)
    , OrganizeUiMessages(..)
    , BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , PrefsSyncUiMessages(..)
    , TemplateUiMessages(..)
    , AccountStorageUiMessages(..)
    , ShareUiMessages(..)
    , jaMessages
    , formatDocumentFormat
    , formatExtensionCategory
    , formatExtensionError
    , localizeExtensionName
    , localizeExtensionDescription
    , localizeCommandLabel
    , localizeCommandDescription
    , localizeParamLabel
    , localizeParamOptionLabel
    , localizeParamPlaceholder
    , localizeExtensionSummary
    , formatApiClientError
    , formatLoginApiError
    , formatRegisterApiError
    , formatValidationError
    , formatFileImportError
    , formatExportSiteWarning
    , formatBackupParseError
    , formatBackupEntryIssue
    , formatCountEn
    , formatParen
    , formatQuoted
    , formatFilterActiveAria
    , formatMacroExtStepLabel
    , formatDocumentsCount
    , formatBulkSelectedCount
    , formatSearchHitCount
    , formatPaletteMatchesCount
    , formatRecStepsCount
    , formatMacroRecordStoppedNotice
    , formatMacroReplayNotice
    , formatBulkFailNotice
    , formatLintFixAllNotice
    , formatMergeCleanFolded
    , formatGoToLinePrompt
    , formatGoToLineConfirm
    , formatRestoreIssuesMore
    , formatReadingTime
    , formatManuscriptPages
    , formatStorageBytes
    , formatStorageDocsRatio
    , formatStorageBytesBreakdown
    , formatStorageRevisionLimit
    , formatLocalCacheSummary
    , formatBrowserStorageEstimate
    , formatTrashRetentionSavedNotice
    , formatTrashRetentionCustomLabel
    , formatTrashRemainingBadge
    , formatOtherSessionsRevokedNotice
    ) where

import           Data.Int                        (Int64)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Client.Api          (ApiClientError(..))
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryError(..)
    , BackupEntryIssue(..)
    , BackupParseError(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportSiteWarningKind(..)
    , FileImportError(..)
    )
import           TamaTsuzura.Common.Api          (ApiError(..), ApiErrorCode(..))
import           TamaTsuzura.Common.Document     (DocumentFormat(..))
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation   (ValidationError(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId(..)
    , ExtensionCategory(..)
    , ExtensionCommandInfo(..)
    , ExtensionError(..)
    , ExtensionId(..)
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    )

-- | 解決済みの UI 表示ロケール (M70 Phase 3)。
data ResolvedLocale
    = ResolvedLocaleJa
      -- ^ 日本語 UI
    | ResolvedLocaleEn
      -- ^ 英語 UI
    deriving (Eq, Ord, Enum, Bounded, Show)

-- | 解決済みロケールを BCP 47 言語コード (@"ja"@ / @"en"@) へ変換する。
localeCode :: ResolvedLocale -> Text
localeCode ResolvedLocaleJa = "ja"
localeCode ResolvedLocaleEn = "en"

-- | ブラウザから取得したロケール文字列（例: @"en-US"@, @"ja-JP"@）を 'ResolvedLocale' へ正規化する。
-- 日本語優先設計のため、@"en"@ / @"en-*"@ 以外は 'ResolvedLocaleJa' へフォールバックする。
parseBrowserLocale :: Text -> ResolvedLocale
parseBrowserLocale raw =
    let norm :: Text
        norm = Txt.toLower (Txt.strip raw)
    in  if norm == "en" || Txt.isPrefixOf "en-" norm || Txt.isPrefixOf "en_" norm
            then ResolvedLocaleEn
            else ResolvedLocaleJa

-- | 'UiMessages' が英語ロケールカタログかを判定する。
isEnglishMessages :: UiMessages -> Bool
isEnglishMessages msgs = msgs.uiLocale == ResolvedLocaleEn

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
    , errExtensionTocNoHeadings  :: !Text
      -- ^ 目次 (TOC) 生成で見出しが見つからない際のエラー
    , extTrimName                :: !Text
      -- ^ 同梱拡張 trim-trailing-spaces の表示名
    , extTrimDesc                :: !Text
      -- ^ 同梱拡張 trim-trailing-spaces の説明
    , extTrimCmdTrimLabel        :: !Text
      -- ^ trim コマンドのラベル
    , extTrimCmdTrimDesc         :: !Text
      -- ^ trim コマンドの説明
    , extTrimCmdTrimSummary      :: !Text
      -- ^ trim コマンドの完了通知
    , extTrimCmdBlankLabel       :: !Text
      -- ^ normalize-blank-lines コマンドのラベル
    , extTrimCmdBlankDesc        :: !Text
      -- ^ normalize-blank-lines コマンドの説明
    , extTrimCmdBlankSummary     :: !Text
      -- ^ normalize-blank-lines コマンドの完了通知
    , extTrimParamMaxBlanks      :: !Text
      -- ^ max_blank_lines パラメータのラベル
    , extTrimOptBlank1           :: !Text
      -- ^ max_blank_lines=1 の選択肢ラベル
    , extTrimOptBlank2           :: !Text
      -- ^ max_blank_lines=2 の選択肢ラベル
    , extMdName                  :: !Text
      -- ^ 同梱拡張 markdown-formatter の表示名
    , extMdDesc                  :: !Text
      -- ^ 同梱拡張 markdown-formatter の説明
    , extMdCmdFormatLabel        :: !Text
      -- ^ format-markdown コマンドのラベル
    , extMdCmdFormatDesc         :: !Text
      -- ^ format-markdown コマンドの説明
    , extMdCmdFormatSummary      :: !Text
      -- ^ format-markdown コマンドの完了通知
    , extMdParamMarker           :: !Text
      -- ^ list_marker パラメータのラベル
    , extMdOptHyphen             :: !Text
      -- ^ list_marker=- の選択肢ラベル
    , extMdOptAsterisk           :: !Text
      -- ^ list_marker=* の選択肢ラベル
    , extMdCmdTocLabel           :: !Text
      -- ^ insert-toc コマンドのラベル
    , extMdCmdTocDesc            :: !Text
      -- ^ insert-toc コマンドの説明
    , extMdCmdTocSummary         :: !Text
      -- ^ insert-toc コマンドの完了通知
    , extMdParamMaxDepth         :: !Text
      -- ^ max_depth パラメータのラベル
    , extMdOptDepth2             :: !Text
      -- ^ max_depth=2 の選択肢ラベル
    , extMdOptDepth3             :: !Text
      -- ^ max_depth=3 の選択肢ラベル
    , extMdOptDepth4             :: !Text
      -- ^ max_depth=4 の選択肢ラベル
    , extTransformName           :: !Text
      -- ^ 同梱拡張 text-transform の表示名
    , extTransformDesc           :: !Text
      -- ^ 同梱拡張 text-transform の説明
    , extTransformCmdSortLabel   :: !Text
      -- ^ sort-lines コマンドのラベル
    , extTransformCmdSortDesc    :: !Text
      -- ^ sort-lines コマンドの説明
    , extTransformCmdSortAscSummary :: !Text
      -- ^ sort-lines (昇順) の完了通知
    , extTransformCmdSortDescSummary :: !Text
      -- ^ sort-lines (降順) の完了通知
    , extTransformParamOrder     :: !Text
      -- ^ order パラメータのラベル
    , extTransformOptAsc         :: !Text
      -- ^ order=asc の選択肢ラベル
    , extTransformOptDesc        :: !Text
      -- ^ order=desc の選択肢ラベル
    , extTransformCmdDedupeLabel :: !Text
      -- ^ dedupe-lines コマンドのラベル
    , extTransformCmdDedupeDesc  :: !Text
      -- ^ dedupe-lines コマンドの説明
    , extTransformCmdDedupeSummary :: !Text
      -- ^ dedupe-lines コマンドの完了通知
    , extTransformCmdAlnumLabel  :: !Text
      -- ^ normalize-fullwidth-alnum コマンドのラベル
    , extTransformCmdAlnumDesc   :: !Text
      -- ^ normalize-fullwidth-alnum コマンドの説明
    , extTransformCmdAlnumSummary :: !Text
      -- ^ normalize-fullwidth-alnum コマンドの完了通知
    , extRubyName                 :: !Text
      -- ^ ルビ・傍点変換拡張: 名称
    , extRubyDesc                 :: !Text
      -- ^ ルビ・傍点変換拡張: 説明
    , extRubyCmdNormLabel         :: !Text
      -- ^ ルビ・傍点変換拡張: 統一コマンド名
    , extRubyCmdNormDesc          :: !Text
      -- ^ ルビ・傍点変換拡張: 統一コマンド説明
    , extRubyCmdNormSummary       :: !Text
      -- ^ ルビ・傍点変換拡張: 統一コマンド完了サマリ
    , extRubyParamStyle           :: !Text
      -- ^ ルビ・傍点変換拡張: ルビ記法パラメータラベル
    , extRubyOptAozoraAuto        :: !Text
      -- ^ ルビ・傍点変換拡張: 青空標準選択肢
    , extRubyOptAozoraExplicit    :: !Text
      -- ^ ルビ・傍点変換拡張: 青空明示選択肢
    , extRubyOptHalfPipe          :: !Text
      -- ^ ルビ・傍点変換拡張: 半角パイプ選択肢
    , extRubyOptBrace             :: !Text
      -- ^ ルビ・傍点変換拡張: Markdown 拡張選択肢
    , extRubyParamBouten          :: !Text
      -- ^ ルビ・傍点変換拡張: 傍点変換パラメータラベル
    , extRubyOptBoutenKeep        :: !Text
      -- ^ ルビ・傍点変換拡張: カクヨム傍点維持選択肢
    , extRubyOptBoutenDots        :: !Text
      -- ^ ルビ・傍点変換拡張: 1 文字ルビ展開選択肢
    , extRubyOptBoutenNote        :: !Text
      -- ^ ルビ・傍点変換拡張: 青空傍点注記選択肢
    , extRubyOptBoutenStrip       :: !Text
      -- ^ ルビ・傍点変換拡張: 傍点除去選択肢
    , extRubyCmdStripLabel        :: !Text
      -- ^ ルビ・傍点変換拡張: 除去コマンド名
    , extRubyCmdStripDesc         :: !Text
      -- ^ ルビ・傍点変換拡張: 除去コマンド説明
    , extRubyCmdStripRubySummary  :: !Text
      -- ^ ルビ・傍点変換拡張: ルビのみ除去サマリ
    , extRubyCmdStripAllSummary   :: !Text
      -- ^ ルビ・傍点変換拡張: ルビ・傍点除去サマリ
    , extRubyParamStripBouten     :: !Text
      -- ^ ルビ・傍点変換拡張: 傍点除去パラメータラベル
    , extRubyOptKeepBouten        :: !Text
      -- ^ ルビ・傍点変換拡張: 傍点維持選択肢
    , extRubyOptStripBouten       :: !Text
      -- ^ ルビ・傍点変換拡張: 傍点も除去選択肢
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
    , writingStatsUi                 :: !WritingStatsMessages
      -- ^ 執筆統計ポップオーバー・選択文字数・目標進捗 UI 用分割文言 (UiMessages レコード幅肥大化を抑止するため分離)
    , editorToolsUi                  :: !EditorToolsMessages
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

-- | バージョン情報・デプロイ更新日時・Service Worker 稼働状態モーダル用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data VersionUiMessages = VersionUiMessages
    { actionOpenVersionInfo             :: !Text
      -- ^ 「表示」設定パネル末尾に配置するバージョン情報モーダル起動ボタン
    , versionModalTitle                 :: !Text
      -- ^ モーダル見出し
    , versionModalLead                  :: !Text
      -- ^ モーダル冒頭の補助説明
    , versionSectionClient              :: !Text
      -- ^ クライアント情報セクション見出し
    , versionSectionServer              :: !Text
      -- ^ サーバ情報セクション見出し
    , versionSectionSw                  :: !Text
      -- ^ Service Worker / 更新状態セクション見出し
    , versionFieldCommit                :: !Text
      -- ^ 項目ラベル: コミット
    , versionFieldCommitDate            :: !Text
      -- ^ 項目ラベル: 最終コミット日時
    , versionFieldBuiltAt               :: !Text
      -- ^ 項目ラベル: ビルド日時
    , versionFieldDeployedAt            :: !Text
      -- ^ 項目ラベル: デプロイ日時
    , versionFieldCacheVersion          :: !Text
      -- ^ 項目ラベル: キャッシュ世代
    , versionFieldSwState               :: !Text
      -- ^ 項目ラベル: Service Worker 状態
    , versionFieldSwScope               :: !Text
      -- ^ 項目ラベル: 登録スコープ
    , versionFieldSwPendingUpdate       :: !Text
      -- ^ 項目ラベル: 待機中の更新
    , versionFieldSwCaches              :: !Text
      -- ^ 項目ラベル: 利用中キャッシュ
    , versionValueUnknown               :: !Text
      -- ^ 未設定・取得不可時の既定表示
    , versionMatchBadge                 :: !Text
      -- ^ クライアントとサーバのバージョンが一致している場合の表示
    , versionMismatchCommitWarn         :: !Text
      -- ^ コミットハッシュ不一致時の警告文言
    , versionMismatchDeployWarn         :: !Text
      -- ^ デプロイ日時不一致時の警告文言
    , versionMismatchBothWarn           :: !Text
      -- ^ コミットおよびデプロイ日時双方が不一致時の警告文言
    , versionServerLoading              :: !Text
      -- ^ サーバ情報取得中メッセージ
    , versionServerUnauthenticated      :: !Text
      -- ^ 未ログイン時のサーバ情報欄案内
    , versionServerOffline              :: !Text
      -- ^ オフライン時のサーバ情報欄案内
    , versionServerErrorPrefix          :: !Text
      -- ^ サーバ情報取得失敗時の前置メッセージ
    , versionSwStateActive              :: !Text
      -- ^ SW 状態: 有効 (制御中)
    , versionSwStateRegistered          :: !Text
      -- ^ SW 状態: 登録済み (未制御 / 次回再読み込みで有効)
    , versionSwStateNotRegistered       :: !Text
      -- ^ SW 状態: 未登録
    , versionSwStateUnsupported         :: !Text
      -- ^ SW 状態: 非対応または非 HTTPS 環境
    , versionSwPendingWaiting           :: !Text
      -- ^ 待機中更新: あり (更新バナーから適用可能)
    , versionSwPendingInstalling        :: !Text
      -- ^ 待機中更新: インストール中
    , versionSwPendingNone              :: !Text
      -- ^ 待機中更新: なし
    , versionSwCachesNone               :: !Text
      -- ^ キャッシュ一覧が空のときの表示
    , versionActionRefresh              :: !Text
      -- ^ バージョン・SW 情報の再取得ボタン
    , versionActionCheckSwUpdate        :: !Text
      -- ^ 手動 Service Worker 更新確認ボタン
    , versionActionCheckingSwUpdate     :: !Text
      -- ^ 手動 Service Worker 更新確認中ボタンラベル
    , versionActionClose                :: !Text
      -- ^ モーダルを閉じるボタン
    , versionSwCheckUpToDate            :: !Text
      -- ^ 更新確認結果: 最新
    , versionSwCheckUpdateAvailable     :: !Text
      -- ^ 更新確認結果: 新バージョン検出
    , versionSwCheckOffline             :: !Text
      -- ^ 更新確認結果: オフラインのため実行不可
    , versionSwCheckNotRegistered       :: !Text
      -- ^ 更新確認結果: Service Worker 未登録
    , versionSwCheckUnsupported         :: !Text
      -- ^ 更新確認結果: 非対応環境
    , versionSwCheckFailedPrefix        :: !Text
      -- ^ 更新確認結果: 失敗前置メッセージ
    , versionActionRebuildCache         :: !Text
      -- ^ キャッシュ再構築開始ボタンラベル
    , versionActionRebuildingCache      :: !Text
      -- ^ キャッシュ再構築実行中ボタンラベル
    , versionRebuildConfirmPrompt       :: !Text
      -- ^ キャッシュ再構築インライン確認メッセージ (IndexedDB ドラフト保護の明示)
    , versionRebuildUnsavedWarn         :: !Text
      -- ^ 未保存変更または保存処理中がある場合の追加警告文言
    , versionRebuildConfirmAction       :: !Text
      -- ^ キャッシュ再構築確定ボタンラベル
    , versionRebuildCancelAction        :: !Text
      -- ^ キャッシュ再構築キャンセルボタンラベル
    , versionRebuildOutcomeReloading    :: !Text
      -- ^ キャッシュ再構築結果: 消去完了・再読み込み中
    , versionRebuildOutcomeOffline      :: !Text
      -- ^ キャッシュ再構築結果: オフラインのため中断
    , versionRebuildOutcomeFailedPrefix :: !Text
      -- ^ キャッシュ再構築結果: 失敗前置メッセージ
    } deriving (Eq)

-- | ショートカットカスタマイズ UI・検証エラー・動的プレースホルダー用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data ShortcutUiMessages = ShortcutUiMessages
    { editorPlaceholderPlain          :: !Text
      -- ^ 本文プレースホルダーの基本文言 (ショートカット案内なしフォールバック)
    , editorPlaceholderOpenParen      :: !Text
      -- ^ 本文プレースホルダーのショートカット案内開始括弧
    , editorPlaceholderCloseParen     :: !Text
      -- ^ 本文プレースホルダーのショートカット案内終了括弧
    , editorPlaceholderSep            :: !Text
      -- ^ 本文プレースホルダーのショートカット案内区切り
    , editorPlaceholderSaveAction     :: !Text
      -- ^ 本文プレースホルダーの保存キー後ろ文言 (区切りなし)
    , editorPlaceholderFindAction     :: !Text
      -- ^ 本文プレースホルダーの検索キー後ろ文言 (区切りなし)
    , editorPlaceholderHelpAction     :: !Text
      -- ^ 本文プレースホルダーのヘルプキー後ろ文言 (括弧なし)
    , shortcutsEditModeEnter          :: !Text
      -- ^ ショートカットモーダル: 編集モード開始ボタン
    , shortcutsEditModeDone           :: !Text
      -- ^ ショートカットモーダル: 編集モード終了ボタン
    , shortcutsResetAll               :: !Text
      -- ^ ショートカットモーダル: 全設定を既定へ戻すボタン
    , shortcutsActionChange           :: !Text
      -- ^ ショートカット編集行: キー変更 (録音開始) ボタン
    , shortcutsActionDisable          :: !Text
      -- ^ ショートカット編集行: 無効化ボタン (標準操作)
    , shortcutsActionClear            :: !Text
      -- ^ ショートカット編集行: 割り当て解除ボタン (拡張コマンド)
    , shortcutsActionResetOne         :: !Text
      -- ^ ショートカット編集行: 個別リセットボタン
    , shortcutsActionCancelRecord     :: !Text
      -- ^ ショートカット録音中: キャンセルボタン
    , shortcutsActionConfirmOverwrite :: !Text
      -- ^ ショートカット競合時: 上書き適用ボタン
    , shortcutsActionConfirmReset     :: !Text
      -- ^ ショートカット個別リセット競合時: 既定に戻す確定ボタン
    , shortcutsResetConflictSuffix    :: !Text
      -- ^ 個別リセット時の重複競合警告の末尾文言
    , shortcutsResetAllConfirmPrompt  :: !Text
      -- ^ 全ショートカット一括リセット確認バーの案内文言
    , shortcutsResetAllConfirmAction  :: !Text
      -- ^ 全ショートカット一括リセット確認バーの実行ボタン
    , shortcutsBadgeCustomized        :: !Text
      -- ^ ショートカット状態バッジ: 変更済み
    , shortcutsBadgeDisabled          :: !Text
      -- ^ ショートカット状態バッジ: 無効
    , shortcutsBadgeFixed             :: !Text
      -- ^ ショートカット状態バッジ: 固定 (Tab / Shift+Tab)
    , shortcutsBadgeUnassigned        :: !Text
      -- ^ ショートカット状態バッジ: 未割当 (拡張コマンド)
    , shortcutsBadgeExtInactive       :: !Text
      -- ^ ショートカット状態バッジ: 拡張が無効
    , shortcutsRecordingPrompt        :: !Text
      -- ^ キー録音中の入力案内文言
    , shortcutsSectionExtensions      :: !Text
      -- ^ ショートカットモーダル: 同梱拡張コマンドセクション見出し
    , shortcutsExtensionsEmpty        :: !Text
      -- ^ 拡張コマンドが空の場合の案内文言
    , shortcutsConflictPrefix         :: !Text
      -- ^ 重複競合警告の冒頭文言
    , shortcutsConflictMid            :: !Text
      -- ^ 重複競合警告のキー直後助詞文言
    , shortcutsConflictSuffix         :: !Text
      -- ^ 重複競合警告の末尾文言
    , shortcutsNoteIndentFixed        :: !Text
      -- ^ 字下げ・字上げの Tab 固定維持に関する編集時注記
    , errShortcutMissingModifier      :: !Text
      -- ^ 検証エラー: 修飾キーなしの文字・数字・記号
    , errShortcutAltOnly              :: !Text
      -- ^ 検証エラー: Alt (Option) 単独修飾
    , errShortcutAltShiftMac          :: !Text
      -- ^ 検証エラー: macOS の Option+Shift 修飾
    , errShortcutBracketMod           :: !Text
      -- ^ 検証エラー: [ / ] への Shift/Alt 併用
    , errShortcutReservedKey          :: !Text
      -- ^ 検証エラー: ブラウザ・OS 予約キー
    , errShortcutUnsupportedKey       :: !Text
      -- ^ 検証エラー: 非サポートキー押下時の冒頭文言
    , errShortcutInvalidKey           :: !Text
      -- ^ 検証エラー: 不正キートークン
    , shortcutLabelNewDocument        :: !Text
      -- ^ ショートカット名: 新規文書作成 (M69 Phase 3)
    , shortcutLabelDiffBeforeSave     :: !Text
      -- ^ ショートカット名: 保存前差分を確認 (M69 Phase 3)
    , shortcutLabelToggleVertical     :: !Text
      -- ^ ショートカット名: 縦書き／横書きプレビュー切替 (M69 Phase 3)
    , shortcutLabelToggleSidebar      :: !Text
      -- ^ ショートカット名: サイドバーの開閉 (M69 Phase 3)
    , shortcutLabelFoldAll            :: !Text
      -- ^ ショートカット名: すべて折りたたむ (M69 Phase 3)
    , shortcutLabelUnfoldAll          :: !Text
      -- ^ ショートカット名: すべて展開 (M69 Phase 3)
    , shortcutLabelToggleHistory      :: !Text
      -- ^ ショートカット名: リビジョン履歴パネルの開閉 (M69 Phase 3)
    , shortcutLabelToggleMetadata     :: !Text
      -- ^ ショートカット名: 文書整理（フォルダ／タグ）パネルの開閉 (M69 Phase 3)
    , shortcutsSearchPlaceholder      :: !Text
      -- ^ ショートカット検索入力のプレースホルダー (M69 Phase 3)
    , shortcutsModifiedOnlyLabel      :: !Text
      -- ^ 変更済みのみ表示チェックボックスラベル (M69 Phase 3)
    , shortcutsReverseLookupStart     :: !Text
      -- ^ キー逆引き開始ボタンラベル (M69 Phase 3)
    , shortcutsReverseLookupWaiting   :: !Text
      -- ^ キー逆引き待機中案内 (M69 Phase 3)
    , shortcutsReverseLookupActivePfx :: !Text
      -- ^ キー逆引き中バナー接頭辞 (M69 Phase 3)
    , shortcutsReverseLookupClear     :: !Text
      -- ^ キー逆引きクリアボタンラベル (M69 Phase 3)
    , shortcutsFilterEmpty            :: !Text
      -- ^ 検索・逆引き・変更済みフィルタで該当 0 件時の案内 (M69 Phase 3)
    , shortcutsSectionMacros          :: !Text
      -- ^ ショートカットモーダル: マクロスロット直接実行セクション見出し (M69 Phase 3)
    , shortcutsMacrosEmpty            :: !Text
      -- ^ 割り当て可能なマクロスロットが空のときの案内 (M69 Phase 3)
    , shortcutsTouchEnableExtKbd      :: !Text
      -- ^ 狭幅タッチ端末向け外部キーボード編集有効化ボタン (M69 Phase 3)
    , shortcutsTouchExtKbdHint        :: !Text
      -- ^ 狭幅タッチ端末向け外部キーボード補足文言 (M69 Phase 3)
    } deriving (Eq)

-- | キーボードマクロ録画・再生・複数スロット管理 UI およびショートカット表示用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data MacroUiMessages = MacroUiMessages
    { shortcutsCatMacro            :: !Text
      -- ^ ショートカット一覧カテゴリ: キーボードマクロ
    , shortcutLabelToggleRecord    :: !Text
      -- ^ ショートカット名: マクロ録画 開始 / 停止
    , shortcutLabelPlayOnce        :: !Text
      -- ^ ショートカット名: マクロ再生 (1 回)
    , shortcutLabelPlayRepeat      :: !Text
      -- ^ ショートカット名: マクロを回数指定 / 末尾まで再生
    , shortcutLabelManager         :: !Text
      -- ^ ショートカット名: マクロ管理・スロット切替
    , quickSlotDefaultName         :: !Text
      -- ^ クイックスロットの既定表示名
    , actionStartRecord            :: !Text
      -- ^ 録画開始ボタン・メニューラベル
    , actionStopRecord             :: !Text
      -- ^ 録画停止ボタン・メニューラベル
    , actionPlayOnce               :: !Text
      -- ^ 1 回再生ボタン・メニューラベル
    , actionPlayRepeat             :: !Text
      -- ^ 回数指定再生ボタン・メニューラベル
    , actionOpenManager            :: !Text
      -- ^ マクロ管理モーダルを開くラベル
    , recIndicatorLabel            :: !Text
      -- ^ 録画中インジケータのバッジ文言
    , recStepsSuffix               :: !Text
      -- ^ ステップ数の単位接尾辞
    , repeatModalTitle             :: !Text
      -- ^ 回数指定再生モーダルの見出し
    , repeatModalLead              :: !Text
      -- ^ 回数指定再生モーダルの補足説明
    , repeatSlotLabel              :: !Text
      -- ^ 対象スロット選択ラベル
    , repeatCountLabel             :: !Text
      -- ^ 繰り返し回数入力ラベル
    , repeatUntilEndLabel          :: !Text
      -- ^ 末尾 (最終行) まで繰り返しチェックボックスラベル
    , repeatActionRun              :: !Text
      -- ^ 再生実行ボタン
    , repeatActionCancel           :: !Text
      -- ^ キャンセルボタン
    , managerModalTitle            :: !Text
      -- ^ マクロ管理モーダルの見出し
    , managerModalLead             :: !Text
      -- ^ マクロ管理モーダルの補足説明
    , managerEmptyNotice           :: !Text
      -- ^ 記録済みマクロがまだない場合の案内
    , managerBadgeActive           :: !Text
      -- ^ アクティブスロット表示バッジ
    , managerSaveNewTitle          :: !Text
      -- ^ アクティブマクロを新しい名前付きスロットへ保存する見出し
    , managerSaveNewPlaceholder    :: !Text
      -- ^ 新規スロット名入力のプレースホルダー
    , managerActionSaveNew         :: !Text
      -- ^ 新規スロット保存ボタン
    , managerActionSelect          :: !Text
      -- ^ アクティブ切替ボタン
    , managerActionPlay            :: !Text
      -- ^ 1 回再生ボタン
    , managerActionRepeat          :: !Text
      -- ^ 回数指定再生ボタン
    , managerActionRename          :: !Text
      -- ^ 名前変更ボタン
    , managerActionRenameApply     :: !Text
      -- ^ 名前変更確定ボタン
    , managerActionRenameCancel    :: !Text
      -- ^ 名前変更キャンセルボタン
    , managerActionDelete          :: !Text
      -- ^ 削除ボタン
    , managerActionClose           :: !Text
      -- ^ 閉じるボタン
    , managerPreviewLabel          :: !Text
      -- ^ ステップ内容プレビュー見出し
    , noticeRecordStarted          :: !Text
      -- ^ 録画開始時の通知
    , noticeRecordStoppedPrefix    :: !Text
      -- ^ 録画完了時の通知接頭辞
    , noticeRecordStoppedSuffix    :: !Text
      -- ^ 録画完了時の通知接尾辞
    , noticeRecordEmpty            :: !Text
      -- ^ 操作が 1 件も記録されず録画停止した際の通知
    , noticeRecordTruncatedSuffix  :: !Text
      -- ^ ステップ上限に達して一部切り詰められた際の補足
    , noticeReplayCompletedPrefix  :: !Text
      -- ^ 再生完了時の通知接頭辞
    , noticeReplayCompletedSuffix  :: !Text
      -- ^ 再生完了時の通知接尾辞
    , noticeReplayReachedEndSuffix :: !Text
      -- ^ 末尾到達で正常終了した際の接尾辞
    , noticeReplayStalledSuffix    :: !Text
      -- ^ 進捗なし・循環検知で安全停止した際の接尾辞
    , noticeReplaySearchWrapped    :: !Text
      -- ^ 検索折り返し・一致なしで安全停止した際の接尾辞
    , noticeReplayMaxIterSuffix    :: !Text
      -- ^ 上限回数到達で安全停止した際の接尾辞
    , noticeReplaySizeLimitSuffix  :: !Text
      -- ^ 5 MiB サイズ上限超過で安全停止した際の接尾辞
    , noticeReplayExtErrorPrefix   :: !Text
      -- ^ 拡張コマンドエラーで中断した際の接頭辞
    , noticeReplayEmpty            :: !Text
      -- ^ 再生対象マクロが空のときの通知
    , noticeCannotRecordReadOnly   :: !Text
      -- ^ 読み取り専用・プレビュー中は録画・再生できない旨の通知
    , noticeSlotSaved              :: !Text
      -- ^ 新規名前付きスロット保存時の通知
    , noticeSlotRenamed            :: !Text
      -- ^ スロット名前変更時の通知
    , noticeSlotDeleted            :: !Text
      -- ^ スロット削除時の通知
    , errSlotNameRequired          :: !Text
      -- ^ スロット名未入力エラー
    , errSlotLimitReached          :: !Text
      -- ^ 最大スロット数上限エラー
    , errInvalidRepeatCount        :: !Text
      -- ^ 不正な繰り返し回数入力エラー
    , managerActionDuplicate       :: !Text
      -- ^ スロット複製ボタン (M69 Phase 3)
    , managerDuplicateCopySuffix   :: !Text
      -- ^ 複製スロット名の接尾辞 (M69 Phase 3)
    , managerDeleteConfirmPrefix   :: !Text
      -- ^ スロット削除確認メッセージ接頭辞 (M69 Phase 3)
    , managerDeleteConfirmSuffix   :: !Text
      -- ^ スロット削除確認メッセージ接尾辞 (M69 Phase 3)
    , managerDeleteConfirmAction   :: !Text
      -- ^ スロット削除確定ボタン (M69 Phase 3)
    , managerStepMoveUpAria        :: !Text
      -- ^ ステップを上へ移動するボタンの @aria-label@ (M69 Phase 3)
    , managerStepMoveDownAria      :: !Text
      -- ^ ステップを下へ移動するボタンの @aria-label@ (M69 Phase 3)
    , managerStepDeleteAria        :: !Text
      -- ^ ステップを削除するボタンの @aria-label@ (M69 Phase 3)
    , managerEmptyStepsHint        :: !Text
      -- ^ ステップ全削除後に 0 件となったスロットの案内 (M69 Phase 3)
    , actionCancelReplay           :: !Text
      -- ^ 再生中断ボタンラベル (M69 Phase 3)
    , replayingIndicatorLabel      :: !Text
      -- ^ マクロ再生中インジケータ文言 (M69 Phase 3)
    , noticeSlotDuplicated         :: !Text
      -- ^ スロット複製完了通知 (M69 Phase 3)
    , noticeReplayCancelled        :: !Text
      -- ^ マクロ再生中断時の通知 (M69 Phase 3)
    } deriving (Eq)

-- | 執筆統計詳細ポップオーバー・選択文字数・原稿用紙換算・目標進捗 UI 用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data WritingStatsMessages = WritingStatsMessages
    { statsSelectionPrefix       :: !Text
      -- ^ ステータスバーの選択文字数接頭辞
    , statsMultiCursorUnit       :: !Text
      -- ^ ステータスバーのマルチカーソル選択箇所数単位 (例: "箇所")
    , statsDetailButtonAria      :: !Text
      -- ^ 執筆統計ポップオーバー開閉ボタンの @aria-label@
    , statsPopoverTitle          :: !Text
      -- ^ 執筆統計ポップオーバーの見出し
    , statsCloseAria             :: !Text
      -- ^ 執筆統計ポップオーバーを閉じるボタンの @aria-label@
    , statsRowSelection          :: !Text
      -- ^ 詳細行: 選択中の文字数
    , statsRowTotalChars         :: !Text
      -- ^ 詳細行: 総文字数（改行含む）
    , statsRowNoSpaceChars       :: !Text
      -- ^ 詳細行: 空白・改行を除く文字数
    , statsRowNetBodyChars       :: !Text
      -- ^ 詳細行: Markdown 記法・ルビ・傍点記号を除いた実本文文字数
    , statsRowManuscript400      :: !Text
      -- ^ 詳細行: 400 字詰め原稿用紙換算
    , statsRowKanjiRatio         :: !Text
      -- ^ 詳細行: 漢字率 (M67 Phase 3)
    , statsRowDialogueRatio      :: !Text
      -- ^ 詳細行: 会話文比率 (M67 Phase 3)
    , statsRowReadingTime        :: !Text
      -- ^ 詳細行: 推定読了時間（見出し接頭辞。後ろに速度表示を付与する）
    , statsSpeedLabel            :: !Text
      -- ^ 読了速度プリセット選択のラベル (M67 Phase 3)
    , statsSpeedUnit             :: !Text
      -- ^ 読了速度の単位 (例: "字/分")
    , statsSelectionManuscriptPrefix :: !Text
      -- ^ 選択範囲の原稿用紙換算の前置括弧 (M67 Phase 3)
    , statsSelectionManuscriptSuffix :: !Text
      -- ^ 選択範囲の原稿用紙換算の後置括弧 (M67 Phase 3)
    , statsManuscriptPageUnit    :: !Text
      -- ^ 原稿用紙換算枚数の単位
    , statsManuscriptLinesPrefix :: !Text
      -- ^ 原稿用紙換算行数の前置括弧
    , statsManuscriptLinesSuffix :: !Text
      -- ^ 原稿用紙換算行数の後置括弧
    , statsReadingApproxPrefix   :: !Text
      -- ^ 推定読了時間の前置文言
    , statsReadingMinUnit        :: !Text
      -- ^ 推定読了時間の分単位
    , statsGoalLabel             :: !Text
      -- ^ 目標文字数セクションの見出し
    , statsGoalPlaceholder       :: !Text
      -- ^ 目標文字数入力欄のプレースホルダー
    , statsGoalApply             :: !Text
      -- ^ 目標文字数の設定ボタン
    , statsGoalClear             :: !Text
      -- ^ 目標文字数の解除ボタン
    , statsGoalInvalidError      :: !Text
      -- ^ 目標文字数の不正入力エラー
    , statsGoalAchieved          :: !Text
      -- ^ 目標文字数達成バッジ文言
    , statsGoalBasisNote         :: !Text
      -- ^ 進捗率の算出基準注記
    } deriving (Eq)

-- | 不可視文字可視化・コード折りたたみ・ライブアウトライン UI 用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data EditorToolsMessages = EditorToolsMessages
    { displayInvisiblesLabel         :: !Text
      -- ^ 表示設定バーの不可視文字グループラベル
    , displayInvisiblesOff           :: !Text
      -- ^ 不可視文字非表示ボタンラベル
    , displayInvisiblesOn            :: !Text
      -- ^ 不可視文字可視化ボタンラベル
    , actionFoldAll                  :: !Text
      -- ^ すべて折りたたむボタンの簡潔ラベル
    , actionFoldAllTitle             :: !Text
      -- ^ すべて折りたたむボタンのツールチップ
    , actionUnfoldAll                :: !Text
      -- ^ すべて展開ボタンの簡潔ラベル
    , actionUnfoldAllTitle           :: !Text
      -- ^ すべて展開ボタンのツールチップ
    , actionToggleOutline            :: !Text
      -- ^ ライブアウトラインパネル開閉ボタンラベル
    , actionCloseOutline             :: !Text
      -- ^ ライブアウトラインパネルを閉じるボタンの aria-label / title
    , outlinePanelHeading            :: !Text
      -- ^ ライブアウトラインパネルの見出しタイトル
    , outlinePanelAriaLabel          :: !Text
      -- ^ ライブアウトライン領域 (aside / nav) の aria-label
    , outlineEmptyHint               :: !Text
      -- ^ 見出しが 1 件もない場合の案内メッセージ
    , outlineUntitledHeading         :: !Text
      -- ^ 空見出し (# のみ) に表示する代替タイトル
    , outlineLinePrefix              :: !Text
      -- ^ 行番号バッジ接頭辞 (例: "L")
    , outlineCharCountUnit           :: !Text
      -- ^ ライブアウトライン章別文字数の単位 (例: "字", M67 Phase 3)
    , shortcutLabelToggleOutline     :: !Text
      -- ^ ショートカット一覧モーダル用のアウトライン開閉操作名
    , displayAdvancedToggle          :: !Text
      -- ^ 表示設定バー内の詳細執筆設定アコーディオン開閉ボタンラベル
    , displayFontFamilyLabel         :: !Text
      -- ^ 書体設定グループラベル
    , displayFontMono                :: !Text
      -- ^ 書体: 等幅ラベル
    , displayFontSans                :: !Text
      -- ^ 書体: ゴシックラベル
    , displayFontSerif               :: !Text
      -- ^ 書体: 明朝ラベル
    , displayLineHeightLabel         :: !Text
      -- ^ 行間設定グループラベル
    , displayLineHeightTight         :: !Text
      -- ^ 行間: 狭めラベル
    , displayLineHeightNormal        :: !Text
      -- ^ 行間: 標準ラベル
    , displayLineHeightRelaxed       :: !Text
      -- ^ 行間: 広めラベル
    , displayContentWidthLabel       :: !Text
      -- ^ 本文最大幅設定グループラベル
    , displayWidthFull               :: !Text
      -- ^ 本文最大幅: 全幅ラベル
    , displayWidthReadable           :: !Text
      -- ^ 本文最大幅: 中央寄せ読書幅ラベル
    , displayLineNumbersLabel        :: !Text
      -- ^ 行番号表示設定グループラベル
    , displayLineNumbersOn           :: !Text
      -- ^ 行番号表示ボタンラベル
    , displayLineNumbersOff          :: !Text
      -- ^ 行番号非表示ボタンラベル
    , displayLineWrapLabel           :: !Text
      -- ^ 行折り返し設定グループラベル
    , displayTypewriterLabel         :: !Text
      -- ^ タイプライタースクロール設定の短縮グループラベル
    , displayTypewriterAria          :: !Text
      -- ^ タイプライタースクロール設定の aria-label
    , displayToggleOn                :: !Text
      -- ^ 汎用 ON ボタンラベル
    , displayToggleOff               :: !Text
      -- ^ 汎用 OFF ボタンラベル
    , actionToggleZenMode            :: !Text
      -- ^ ツールバーの集中（Zen）モード切替ボタンラベル
    , actionToggleZenModeTitle       :: !Text
      -- ^ 集中（Zen）モード切替ボタンのツールチップ
    , actionExitZenMode              :: !Text
      -- ^ 集中モード中に表示する常時アクセス可能な解除ボタンの通常ラベル
    , actionExitZenModeCompact       :: !Text
      -- ^ 集中モード解除ボタンのコンパクト短縮ラベル
    , actionExitZenModeAria          :: !Text
      -- ^ 集中モード解除ボタンの aria-label / title
    , shortcutLabelToggleZenMode     :: !Text
      -- ^ ショートカット一覧モーダル用の集中モード切替操作名
    , actionCollapseSidebar          :: !Text
      -- ^ デスクトップサイドバーを折りたたむボタンの aria-label / title
    , actionExpandSidebar            :: !Text
      -- ^ デスクトップサイドバーを展開するボタンの aria-label / title
    , actionSidebarShort             :: !Text
      -- ^ デスクトップサイドバー開閉ボタンの簡潔ラベル
    , displayScrollSyncLabel         :: !Text
      -- ^ 表示設定バーの分割スクロール同期ラベル
    , actionScrollSyncShort          :: !Text
      -- ^ 分割モードツールバーのスクロール同期トグル簡潔ラベル
    , actionScrollSyncAria           :: !Text
      -- ^ スクロール同期トグルの aria-label / title
    , splitResizerAriaLabel          :: !Text
      -- ^ 分割ペインリサイズハンドルの aria-label
    , splitResizerTitle              :: !Text
      -- ^ 分割ペインリサイズハンドルのツールチップ
    , displayPreviewWritingLabel     :: !Text
      -- ^ 表示設定バーのプレビュー組版（書字方向）グループラベル
    , displayWritingHorizontal       :: !Text
      -- ^ プレビュー組版: 横書きラベル
    , displayWritingVertical         :: !Text
      -- ^ プレビュー組版: 縦書きラベル
    , displayRememberViewModeLabel   :: !Text
      -- ^ 表示設定バーの文書別表示モード記憶グループラベル
    , displayRememberViewModeHint    :: !Text
      -- ^ 文書別表示モード記憶のツールチップ補足説明
    , displayRememberViewModeOn      :: !Text
      -- ^ 文書別表示モード記憶: 有効（記憶する）ラベル
    , displayRememberViewModeOff     :: !Text
      -- ^ 文書別表示モード記憶: 無効（常に編集で開く）ラベル
    , displayMarkdownGfmBreaksLabel  :: !Text
      -- ^ 表示設定バーの Markdown 単一改行設定グループラベル
    , displayMarkdownGfmBreaksHint   :: !Text
      -- ^ Markdown 単一改行設定のツールチップ補足説明
    , displayMarkdownGfmBreaksOff    :: !Text
      -- ^ Markdown 単一改行設定: 標準（ソフトブレイク＋CJK スペース抑止）ラベル
    , displayMarkdownGfmBreaksOn     :: !Text
      -- ^ Markdown 単一改行設定: 改行を反映（GFM breaks）ラベル
    , displayVerticalIndentLabel     :: !Text
      -- ^ 表示設定バーの縦書き段落字下げオプションラベル
    , displayVerticalIndentHint      :: !Text
      -- ^ 縦書き段落字下げオプションのツールチップ補足説明
    , displayVerticalIndentOff       :: !Text
      -- ^ 縦書き段落字下げ: 無効ラベル
    , displayVerticalIndentOn        :: !Text
      -- ^ 縦書き段落字下げ: 1字下げ有効ラベル
    , previewTaskMarkDoneAria        :: !Text
      -- ^ プレビュー上の未完了タスクリストチェックボックスの aria-label
    , previewTaskMarkUndoneAria      :: !Text
      -- ^ プレビュー上の完了済みタスクリストチェックボックスの aria-label
    , actionVerticalPreview          :: !Text
      -- ^ ツールバーの縦書きプレビュー切替ボタン通常ラベル
    , actionVerticalPreviewCompact   :: !Text
      -- ^ ツールバーの縦書きプレビュー切替ボタンコンパクト短縮ラベル
    , actionVerticalPreviewAria      :: !Text
      -- ^ 縦書きプレビュー切替ボタンの aria-label / title
    , actionScrollSyncPausedVertical :: !Text
      -- ^ 縦書きプレビュー表示中にスクロール同期が一時停止している旨の案内 (aria-label / title)
    , exportHtmlWritingLabel         :: !Text
      -- ^ 形式変換エクスポートモーダルの HTML 書字方向選択ラベル
    , exportHtmlWritingHorizontal    :: !Text
      -- ^ スタンドアロン HTML 出力: 横書き選択肢
    , exportHtmlWritingVertical      :: !Text
      -- ^ スタンドアロン HTML 出力: 縦書き選択肢
    , shortcutLabelQuickSwitcher     :: !Text
      -- ^ ショートカット一覧モーダル用の文書クイックスイッチャー起動操作名
    , shortcutNoteQuickSwitcher      :: !Text
      -- ^ 文書クイックスイッチャーの印刷ショートカット共存および代替導線注記
    , actionPrintDocument            :: !Text
      -- ^ エディタツールバー／メニューの印刷ボタンラベル
    , noticePrintEditModeLongHint    :: !Text
      -- ^ 長文を編集モードのまま印刷する際のプレビュー推奨案内
    , extTransformParamProtectContext :: !Text
      -- ^ text-transform normalize-fullwidth-alnum の保護対象パラメータラベル
    , extTransformOptProtectCodeUrl   :: !Text
      -- ^ text-transform 保護対象: コード・URL・行頭字下げを保護
    , extTransformOptProtectNone      :: !Text
      -- ^ text-transform 保護対象: すべて変換（保護なし）
    , skipToMainContent               :: !Text
      -- ^ キーボード向けスキップリンク文言（本文へスキップ）
    , tablistAuthModeAria             :: !Text
      -- ^ ログイン／新規登録タブリストの aria-label
    , tablistStatusAria               :: !Text
      -- ^ 稼働中／ゴミ箱タブリストの aria-label
    , tablistEditorModeAria           :: !Text
      -- ^ 編集／分割／プレビュー切替タブリストの aria-label
    , tablistRevisionDetailAria       :: !Text
      -- ^ リビジョン履歴詳細タブリストの aria-label
    , backlinksSectionTitle           :: !Text
      -- ^ 整理パネル内のバックリンクセクション見出し (M67 Phase 3)
    , backlinksLoading                :: !Text
      -- ^ バックリンク一覧取得中メッセージ (M67 Phase 3)
    , backlinksEmpty                  :: !Text
      -- ^ バックリンク 0 件時の案内メッセージ (M67 Phase 3)
    , backlinksOfflineBadge           :: !Text
      -- ^ オフラインキャッシュ算出バックリンクを示すバッジ (M67 Phase 3)
    , backlinksRefreshLabel           :: !Text
      -- ^ バックリンク再読込ボタンラベル (M67 Phase 3)
    , backlinksUnresolvedNoticePrefix :: !Text
      -- ^ 未作成の @[[文書タイトル]]@ クリック時の通知接頭辞 (M67 Phase 3)
    , exportPreviewHeading            :: !Text
      -- ^ 形式変換モーダル内の変換結果プレビュー見出し (M67 Phase 3)
    , exportPreviewTruncatedPrefix    :: !Text
      -- ^ 変換結果プレビュー切り詰め表示の前置文言 (M67 Phase 3)
    , exportPreviewTruncatedSuffix    :: !Text
      -- ^ 変換結果プレビュー切り詰め表示の後置文言 (M67 Phase 3)
    , exportWarningsHeading           :: !Text
      -- ^ 形式変換モーダル内の投稿サイト互換チェック警告見出し (M67 Phase 3)
    , actionCopyRichHtml              :: !Text
      -- ^ スタンドアロン HTML 出力時のリッチテキストコピーボタンラベル (M67 Phase 3)
    , actionCopyHtmlSource            :: !Text
      -- ^ スタンドアロン HTML 出力時の HTML ソースコピーボタンラベル (M67 Phase 3)
    , noticeRichHtmlCopied            :: !Text
      -- ^ リッチテキスト (HTML) コピー完了通知 (M67 Phase 3)
    , extQuickBarConfigTitle          :: !Text
      -- ^ 拡張機能パネル: クイックバー配置セクション見出し (M69 Phase 1)
    , extQuickBarConfigHint           :: !Text
      -- ^ 拡張機能パネル: クイックバー配置の説明 (M69 Phase 1)
    , extQuickBarDefaultBadge         :: !Text
      -- ^ 拡張機能パネル: 既定表示中を示すバッジ (M69 Phase 1)
    , extQuickBarCustomBadge          :: !Text
      -- ^ 拡張機能パネル: カスタム配置中を示すバッジ (M69 Phase 1)
    , extQuickBarEmptyHint            :: !Text
      -- ^ 拡張機能パネル: クイックバーにピン留め済みコマンドがないときの案内 (M69 Phase 1)
    , extQuickBarResetLabel           :: !Text
      -- ^ 拡張機能パネル: クイックバー配置を既定に戻すボタンラベル (M69 Phase 1)
    , extQuickBarPinLabel             :: !Text
      -- ^ 拡張コマンド行: クイックバーへピン留めするボタンラベル (M69 Phase 1)
    , extQuickBarPinnedLabel          :: !Text
      -- ^ 拡張コマンド行: クイックバーへピン留め済みを示すボタンラベル (M69 Phase 1)
    , extQuickBarMoveUpAria           :: !Text
      -- ^ クイックバー配置: コマンドを前へ移動するボタンの aria-label (M69 Phase 1)
    , extQuickBarMoveDownAria         :: !Text
      -- ^ クイックバー配置: コマンドを後ろへ移動するボタンの aria-label (M69 Phase 1)
    , extQuickBarUnpinAria            :: !Text
      -- ^ クイックバー配置: ピン留めを解除するボタンの aria-label (M69 Phase 1)
    , extQuickBarMaxLimitErr          :: !Text
      -- ^ クイックバーのピン留め上限超過エラー (M69 Phase 1)
    , extCatLint                      :: !Text
      -- ^ 拡張カテゴリ: 校正・診断 (M69 Phase 2)
    , extSaveHookToggleLabel          :: !Text
      -- ^ 拡張コマンド行: 保存前自動実行トグルのラベル (M69 Phase 2)
    , extSaveHookActiveBadge          :: !Text
      -- ^ 拡張コマンド行: 保存前自動実行が有効であることを示すバッジ (M69 Phase 2)
    , extSaveHookMaxLimitErr          :: !Text
      -- ^ 保存前フックの上限超過エラー (M69 Phase 2)
    , extParamPromptOpenLabel         :: !Text
      -- ^ パラメータ付きコマンドの対話入力実行ボタンラベル (M69 Phase 2)
    , extParamPromptTitlePrefix       :: !Text
      -- ^ 対話パラメータモーダルの見出し接頭辞 (M69 Phase 2)
    , extParamPromptRunLabel          :: !Text
      -- ^ 対話パラメータモーダルの実行ボタンラベル (M69 Phase 2)
    , lintPanelTitle                  :: !Text
      -- ^ 校正結果パネルの見出し (M69 Phase 2)
    , lintPanelEmpty                  :: !Text
      -- ^ 校正結果が 0 件のときのメッセージ (M69 Phase 2)
    , lintPanelRerunLabel             :: !Text
      -- ^ 校正結果パネル: 再チェックボタンラベル (M69 Phase 2)
    , lintPanelFixAllLabel            :: !Text
      -- ^ 校正結果パネル: すべて自動修正ボタンラベル (M69 Phase 2)
    , lintPanelClearLabel             :: !Text
      -- ^ 校正結果パネル: クリアボタンラベル (M69 Phase 2)
    , lintPanelCloseLabel             :: !Text
      -- ^ 校正結果パネル: 閉じるボタンラベル (M69 Phase 2)
    , lintBadgeError                  :: !Text
      -- ^ 診断深刻度ラベル: エラー (M69 Phase 2)
    , lintBadgeWarning                :: !Text
      -- ^ 診断深刻度ラベル: 警告 (M69 Phase 2)
    , lintBadgeInfo                   :: !Text
      -- ^ 診断深刻度ラベル: 情報 (M69 Phase 2)
    , lintJumpAriaPrefix              :: !Text
      -- ^ 診断箇所へジャンプボタンの aria-label 接頭辞 (M69 Phase 2)
    , lintStatusBarPrefix             :: !Text
      -- ^ ステータスバーの校正件数トグル接頭辞 (M69 Phase 2)
    , lintNoticeFixApplied            :: !Text
      -- ^ 単一 Quick Fix 適用完了通知 (M69 Phase 2)
    , lintNoticeFixAllPrefix          :: !Text
      -- ^ 一括 Quick Fix 適用完了通知の接頭辞 (M69 Phase 2)
    , lintNoticeFixAllSuffix          :: !Text
      -- ^ 一括 Quick Fix 適用完了通知の接尾辞 (M69 Phase 2)
    , overflowCatViewNav              :: !Text
      -- ^ エディタ「その他」メニューカテゴリ見出し: 表示・移動 (M70 Phase 1)
    , overflowCatEditTools            :: !Text
      -- ^ エディタ「その他」メニューカテゴリ見出し: 編集・ツール (M70 Phase 1)
    , overflowCatMacros               :: !Text
      -- ^ エディタ「その他」メニューカテゴリ見出し: マクロ (M70 Phase 1)
    , overflowCatExportPrint          :: !Text
      -- ^ エディタ「その他」メニューカテゴリ見出し: 出力・印刷 (M70 Phase 1)
    , overflowCatDocActions           :: !Text
      -- ^ エディタ「その他」メニューカテゴリ見出し: 文書操作 (M70 Phase 1)
    , actionCloseAdvancedSettings     :: !Text
      -- ^ モバイル詳細設定ボトムシートを閉じるボタンラベル (M70 Phase 1)
    , actionCloseAdvancedSettingsAria :: !Text
      -- ^ モバイル詳細設定ボトムシートを閉じるボタンの aria-label (M70 Phase 1)
    , listBottomBarAria               :: !Text
      -- ^ モバイル文書一覧下部操作バーの aria-label (M70 Phase 1)
    , actionQuickSwitcherCompact      :: !Text
      -- ^ 文書一覧下部操作バーのクイック切替短縮ラベル (M70 Phase 1)
    , kbAccessoryQuickActionsAria     :: !Text
      -- ^ ソフトキーボード展開時のクイック操作グループ aria-label (M70 Phase 1)
    , kbAccessorySearchAria           :: !Text
      -- ^ ソフトキーボード展開時アクセサリバーの検索ボタン aria-label (M70 Phase 1)
    , actionSearchCompact             :: !Text
      -- ^ ソフトキーボード展開時アクセサリバーの検索短縮ラベル (M70 Phase 1)
    , kbAccessoryPreviewAria          :: !Text
      -- ^ ソフトキーボード展開時アクセサリバーのプレビュー切替ボタン aria-label (M70 Phase 1)
    , displayThemeSepia               :: !Text
      -- ^ セピア（和紙調）テーマラベル (M70 Phase 2)
    , displayThemeHighContrast        :: !Text
      -- ^ ハイコントラストテーマラベル (M70 Phase 2)
    , displayFontXLarge               :: !Text
      -- ^ 文字サイズ XL (20px) ラベル (M70 Phase 2)
    , displayLocaleLabel              :: !Text
      -- ^ 表示言語グループラベル (M70 Phase 3)
    , displayLocaleAuto               :: !Text
      -- ^ 表示言語: 自動ラベル (M70 Phase 3)
    , displayLocaleJa                 :: !Text
      -- ^ 表示言語: 日本語ラベル (autonym) (M70 Phase 3)
    , displayLocaleEn                 :: !Text
      -- ^ 表示言語: English ラベル (autonym) (M70 Phase 3)
    , cmdCycleLocale                  :: !Text
      -- ^ コマンドパレット: 表示言語切替ラベル (M70 Phase 3)
    , cmdCycleLocaleDesc              :: !Text
      -- ^ コマンドパレット: 表示言語切替説明 (M70 Phase 3)
    , mdTocHeading                    :: !Text
      -- ^ Markdown プレビュー動的目次 ([TOC]) 見出し・aria-label (M70 Phase 3)
    , mdFrontmatterAria               :: !Text
      -- ^ Markdown プレビュー YAML Frontmatter カードの aria-label (M70 Phase 3)
    , mdFootnotesAria                 :: !Text
      -- ^ Markdown プレビュー脚注セクションの aria-label (M70 Phase 3)
    , mdFootnoteBackAria              :: !Text
      -- ^ Markdown プレビュー脚注戻りリンクの aria-label / title (M70 Phase 3)
    , mdBrokenWikiLinkPrefix          :: !Text
      -- ^ Markdown プレビュー未一致 Wiki リンクの title 接頭辞 (M70 Phase 3)
    } deriving (Eq)

-- | 文書クイックスイッチャーおよび拡張コマンドパレット用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data PaletteUiMessages = PaletteUiMessages
    { actionOpenQuickSwitcher         :: !Text
      -- ^ ヘッダ／一覧に配置する文書クイックスイッチャー起動ボタンラベル
    , actionOpenQuickSwitcherAria     :: !Text
      -- ^ 文書クイックスイッチャー起動ボタンの aria-label
    , actionOpenCommandPaletteAria    :: !Text
      -- ^ コマンドパレット起動ボタンの aria-label
    , tabQuickSwitcher                :: !Text
      -- ^ パレットモード切替タブ: 文書切替
    , tabCommandPalette               :: !Text
      -- ^ パレットモード切替タブ: コマンド
    , quickSwitcherTitle              :: !Text
      -- ^ 文書クイックスイッチャーモード時のモーダル見出し
    , quickSwitcherPlaceholder        :: !Text
      -- ^ 文書クイックスイッチャー検索欄プレースホルダー
    , quickSwitcherEmpty              :: !Text
      -- ^ 一致する文書がない場合の案内
    , commandPaletteSearchPlaceholder :: !Text
      -- ^ 拡張コマンドパレット検索欄プレースホルダー
    , statusMatchesSuffix             :: !Text
      -- ^ 候補件数ライブ通知の接尾辞 (例: " 件の候補")
    , statusKeyboardHint              :: !Text
      -- ^ PC 向けキーボード操作ヒント
    , listboxQuickSwitcherAria        :: !Text
      -- ^ 文書候補リストボックスの aria-label
    , listboxCommandPaletteAria       :: !Text
      -- ^ コマンド候補リストボックスの aria-label
    , badgeCurrentDoc                 :: !Text
      -- ^ 現在開いている文書を示すバッジ
    , badgeRecentItem                 :: !Text
      -- ^ 最近開いた文書／最近使用したコマンドを示すバッジ
    , badgeOfflineCached              :: !Text
      -- ^ オフラインキャッシュ済み文書を示すバッジ
    , catDocument                     :: !Text
      -- ^ コマンドカテゴリ: 文書
    , catEditor                       :: !Text
      -- ^ コマンドカテゴリ: 編集・パネル
    , catView                         :: !Text
      -- ^ コマンドカテゴリ: 表示
    , catSyncAccount                  :: !Text
      -- ^ コマンドカテゴリ: 同期・設定
    , catExtension                    :: !Text
      -- ^ コマンドカテゴリ: 拡張機能
    , catMacro                        :: !Text
      -- ^ コマンドカテゴリ: マクロ
    , cmdNewDocument                  :: !Text
      -- ^ コマンド: 新規文書を作成
    , cmdNewDocumentDesc              :: !Text
      -- ^ 説明: 新規文書を作成
    , cmdSaveDocument                 :: !Text
      -- ^ コマンド: 現在の文書を保存
    , cmdSaveDocumentDesc             :: !Text
      -- ^ 説明: 現在の文書を保存
    , cmdOpenQuickSwitcher            :: !Text
      -- ^ コマンド: 文書を切り替え (クイックスイッチャー)
    , cmdOpenQuickSwitcherDesc        :: !Text
      -- ^ 説明: 文書を切り替え
    , cmdTogglePinDocument            :: !Text
      -- ^ コマンド: 現在の文書をピン留め／解除
    , cmdTogglePinDocumentDesc        :: !Text
      -- ^ 説明: 現在の文書のピン留めを切り替え
    , cmdDuplicateDocument            :: !Text
      -- ^ コマンド: 現在の文書を複製
    , cmdDuplicateDocumentDesc        :: !Text
      -- ^ 説明: 現在の文書を複製
    , cmdMoveToTrash                  :: !Text
      -- ^ コマンド: 現在の文書をゴミ箱へ移動
    , cmdMoveToTrashDesc              :: !Text
      -- ^ 説明: 現在の文書をゴミ箱へ移動
    , cmdExportOriginal               :: !Text
      -- ^ コマンド: 原本エクスポート
    , cmdExportOriginalDesc           :: !Text
      -- ^ 説明: 原本エクスポート
    , cmdOpenExportModal              :: !Text
      -- ^ コマンド: 形式変換出力モーダルを開く
    , cmdOpenExportModalDesc          :: !Text
      -- ^ 説明: 形式変換出力モーダルを開く
    , cmdImportDocument               :: !Text
      -- ^ コマンド: ファイルからインポート
    , cmdImportDocumentDesc           :: !Text
      -- ^ 説明: ファイルからインポート
    , cmdPrintDocument                :: !Text
      -- ^ コマンド: 現在の文書を印刷
    , cmdPrintDocumentDesc            :: !Text
      -- ^ 説明: 現在の文書を印刷
    , cmdToggleSearch                 :: !Text
      -- ^ コマンド: 文書内検索を開く
    , cmdToggleSearchDesc             :: !Text
      -- ^ 説明: 文書内検索を開く
    , cmdToggleReplace                :: !Text
      -- ^ コマンド: 検索と置換を開く
    , cmdToggleReplaceDesc            :: !Text
      -- ^ 説明: 検索と置換を開く
    , cmdToggleMetadata               :: !Text
      -- ^ コマンド: 整理パネル（フォルダ・タグ）を開閉
    , cmdToggleMetadataDesc           :: !Text
      -- ^ 説明: 整理パネルを開閉
    , cmdToggleHistory                :: !Text
      -- ^ コマンド: リビジョン履歴パネルを開閉
    , cmdToggleHistoryDesc            :: !Text
      -- ^ 説明: リビジョン履歴パネルを開閉
    , cmdToggleExtensions             :: !Text
      -- ^ コマンド: 拡張機能管理パネルを開閉
    , cmdToggleExtensionsDesc         :: !Text
      -- ^ 説明: 拡張機能管理パネルを開閉
    , cmdToggleOutline                :: !Text
      -- ^ コマンド: ライブアウトラインを開閉
    , cmdToggleOutlineDesc            :: !Text
      -- ^ 説明: ライブアウトラインを開閉
    , cmdFoldAll                      :: !Text
      -- ^ コマンド: 見出し・コードをすべて折りたたむ
    , cmdFoldAllDesc                  :: !Text
      -- ^ 説明: すべて折りたたむ
    , cmdUnfoldAll                    :: !Text
      -- ^ コマンド: 折りたたみをすべて展開する
    , cmdUnfoldAllDesc                :: !Text
      -- ^ 説明: すべて展開
    , cmdToggleTaskDone               :: !Text
      -- ^ コマンド: タスク完了状態を切り替え ([ ] <-> [x])
    , cmdToggleTaskDoneDesc           :: !Text
      -- ^ 説明: タスク完了状態の切替
    , cmdInsertTable                  :: !Text
      -- ^ コマンド: Markdown テーブルを挿入
    , cmdInsertTableDesc              :: !Text
      -- ^ 説明: Markdown テーブル挿入
    , cmdTableAddRow                  :: !Text
      -- ^ コマンド: テーブルの下に行を追加
    , cmdTableAddRowDesc              :: !Text
      -- ^ 説明: テーブル下に行追加
    , cmdTableDeleteRow               :: !Text
      -- ^ コマンド: テーブルの現在行を削除
    , cmdTableDeleteRowDesc           :: !Text
      -- ^ 説明: テーブル現在行削除
    , cmdTableAddColumn               :: !Text
      -- ^ コマンド: テーブルの右に列を追加
    , cmdTableAddColumnDesc           :: !Text
      -- ^ 説明: テーブル右に列追加
    , cmdTableDeleteColumn            :: !Text
      -- ^ コマンド: テーブルの現在列を削除
    , cmdTableDeleteColumnDesc        :: !Text
      -- ^ 説明: テーブル現在列削除
    , cmdRenumberOrderedList          :: !Text
      -- ^ コマンド: 番号付きリストを連番に振り直す
    , cmdRenumberOrderedListDesc      :: !Text
      -- ^ 説明: 番号付きリスト連番振り直し
    , cmdModeEdit                     :: !Text
      -- ^ コマンド: 表示モードを編集へ切替
    , cmdModeEditDesc                 :: !Text
      -- ^ 説明: 編集モード
    , cmdModeSplit                    :: !Text
      -- ^ コマンド: 表示モードを分割へ切替
    , cmdModeSplitDesc                :: !Text
      -- ^ 説明: 分割モード
    , cmdModePreview                  :: !Text
      -- ^ コマンド: 表示モードをプレビューへ切替
    , cmdModePreviewDesc              :: !Text
      -- ^ 説明: プレビューモード
    , cmdToggleVerticalPreview        :: !Text
      -- ^ コマンド: 縦書き／横書きプレビューを切替
    , cmdToggleVerticalPreviewDesc    :: !Text
      -- ^ 説明: 縦書き／横書き切替
    , cmdToggleZenMode                :: !Text
      -- ^ コマンド: 集中（Zen）モードを切替
    , cmdToggleZenModeDesc            :: !Text
      -- ^ 説明: 集中モード切替
    , cmdToggleDesktopSidebar         :: !Text
      -- ^ コマンド: サイドバーの折りたたみ／展開を切替
    , cmdToggleDesktopSidebarDesc     :: !Text
      -- ^ 説明: サイドバー切替
    , cmdCycleTheme                   :: !Text
      -- ^ コマンド: 配色テーマを切替
    , cmdCycleThemeDesc               :: !Text
      -- ^ 説明: 配色テーマ切替
    , cmdCycleLayoutDensity           :: !Text
      -- ^ コマンド: レイアウト密度を切替
    , cmdCycleLayoutDensityDesc       :: !Text
      -- ^ 説明: レイアウト密度切替
    , cmdToggleDisplaySettings        :: !Text
      -- ^ コマンド: 表示設定パネルを開閉
    , cmdToggleDisplaySettingsDesc    :: !Text
      -- ^ 説明: 表示設定パネル開閉
    , cmdSyncNow                      :: !Text
      -- ^ コマンド: 今すぐ同期（手動同期）
    , cmdSyncNowDesc                  :: !Text
      -- ^ 説明: 手動同期
    , cmdOpenShortcutsHelp            :: !Text
      -- ^ コマンド: ショートカット一覧を表示
    , cmdOpenShortcutsHelpDesc        :: !Text
      -- ^ 説明: ショートカット一覧
    , cmdOpenAccountSettings          :: !Text
      -- ^ コマンド: アカウント設定を開く
    , cmdOpenAccountSettingsDesc      :: !Text
      -- ^ 説明: アカウント設定
    , cmdOpenVersionInfo              :: !Text
      -- ^ コマンド: バージョン情報を表示
    , cmdOpenVersionInfoDesc          :: !Text
      -- ^ 説明: バージョン情報
    , cmdRunMacroSlotPrefix           :: !Text
      -- ^ 個別マクロスロット直接実行コマンドの接頭辞 (例: "マクロ実行: ")
    , cmdRunMacroSlotDescPrefix       :: !Text
      -- ^ 個別マクロスロット説明の接頭辞
    , cmdGoToLine                     :: !Text
      -- ^ コマンド: 指定行へジャンプ
    , cmdGoToLineDesc                 :: !Text
      -- ^ 説明: 指定行へジャンプ
    , headingModeTitle                :: !Text
      -- ^ パレット @ 見出しジャンプモードのタイトル
    , headingModePlaceholder          :: !Text
      -- ^ パレット @ 見出しジャンプモードのプレースホルダー
    , headingModeEmptyNoDoc           :: !Text
      -- ^ Markdown 文書未選択時の @ 見出しジャンプ案内
    , headingModeEmptyNoMatch         :: !Text
      -- ^ 一致する見出しがない場合の案内
    , listboxHeadingsAria             :: !Text
      -- ^ 見出し候補リストボックスの aria-label
    , goToLineModeTitle               :: !Text
      -- ^ パレット : 行番号ジャンプモードのタイトル
    , goToLineModePlaceholder         :: !Text
      -- ^ パレット : 行番号ジャンプモードのプレースホルダー
    , goToLinePromptNoDoc             :: !Text
      -- ^ 文書未選択時の行ジャンプ案内
    , goToLinePromptHintPrefix        :: !Text
      -- ^ 行ジャンプ範囲ガイド接頭辞 (例: "1 〜 ")
    , goToLinePromptHintSuffix        :: !Text
      -- ^ 行ジャンプ範囲ガイド中置辞 (例: " 行の範囲で入力してください（現在 ")
    , goToLinePromptCurrentSuffix     :: !Text
      -- ^ 行ジャンプ現在行ガイド接尾辞 (例: " 行目）")
    , goToLineConfirmPrefix           :: !Text
      -- ^ 行ジャンプ確定候補ラベル接頭辞 (例: "行 ")
    , goToLineConfirmSuffix           :: !Text
      -- ^ 行ジャンプ確定候補ラベル接尾辞 (例: " へジャンプ")
    , goToLineClampedNotePrefix       :: !Text
      -- ^ 総行数超過時のクランプ案内接頭辞 (例: "（最終行 ")
    , goToLineClampedNoteSuffix       :: !Text
      -- ^ 総行数超過時のクランプ案内接尾辞 (例: " へ移動）")
    , quickSwitcherLoadingLabel       :: !Text
      -- ^ クイックスイッチャー全件検索通信中ラベル
    , quickSwitcherPrefixHint         :: !Text
      -- ^ パレット入力欄のプレフィックス案内 (@見出し / :行番号 / >コマンド)
    , statusCursorJumpAria            :: !Text
      -- ^ ステータスバー行・列ボタンの行ジャンプ起動案内
    } deriving (Eq)

-- | ピン留め・折りたたみフォルダ階層ツリー・文書複製 UI 用の独立文言レコード (M51)。
data OrganizeUiMessages = OrganizeUiMessages
    { actionPinDocument              :: !Text
      -- ^ ピン留めボタンラベル (未ピン留め時)
    , actionUnpinDocument            :: !Text
      -- ^ ピン解除ボタンラベル (ピン留め時)
    , actionDocRowMenuAria           :: !Text
      -- ^ サイドバー文書行の「…」操作メニューボタンの aria-label / title
    , docRowMenuAria                 :: !Text
      -- ^ サイドバー文書行の展開メニューの aria-label
    , badgePinned                    :: !Text
      -- ^ ピン留め済みバッジ文言
    , actionDuplicateDocument        :: !Text
      -- ^ 文書複製ボタンラベル
    , actionDuplicating              :: !Text
      -- ^ 文書複製中ラベル
    , duplicateTitleSuffix           :: !Text
      -- ^ 複製文書のタイトル末尾接尾辞
    , duplicateUntitledLabel         :: !Text
      -- ^ 元タイトルが空の文書を複製した際のタイトル
    , noticeDocumentPinned           :: !Text
      -- ^ ピン留め完了通知
    , noticeDocumentUnpinned         :: !Text
      -- ^ ピン解除完了通知
    , noticePinQueuedOffline         :: !Text
      -- ^ オフライン時のピン留め変更予約通知
    , noticeDocumentDuplicated       :: !Text
      -- ^ オンライン複製完了通知
    , noticeDuplicatedOffline        :: !Text
      -- ^ オフライン複製完了通知
    , errOfflinePinNotCached         :: !Text
      -- ^ オフライン時にキャッシュ未保存文書のピン切替を試みた際のエラー
    , errOfflineDuplicateNotCached   :: !Text
      -- ^ オフライン時にキャッシュ未保存文書の複製を試みた際のエラー
    , filterRootUnfoldered           :: !Text
      -- ^ 未分類 (ルート直下) フォルダ絞り込み選択肢・ツリー項目ラベル
    , folderTreeAriaLabel            :: !Text
      -- ^ フォルダ階層ツリーの aria-label
    , folderTreeAllLabel             :: !Text
      -- ^ フォルダツリーの「すべて」項目ラベル
    , folderTreeExpandAria           :: !Text
      -- ^ 親フォルダ展開ボタンの aria-label 接頭辞
    , folderTreeCollapseAria         :: !Text
      -- ^ 親フォルダ折りたたみボタンの aria-label 接頭辞
    , folderTreeDirectSuffix         :: !Text
      -- ^ フォルダツールチップ用の直下件数ラベル
    , folderTreeTotalSuffix          :: !Text
      -- ^ フォルダツールチップ用の配下合計件数ラベル
    , mergeMetaPinnedLabel           :: !Text
      -- ^ 3-way マージモーダルのピン留め項目ラベル
    , mergeMetaPinnedTrue            :: !Text
      -- ^ 3-way マージモーダルのピン留め ON 表示
    , mergeMetaPinnedFalse           :: !Text
      -- ^ 3-way マージモーダルのピン留め OFF 表示
    , sortDeletedDesc                :: !Text
      -- ^ ゴミ箱ソート選択肢: 削除が新しい順
    , sortDeletedAsc                 :: !Text
      -- ^ ゴミ箱ソート選択肢: 削除が古い順
    , docDeletedAtPrefix             :: !Text
      -- ^ ゴミ箱一覧行の削除日時表示接頭辞 (例: "削除: ")
    , searchQuerySyntaxHint          :: !Text
      -- ^ サイドバー検索入力欄の複数語 AND / 除外構文ツールチップ案内
    , filterFormatLabel              :: !Text
      -- ^ 形式フィルタセレクトの aria-label
    , filterAllFormats               :: !Text
      -- ^ 形式フィルタ「すべての形式」選択肢
    , filterPinnedOnly               :: !Text
      -- ^ ピン留めのみ絞り込みトグルラベル
    , filterUntaggedOnly             :: !Text
      -- ^ タグなし文書のみ絞り込みトグルラベル
    , filterAddTagPlaceholder        :: !Text
      -- ^ 複数タグ絞り込み用「+ タグ追加」セレクトのプレースホルダ
    , filterAddTagAria               :: !Text
      -- ^ 複数タグ追加セレクトの aria-label
    , filterRemoveTagAriaPrefix      :: !Text
      -- ^ 選択中タグチップ解除ボタンの aria-label 接頭辞
    , filterTagModeAria              :: !Text
      -- ^ 複数タグ AND/OR 切替グループの aria-label
    , filterTagModeAnd               :: !Text
      -- ^ 複数タグ AND 結合ボタンラベル
    , filterTagModeOr                :: !Text
      -- ^ 複数タグ OR 結合ボタンラベル
    , searchHitCountSuffix           :: !Text
      -- ^ 検索結果行の一致件数バッジ接尾辞 (例: "件一致")
    , searchHitLinePrefix            :: !Text
      -- ^ 検索結果行の先頭一致行番号接頭辞 (例: "L")
    , savedSearchesHeading           :: !Text
      -- ^ 保存済み検索セクションのラベル / aria-label
    , actionOpenSaveSearch           :: !Text
      -- ^ 現在の絞込条件を保存するフォーム展開ボタン
    , savedSearchNamePlaceholder     :: !Text
      -- ^ 保存済み検索の名前入力欄プレースホルダ
    , actionSaveSearchConfirm        :: !Text
      -- ^ 保存済み検索を確定保存するボタン
    , actionCancelSaveSearch         :: !Text
      -- ^ 保存済み検索フォームを閉じるボタン
    , actionDeleteSavedSearchAria    :: !Text
      -- ^ 保存済み検索削除ボタンの aria-label 接頭辞
    , noticeSavedSearchSaved         :: !Text
      -- ^ 保存済み検索を保存した際のトースト通知
    , noticeSavedSearchDeleted       :: !Text
      -- ^ 保存済み検索を削除した際のトースト通知
    , noticeSavedSearchLimitReached  :: !Text
      -- ^ 保存済み検索が上限 (32 件) に達している場合の通知
    , noticeSavedSearchNameEmpty     :: !Text
      -- ^ 保存済み検索の名前が空欄の場合の通知
    , previewSearchRegexDisabled     :: !Text
      -- ^ プレビュー専用モードで正規表現検索が無効である旨のツールチップ案内
    , actionToggleBulkSelect         :: !Text
      -- ^ サイドバー複数選択モード切替ボタンラベル (M66)
    , actionExitBulkSelect           :: !Text
      -- ^ 複数選択モード終了ボタンラベル
    , bulkSelectedCountSuffix        :: !Text
      -- ^ 選択中件数サマリ接尾辞 (例: "件選択")
    , actionBulkSelectAll            :: !Text
      -- ^ 表示中の文書を全選択するボタンラベル
    , actionBulkClearSelection       :: !Text
      -- ^ 選択解除ボタンラベル
    , actionBulkMoveFolder           :: !Text
      -- ^ 一括フォルダ移動パネル展開ボタン
    , actionBulkMoveToRoot           :: !Text
      -- ^ ルート (未分類) へ移動するボタン
    , actionBulkAddTags              :: !Text
      -- ^ 一括タグ追加パネル展開ボタン
    , actionBulkRemoveTags           :: !Text
      -- ^ 一括タグ削除パネル展開ボタン
    , actionBulkPin                  :: !Text
      -- ^ 一括ピン留めボタン
    , actionBulkUnpin                :: !Text
      -- ^ 一括ピン解除ボタン
    , actionBulkSoftDelete           :: !Text
      -- ^ 一括ゴミ箱移動ボタン
    , actionBulkRestore              :: !Text
      -- ^ 一括復元ボタン (ゴミ箱タブ)
    , actionBulkPermanentDelete      :: !Text
      -- ^ 一括完全削除ボタン (ゴミ箱タブ)
    , bulkFolderInputPlaceholder     :: !Text
      -- ^ 一括フォルダ移動先の入力欄プレースホルダ
    , bulkTagsInputPlaceholder       :: !Text
      -- ^ 一括タグ追加／削除の入力欄プレースホルダ
    , actionBulkApply                :: !Text
      -- ^ 一括移動／タグ操作の適用ボタン
    , bulkSelectLimitNotice          :: !Text
      -- ^ 一括選択上限 (200 件) 到達時の案内
    , bulkDocCheckboxAriaPrefix      :: !Text
      -- ^ 各文書チェックボックスの aria-label 接頭辞
    , confirmBulkPermanentDelTitle   :: !Text
      -- ^ 一括完全削除確認モーダルのタイトル
    , confirmBulkPermanentDelPrefix  :: !Text
      -- ^ 一括完全削除確認モーダル本文接頭辞
    , confirmBulkPermanentDelSuffix  :: !Text
      -- ^ 一括完全削除確認モーダル本文接尾辞
    , noticeBulkMovedSuffix          :: !Text
      -- ^ 一括移動完了トースト接尾辞
    , noticeBulkTagsAddedSuffix      :: !Text
      -- ^ 一括タグ追加完了トースト接尾辞
    , noticeBulkTagsRemovedSuffix    :: !Text
      -- ^ 一括タグ削除完了トースト接尾辞
    , noticeBulkPinnedSuffix         :: !Text
      -- ^ 一括ピン留め完了トースト接尾辞
    , noticeBulkUnpinnedSuffix       :: !Text
      -- ^ 一括ピン解除完了トースト接尾辞
    , noticeBulkSoftDeletedSuffix    :: !Text
      -- ^ 一括ゴミ箱移動完了トースト接尾辞
    , noticeBulkRestoredSuffix       :: !Text
      -- ^ 一括復元完了トースト接尾辞
    , noticeBulkPermanentDelSuffix   :: !Text
      -- ^ 一括完全削除完了トースト接尾辞
    , noticeBulkNoEligible           :: !Text
      -- ^ 一括操作の対象文書が 0 件だったときの通知
    , errBulkRequiresOnline          :: !Text
      -- ^ オフライン時に一括／フォルダ管理／タグ管理を試みた際の案内
    , actionCreateDocInFolderAria    :: !Text
      -- ^ フォルダツリー行「配下に新規作成」ボタンの aria-label 接頭辞
    , actionManageFolderAria         :: !Text
      -- ^ フォルダツリー行「フォルダ管理」ボタンの aria-label 接頭辞
    , folderManageTitlePrefix        :: !Text
      -- ^ フォルダ管理インラインパネルの見出し接頭辞
    , folderRenamePlaceholder        :: !Text
      -- ^ フォルダリネーム先入力欄のプレースホルダ
    , actionFolderRename             :: !Text
      -- ^ フォルダリネーム確定ボタン
    , actionFolderDeleteMoveRoot     :: !Text
      -- ^ フォルダ削除 (ルート退避) ボタン
    , actionFolderDeleteTrash        :: !Text
      -- ^ フォルダ削除 (配下ゴミ箱移動) 開始ボタン
    , actionFolderDeleteTrashConfirm :: !Text
      -- ^ フォルダ削除 (配下ゴミ箱移動) 最終確定ボタン
    , noticeFolderRenamedSuffix      :: !Text
      -- ^ フォルダリネーム完了トースト接尾辞
    , noticeFolderDeletedRootSuffix  :: !Text
      -- ^ フォルダ削除 (ルート退避) 完了トースト接尾辞
    , noticeFolderDeletedTrashSuffix :: !Text
      -- ^ フォルダ削除 (ゴミ箱移動) 完了トースト接尾辞
    , actionToggleTagManager         :: !Text
      -- ^ タグ一括管理パネル開閉ボタン
    , tagManagerHeading              :: !Text
      -- ^ タグ一括管理パネル見出し
    , tagRenamePlaceholder           :: !Text
      -- ^ タグリネーム／統合先入力欄のプレースホルダ
    , actionTagRename                :: !Text
      -- ^ タグリネーム／統合確定ボタン
    , actionTagDelete                :: !Text
      -- ^ タグ一括削除開始ボタン
    , actionTagDeleteConfirm         :: !Text
      -- ^ タグ一括削除最終確定ボタン
    , noticeTagRenamedSuffix         :: !Text
      -- ^ タグリネーム／統合完了トースト接尾辞
    , noticeTagDeletedSuffix         :: !Text
      -- ^ タグ一括削除完了トースト接尾辞
    , valBatchDocumentsEmpty         :: !Text
      -- ^ 一括操作の対象文書未選択エラー
    , valBatchDocumentsTooMany       :: !Text
      -- ^ 一括操作の対象文書上限超過エラー
    , valBatchTagsEmpty              :: !Text
      -- ^ 一括タグ操作のタグ未入力エラー
    , valFolderRenameSame            :: !Text
      -- ^ フォルダリネーム同一パスエラー
    , valFolderRenameDescendant      :: !Text
      -- ^ フォルダ自身の配下へのリネームエラー
    , valTagRenameSame               :: !Text
      -- ^ タグリネーム同一名エラー
    } deriving (Eq)

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル用の独立文言レコード (M52)。
data BackupZipUiMessages = BackupZipUiMessages
    { actionOpenBackupZipModal          :: !Text
      -- ^ サイドバー一覧ヘッダに配置するコンパクトな起動ボタンラベル
    , actionOpenBackupZipModalAria      :: !Text
      -- ^ 起動ボタンの aria-label / title
    , modalTitle                        :: !Text
      -- ^ モーダル見出し
    , modalLead                         :: !Text
      -- ^ モーダル冒頭の補助説明
    , zipSectionTitle                   :: !Text
      -- ^ ZIP 一括出力セクション見出し
    , zipSectionDesc                    :: !Text
      -- ^ ZIP 一括出力セクションの説明文
    , zipScopeLabel                     :: !Text
      -- ^ ZIP 出力対象範囲ラジオ群のラベル
    , zipScopeAllActive                 :: !Text
      -- ^ 選択肢: 稼働中のすべての文書
    , zipScopeCurrentFilter             :: !Text
      -- ^ 選択肢: 現在の絞込条件に一致する文書
    , zipScopeTrashHint                 :: !Text
      -- ^ ゴミ箱タブ表示中に稼働中全文書へフォールバックする旨の注記
    , actionStartZipExport              :: !Text
      -- ^ ZIP 出力実行ボタン
    , actionZipExporting                :: !Text
      -- ^ ZIP 出力中の進捗ラベル接頭辞
    , noticeZipExportEmpty              :: !Text
      -- ^ ZIP 出力対象が 0 件のときの通知
    , noticeZipExportCancelled          :: !Text
      -- ^ ZIP 出力キャンセル通知
    , noticeZipExportDonePrefix         :: !Text
      -- ^ ZIP 出力完了通知の接頭辞
    , noticeZipExportDoneSuffix         :: !Text
      -- ^ ZIP 出力完了通知の接尾辞
    , restoreSectionTitle               :: !Text
      -- ^ JSON バックアップ復元セクション見出し
    , restoreSectionDesc                :: !Text
      -- ^ JSON バックアップ復元セクションの説明文
    , actionPickBackupFile              :: !Text
      -- ^ JSON ファイル選択ボタン (未選択時)
    , actionChangeBackupFile            :: !Text
      -- ^ JSON ファイル再選択ボタン (選択済み時)
    , actionClearBackupFile             :: !Text
      -- ^ 選択済みバックアップのクリアボタン
    , restoreLoadingExisting            :: !Text
      -- ^ 重複判定用の既存文書サマリ取得中メッセージ
    , restorePreviewFileLabel           :: !Text
      -- ^ 選択中ファイル名の接頭辞
    , restorePreviewTotalLabel          :: !Text
      -- ^ プレビュー統計: 総件数
    , restorePreviewValidLabel          :: !Text
      -- ^ プレビュー統計: 復元可能
    , restorePreviewImportCountLabel    :: !Text
      -- ^ プレビュー統計: 作成予定
    , restorePreviewSkipLabel           :: !Text
      -- ^ プレビュー統計: 重複スキップ
    , restorePreviewInvalidLabel        :: !Text
      -- ^ プレビュー統計: 検証エラー
    , restoreIssuesHeading              :: !Text
      -- ^ 個別検証エラー一覧の見出し
    , restoreIssuesMorePrefix           :: !Text
      -- ^ 6 件目以降の省略表示接頭辞 (例: "他 ")
    , restoreIssuesMoreSuffix           :: !Text
      -- ^ 6 件目以降の省略表示接尾辞 (例: " 件のエラー")
    , restorePolicyLabel                :: !Text
      -- ^ 衝突処理ポリシーラジオ群のラベル
    , restorePolicyCreateAll            :: !Text
      -- ^ 選択肢: すべて新規文書として取り込む
    , restorePolicySkipDuplicate        :: !Text
      -- ^ 選択肢: 既存文書と重複するエントリをスキップ
    , actionStartRestore                :: !Text
      -- ^ 復元実行ボタン
    , actionRestoring                   :: !Text
      -- ^ 復元処理中の進捗ラベル接頭辞
    , restoreOfflineHint                :: !Text
      -- ^ オフライン時のローカル復元・自動同期案内
    , restoreNoImportableHint           :: !Text
      -- ^ 作成対象が 0 件のときの案内
    , restoreReportHeading              :: !Text
      -- ^ 復元結果レポート見出し
    , restoreReportCreatedLabel         :: !Text
      -- ^ レポート項目: 作成
    , restoreReportSkippedLabel         :: !Text
      -- ^ レポート項目: 重複スキップ
    , restoreReportFailedLabel          :: !Text
      -- ^ レポート項目: 失敗
    , restoreReportRemainingLabel       :: !Text
      -- ^ レポート項目: 未処理
    , restoreReportQuotaStopped         :: !Text
      -- ^ クォータ上限到達による安全中断メッセージ
    , restoreReportCancelled            :: !Text
      -- ^ ユーザーキャンセルによる中断メッセージ
    , restoreReportOfflineStopped       :: !Text
      -- ^ 通信エラーによる中断メッセージ
    , noticeRestoreDonePrefix           :: !Text
      -- ^ 復元完了トースト接頭辞
    , noticeRestoreDoneSuffix           :: !Text
      -- ^ 復元完了トースト接尾辞
    , noticeRestorePartialSuffix        :: !Text
      -- ^ 部分成功・中断時のトースト接尾辞
    , errBackupFileTooLarge             :: !Text
      -- ^ バックアップファイル全体サイズ超過エラー
    , errBackupMalformedJson            :: !Text
      -- ^ JSON 構文不正エラー
    , errBackupMissingVersion           :: !Text
      -- ^ version フィールド欠落エラー
    , errBackupUnsupportedVersionPrefix :: !Text
      -- ^ 未対応バージョン接頭辞
    , errBackupUnsupportedVersionSuffix :: !Text
      -- ^ 未対応バージョン接尾辞
    , errBackupMissingDocuments         :: !Text
      -- ^ documents 配列欠落エラー
    , errBackupEmptyDocuments           :: !Text
      -- ^ documents 配列空エラー
    , errBackupTooManyDocumentsPrefix   :: !Text
      -- ^ 文書件数上限超過接頭辞
    , errBackupTooManyDocumentsSuffix   :: !Text
      -- ^ 文書件数上限超過接尾辞
    , errEntryNotObject                 :: !Text
      -- ^ 個別エントリが JSON オブジェクトではない
    , errEntryMissingFieldPrefix        :: !Text
      -- ^ 個別エントリの必須フィールド欠落接頭辞
    , errEntryInvalidFieldPrefix        :: !Text
      -- ^ 個別エントリのフィールド型/書式不正接頭辞
    , cmdOpenBackupZipModal             :: !Text
      -- ^ コマンドパレット項目名
    , cmdOpenBackupZipModalDesc         :: !Text
      -- ^ コマンドパレット説明文
    , errZipEncrypted                   :: !Text
      -- ^ 暗号化 ZIP エラー
    , errZipUnsupportedMethod           :: !Text
      -- ^ 未対応圧縮方式 ZIP エラー
    , errZipBomb                        :: !Text
      -- ^ ZIP bomb 検知エラー
    , errZipPathTraversal               :: !Text
      -- ^ パストラバーサル / シンボリックリンク検知エラー
    , errZipMalformed                   :: !Text
      -- ^ ZIP 形式不正エラー
    , errZipEmpty                       :: !Text
      -- ^ 取り込み対象ファイルなし ZIP エラー
    , errZipTooManyEntriesPrefix        :: !Text
      -- ^ ZIP エントリ数上限超過接頭辞
    , errZipTooManyEntriesSuffix        :: !Text
      -- ^ ZIP エントリ数上限超過接尾辞
    , errZipEntryUnsupportedType        :: !Text
      -- ^ ZIP 個別エントリ: 未対応拡張子
    , errZipEntryTooLarge               :: !Text
      -- ^ ZIP 個別エントリ: 5 MiB 超過
    , errZipEntryCorrupt                :: !Text
      -- ^ ZIP 個別エントリ: CRC 不一致・破損
    , errZipEntryInvalidUtf8            :: !Text
      -- ^ ZIP 個別エントリ: UTF-8 不正
    , errZipEntryUnsupportedMethod      :: !Text
      -- ^ ZIP 個別エントリ: 未対応圧縮方式
    , importFrontmatterLabel            :: !Text
      -- ^ 通常 .md インポート時の任意 YAML Frontmatter 復元チェックボックスラベル
    , importFrontmatterHint             :: !Text
      -- ^ 通常 .md インポート時の任意 YAML Frontmatter 復元補足説明
    , dropOverlayTitle                  :: !Text
      -- ^ ドラッグ＆ドロップ重ね表示見出し
    , dropOverlayDesc                   :: !Text
      -- ^ ドラッグ＆ドロップ重ね表示補足
    , errDropUnsupportedPrefix          :: !Text
      -- ^ 未対応ファイルドロップエラー接頭辞
    , errDropUnsupportedFile            :: !Text
      -- ^ 混在ドロップ時の個別未対応ファイル理由
    , errDropMixedBackup                :: !Text
      -- ^ .json/.zip を含む複数同時ドロップ拒否メッセージ
    , multiImportProgressPrefix         :: !Text
      -- ^ 複数ファイル逐次インポート進捗接頭辞
    , noticeMultiImportCancelled        :: !Text
      -- ^ 複数ファイル逐次インポートキャンセル通知
    , noticeMultiImportQuotaStopped     :: !Text
      -- ^ 複数ファイル逐次インポートクォータ到達中断メッセージ
    , noticeMultiImportOfflineStopped   :: !Text
      -- ^ 複数ファイル逐次インポート通信エラー中断メッセージ
    , noticeMultiImportPartialSuffix    :: !Text
      -- ^ 複数ファイル逐次インポート途中中断通知接尾辞
    , jsonBackupSectionTitle            :: !Text
      -- ^ JSON 完全バックアップ出力セクション見出し (M68 Phase 2)
    , jsonBackupSectionDesc             :: !Text
      -- ^ JSON 完全バックアップ出力セクション説明 (M68 Phase 2)
    , jsonBackupIncludeTrashedLabel     :: !Text
      -- ^ ゴミ箱文書を含めるチェックボックスラベル (M68 Phase 2)
    , jsonBackupIncludeRevisionsLabel   :: !Text
      -- ^ リビジョン履歴を含めるチェックボックスラベル (M68 Phase 2)
    , jsonBackupRevisionsOfflineHint    :: !Text
      -- ^ オフライン時はリビジョン履歴出力が無効である旨の案内 (M68 Phase 2)
    , actionStartJsonBackup             :: !Text
      -- ^ JSON バックアップ実行ボタン (M68 Phase 2)
    , previewTrashedBadgePrefix         :: !Text
      -- ^ 復元プレビュー: 元バックアップ内のゴミ箱文書件数接頭辞 (M68 Phase 2)
    , previewRevisionsBadgePrefix       :: !Text
      -- ^ 復元プレビュー: 元バックアップ内のリビジョン履歴合計件数接頭辞 (M68 Phase 2)
    , previewRevisionsBadgeUnit         :: !Text
      -- ^ 復元プレビュー: リビジョン件数単位 (M68 Phase 2)
    } deriving (Eq)

-- | 保存前差分確認モーダル・Unified / Side-by-Side 切替・コンテキスト行数切替用の独立文言レコード (M53)。
data DiffUiMessages = DiffUiMessages
    { actionOpenDiffBeforeSave      :: !Text
      -- ^ ツールバーに配置する「差分確認」ボタンラベル
    , actionOpenDiffBeforeSaveTitle :: !Text
      -- ^ 「差分確認」ボタンの title ツールチップ
    , saveDiffModalTitle            :: !Text
      -- ^ 保存前差分確認モーダルの見出し
    , saveDiffModalLead             :: !Text
      -- ^ 保存前差分確認モーダルの補足説明
    , saveDiffOfflineLead           :: !Text
      -- ^ オフライン時の保存前差分確認モーダルの補足説明
    , saveDiffNoChanges             :: !Text
      -- ^ 直近保存版と差分がない場合の案内
    , saveDiffBodyUnchanged         :: !Text
      -- ^ メタデータのみ変更され本文に差分がない場合の案内
    , saveDiffMetaHeading           :: !Text
      -- ^ タイトル・形式・フォルダ・タグ変更一覧の見出し
    , saveDiffMetaTitle             :: !Text
      -- ^ メタデータ差分: タイトルラベル
    , saveDiffMetaFormat            :: !Text
      -- ^ メタデータ差分: 形式ラベル
    , saveDiffMetaFolder            :: !Text
      -- ^ メタデータ差分: フォルダラベル
    , saveDiffMetaTags              :: !Text
      -- ^ メタデータ差分: タグラベル
    , saveDiffMetaRootFolder        :: !Text
      -- ^ フォルダ未指定 (ルート) 表記
    , saveDiffMetaNoTags            :: !Text
      -- ^ タグ未設定表記
    , actionSaveFromDiff            :: !Text
      -- ^ 保存前差分モーダル内の直接保存ボタンラベル
    , actionSaveFromDiffOffline     :: !Text
      -- ^ オフライン時の保存前差分モーダル内直接保存ボタンラベル
    , diffModeGroupAria             :: !Text
      -- ^ Unified / Side-by-Side 切替グループの aria-label
    , diffModeUnifiedLabel          :: !Text
      -- ^ Unified 表示切替ボタンラベル
    , diffModeSideBySideLabel       :: !Text
      -- ^ Side-by-Side 表示切替ボタンラベル
    , diffModeSbsDisabledTitle      :: !Text
      -- ^ 狭幅・コンパクト表示で Side-by-Side が無効化されている際のツールチップ
    , diffModeFallbackNote          :: !Text
      -- ^ Side-by-Side 選択中に狭幅・コンパクト表示へ自動フォールバックした際の補足表示
    , diffContextLabel              :: !Text
      -- ^ コンテキスト行数セレクタのラベル
    , diffContextOptZero            :: !Text
      -- ^ コンテキスト 0 行 (変更行のみ)
    , diffContextOptThree           :: !Text
      -- ^ コンテキスト 3 行 (標準)
    , diffContextOptFive            :: !Text
      -- ^ コンテキスト 5 行
    , diffContextOptTen             :: !Text
      -- ^ コンテキスト 10 行
    , diffContextOptTwenty          :: !Text
      -- ^ コンテキスト 20 行
    , diffContextOptFifty           :: !Text
      -- ^ コンテキスト 50 行
    , diffContextOptFull            :: !Text
      -- ^ 保存前差分向けの全文コンテキスト表示
    , diffStatsLinesUnit            :: !Text
      -- ^ 差分行数統計の単位接尾辞
    , diffSbsOldHeader              :: !Text
      -- ^ Side-by-Side 左カラム (変更前) ヘッダ
    , diffSbsNewHeader              :: !Text
      -- ^ Side-by-Side 右カラム (変更後) ヘッダ
    , cmdOpenDiffBeforeSave         :: !Text
      -- ^ コマンドパレット項目名
    , cmdOpenDiffBeforeSaveDesc     :: !Text
      -- ^ コマンドパレット説明文
    , saveDiffNoteLabel             :: !Text
      -- ^ 保存前差分モーダル: リビジョンメモ入力欄ラベル
    , saveDiffNotePlaceholder       :: !Text
      -- ^ 保存前差分モーダル: リビジョンメモ入力欄プレースホルダ
    , saveDiffLabelLabel            :: !Text
      -- ^ 保存前差分モーダル: 名前付きスナップショットラベル入力欄ラベル
    , saveDiffLabelPlaceholder      :: !Text
      -- ^ 保存前差分モーダル: 名前付きスナップショットラベル入力欄プレースホルダ
    , saveDiffMetaOnlyNoRevHint     :: !Text
      -- ^ 保存前差分モーダル: メタデータのみ変更時は新リビジョンが作られないためメモ・ラベル非適用の案内
    , historySearchPlaceholder      :: !Text
      -- ^ 履歴パネル: キーワード検索入力欄プレースホルダ
    , historySearchAria             :: !Text
      -- ^ 履歴パネル: キーワード検索入力欄の aria-label
    , historySearchSubmit           :: !Text
      -- ^ 履歴パネル: 検索実行ボタン
    , historySearchClear            :: !Text
      -- ^ 履歴パネル: 検索クリアボタン
    , historyNamedOnlyLabel         :: !Text
      -- ^ 履歴パネル: 名前付きスナップショットのみフィルタトグル
    , historyFilteredEmpty          :: !Text
      -- ^ 履歴パネル: 検索・フィルタ条件に一致するリビジョンがない場合の案内
    , historyTabDraftDiff           :: !Text
      -- ^ 履歴パネル詳細タブ: 現在編集中のドラフトと過去版の直接比較
    , historyDraftDiffTargetLabel   :: !Text
      -- ^ ドラフト比較タブの比較先バッジ文言 (例: "編集中")
    , historyDraftDiffHeading       :: !Text
      -- ^ ドラフト比較タブの見出し説明 (選択リビジョン -> 現在の編集内容)
    , historyDraftDiffUnchanged     :: !Text
      -- ^ ドラフト比較タブで選択リビジョンと現在の編集内容が完全一致している場合の案内
    , historyDraftDiffBodyUnchanged :: !Text
      -- ^ ドラフト比較タブでタイトル・形式のみ異なり本文が一致している場合の案内
    , historyDraftDiffRefresh       :: !Text
      -- ^ ドラフト比較タブで最新の編集内容から再計算するボタン
    , historyEditMetaAction         :: !Text
      -- ^ 履歴詳細: メモ・ラベル編集フォームを開くボタン
    , historyEditMetaSave           :: !Text
      -- ^ 履歴詳細: メモ・ラベルを保存するボタン
    , historyEditMetaSaving         :: !Text
      -- ^ 履歴詳細: メモ・ラベル保存中ラベル
    , historyNoteLabel              :: !Text
      -- ^ 履歴詳細: メモラベル
    , historySnapshotLabel          :: !Text
      -- ^ 履歴詳細: スナップショットラベル
    , historyActionFork             :: !Text
      -- ^ 履歴詳細: 過去版を別文書として複製（フォーク）ボタン
    , historyActionForking          :: !Text
      -- ^ 履歴詳細: フォーク処理中ラベル
    , historyActionCopyBody         :: !Text
      -- ^ 履歴詳細: 過去版本文コピーボタン
    , historyActionExportBody       :: !Text
      -- ^ 履歴詳細: 過去版本文ダウンロードボタン
    , historyForkTitleSuffixPrefix  :: !Text
      -- ^ フォーク作成タイトル接尾辞の前半 (例: @" (r"@)
    , historyForkTitleSuffixSuffix  :: !Text
      -- ^ フォーク作成タイトル接尾辞の後半 (例: @" から複製)"@)
    , historyForkDefaultNoteSuffix  :: !Text
      -- ^ フォーク作成時に初版へ付与する既定メモの後半 (例: @" から複製"@)
    , noticeRevisionMetaSaved       :: !Text
      -- ^ リビジョンメモ・ラベル更新成功トースト
    , noticeRevisionForked          :: !Text
      -- ^ 過去版フォーク成功トースト
    , noticeRevisionBodyCopied      :: !Text
      -- ^ 過去版本文コピー成功トースト
    , valRevisionNoteEmpty          :: !Text
      -- ^ バリデーション: 空のリビジョンメモ
    , valRevisionNoteTooLong        :: !Text
      -- ^ バリデーション: リビジョンメモ文字数超過
    , valRevisionNoteControlChar    :: !Text
      -- ^ バリデーション: リビジョンメモ制御文字
    , valSnapshotLabelEmpty         :: !Text
      -- ^ バリデーション: 空のスナップショットラベル
    , valSnapshotLabelTooLong       :: !Text
      -- ^ バリデーション: スナップショットラベル文字数超過
    , valSnapshotLabelControlChar   :: !Text
      -- ^ バリデーション: スナップショットラベル制御文字
    , actionOpenDraftCenter         :: !Text
      -- ^ ヘッダ: ドラフトセンターを開くボタンラベル (M68 Phase 2)
    , actionOpenDraftCenterAria     :: !Text
      -- ^ ヘッダ: ドラフトセンターボタンの aria-label (M68 Phase 2)
    , cmdOpenDraftCenter            :: !Text
      -- ^ コマンドパレット: ドラフトセンターを開く (M68 Phase 2)
    , cmdOpenDraftCenterDesc        :: !Text
      -- ^ コマンドパレット: ドラフトセンター説明 (M68 Phase 2)
    , draftCenterTitle              :: !Text
      -- ^ ドラフトセンターモーダル見出し (M68 Phase 2)
    , draftCenterLead               :: !Text
      -- ^ ドラフトセンターモーダル説明 (M68 Phase 2)
    , draftCenterEmpty              :: !Text
      -- ^ 未保存ドラフト・未同期キュー・競合がすべて 0 件のときの案内 (M68 Phase 2)
    , draftCenterStatDrafts         :: !Text
      -- ^ サマリ: 未保存ドラフト (M68 Phase 2)
    , draftCenterStatOrphans        :: !Text
      -- ^ サマリ: 孤立ドラフト (M68 Phase 2)
    , draftCenterStatPending        :: !Text
      -- ^ サマリ: 未同期キュー (M68 Phase 2)
    , draftCenterStatConflicts      :: !Text
      -- ^ サマリ: 同期競合 (M68 Phase 2)
    , draftCenterSecDrafts          :: !Text
      -- ^ セクション: 未保存ローカルドラフト (M68 Phase 2)
    , draftCenterSecOrphans         :: !Text
      -- ^ セクション: 孤立ドラフト (M68 Phase 2)
    , draftCenterSecPending         :: !Text
      -- ^ セクション: 未同期保存キュー (M68 Phase 2)
    , draftCenterSecConflicts       :: !Text
      -- ^ セクション: 同期競合 (M68 Phase 2)
    , draftCenterCurrentBadge       :: !Text
      -- ^ 現在編集中の文書であることを示すバッジ (M68 Phase 2)
    , draftCenterLocalCreateBadge   :: !Text
      -- ^ オフライン新規作成文書バッジ (M68 Phase 2)
    , draftCenterActionOpen         :: !Text
      -- ^ ドラフトセンター: 文書を開く (M68 Phase 2)
    , draftCenterActionDiscard      :: !Text
      -- ^ ドラフトセンター: 個別破棄 (M68 Phase 2)
    , draftCenterActionSyncAll      :: !Text
      -- ^ ドラフトセンター: 今すぐ一括同期 (M68 Phase 2)
    , draftCenterActionDiscardAll   :: !Text
      -- ^ ドラフトセンター: 未保存ドラフトをすべて破棄 (M68 Phase 2)
    , draftCenterConfirmDiscardAll  :: !Text
      -- ^ ドラフトセンター: 全件破棄確認ボタン (M68 Phase 2)
    , noticeDraftsAllDiscarded      :: !Text
      -- ^ ドラフトセンター: 未保存ドラフト全件破棄完了通知 (M68 Phase 2)
    , noticeDraftDiscardedOne       :: !Text
      -- ^ ドラフトセンター: 個別ドラフト破棄完了通知 (M68 Phase 2)
    , mergeTabResolveLabel          :: !Text
      -- ^ 3-way マージタブ: 競合の解決 (M68 Phase 2)
    , mergeTabPreviewLabel          :: !Text
      -- ^ 3-way マージタブ: 結果プレビュー (M68 Phase 2)
    , mergeCompareOursTheirsLabel   :: !Text
      -- ^ 3-way マージ対比切替: ローカル vs サーバ (M68 Phase 2)
    , mergeCompareFromBaseLabel     :: !Text
      -- ^ 3-way マージ対比切替: Base からの差分対比 (M68 Phase 2)
    , mergeCompareBaseToOursLabel   :: !Text
      -- ^ Base 対比左ペイン見出し (M68 Phase 2)
    , mergeCompareBaseToTheirsLabel :: !Text
      -- ^ Base 対比右ペイン見出し (M68 Phase 2)
    , mergePreviewVsServerLabel     :: !Text
      -- ^ 結果プレビュー基準: サーバ最新版との差分 (M68 Phase 2)
    , mergePreviewVsBaseLabel       :: !Text
      -- ^ 結果プレビュー基準: 共通祖先 (Base) との差分 (M68 Phase 2)
    , mergePreviewUnresolvedWarn    :: !Text
      -- ^ 結果プレビュー: 未解決ブロック残存警告 (M68 Phase 2)
    , mergePreviewNoDiff            :: !Text
      -- ^ 結果プレビュー: 基準版と差分なし (M68 Phase 2)
    , mergeActionPrevConflict       :: !Text
      -- ^ 3-way マージ: 前の競合へ (M68 Phase 2)
    , mergeActionNextConflictStep   :: !Text
      -- ^ 3-way マージ: 次の競合へ (M68 Phase 2)
    , mergeKeyboardGuide            :: !Text
      -- ^ 3-way マージ: キーボードショートカット案内 (M68 Phase 2)
    , mergeCustomInsertOurs         :: !Text
      -- ^ カスタム編集補助: ローカルを貼付 (M68 Phase 2)
    , mergeCustomInsertTheirs       :: !Text
      -- ^ カスタム編集補助: サーバを貼付 (M68 Phase 2)
    , mergeCustomInsertBoth         :: !Text
      -- ^ カスタム編集補助: 両方を貼付 (M68 Phase 2)
    , mergeCustomInsertBase         :: !Text
      -- ^ カスタム編集補助: Base を貼付 (M68 Phase 2)
    , mergeActionSaveAsNew          :: !Text
      -- ^ 3-way マージ: 別文書として保存 (M68 Phase 2)
    , mergeActionSavingAsNew        :: !Text
      -- ^ 3-way マージ: 別文書保存中 (M68 Phase 2)
    , mergeSaveAsNewTitleSuffix     :: !Text
      -- ^ 別文書保存タイトル接尾辞 (M68 Phase 2)
    , mergeSaveAsNewNoteSuffix      :: !Text
      -- ^ 別文書保存時の初版リビジョンメモ接尾辞 (M68 Phase 2)
    , noticeMergeSavedAsNew         :: !Text
      -- ^ 3-way マージ結果を別文書として保存完了通知 (M68 Phase 2)
    , displayIdleAutoSaveLabel      :: !Text
      -- ^ 詳細設定: アイドル自動保存ラベル (M68 Phase 2)
    , displayIdleAutoSaveHint       :: !Text
      -- ^ 詳細設定: アイドル自動保存説明 (M68 Phase 2)
    , displayIdleAutoSaveOff        :: !Text
      -- ^ アイドル自動保存: オフ (既定) (M68 Phase 2)
    , displayIdleAutoSave30s        :: !Text
      -- ^ アイドル自動保存: 30秒 (M68 Phase 2)
    , displayIdleAutoSave60s        :: !Text
      -- ^ アイドル自動保存: 60秒 (M68 Phase 2)
    , displayIdleAutoSave120s       :: !Text
      -- ^ アイドル自動保存: 2分 (M68 Phase 2)
    , idleAutoSaveRevisionNote      :: !Text
      -- ^ アイドル自動保存で作成されたリビジョンへ付与する識別用メモ (M68 Phase 2)
    } deriving (Eq)

-- | ユーザー設定マルチ端末同期 UI およびマクロ／ショートカット JSON 入出力 UI 用の独立文言レコード (M54)。
data PrefsSyncUiMessages = PrefsSyncUiMessages
    { syncSectionTitle                    :: !Text
      -- ^ アカウント設定モーダル内の設定同期セクション見出し
    , syncSectionDesc                     :: !Text
      -- ^ 設定同期セクションの補足説明
    , syncStatusLabel                     :: !Text
      -- ^ 設定同期ステータスのグループラベル
    , syncStatusIdle                      :: !Text
      -- ^ 同期ステータス: 未同期
    , syncStatusSyncing                   :: !Text
      -- ^ 同期ステータス: 同期中
    , syncStatusSynced                    :: !Text
      -- ^ 同期ステータス: 同期済み
    , syncStatusPending                   :: !Text
      -- ^ 同期ステータス: 未送信あり
    , syncStatusError                     :: !Text
      -- ^ 同期ステータス: 同期エラー
    , syncVersionPrefix                   :: !Text
      -- ^ バージョン番号接頭辞 (例: "v")
    , syncActionNow                       :: !Text
      -- ^ 今すぐ同期ボタンラベル
    , syncActionSyncing                   :: !Text
      -- ^ 同期実行中ボタンラベル
    , syncDisplayToggleLabel              :: !Text
      -- ^ 表示設定バー内の同期トグルラベル
    , syncDisplayAccountLabel             :: !Text
      -- ^ アカウント設定モーダル内の表示設定同期トグルラベル
    , syncDisplayOn                       :: !Text
      -- ^ 表示設定同期 ON ボタンラベル
    , syncDisplayOff                      :: !Text
      -- ^ 表示設定同期 OFF (端末独立) ボタンラベル
    , syncDisplayHint                     :: !Text
      -- ^ 同期対象 11 項目と端末固有 7 項目の説明文
    , syncDisplayLocalOnlyNote            :: !Text
      -- ^ 表示設定同期 OFF 時の案内文
    , syncOfflineHint                     :: !Text
      -- ^ オフライン時の設定同期案内文
    , syncOfflineTag                      :: !Text
      -- ^ オフライン状態を示す簡潔バッジ文言
    , actionExportMacrosJson              :: !Text
      -- ^ マクロ管理モーダル: JSON エクスポートボタン
    , actionImportMacrosJson              :: !Text
      -- ^ マクロ管理モーダル: JSON インポートボタン
    , actionExportShortcutsJson           :: !Text
      -- ^ ショートカットモーダル: JSON エクスポートボタン
    , actionImportShortcutsJson           :: !Text
      -- ^ ショートカットモーダル: JSON インポートボタン
    , transferBarAriaMacros               :: !Text
      -- ^ マクロ定義入出力バーの aria-label
    , transferBarAriaShortcuts            :: !Text
      -- ^ ショートカット定義入出力バーの aria-label
    , noticeMacrosExported                :: !Text
      -- ^ マクロ JSON エクスポート完了通知
    , noticeMacrosImportedPrefix          :: !Text
      -- ^ マクロ JSON インポート完了通知の接頭辞
    , noticeMacrosImportedSuffix          :: !Text
      -- ^ マクロ JSON インポート完了通知の接尾辞
    , noticeMacrosSkippedPrefix           :: !Text
      -- ^ マクロ JSON インポート除外件数注記の接頭辞
    , noticeMacrosSkippedSlotsUnit        :: !Text
      -- ^ 除外スロット件数の単位
    , noticeMacrosSkippedStepsUnit        :: !Text
      -- ^ 除外ステップ件数の単位
    , noticeMacrosSkippedSuffix           :: !Text
      -- ^ マクロ JSON インポート除外件数注記の接尾辞
    , noticeShortcutsExported             :: !Text
      -- ^ ショートカット JSON エクスポート完了通知
    , noticeShortcutsImportedPrefix       :: !Text
      -- ^ ショートカット JSON インポート完了通知の接頭辞
    , noticeShortcutsImportedSuffix       :: !Text
      -- ^ ショートカット JSON インポート完了通知の接尾辞
    , noticeShortcutsImportedDefault      :: !Text
      -- ^ カスタム 0 件 (既定設定) のショートカット JSON インポート完了通知
    , noticeShortcutsSkippedPrefix        :: !Text
      -- ^ ショートカット JSON インポート除外件数注記の接頭辞
    , noticeShortcutsSkippedSuffix        :: !Text
      -- ^ ショートカット JSON インポート除外件数注記の接尾辞
    , errTransferFileTooLarge             :: !Text
      -- ^ 定義ファイルサイズ上限 (256 KiB) 超過エラー
    , errTransferInvalidJson              :: !Text
      -- ^ 定義 JSON 構文不正エラー
    , errTransferWrongKindMacros          :: !Text
      -- ^ マクロ定義以外の JSON 種別エラー
    , errTransferWrongKindShortcuts       :: !Text
      -- ^ ショートカット定義以外の JSON 種別エラー
    , errTransferUnsupportedVersionPrefix :: !Text
      -- ^ 未対応スキーマバージョンエラーの接頭辞
    , errTransferUnsupportedVersionSuffix :: !Text
      -- ^ 未対応スキーマバージョンエラーの接尾辞
    , errTransferEmptyMacros              :: !Text
      -- ^ 有効なマクロスロットが 0 件のときのエラー
    , errTransferEmptyShortcuts           :: !Text
      -- ^ 有効なショートカット定義が 0 件のときのエラー
    , errTransferInvalidPayload           :: !Text
      -- ^ 定義 JSON の必須フィールド不足・型不正・件数超過エラー
    } deriving (Eq)

-- | 文書テンプレート管理・変数展開付き新規作成 UI 用の独立文言レコード (M66 Phase 3)。
data TemplateUiMessages = TemplateUiMessages
    { actionOpenTemplateModal        :: !Text
      -- ^ ヘッダのテンプレートモーダル起動ボタンラベル
    , actionOpenTemplateModalAria    :: !Text
      -- ^ ヘッダのテンプレートモーダル起動ボタンの aria-label / title
    , cmdOpenTemplateModal           :: !Text
      -- ^ コマンドパレット: テンプレート管理・新規作成モーダルを開く
    , cmdOpenTemplateModalDesc       :: !Text
      -- ^ コマンドパレット説明文
    , cmdCreateFromTemplatePrefix    :: !Text
      -- ^ コマンドパレット: 個別テンプレート作成項目の接頭辞
    , modalTitle                     :: !Text
      -- ^ モーダル見出し
    , modalLead                      :: !Text
      -- ^ モーダル冒頭の案内文
    , offlineReadOnlyHint            :: !Text
      -- ^ オフライン時は作成のみ利用可能な旨の注意文
    , loadingLabel                   :: !Text
      -- ^ テンプレート一覧読み込み中ラベル
    , emptyListHint                  :: !Text
      -- ^ テンプレート未登録時の案内文
    , countPrefix                    :: !Text
      -- ^ 登録件数表示の接頭辞
    , createTitleLabel               :: !Text
      -- ^ 新規文書タイトル任意入力欄のラベル
    , createTitlePlaceholder         :: !Text
      -- ^ 新規文書タイトル任意入力欄のプレースホルダ
    , variableHint                   :: !Text
      -- ^ 対応プレースホルダ変数の案内文
    , previewHeading                 :: !Text
      -- ^ 変数展開プレビュー領域の見出し
    , previewTitlePrefix             :: !Text
      -- ^ プレビュー展開後タイトルの接頭辞
    , actionTogglePreview            :: !Text
      -- ^ プレビュー開閉ボタンラベル
    , actionCreateDoc                :: !Text
      -- ^ テンプレートから新規文書を作成するボタンラベル
    , actionEditTemplate             :: !Text
      -- ^ テンプレート編集開始ボタンラベル
    , actionDeleteTemplate           :: !Text
      -- ^ テンプレート削除開始ボタンラベル
    , actionConfirmDeleteTemplate    :: !Text
      -- ^ テンプレート削除 2 段階確認の確定ボタンラベル
    , badgeNoFolder                  :: !Text
      -- ^ フォルダ未指定 (現在フォルダまたはルート) を示すバッジ
    , formHeadingCreate              :: !Text
      -- ^ 新規登録フォーム見出し
    , formHeadingEdit                :: !Text
      -- ^ 編集フォーム見出し
    , actionFillFromCurrentDoc       :: !Text
      -- ^ 現在開いている文書の内容をフォームへ取り込むボタンラベル
    , labelName                      :: !Text
      -- ^ テンプレート名入力欄ラベル
    , placeholderName                :: !Text
      -- ^ テンプレート名入力欄プレースホルダ
    , labelTitlePattern              :: !Text
      -- ^ タイトル雛形入力欄ラベル
    , placeholderTitlePattern        :: !Text
      -- ^ タイトル雛形入力欄プレースホルダ
    , labelFormat                    :: !Text
      -- ^ 記法フォーマット選択ラベル
    , labelFolder                    :: !Text
      -- ^ 既定フォルダ入力欄ラベル
    , placeholderFolder              :: !Text
      -- ^ 既定フォルダ入力欄プレースホルダ
    , labelTags                      :: !Text
      -- ^ 既定タグ入力欄ラベル
    , placeholderTags                :: !Text
      -- ^ 既定タグ入力欄プレースホルダ
    , labelBodyPattern               :: !Text
      -- ^ 本文雛形入力欄ラベル
    , placeholderBodyPattern         :: !Text
      -- ^ 本文雛形入力欄プレースホルダ
    , actionSaveCreate               :: !Text
      -- ^ テンプレート新規登録ボタンラベル
    , actionSaveUpdate               :: !Text
      -- ^ テンプレート更新保存ボタンラベル
    , actionSavingTemplate           :: !Text
      -- ^ テンプレート保存中ボタンラベル
    , actionCancelEdit               :: !Text
      -- ^ 編集モード解除ボタンラベル
    , noticeTemplateCreated          :: !Text
      -- ^ テンプレート登録完了通知
    , noticeTemplateUpdated          :: !Text
      -- ^ テンプレート更新完了通知
    , noticeTemplateDeleted          :: !Text
      -- ^ テンプレート削除完了通知
    , noticeDocCreatedFromTemplate   :: !Text
      -- ^ テンプレートからのオンライン新規文書作成完了通知
    , noticeDocCreatedOfflineTpl     :: !Text
      -- ^ テンプレートからのオフライン新規文書作成完了通知
    , noticeFilledFromCurrentDoc     :: !Text
      -- ^ 現在文書からフォーム取り込み完了通知
    , errTemplateRequiresOnline      :: !Text
      -- ^ オフライン時のテンプレート登録・編集・削除ブロックエラー
    , errTemplateNotFoundLocal       :: !Text
      -- ^ 選択テンプレートが一覧に見つからないときのエラー
    , valEmptyTemplateName           :: !Text
      -- ^ テンプレート名空欄エラー
    , valTemplateNameTooLong         :: !Text
      -- ^ テンプレート名文字数超過エラー
    , valTemplateNameControlChar     :: !Text
      -- ^ テンプレート名制御文字エラー
    , valTemplateTitleTooLong        :: !Text
      -- ^ タイトル雛形文字数超過エラー
    , valTemplateTitleControlChar    :: !Text
      -- ^ タイトル雛形制御文字エラー
    , valTemplateBodyTooLarge        :: !Text
      -- ^ テンプレート本文サイズ上限 (64 KiB) 超過エラー
    , valTemplateIdInvalid           :: !Text
      -- ^ テンプレート ID 不正エラー
    } deriving (Eq)

-- | アカウント設定モーダルのストレージ使用量・ローカルキャッシュ・ゴミ箱自動期限削除 UI 用分割文言 (M71 Phase 1)。
data AccountStorageUiMessages = AccountStorageUiMessages
    { storageSectionTitle          :: !Text
      -- ^ ストレージ使用量・クォータセクション見出し
    , storageLoading               :: !Text
      -- ^ ストレージ使用量取得中表示
    , storageRefreshAction         :: !Text
      -- ^ 使用量再読込ボタンラベル
    , storageDocsLabel             :: !Text
      -- ^ 文書数プログレスバーラベル
    , storageBytesLabel            :: !Text
      -- ^ サーバ保存容量プログレスバーラベル
    , storageRevisionsLimitLabel   :: !Text
      -- ^ 1 文書あたりリビジョン上限ラベル
    , storageQuotaWarning80        :: !Text
      -- ^ クォータ使用率 80% 超過時の注意バナー文言
    , storageQuotaDanger95         :: !Text
      -- ^ クォータ使用率 95% 以上到達時の警告バナー文言
    , localCacheTitle              :: !Text
      -- ^ IndexedDB ローカルキャッシュカード見出し
    , localCacheLoading            :: !Text
      -- ^ ローカルキャッシュ集計中表示
    , localCacheSafeNote           :: !Text
      -- ^ 手動クリア時に未保存ドラフト・未同期キュー・競合退避が保護される注記
    , localCacheClearAction        :: !Text
      -- ^ ローカルキャッシュ手動クリアボタンラベル
    , localCacheClearing           :: !Text
      -- ^ ローカルキャッシュクリア実行中ラベル
    , localCacheClearConfirm       :: !Text
      -- ^ ローカルキャッシュ手動クリア二段階確認ボタンラベル
    , localCacheOfflineHint        :: !Text
      -- ^ オフライン時はローカルキャッシュ手動クリアを無効化する案内
    , noticeLocalCacheCleared      :: !Text
      -- ^ ローカルキャッシュクリア完了通知
    , trashRetentionSectionTitle   :: !Text
      -- ^ ゴミ箱自動期限削除セクション見出し
    , trashRetentionDesc           :: !Text
      -- ^ ゴミ箱自動期限削除の説明文言
    , trashRetentionGroupAria      :: !Text
      -- ^ ゴミ箱保持期間セグメントグループの @aria-label@
    , trashRetentionOff            :: !Text
      -- ^ 保持期間: 無効ラベル
    , trashRetention7Days          :: !Text
      -- ^ 保持期間: 7 日ラベル
    , trashRetention30Days         :: !Text
      -- ^ 保持期間: 30 日ラベル
    , trashRetention90Days         :: !Text
      -- ^ 保持期間: 90 日ラベル
    , trashRetentionWarning        :: !Text
      -- ^ 有効化保存時に期限超過済みゴミ箱文書が即時削除される旨の注意文言
    , trashRetentionSaveAction     :: !Text
      -- ^ 保持期間設定保存ボタンラベル
    , trashRetentionSaving         :: !Text
      -- ^ 保持期間設定保存中ラベル
    , noticeTrashRetentionSavedOff :: !Text
      -- ^ ゴミ箱自動期限削除を無効化したときの完了通知
    , trashExpiryBadgeToday        :: !Text
      -- ^ 残り日数が 0 日 (本日中に期限切れ) のゴミ箱バッジ文言
    , valTrashRetentionOutOfRange   :: !Text
      -- ^ 保持日数範囲外バリデーションエラー文言
    , accountOfflineBanner          :: !Text
      -- ^ オフライン時のアカウント設定モーダル閲覧モード案内バナー (M71 Phase 2)
    , accountCreatedAtLabel         :: !Text
      -- ^ アカウント作成日時ラベル
    , storageOfflineHint            :: !Text
      -- ^ オフライン時のサーバストレージ使用量未取得案内
    , sessionsOfflineHint           :: !Text
      -- ^ オフライン時のアクティブセッション一覧閲覧・操作不可案内
    , sessionsLoading               :: !Text
      -- ^ アクティブセッション一覧読み込み中表示
    , sessionsRefreshAction         :: !Text
      -- ^ アクティブセッション一覧再読込ボタンラベル
    , sessionsEmpty                 :: !Text
      -- ^ アクティブセッション 0 件時の空表示
    , sessionCurrentBadge           :: !Text
      -- ^ 現在ログイン中端末を示すバッジ文言
    , sessionUnknownDevice          :: !Text
      -- ^ User-Agent 要約が未取得なセッションの代替ラベル
    , sessionCreatedLabel           :: !Text
      -- ^ セッション作成日時プレフィックス
    , sessionLastAccessLabel        :: !Text
      -- ^ セッション最終アクセス日時プレフィックス
    , sessionExpiresLabel           :: !Text
      -- ^ セッション有効期限プレフィックス
    , sessionIpCreatedLabel         :: !Text
      -- ^ セッション作成元 IP プレフィックス
    , sessionIpLastSeenLabel        :: !Text
      -- ^ セッション最終アクセス元 IP プレフィックス
    , sessionRevokeOneAction        :: !Text
      -- ^ 単一セッションの個別サインアウトボタンラベル
    , sessionRevokingOne            :: !Text
      -- ^ 単一セッションの個別サインアウト実行中ラベル
    , sessionRevokeOthersAction     :: !Text
      -- ^ 現在の端末以外をすべてサインアウトするボタンラベル
    , sessionRevokeOthersConfirm    :: !Text
      -- ^ 現在の端末以外の一括サインアウト二段階確認ボタンラベル
    , sessionRevokingOthers         :: !Text
      -- ^ 現在の端末以外の一括サインアウト実行中ラベル
    , noticeSessionRevoked          :: !Text
      -- ^ 単一セッション個別失効完了通知
    , noticeOtherSessionsRevokedNone :: !Text
      -- ^ 他端末セッションが 0 件だった場合の完了通知
    , deleteAccountSectionTitle     :: !Text
      -- ^ セルフサービスアカウント削除セクション見出し
    , deleteAccountWarning          :: !Text
      -- ^ アカウント削除の不可逆警告文言
    , deleteAccountPasswordLabel    :: !Text
      -- ^ アカウント削除時の本人確認パスワード入力欄ラベル
    , deleteAccountRequestAction    :: !Text
      -- ^ アカウント削除確認ステップを開くボタンラベル
    , deleteAccountConfirmPrompt    :: !Text
      -- ^ アカウント削除最終確認プロンプト
    , deleteAccountConfirmAction    :: !Text
      -- ^ アカウント削除を確定実行するボタンラベル
    , deleteAccountDeleting         :: !Text
      -- ^ アカウント削除実行中ラベル
    , noticeAccountDeleted          :: !Text
      -- ^ アカウント削除完了通知
    , valSessionIdInvalid           :: !Text
      -- ^ セッション ID 書式不正バリデーションエラー文言
    } deriving (Eq)

-- | 読み取り専用公開リンク共有モーダルおよび未認証公開閲覧ビュー用の独立文言レコード (M71 Phase 3)。
data ShareUiMessages = ShareUiMessages
    { actionOpenShareModal        :: !Text
      -- ^ ツールバーメニュー・コマンドパレットの公開共有管理ラベル
    , cmdOpenShareModalDesc       :: !Text
      -- ^ コマンドパレット説明文
    , modalTitle                  :: !Text
      -- ^ 共有管理モーダル見出し
    , modalLead                   :: !Text
      -- ^ 共有管理モーダル冒頭の案内文
    , loadingStatus               :: !Text
      -- ^ 共有状態読み込み中メッセージ
    , statusInactive              :: !Text
      -- ^ 未共有ステータスバッジ
    , statusActive                :: !Text
      -- ^ 公開中ステータスバッジ
    , statusExpired               :: !Text
      -- ^ 期限切れステータスバッジ
    , statusPasscodeBadge         :: !Text
      -- ^ パスコード保護有効バッジ
    , statusNoPasscodeBadge       :: !Text
      -- ^ パスコードなしバッジ
    , urlLabel                    :: !Text
      -- ^ 公開共有 URL 欄ラベル
    , actionCopyUrl               :: !Text
      -- ^ 共有 URL コピーボタン
    , actionCopiedUrl             :: !Text
      -- ^ 共有 URL コピー完了ラベル
    , actionOpenInNewTab          :: !Text
      -- ^ 新しいタブで公開ページを開くリンクラベル
    , expiryLabel                 :: !Text
      -- ^ 有効期限選択肢グループラベル
    , expiryGroupAria             :: !Text
      -- ^ 有効期限選択肢グループ aria-label
    , expiryKeep                  :: !Text
      -- ^ 既存有効期限を維持する選択肢
    , expiryNever                 :: !Text
      -- ^ 無期限選択肢
    , expiry24h                   :: !Text
      -- ^ 24 時間選択肢
    , expiry7d                    :: !Text
      -- ^ 7 日間選択肢
    , expiry30d                   :: !Text
      -- ^ 30 日間選択肢
    , currentExpiresLabel         :: !Text
      -- ^ 現在の有効期限表示プレフィックス
    , currentExpiresNever         :: !Text
      -- ^ 現在の有効期限が無期限である表示
    , passcodeLabel               :: !Text
      -- ^ パスコード入力欄ラベル
    , passcodePlaceholderNew      :: !Text
      -- ^ パスコード未設定時のプレースホルダ
    , passcodePlaceholderReplace  :: !Text
      -- ^ パスコード設定済み時のプレースホルダ
    , passcodeHint                :: !Text
      -- ^ パスコード要件・セキュリティ案内
    , clearPasscodeLabel          :: !Text
      -- ^ 既存パスコード保護を解除するチェックボックスラベル
    , actionCreateShare           :: !Text
      -- ^ 共有リンクを発行するボタン
    , actionUpdateShare           :: !Text
      -- ^ 共有設定を保存するボタン
    , actionSavingShare           :: !Text
      -- ^ 共有設定保存中ラベル
    , actionRotateLink            :: !Text
      -- ^ トークン再発行（旧リンク無効化）開始ボタン
    , actionRotateLinkConfirm     :: !Text
      -- ^ トークン再発行二段階確認ボタン
    , rotateConfirmPrompt         :: !Text
      -- ^ トークン再発行確認プロンプト
    , actionStopSharing           :: !Text
      -- ^ 公開停止開始ボタン
    , actionStopSharingConfirm    :: !Text
      -- ^ 公開停止二段階確認ボタン
    , stopConfirmPrompt           :: !Text
      -- ^ 公開停止確認プロンプト
    , noticeShareCreated          :: !Text
      -- ^ 公開共有リンク作成完了トースト
    , noticeShareUpdated          :: !Text
      -- ^ 公開共有設定更新完了トースト
    , noticeShareRotated          :: !Text
      -- ^ 公開共有リンク再発行完了トースト
    , noticeShareStopped          :: !Text
      -- ^ 公開共有停止完了トースト
    , noticeShareUrlCopied        :: !Text
      -- ^ 公開共有 URL コピー完了トースト
    , errShareRequiresOnline      :: !Text
      -- ^ オフライン・未同期ローカル文書時の共有不可エラー
    , errShareTrashedDocument     :: !Text
      -- ^ ゴミ箱内文書への共有不可エラー
    , errShareCopyFailed          :: !Text
      -- ^ クリップボードコピー失敗メッセージ
    , publicReadOnlyBadge         :: !Text
      -- ^ 公開閲覧ページの読み取り専用バッジ
    , publicActionOpenApp         :: !Text
      -- ^ 公開閲覧ヘッダからアプリ本体へ戻るボタン
    , publicActionToggleWriting   :: !Text
      -- ^ 公開閲覧ヘッダの横書き／縦書き切替ボタン (横書き表示中)
    , publicActionToggleWritingH  :: !Text
      -- ^ 公開閲覧ヘッダの横書き／縦書き切替ボタン (縦書き表示中)
    , publicActionToggleWritingAria :: !Text
      -- ^ 公開閲覧ヘッダの書字方向切替 aria-label
    , publicLoadingMessage        :: !Text
      -- ^ 公開文書読み込み中メッセージ
    , publicNotFoundTitle         :: !Text
      -- ^ 公開文書未存在・期限切れ見出し
    , publicNotFoundMessage       :: !Text
      -- ^ 公開文書未存在・期限切れ説明文
    , publicLoadErrorTitle        :: !Text
      -- ^ 公開文書取得エラー見出し
    , publicActionRetry           :: !Text
      -- ^ 公開文書再読込ボタン
    , publicPasscodeTitle         :: !Text
      -- ^ パスコード入力画面見出し
    , publicPasscodeLead          :: !Text
      -- ^ パスコード入力画面説明文
    , publicPasscodeLabel         :: !Text
      -- ^ パスコード入力欄ラベル
    , publicPasscodePlaceholder   :: !Text
      -- ^ パスコード入力欄プレースホルダ
    , publicActionUnlock          :: !Text
      -- ^ パスコード解除送信ボタン
    , publicUnlocking             :: !Text
      -- ^ パスコード確認中ラベル
    , publicInvalidPasscode       :: !Text
      -- ^ パスコード不一致エラー
    , publicUpdatedLabel          :: !Text
      -- ^ 公開文書の最終更新日時プレフィックス
    , publicExpiresLabel          :: !Text
      -- ^ 公開文書の有効期限プレフィックス
    , valShareTokenInvalid        :: !Text
      -- ^ 共有トークン形式不正エラー
    , valSharePasscodeEmpty       :: !Text
      -- ^ パスコード空欄エラー
    , valSharePasscodeTooShort    :: !Text
      -- ^ パスコード最小文字数不足エラー
    , valSharePasscodeTooLong     :: !Text
      -- ^ パスコードバイト長上限超過エラー
    , valSharePasscodeNullChar    :: !Text
      -- ^ パスコード NUL 文字禁止エラー
    , valShareExpiryInPast        :: !Text
      -- ^ 過去日時の有効期限エラー
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show UiMessages
deriving instance Show VersionUiMessages
deriving instance Show ShortcutUiMessages
deriving instance Show MacroUiMessages
deriving instance Show WritingStatsMessages
deriving instance Show EditorToolsMessages
deriving instance Show PaletteUiMessages
deriving instance Show OrganizeUiMessages
deriving instance Show BackupZipUiMessages
deriving instance Show DiffUiMessages
deriving instance Show PrefsSyncUiMessages
deriving instance Show TemplateUiMessages
deriving instance Show AccountStorageUiMessages
deriving instance Show ShareUiMessages
#endif

-- | 既定の日本語 UI メッセージカタログ。
jaMessages :: UiMessages
jaMessages = UiMessages
    { uiLocale                   = ResolvedLocaleJa
    , appTitle                   = "TamaTsuzura"
    , appSubtitle                = "モバイルファースト・テキストエディタ"
    , statusChecking             = "接続確認中..."
    , statusOnline               = "サーバ接続済み"
    , statusOffline              = "オフライン"
    , statusError                = "接続エラー"
    , actionSyncNow              = "今すぐ同期"
    , actionSyncing              = "同期中..."
    , badgePendingSync           = "未同期"
    , badgeLocalUnsynced         = "未同期 (ローカル)"
    , badgeSyncConflict          = "競合退避"
    , syncStatusPendingPrefix    = "未同期 "
    , syncStatusSyncingPrefix    = "同期中 "
    , syncStatusConflictPrefix   = "競合 "
    , offlineCacheBanner         = "オフラインのためローカルキャッシュを表示しています。保存した変更はオンライン復帰時に自動同期されます。"
    , noticeSavedOffline         = "オフラインのため未同期保存キューへ保存しました。オンライン復帰時に自動同期されます。"
    , noticeCreatedOffline       = "オフラインのためローカルに新規文書を作成しました。オンライン復帰時に自動同期されます。"
    , noticeOfflineAuthRestored    = "オフラインのためキャッシュ済みの認証情報で起動しました。オンライン復帰時に自動で再認証します。"
    , noticeOfflineAuthRevalidated = "オンラインに復帰し、セッションを再認証しました。"
    , noticeLocalDocDiscarded      = "未同期のローカル文書を削除しました。"
    , noticeOpenedFromCache      = "オフラインキャッシュから文書を開きました。"
    , noticeSyncCompleted        = "未同期の変更をサーバへ同期しました。"
    , noticeConflictRecovered    = "競合退避された変更を別文書として保存しました。"
    , noticeConflictDismissed    = "競合退避された変更を破棄しました。"
    , conflictBannerPrefix       = "サーバ側で別更新が行われたため、ローカルの変更を安全に退避しました: "
    , conflictTitleSuffix        = " (競合退避)"
    , actionRecoverConflictAsNew = "別文書として保存"
    , actionApplyConflictLocal   = "退避内容をエディタへ反映"
    , actionDismissConflict      = "退避を破棄"
    , errSyncConflictReason      = "サーバ側でリビジョンが更新されているため上書きせず退避しました。"
    , errSyncInTrashReason       = "この文書は他端末等でゴミ箱へ移動されているため保存できませんでした。ゴミ箱から復元するか、別文書として救出してください。"
    , errSyncNotFoundReason      = "対象文書がサーバ上に見つからないためローカル変更を退避しました。"
    , noticeOtherTabUpdated      = "別のタブでこの文書が更新されました。上書きを防ぐため、保存前に内容を確認してください。"
    , noticeOtherTabDeleted      = "別のタブでこの文書が削除されました。"
    , noticeSwrServerUpdated     = "サーバ側に新しい版があります。入力内容を保護しているため、保存時に競合解決または内容を確認してください。"
    , noticeSwrServerTrashed     = "この文書はサーバ側でゴミ箱へ移動されました。入力中の内容はローカルドラフトとして保護されています。"
    , errSyncPermanentPrefix     = "サーバで変更が拒否されたため安全に退避しました: "
    , errOfflinePersistPrefix    = "オフラインデータの保存に失敗しました"
    , actionReload               = "再読込"
    , actionNewDocument          = "新規作成"
    , actionCreating             = "作成中..."
    , actionDismissError         = "閉じる"
    , actionDismissNotice        = "通知を閉じる"
    , actionBackToList           = "一覧へ"
    , actionSave                 = "保存"
    , actionSaving               = "保存中..."
    , actionUndo                 = "戻す"
    , actionRedo                 = "やり直す"
    , actionSearchToggle         = "検索・置換"
    , actionMetadataToggle       = "整理"
    , actionHistoryToggle        = "履歴"
    , actionRefreshHistory       = "再読込"
    , actionLoadMoreHistory      = "さらに読み込む"
    , actionLoadMoreDocuments    = "さらに読み込む"
    , actionLoadingMoreDocuments = "読み込み中..."
    , filterSortLabel            = "並び順"
    , sortUpdatedDesc            = "更新が新しい順"
    , sortUpdatedAsc             = "更新が古い順"
    , sortCreatedDesc            = "作成が新しい順"
    , sortCreatedAsc             = "作成が古い順"
    , sortTitleAsc               = "タイトル昇順"
    , sortTitleDesc              = "タイトル降順"
    , actionCloseHistory         = "閉じる"
    , actionRestoreRevision      = "この版へ復元"
    , actionRestoringRevision    = "復元中..."
    , actionConfirmRestoreRev    = "この版へ復元する"
    , historyHeading             = "編集履歴"
    , historyCurrentBadge        = "現在"
    , historyLoadingList         = "編集履歴を読み込んでいます..."
    , historyLoadingDetail       = "リビジョン内容を読み込んでいます..."
    , historyEmpty               = "編集履歴はまだありません。"
    , historySelectPrompt        = "一覧からリビジョンを選ぶと、本文と差分を確認できます。"
    , historyTabBody             = "本文"
    , historyTabDiff             = "差分"
    , historyTabCompare          = "2版比較"
    , historyCompareFromLabel    = "比較元"
    , historyCompareToLabel      = "比較先"
    , actionRunCompare           = "比較する"
    , historyCompareLoading      = "リビジョン間の差分を計算しています..."
    , historyComparePrompt       = "比較元と比較先のリビジョンを選択して「比較する」を押してください。"
    , historyCompareTitleChanged = "タイトル変更あり"
    , historyCompareFmtChanged   = "形式変更あり"
    , actionOpenConflictMerge    = "3-way マージで解決"
    , mergeModalTitle            = "競合の 3-way マージ解決"
    , mergeLoadingMessage        = "共通祖先とサーバ最新版を読み込んでいます..."
    , mergeAutoCleanHint         = "競合箇所はありません。そのまま自動マージして保存できます。"
    , mergeUnresolvedPrefix      = "未解決の競合: "
    , mergeActionAllOurs         = "すべてローカルを採用"
    , mergeActionAllTheirs       = "すべてサーバを採用"
    , mergeActionNextConflict    = "次の未解決競合へ"
    , mergeCleanFoldedPrefix     = "… 他 "
    , mergeCleanFoldedSuffix     = " 行を折りたたみ中"
    , mergeActionExpandClean     = "展開"
    , mergeActionCollapseClean   = "折りたたむ"
    , mergeChoiceOurs            = "ローカルを採用"
    , mergeChoiceTheirs          = "サーバを採用"
    , mergeChoiceBothOursFirst   = "両方 (ローカル→サーバ)"
    , mergeChoiceBothTheirsFirst = "両方 (サーバ→ローカル)"
    , mergeChoiceBase            = "共通祖先へ戻す"
    , mergeChoiceCustom          = "手動編集"
    , mergeCustomPlaceholder     = "採用するテキストを手動で編集してください..."
    , mergeMetadataHeading       = "メタデータの差異"
    , mergeMetaTitleLabel        = "タイトル"
    , mergeMetaFormatLabel       = "形式"
    , mergeMetaFolderLabel       = "フォルダ"
    , mergeMetaTagsLabel         = "タグ"
    , mergeMetaUnsetHint         = "(なし)"
    , mergeLabelBase             = "共通祖先 (BASE)"
    , mergeLabelOurs             = "ローカル変更 (LOCAL)"
    , mergeLabelTheirs           = "サーバ変更 (SERVER)"
    , mergeEmptyBlockHint        = "(空)"
    , actionSaveMerged           = "マージ結果を保存"
    , actionSavingMerged         = "マージ保存中..."
    , noticeMergeSaved           = "競合を 3-way マージして保存しました。"
    , noticeMergeReloaded        = "マージ中にサーバ側で別の更新がありました。編集内容を保持したまま最新版で再マージしました。内容を確認して再度保存してください。"
    , errMergeUnresolved         = "未解決の競合箇所が残っています。すべての競合ブロックで採用方針を選択してください。"
    , historyDiffEmpty           = "前の版からの本文差分はありません（タイトル・形式のみの変更、または空本文です）。"
    , revBodyTruncatedNotice     = "大容量本文のため先頭のみ表示しています。"
    , diffTruncatedNotice        = "大容量差分のため先頭の一部行のみ表示しています。"
    , previewTruncatedNotice     = "大容量文書のため先頭ブロックのみ描画しています。"
    , actionShowMoreContent      = "さらに表示"
    , actionShowAllContent       = "すべて表示"
    , historyTrashedRestoreHint  = "ゴミ箱内の文書は過去リビジョンへ復元できません。先に文書を復元してください。"
    , historyCurrentVersionHint  = "現在表示中の最新リビジョンです。"
    , confirmRestoreRevTitle     = "過去のリビジョンへ復元しますか？"
    , confirmRestoreRevBody      = "選択したリビジョンのタイトル・形式・本文を最新の内容として復元します（履歴は追記保存されます）。現在の未保存変更がある場合は破棄されます。"
    , noticeRevisionRestored     = "選択したリビジョンへ復元しました。"
    , actionMoveToTrash          = "ゴミ箱へ"
    , actionDeleteLocalDoc       = "ローカル削除"
    , actionRestore              = "復元"
    , actionPermanentDelete      = "完全削除"
    , actionCancel               = "キャンセル"
    , actionClearFilters         = "解除"
    , actionSearchRun            = "検索"
    , actionDiscardAndContinue   = "変更を破棄して移動"
    , actionSaveAndContinue      = "保存して移動"
    , actionConfirmPermanentDel  = "完全に削除する"
    , actionImport               = "インポート"
    , actionImporting            = "インポート中..."
    , actionExport               = "エクスポート"
    , actionExportConverted      = "形式変換出力"
    , exportModalTitle           = "形式変換エクスポート"
    , exportModalDesc            = "HTML（ルビ・傍点付き単体ファイル）や小説投稿サイト向けテキストへ変換してダウンロードまたはコピーします。"
    , exportTargetLabel          = "出力形式"
    , exportTargetOriginal       = "原本のまま (.md / .txt)"
    , exportTargetHtml           = "スタンドアロン HTML (.html / ルビ・傍点対応)"
    , exportTargetNarou          = "小説家になろう向けテキスト (.txt)"
    , exportTargetKakuyomu       = "カクヨム向けテキスト (.txt)"
    , exportTargetAozora         = "青空文庫向けテキスト (.txt)"
    , exportTargetPlainNoBouten  = "汎用テキスト・傍点非対応サイト向け (.txt)"
    , exportBoutenLabel          = "傍点の出力方法（傍点記法の有無）"
    , exportBoutenPreset         = "出力先の標準既定に従う"
    , exportBoutenKakuyomu       = "カクヨム専用記法を維持（《《強調》》）"
    , exportBoutenRubyDots       = "傍点非対応向け：1文字ずつルビ展開（｜文《・》）"
    , exportBoutenAozoraNote     = "青空文庫注記へ変換（［＃「…」に傍点］）"
    , exportBoutenStrip          = "傍点記法を除去して本文のみ出力"
    , exportHtmlBoutenLabel      = "HTML 傍点の表現方法"
    , exportHtmlBoutenCss        = "CSS 傍点表示（text-emphasis・推奨）"
    , exportHtmlBoutenRubyDots   = "1文字ずつルビ要素（<ruby>・</ruby>）"
    , exportHtmlBoutenStrip      = "傍点装飾なしで本文のみ出力"
    , exportStripMarkdownLabel   = "Markdown 装飾記号（見出し #・太字 ** 等）を除去してプレーン化する"
    , exportStripMarkdownHint    = "オフの場合はルビ・傍点記法のみ変換し、他の本文テキストは維持します（コード領域は常に保護）。"
    , actionExecuteExport        = "変換してダウンロード"
    , actionCopyConvertedExport  = "変換結果をコピー"
    , actionDiscardDraft         = "ドラフトを破棄"
    , actionApplyDraft           = "ドラフトを適用"
    , actionRecoverOrphanDraft   = "新規文書として復元"
    , actionLogin                = "ログイン"
    , actionLoggingIn            = "ログイン中..."
    , actionRegister             = "アカウント作成"
    , actionRegistering          = "登録中..."
    , actionLogout               = "ログアウト"
    , actionLoggingOut           = "ログアウト中..."
    , actionDiscardAndLogout     = "変更を破棄してログアウト"
    , actionSaveAndLogout        = "保存してログアウト"
    , authCheckingMessage        = "ログイン状態を確認しています..."
    , authTabLogin               = "ログイン"
    , authTabRegister            = "新規登録"
    , authLoginHeading           = "TamaTsuzura へログイン"
    , authRegisterHeading        = "新規アカウント登録"
    , authLoginLead              = "ユーザー名とパスワードを入力して文書ワークスペースを開きます。"
    , authRegisterLead           = "新しいアカウントを作成し、専用の文書空間を開始します。"
    , authUsernameLabel          = "ユーザー名"
    , authUsernamePlaceholder    = "例: alice_01"
    , authUsernameHint           = "半角英数字で始まる 3〜32 文字（英数字・_・-、大文字は小文字に統一）"
    , authDisplayNameLabel       = "表示名（任意）"
    , authDisplayNamePlaceholder = "例: アリス（省略可）"
    , authPasswordLabel          = "パスワード"
    , authPasswordPlaceholder    = "パスワードを入力"
    , authPasswordHint           = "8 文字以上（UTF-8 で最大 128 バイト）"
    , authPasswordConfirmLabel   = "パスワード（確認）"
    , authPasswordConfirmPh      = "もう一度パスワードを入力"
    , actionShowPassword         = "表示"
    , actionHidePassword         = "隠す"
    , ariaShowPasswordSuffix     = "を表示"
    , ariaHidePasswordSuffix     = "を隠す"
    , noticeLoggedIn             = "ログインしました。"
    , noticeRegistered           = "アカウントを作成してログインしました。"
    , noticeLoggedOut            = "ログアウトしました。"
    , confirmUnsavedLogoutBody   = "現在の文書に未保存の変更があります。保存せずにログアウトすると、この端末上の未保存ドラフトとローカルキャッシュはすべて消去されます。"
    , confirmLogoutPendingTitle  = "ログアウトの確認"
    , confirmUnsavedLogoutPendingBody = "未保存の変更に加え、未同期の保存または未解決の競合が残っています。同期完了前にログアウトすると、この端末上の未保存ドラフト・未同期データ・ローカルキャッシュはすべて消去されます。"
    , confirmLogoutPendingOnlyBody    = "未保存ドラフト、未同期の保存、または未解決の競合が残っています。同期完了前にログアウトすると、この端末上の未保存ドラフト・未同期データとローカルキャッシュはすべて消去されます。続行してもよろしいですか？"
    , confirmLogoutCleanBody          = "ログアウトすると、この端末上のローカルセッションとオフラインキャッシュはすべて消去されます。ログアウトしてもよろしいですか？"
    , actionLogoutAnyway         = "このままログアウト"
    , tooltipLogoutOfflineLocal  = "オフライン中はこの端末のローカルセッションとキャッシュを消去してログアウトします"
    , confirmOfflineLogoutTitle  = "オフラインでのローカルログアウト"
    , confirmOfflineLogoutBody   = "オフライン中はサーバ側のセッションを失効できません。この端末上のローカルセッションとオフラインキャッシュをすべて消去してログアウトしますか？（再ログインにはオンライン接続が必要です。サーバ側セッションの失効はオンライン復帰後または別端末から行ってください。）"
    , confirmOfflineLogoutUnsyncedBody = "未保存の変更または未同期・競合データが残っています。オフラインでローカルログアウトすると、この端末上の未保存・未同期データおよびオフラインキャッシュはすべて消去され復元できません。続行しますか？（サーバ側セッションの失効はオンライン復帰後または別端末から行ってください。）"
    , actionOfflineLocalLogout   = "端末データを消去してログアウト"
    , noticeOfflineLocalLoggedOut = "この端末のローカルセッションとオフラインキャッシュを消去しました。サーバ側セッションの失効はオンライン復帰後または別端末から行ってください。"
    , errOfflineAuthExpired      = "オフライン認証キャッシュの有効期限が切れたため、自動復元できません。オンラインに接続して再ログインしてください。"
    , noticeSavedRetryImport     = "保存しました。続けて「インポート」ボタンを押してファイルを選択してください。"
    , errInvalidCredentials      = "ユーザー名またはパスワードが正しくありません。"
    , errUsernameAlreadyExists   = "このユーザー名はすでに使用されています。別のユーザー名をお試しください。"
    , errRegistrationDisabled    = "現在、新規ユーザー登録は利用できません。"
    , errSessionExpired          = "セッションの有効期限が切れたため、再ログインが必要です。"
    , errSessionSwitchedOtherTab = "別タブでログアウトまたはアカウント切替が行われたため、作業画面をリセットしました。必要に応じて再ログインしてください。"
    , valUsernameTooShort        = "ユーザー名は 3 文字以上で入力してください"
    , valUsernameTooLong         = "ユーザー名が文字数上限を超えています"
    , valUsernameInvalidFormat   = "ユーザー名は半角英数字で始まり、半角英数字・_・- のみ使用できます"
    , valDisplayNameTooLong      = "表示名が文字数上限を超えています"
    , valDisplayNameControlChar  = "表示名に改行や制御文字は使用できません"
    , valEmptyPassword           = "パスワードを入力してください"
    , valPasswordTooShort        = "パスワードは 8 文字以上で入力してください"
    , valPasswordTooLong         = "パスワードが最大バイト数上限を超えています"
    , valPasswordNullChar        = "パスワードに NUL 文字は使用できません"
    , valPasswordMismatch        = "確認用パスワードが一致しません"
    , badgeHasDraft              = "ドラフトあり"
    , draftStatePending          = "ドラフト退避中..."
    , draftStateSaved            = "ドラフト退避済み"
    , draftStateFailed           = "ドラフト退避失敗"
    , draftRestoredBanner        = "ローカルに退避されていた未保存ドラフトを復元しました。"
    , draftStaleBanner           = "この文書はサーバ側で更新されていますが、更新前のローカル未保存ドラフトが残っています。"
    , draftTrashedBanner         = "この文書にはゴミ箱移動前のローカル未保存ドラフトが残っています。"
    , draftOrphanedBanner        = "元の文書がサーバ上に見つかりませんでした。ローカルの未保存ドラフトを新規文書として復元するか、破棄できます。"
    , tabActiveDocuments         = "文書"
    , tabTrashDocuments          = "ゴミ箱"
    , modeEditLabel              = "編集"
    , modeSplitLabel             = "分割"
    , modePreviewLabel           = "プレビュー"
    , documentsHeading           = "文書一覧"
    , documentsCountUnit         = "件"
    , loadingDocuments           = "文書一覧を読み込んでいます..."
    , loadingDocumentBody        = "文書を読み込んでいます..."
    , emptyDocuments             = "文書はまだありません。「新規作成」から最初のメモを作成できます。"
    , emptyTrashDocuments        = "ゴミ箱は空です。"
    , emptyFilteredDocuments     = "条件に一致する文書が見つかりませんでした。"
    , emptyEditorPrompt          = "左の一覧から文書を選ぶか、「新規作成」から執筆を始めてください。"
    , untitledDocument           = "無題"
    , formatMarkdownLabel        = "Markdown"
    , formatPlainTextLabel       = "テキスト"
    , listSearchPlaceholder      = "タイトル・本文を検索"
    , filterAllTags              = "すべてのタグ"
    , filterIncludeSubfolders    = "配下フォルダも含む"
    , filterFolderLabel             = "フォルダ"
    , filterTagLabel                = "タグ"
    , filterSummaryAriaLabel        = "適用中の絞り込み条件"
    , actionToggleListFilters       = "絞込"
    , actionExpandListFiltersAria   = "フォルダ・詳細フィルタを展開"
    , actionCollapseListFiltersAria = "フォルダ・詳細フィルタを折りたたむ"
    , filterActiveCountSuffix       = "件適用中"
    , fieldTitleLabel            = "タイトル"
    , fieldTitlePlaceholder      = "タイトルを入力（省略可）"
    , fieldFormatLabel           = "形式"
    , fieldFolderLabel           = "フォルダ"
    , fieldFolderPlaceholder     = "例: work/notes（空欄でルート）"
    , folderSuggestionsAriaLabel = "既存フォルダの候補"
    , fieldTagsLabel             = "タグ"
    , fieldTagsPlaceholder       = "例: メモ, アイデア（カンマ区切り）"
    , tagSuggestionsAriaLabel    = "既存タグの候補"
    , editorBodyPlaceholder      = "ここに本文を入力してください（Ctrl+S で保存 / Ctrl+F で検索）"
    , stateSavedLabel            = "保存済み"
    , stateUnsavedLabel          = "未保存"
    , stateReadOnlyLabel         = "閲覧専用"
    , trashReadOnlyBanner        = "ゴミ箱内の文書は閲覧専用です。編集するには「復元」を押してください。"
    , previewEmptyHint           = "本文を入力すると、ここに Markdown プレビューが表示されます。"
    , searchInputPlaceholder     = "検索語を入力"
    , replaceInputPlaceholder    = "置換後の文字列"
    , searchCaseSensitiveLabel   = "Aa"
    , searchWholeWordLabel       = "単語"
    , searchRegexLabel           = ".*"
    , searchPrevLabel            = "前へ"
    , searchNextLabel            = "次へ"
    , searchReplaceLabel         = "置換"
    , searchReplaceAllLabel      = "すべて置換"
    , searchToggleReplaceLabel   = "置換欄"
    , searchNoMatches            = "一致なし"
    , searchInvalidRegex         = "正規表現の構文が正しくありません"
    , actionDisplaySettings      = "表示"
    , actionHeaderMenu           = "メニュー"
    , actionToolbarMore          = "その他"
    , displayThemeLabel          = "テーマ"
    , displayThemeSystem         = "自動"
    , displayThemeLight          = "ライト"
    , displayThemeDark           = "ダーク"
    , displayFontSizeLabel       = "文字サイズ"
    , displayFontSmall           = "小"
    , displayFontMedium          = "標準"
    , displayFontLarge           = "大"
    , displayLayoutDensityLabel  = "レイアウト"
    , displayDensityAuto         = "自動"
    , displayDensityStandard     = "標準"
    , displayDensityCompact      = "コンパクト"
    , displayMobileToolbarLabel  = "操作バー"
    , displayToolbarTop          = "上部"
    , displayToolbarTopFull      = "上部（標準）"
    , displayToolbarBottomRight  = "下・右"
    , displayToolbarBottomRightFull = "下部（右手）"
    , displayToolbarBottomLeft   = "下・左"
    , displayToolbarBottomLeftFull = "下部（左手）"
    , actionToggleMdHelper       = "補助"
    , actionShowMdHelper         = "Markdown 入力補助を表示"
    , actionHideMdHelper         = "Markdown 入力補助を折りたたむ"
    , actionToggleMdHelperCompact = "¶"
    , actionShowExtQuickBar      = "拡張クイックバーを表示"
    , actionHideExtQuickBar      = "拡張クイックバーを折りたたむ"
    , extensionsHeadingCompact   = "拡張"
    , extQuickBarToggleOpenIcon  = "▾"
    , extQuickBarToggleClosedIcon = "▸"
    , actionNewDocumentCompact   = "＋"
    , actionCreatingCompact      = "…"
    , actionHeaderMenuCompact    = "≡"
    , actionBackToListCompact    = "←"
    , actionUndoCompact          = "↶"
    , actionRedoCompact          = "↷"
    , actionToolbarMoreCompact   = "⋯"
    , modePreviewCompact         = "閲覧"
    , actionRestoreCompact       = "復元"
    , actionPermanentDeleteCompact = "削除"
    , mdHelperBarAriaLabel       = "Markdown 入力補助"
    , mdHelperH1                 = "H1"
    , mdHelperH2                 = "H2"
    , mdHelperBold               = "太字"
    , mdHelperItalic             = "斜体"
    , mdHelperBullet             = "・リスト"
    , mdHelperTask               = "☑ タスク"
    , mdHelperCode               = "`code`"
    , mdHelperQuote              = "> 引用"
    , mdHelperLink               = "リンク"
    , mdHelperTable              = "表"
    , mdHelperRuby               = "ルビ"
    , mdHelperBouten             = "傍点"
    , mdHelperIndent             = "⇥ 字下げ"
    , mdHelperOutdent            = "⇤ 字上げ"
    , actionBulkExport           = "一括保存"
    , actionBulkExporting        = "出力中..."
    , noticeBulkExportCancelled  = "一括エクスポートをキャンセルしました。"
    , noticeBulkTrashCancelled   = "ゴミ箱の一括操作を中断しました。"
    , actionCancelBulkTrash      = "中断"
    , actionRestoreAllTrash           = "すべて復元"
    , actionRestoreFilteredTrash      = "絞込結果を復元"
    , actionEmptyTrash                = "ゴミ箱を空にする"
    , actionEmptyFilteredTrash        = "絞込結果を完全削除"
    , confirmEmptyTrashTitle          = "ゴミ箱を空にしますか？"
    , confirmEmptyTrashBody           = "ゴミ箱内のすべての文書が完全に削除され、元に戻せなくなります。"
    , actionConfirmEmptyTrash         = "すべて完全に削除する"
    , confirmEmptyFilteredTrashTitle  = "絞り込んだゴミ箱文書を完全削除しますか？"
    , confirmEmptyFilteredTrashBody   = "現在の検索・フィルタ条件に一致するゴミ箱内の文書が完全に削除され、元に戻せなくなります。"
    , actionConfirmEmptyFilteredTrash = "絞込結果を完全に削除する"
    , actionCopyCode                  = "コピー"
    , actionCopyCodeAria              = "コードをコピー"
    , noticeCodeCopied                = "コードをクリップボードにコピーしました。"
    , noticeConvertedExportCopied     = "変換結果をクリップボードにコピーしました。"
    , errCopyFailedPrefix             = "クリップボードへのコピーに失敗しました: "
    , noticeBulkExportEmpty      = "エクスポート対象の文書がありません。"
    , noticeBulkExportPrefix     = "全 "
    , noticeBulkExportSuffix     = " 件の文書をバックアップへエクスポートしました。"
    , noticeMultiImportSuffix    = " 件のファイルをインポートしました。"
    , noticeRestoreAllTrash      = " 件の文書をゴミ箱から復元しました。"
    , noticeEmptyTrash           = " 件の文書を完全に削除しました。"
    , statsLinesUnit             = "行"
    , statsCharsUnit             = "文字"
    , statsCursorPrefix          = "カーソル"
    , extensionsHeading          = "拡張機能"
    , actionExtensionsToggle     = "拡張機能"
    , actionCloseExtensions      = "閉じる"
    , extensionsPanelHeading     = "拡張機能管理"
    , extensionsEnabledLabel     = "有効"
    , extensionsDisabledLabel    = "無効"
    , extensionsMarkdownOnly     = "Markdown 専用"
    , extensionsCatFormatting    = "書式整形"
    , extensionsCatMarkdown      = "Markdown"
    , extensionsCatTextTransform = "テキスト変換"
    , extensionsTrashedHint      = "ゴミ箱内の文書では拡張コマンドを実行できません。"
    , extensionsNoDocHint        = "文書を開くと拡張コマンドを実行できます（有効化・パラメータ設定は文書未選択でも変更可能です）。"
    , errExtensionNotEnabled     = "この拡張機能は現在無効です。拡張機能管理から有効化してください。"
    , errExtensionUnsupportedFmt = "このコマンドは Markdown 形式の文書でのみ実行できます。"
    , errExtensionNotFound       = "指定された拡張コマンドが見つかりませんでした。"
    , errExtensionFailedPrefix   = "拡張コマンドを実行できませんでした"
    , errExtensionTocNoHeadings  = "見出しが見つからないため目次を生成できません。"
    , extTrimName                = "空白・改行の整形"
    , extTrimDesc                = "各行末の不要な空白や過剰な連続空行を整理します。"
    , extTrimCmdTrimLabel        = "行末空白の除去"
    , extTrimCmdTrimDesc         = "各行の末尾にある半角スペースとタブを除去します（選択範囲がある場合は選択範囲のみ）。"
    , extTrimCmdTrimSummary      = "行末の不要な空白を除去しました。"
    , extTrimCmdBlankLabel       = "連続空行の整理"
    , extTrimCmdBlankDesc        = "連続する空行を指定行数以下に圧縮し、末尾の余分な空行を整理します（コードブロック内は保護）。"
    , extTrimCmdBlankSummary     = "連続する空行を整理しました。"
    , extTrimParamMaxBlanks      = "許容する連続空行数"
    , extTrimOptBlank1           = "1 行まで"
    , extTrimOptBlank2           = "2 行まで"
    , extMdName                  = "Markdown 整形"
    , extMdDesc                  = "見出し・箇条書きの書式統一と目次 (TOC) の自動生成を行います。"
    , extMdCmdFormatLabel        = "Markdown 書式整形"
    , extMdCmdFormatDesc         = "見出しのスペース統一・箇条書き記号の統一・行末空白除去を行います（コードブロックは保護）。"
    , extMdCmdFormatSummary      = "Markdown の書式を整形しました。"
    , extMdParamMarker           = "箇条書き記号"
    , extMdOptHyphen             = "- (ハイフン)"
    , extMdOptAsterisk           = "* (アスタリスク)"
    , extMdCmdTocLabel           = "目次 (TOC) を生成・更新"
    , extMdCmdTocDesc            = "文書内の見出しからリンク付き目次ブロックを生成または元の位置で更新します。"
    , extMdCmdTocSummary         = "目次 (TOC) を生成・更新しました。"
    , extMdParamMaxDepth         = "対象見出しレベル"
    , extMdOptDepth2             = "#〜## (H2 まで)"
    , extMdOptDepth3             = "#〜### (H3 まで)"
    , extMdOptDepth4             = "#〜#### (H4 まで)"
    , extTransformName           = "テキスト変換"
    , extTransformDesc           = "行のソート・重複行の除去・全角英数の半角統一を行います（選択範囲がある場合は選択範囲のみ対象）。"
    , extTransformCmdSortLabel   = "行をソート"
    , extTransformCmdSortDesc    = "本文または選択範囲の行を辞書順（昇順／降順）に並び替えます。"
    , extTransformCmdSortAscSummary  = "行を昇順ソートしました。"
    , extTransformCmdSortDescSummary = "行を降順ソートしました。"
    , extTransformParamOrder     = "並び順"
    , extTransformOptAsc         = "昇順 (A → Z)"
    , extTransformOptDesc        = "降順 (Z → A)"
    , extTransformCmdDedupeLabel = "重複行を除去"
    , extTransformCmdDedupeDesc  = "初出順を保ったまま重複する行を除去します（選択範囲がある場合は選択範囲のみ）。"
    , extTransformCmdDedupeSummary = "重複する行を除去しました。"
    , extTransformCmdAlnumLabel  = "全角英数を半角へ統一"
    , extTransformCmdAlnumDesc   = "全角の英数字 (０-９, Ａ-Ｚ, ａ-ｚ) と全角スペースを半角へ変換します（選択範囲対応）。"
    , extTransformCmdAlnumSummary = "全角英数字を半角へ統一しました。"
    , extRubyName                 = "ルビ・傍点変換"
    , extRubyDesc                 = "ルビ・傍点記法の統一変換や一括除去を行います（コードブロック保護・選択範囲対応）。"
    , extRubyCmdNormLabel         = "ルビ・傍点記法を統一"
    , extRubyCmdNormDesc          = "文書または選択範囲内のルビ・傍点記法を指定スタイルへ統一します（コード内は保護）。"
    , extRubyCmdNormSummary       = "ルビ・傍点記法を統一しました。"
    , extRubyParamStyle           = "ルビ記法"
    , extRubyOptAozoraAuto        = "青空標準（漢字省略）"
    , extRubyOptAozoraExplicit    = "青空明示（常に｜）"
    , extRubyOptHalfPipe          = "半角パイプ（|親《ルビ》）"
    , extRubyOptBrace             = "Markdown 拡張（{親|ルビ}）"
    , extRubyParamBouten          = "傍点の変換"
    , extRubyOptBoutenKeep        = "カクヨム形式を維持（《《》》）"
    , extRubyOptBoutenDots        = "1文字ずつルビ化（・）"
    , extRubyOptBoutenNote        = "青空文庫注記へ変換"
    , extRubyOptBoutenStrip       = "傍点を除去"
    , extRubyCmdStripLabel        = "ルビを一括除去"
    , extRubyCmdStripDesc         = "ルビ記法から読みを取り除き親文字のみ残します（任意で傍点も除去・コード内は保護）。"
    , extRubyCmdStripRubySummary  = "ルビを除去しました。"
    , extRubyCmdStripAllSummary   = "ルビと傍点を除去しました。"
    , extRubyParamStripBouten     = "傍点も除去"
    , extRubyOptKeepBouten        = "傍点は維持する"
    , extRubyOptStripBouten       = "傍点も除去する"
    , noticeSaved                = "文書を保存しました。"
    , noticeMovedToTrash         = "文書をゴミ箱へ移動しました。"
    , noticeRestored             = "文書をゴミ箱から復元しました。"
    , noticePermanentlyDeleted   = "文書を完全に削除しました。"
    , noticeExtensionApplied     = "拡張機能を適用しました。"
    , noticeDraftRestored        = "未保存ドラフトを復元しました。"
    , noticeDraftDiscarded       = "ローカルの未保存ドラフトを破棄しました。"
    , noticeExportedPrefix       = "ファイルをエクスポートしました: "
    , noticeImportedPrefix       = "ファイルをインポートしました: "
    , confirmUnsavedTitle        = "未保存の変更があります"
    , confirmUnsavedBody         = "現在の文書に未保存の変更があります。保存せずに移動すると変更は失われます。"
    , confirmPermanentDelTitle   = "文書を完全に削除しますか？"
    , confirmSoftDeleteTitle     = "未保存の変更があります。ゴミ箱へ移動しますか？"
    , confirmSoftDeleteBody      = "この文書には未保存のローカル変更があります。ゴミ箱へ移動すると未保存ドラフトは破棄されます。"
    , actionConfirmSoftDelete    = "破棄してゴミ箱へ"
    , confirmLocalDeleteTitle    = "未同期のローカル文書を削除しますか？"
    , confirmLocalDeleteBody     = "この文書はまだサーバへ同期されていないためゴミ箱へは移動せず、この端末から完全に削除されます。この操作は取り消せません。"
    , actionConfirmLocalDelete   = "ローカルから完全削除"
    , confirmPermanentDelBody    = "この操作は取り消せません。対象文書はサーバから完全に削除されます。"
    , errNetworkPrefix           = "サーバへ接続できませんでした"
    , errValidationPrefix        = "入力内容に誤りがあります"
    , errUnauthorizedMessage     = "ログインが必要です。再度ログインしてください。"
    , errForbiddenMessage        = "この操作は許可されていません。画面を再読込して再度お試しください。"
    , errNotFoundMessage            = "対象の文書または API が見つかりませんでした。"
    , errInvalidDocumentUrl         = "指定された文書 URL の形式が正しくないため、一覧画面へ戻りました。"
    , errDeepLinkUnavailable        = "指定された URL の文書が見つからないか、現在のアカウントでは閲覧できません。"
    , errDeepLinkOfflineUnavailable = "オフラインのため指定された URL の文書を開けませんでした（端末にキャッシュされていません）。"
    , errConflictMessage         = "文書の現在状態と競合しました。一覧を再読込してください。"
    , errPayloadTooLarge         = "文書サイズが上限 (5 MiB) を超えています。"
    , errServerPrefix            = "サーバエラーが発生しました"
    , errDecodeMessage           = "サーバ応答の読み取りに失敗しました。"
    , errDraftStoragePrefix      = "ローカルドラフトの保存に失敗しました"
    , errExportFailedPrefix      = "ファイルのエクスポートに失敗しました"
    , errImportInvalidUtf8       = "UTF-8 テキストとして読み込めないファイルのためインポートできません。"
    , errImportFailedPrefix      = "ファイルのインポートに失敗しました"
    , valTitleTooLong            = "タイトルが文字数上限を超えています"
    , valTitleControlChar        = "タイトルに改行や制御文字は使用できません"
    , valEmptyTag                = "空のタグは指定できません"
    , valTagTooLong              = "タグが文字数上限を超えています"
    , valTagControlChar          = "タグに制御文字は使用できません"
    , valTooManyTags             = "タグの最大個数を超えています"
    , valEmptyFolder             = "フォルダパスが不正です"
    , valFolderTooLong           = "フォルダパスが文字数上限を超えています"
    , valFolderTooDeep           = "フォルダ階層の最大深さを超えています"
    , valFolderInvalidSegment    = "フォルダパスに空セグメント・'.'・'..'・バックスラッシュは使用できません"
    , valSearchTooLong           = "検索語が文字数上限を超えています"
    , valSearchControlChar       = "検索語に制御文字は使用できません"
    , accountSettingsTitle           = "アカウント設定"
    , accountProfileSectionTitle     = "表示名の変更"
    , accountSaveProfile             = "表示名を保存"
    , accountSavingProfile           = "保存中..."
    , accountPasswordSectionTitle    = "パスワードの変更"
    , accountCurrentPasswordLabel    = "現在のパスワード"
    , accountNewPasswordLabel        = "新しいパスワード"
    , accountNewPasswordConfirmLabel = "新しいパスワード（確認）"
    , accountChangePassword          = "パスワードを変更"
    , accountChangingPassword        = "変更中..."
    , accountSessionsSectionTitle    = "全端末のセッション管理"
    , accountSessionsHint            = "ログイン中の端末を確認し、個別サインアウト・他端末の一括サインアウト・全端末ログアウトを実行できます。"
    , accountRevokeAllSessions       = "全端末からログアウト"
    , accountConfirmRevokeAll        = "本当に全端末からログアウトする"
    , accountRevokingSessions        = "失効処理中..."
    , noticeProfileUpdated           = "表示名を更新しました。"
    , noticePasswordChanged          = "パスワードを変更し、他端末のセッションを失効させました。"
    , noticeAllSessionsRevoked       = "すべての端末からログアウトしました。"
    , errCurrentPasswordIncorrect    = "現在のパスワードが正しくありません。"
    , errRateLimitedMessage          = "ログイン試行回数が上限に達しました。しばらく待ってから再試行してください。"
    , actionCommandPalette           = "コマンド"
    , commandPaletteTitle            = "拡張コマンドパレット"
    , commandPalettePlaceholder      = "コマンド名・拡張機能名で絞り込み..."
    , commandPaletteEmpty            = "実行可能な拡張コマンドが見つかりません。"
    , diffNoTrailingNewline          = "末尾に改行なし"
    , noticeBulkFailCountPrefix      = "（"
    , noticeBulkFailCountSuffix      = " 件失敗"
    , noticeBulkFailDetailClose      = "）"
    , actionShortcutsHelp            = "ショートカット"
    , shortcutsModalTitle            = "キーボードショートカット"
    , shortcutsModalSubtitle         = "物理キーボードが使用できる環境では画面幅を問わず動作します。Markdown 装飾・見出し・リストは Markdown 形式の文書で有効です。"
    , shortcutsModalClose            = "閉じる"
    , shortcutsBrowserReservedNote   = "※ 一部のキーはブラウザや OS の予約操作が優先される場合があります。その際は代替キーまたはツールバー／メニューから操作してください。"
    , shortcutsCatGeneral            = "基本・検索操作"
    , shortcutsCatInline             = "インライン装飾 (Markdown)"
    , shortcutsCatBlock              = "見出し・段落・リスト"
    , shortcutsCatRuby               = "ルビ・傍点 (Markdown)"
    , shortcutsCatViewTools          = "表示・ツール"
    , shortcutLabelSave              = "保存"
    , shortcutLabelUndo              = "元に戻す"
    , shortcutLabelRedo              = "やり直す"
    , shortcutLabelFind              = "文書内検索"
    , shortcutLabelReplace           = "検索と置換"
    , shortcutLabelFindNext          = "次の一致へ移動"
    , shortcutLabelFindPrev          = "前の一致へ移動"
    , shortcutLabelBold              = "太字"
    , shortcutLabelItalic            = "斜体"
    , shortcutLabelStrikethrough     = "取り消し線"
    , shortcutLabelInlineCode        = "インラインコード"
    , shortcutLabelLink              = "リンクを挿入"
    , shortcutLabelNormalText        = "標準テキスト (見出し解除)"
    , shortcutLabelHeading1          = "見出し 1"
    , shortcutLabelHeading2          = "見出し 2"
    , shortcutLabelHeading3          = "見出し 3"
    , shortcutLabelHeading4          = "見出し 4"
    , shortcutLabelHeading5          = "見出し 5"
    , shortcutLabelHeading6          = "見出し 6"
    , shortcutLabelOrderedList       = "番号付きリスト"
    , shortcutLabelBulletList        = "箇条書きリスト"
    , shortcutLabelChecklist         = "チェックリスト"
    , shortcutLabelToggleTaskDone    = "タスク完了切替"
    , shortcutLabelBlockquote        = "引用"
    , shortcutLabelIndentMore        = "字下げ (インデント増)"
    , shortcutLabelIndentLess        = "字上げ (インデント減)"
    , shortcutLabelRuby              = "ルビを挿入"
    , shortcutLabelBouten            = "傍点 (トグル)"
    , shortcutLabelTogglePreview     = "編集 / プレビュー切替"
    , shortcutLabelCommandPalette    = "拡張コマンドパレット"
    , shortcutLabelShortcutsHelp     = "ショートカット一覧を表示"
    , shortcutNoteIndentFallback     = "ブラウザの戻る／進むと競合する場合は Tab / Shift+Tab を利用してください。"
    , shortcutNotePaletteFallback    = "ブラウザ側ショートカットと競合する場合はツールバーの「コマンド」ボタンから開けます。"
    , shortcutUi                     = ShortcutUiMessages
        { editorPlaceholderPlain          = "ここに本文を入力してください"
        , editorPlaceholderOpenParen      = "（"
        , editorPlaceholderCloseParen     = "）"
        , editorPlaceholderSep            = " / "
        , editorPlaceholderSaveAction     = " で保存"
        , editorPlaceholderFindAction     = " で検索"
        , editorPlaceholderHelpAction     = " でショートカット一覧"
        , shortcutsEditModeEnter          = "カスタマイズ"
        , shortcutsEditModeDone           = "編集を終了"
        , shortcutsResetAll               = "すべて既定に戻す"
        , shortcutsActionChange           = "変更"
        , shortcutsActionDisable          = "無効化"
        , shortcutsActionClear            = "解除"
        , shortcutsActionResetOne         = "戻す"
        , shortcutsActionCancelRecord     = "キャンセル"
        , shortcutsActionConfirmOverwrite = "上書きして適用"
        , shortcutsActionConfirmReset     = "競合を解除して戻す"
        , shortcutsResetConflictSuffix    = " に既に割り当てられています。既定へ戻すと競合元は無効化／解除されます。"
        , shortcutsResetAllConfirmPrompt  = "すべてのカスタムショートカットを既定設定へリセットします。よろしいですか？"
        , shortcutsResetAllConfirmAction  = "すべてリセット"
        , shortcutsBadgeCustomized        = "変更済み"
        , shortcutsBadgeDisabled          = "無効"
        , shortcutsBadgeFixed             = "固定"
        , shortcutsBadgeUnassigned        = "未割当"
        , shortcutsBadgeExtInactive       = "拡張が無効"
        , shortcutsRecordingPrompt        = "キーを押してください… (Esc でキャンセル)"
        , shortcutsSectionExtensions      = "拡張コマンド"
        , shortcutsExtensionsEmpty        = "割り当て可能な拡張コマンドはありません。"
        , shortcutsConflictPrefix         = "競合: "
        , shortcutsConflictMid            = " は "
        , shortcutsConflictSuffix         = " に既に割り当てられています。上書きすると競合元は無効化／解除されます。"
        , shortcutsNoteIndentFixed        = "Tab / Shift+Tab は基本インデントとして常に固定維持されます。"
        , errShortcutMissingModifier      = "文字・数字・記号キーには修飾キー（Ctrl / ⌘ / Alt+Shift）を併用してください。"
        , errShortcutAltOnly              = "Alt (Option) 単独との組み合わせは割り当てできません。"
        , errShortcutAltShiftMac          = "macOS では Option+Shift の組み合わせは特殊文字入力保護のため割り当てできません。"
        , errShortcutBracketMod           = "[ / ] キーは Ctrl / ⌘ 単体との組み合わせのみ割り当て可能です（Shift・Alt 併用不可）。"
        , errShortcutReservedKey          = "ブラウザまたは OS の予約キーのため割り当てできません。"
        , errShortcutUnsupportedKey       = "このキーはショートカットとして割り当てできません: "
        , errShortcutInvalidKey           = "無効なキー指定です。"
        , shortcutLabelNewDocument        = "新規文書を作成"
        , shortcutLabelDiffBeforeSave     = "保存前差分を確認"
        , shortcutLabelToggleVertical     = "縦書き／横書きプレビュー切替"
        , shortcutLabelToggleSidebar      = "サイドバーの開閉"
        , shortcutLabelFoldAll            = "すべて折りたたむ"
        , shortcutLabelUnfoldAll          = "すべて展開"
        , shortcutLabelToggleHistory      = "リビジョン履歴パネルの開閉"
        , shortcutLabelToggleMetadata     = "文書整理（フォルダ／タグ）の開閉"
        , shortcutsSearchPlaceholder      = "操作名やキーで検索..."
        , shortcutsModifiedOnlyLabel      = "変更済みのみ"
        , shortcutsReverseLookupStart     = "キー逆引き"
        , shortcutsReverseLookupWaiting   = "調べたいキーを押してください… (Esc で取消)"
        , shortcutsReverseLookupActivePfx = "逆引き中: "
        , shortcutsReverseLookupClear     = "逆引き解除"
        , shortcutsFilterEmpty            = "条件に一致するショートカットはありません。"
        , shortcutsSectionMacros          = "キーボードマクロ（スロット直接実行）"
        , shortcutsMacrosEmpty            = "割り当て可能な記録済みマクロスロットはありません。"
        , shortcutsTouchEnableExtKbd      = "外部キーボードで編集を有効化"
        , shortcutsTouchExtKbdHint        = "Bluetooth / 外付けキーボードをご利用の場合はカスタマイズを有効にできます。"
        }
    , versionUi                      = VersionUiMessages
        { actionOpenVersionInfo             = "バージョン情報"
        , versionModalTitle                 = "バージョン情報"
        , versionModalLead                  = "動作中のクライアント、接続先サーバ、および Service Worker の稼働状態を確認できます。"
        , versionSectionClient              = "クライアント（動作中）"
        , versionSectionServer              = "サーバ（接続先）"
        , versionSectionSw                  = "Service Worker / 更新状態"
        , versionFieldCommit                = "コミット"
        , versionFieldCommitDate            = "最終コミット日時"
        , versionFieldBuiltAt               = "ビルド日時"
        , versionFieldDeployedAt            = "デプロイ日時"
        , versionFieldCacheVersion          = "キャッシュ世代"
        , versionFieldSwState               = "稼働状態"
        , versionFieldSwScope               = "登録スコープ"
        , versionFieldSwPendingUpdate       = "待機中の更新"
        , versionFieldSwCaches              = "利用中キャッシュ"
        , versionValueUnknown               = "—"
        , versionMatchBadge                 = "クライアントとサーバのバージョンは一致しています。"
        , versionMismatchCommitWarn         = "クライアントとサーバのコミットが異なります。Service Worker の更新確認またはページ再読み込みをお試しください。"
        , versionMismatchDeployWarn         = "クライアントとサーバのデプロイ日時が異なります。Service Worker の更新確認またはページ再読み込みをお試しください。"
        , versionMismatchBothWarn           = "クライアントとサーバのコミットおよびデプロイ日時が異なります。Service Worker の更新確認またはページ再読み込みをお試しください。"
        , versionServerLoading              = "サーバ情報を取得中..."
        , versionServerUnauthenticated      = "ログイン後にオンライン状態で確認できます。"
        , versionServerOffline              = "オフラインのためサーバ情報は取得できません。"
        , versionServerErrorPrefix          = "サーバ情報の取得に失敗しました: "
        , versionSwStateActive              = "有効（制御中）"
        , versionSwStateRegistered          = "登録済み（未制御・再読み込みで有効化）"
        , versionSwStateNotRegistered       = "未登録"
        , versionSwStateUnsupported         = "非対応または非 HTTPS 環境"
        , versionSwPendingWaiting           = "あり（画面上部の更新バナーから適用できます）"
        , versionSwPendingInstalling        = "新しいバージョンをインストール中..."
        , versionSwPendingNone              = "なし"
        , versionSwCachesNone               = "なし"
        , versionActionRefresh              = "再取得"
        , versionActionCheckSwUpdate        = "更新を確認"
        , versionActionCheckingSwUpdate     = "確認中..."
        , versionActionClose                = "閉じる"
        , versionSwCheckUpToDate            = "更新を確認しました。現在のクライアントは最新です。"
        , versionSwCheckUpdateAvailable     = "新しいバージョンを検出しました。画面上部の更新バナーから適用してください。"
        , versionSwCheckOffline             = "オフラインのため更新を確認できません。"
        , versionSwCheckNotRegistered       = "Service Worker が未登録のため更新を確認できません。"
        , versionSwCheckUnsupported         = "この環境では Service Worker を利用できません。"
        , versionSwCheckFailedPrefix        = "更新の確認に失敗しました: "
        , versionActionRebuildCache         = "キャッシュを再構築"
        , versionActionRebuildingCache      = "再構築中..."
        , versionRebuildConfirmPrompt       = "Service Worker を解除し、アプリのキャッシュを消去してページを再読み込みします。ローカルに保存された未送信ドラフト・オフラインデータは保持されます。"
        , versionRebuildUnsavedWarn         = "※ 未保存または保存処理中の変更があります。可能であれば先に保存してから実行してください。"
        , versionRebuildConfirmAction       = "再構築して再読み込み"
        , versionRebuildCancelAction        = "キャンセル"
        , versionRebuildOutcomeReloading    = "キャッシュを消去しました。ページを再読み込みしています..."
        , versionRebuildOutcomeOffline      = "オフラインのためキャッシュを再構築できません。オンライン復帰後に実行してください。"
        , versionRebuildOutcomeFailedPrefix = "キャッシュの再構築に失敗しました: "
        }
    , macroUi                        = MacroUiMessages
        { shortcutsCatMacro            = "キーボードマクロ"
        , shortcutLabelToggleRecord    = "マクロ録画 開始 / 停止"
        , shortcutLabelPlayOnce        = "マクロ再生 (1 回)"
        , shortcutLabelPlayRepeat      = "マクロ回数指定 / 末尾まで再生"
        , shortcutLabelManager         = "マクロ管理・スロット切替"
        , quickSlotDefaultName         = "クイックスロット"
        , actionStartRecord            = "マクロ録画開始"
        , actionStopRecord             = "録画停止"
        , actionPlayOnce               = "マクロ再生"
        , actionPlayRepeat             = "回数指定再生"
        , actionOpenManager            = "マクロ管理"
        , recIndicatorLabel            = "REC"
        , recStepsSuffix               = " 操作"
        , repeatModalTitle             = "マクロを繰り返し再生"
        , repeatModalLead              = "現在のカーソル位置から選択中スロットの操作を繰り返し実行します（再生結果は 1 回の元に戻すで取り消せます）。"
        , repeatSlotLabel              = "再生スロット"
        , repeatCountLabel             = "繰り返し回数 (1〜10000)"
        , repeatUntilEndLabel          = "末尾（最終行）まで繰り返す"
        , repeatActionRun              = "再生する"
        , repeatActionCancel           = "キャンセル"
        , managerModalTitle            = "キーボードマクロ管理"
        , managerModalLead             = "記録した操作を複数スロットへ保存・切り替え・再生できます。データはユーザー別にブラウザへ保存されます。"
        , managerEmptyNotice           = "まだ記録されたマクロはありません。エディタ編集画面で録画を開始してください。"
        , managerBadgeActive           = "使用中"
        , managerSaveNewTitle          = "現在のマクロを名前付きスロットへ保存"
        , managerSaveNewPlaceholder    = "スロット名（例: 箇条書き整形）"
        , managerActionSaveNew         = "別名保存"
        , managerActionSelect          = "使用"
        , managerActionPlay            = "再生"
        , managerActionRepeat          = "回数再生"
        , managerActionRename          = "名前変更"
        , managerActionRenameApply     = "決定"
        , managerActionRenameCancel    = "取消"
        , managerActionDelete          = "削除"
        , managerActionClose           = "閉じる"
        , managerPreviewLabel          = "記録手順"
        , noticeRecordStarted          = "マクロ録画を開始しました。停止すると操作が保存されます。"
        , noticeRecordStoppedPrefix    = "マクロを保存しました（"
        , noticeRecordStoppedSuffix    = " 操作）。"
        , noticeRecordEmpty            = "操作が記録されなかったため、録画を終了しました。"
        , noticeRecordTruncatedSuffix  = " ※上限に達したため以降を省略"
        , noticeReplayCompletedPrefix  = "マクロを "
        , noticeReplayCompletedSuffix  = " 回再生しました。"
        , noticeReplayReachedEndSuffix = " 回再生し、文書末尾まで完了しました。"
        , noticeReplayStalledSuffix    = " 回再生後、進捗がないため安全停止しました。"
        , noticeReplaySearchWrapped    = " 回再生後、検索一致終了（折り返し）のため停止しました。"
        , noticeReplayMaxIterSuffix    = " 回で安全上限に達したため停止しました。"
        , noticeReplaySizeLimitSuffix  = " 回で文書サイズ上限 (5 MiB) に達したため停止しました。"
        , noticeReplayExtErrorPrefix   = "マクロ再生中の拡張コマンドで停止しました: "
        , noticeReplayEmpty            = "再生できるマクロ操作が記録されていません。"
        , noticeCannotRecordReadOnly   = "読み取り専用またはプレビュー表示中はマクロを録画・再生できません。"
        , noticeSlotSaved              = "新しいマクロスロットを保存しました。"
        , noticeSlotRenamed            = "マクロスロット名を変更しました。"
        , noticeSlotDeleted            = "マクロスロットを削除しました。"
        , errSlotNameRequired          = "スロット名を入力してください。"
        , errSlotLimitReached          = "マクロスロットの上限（32 件）に達しています。不要なスロットを削除してください。"
        , errInvalidRepeatCount        = "繰り返し回数は 1〜10000 の整数で入力してください。"
        , managerActionDuplicate       = "複製"
        , managerDuplicateCopySuffix   = " のコピー"
        , managerDeleteConfirmPrefix   = "「"
        , managerDeleteConfirmSuffix   = "」を削除しますか？（割り当て済みショートカットも解除されます）"
        , managerDeleteConfirmAction   = "削除を確定"
        , managerStepMoveUpAria        = "このステップを上へ移動"
        , managerStepMoveDownAria      = "このステップを下へ移動"
        , managerStepDeleteAria        = "このステップを削除"
        , managerEmptyStepsHint        = "ステップがありません。"
        , actionCancelReplay           = "中断"
        , replayingIndicatorLabel      = "マクロ再生中…"
        , noticeSlotDuplicated         = "マクロスロットを複製しました。"
        , noticeReplayCancelled        = "マクロの再生を中断しました。"
        }
    , writingStatsUi                 = WritingStatsMessages
        { statsSelectionPrefix       = "選択"
        , statsMultiCursorUnit       = "箇所"
        , statsDetailButtonAria      = "執筆統計の詳細を表示"
        , statsPopoverTitle          = "執筆統計"
        , statsCloseAria             = "執筆統計を閉じる"
        , statsRowSelection          = "選択中"
        , statsRowTotalChars         = "総文字数（改行含む）"
        , statsRowNoSpaceChars       = "空白・改行を除く"
        , statsRowNetBodyChars       = "本文（記法・ルビ記号除く）"
        , statsRowManuscript400      = "400字原稿用紙 (20×20)"
        , statsRowKanjiRatio         = "漢字率"
        , statsRowDialogueRatio      = "会話文比率"
        , statsRowReadingTime        = "推定読了時間"
        , statsSpeedLabel            = "読了速度"
        , statsSpeedUnit             = "字/分"
        , statsSelectionManuscriptPrefix = "（原稿用紙 "
        , statsSelectionManuscriptSuffix = "）"
        , statsManuscriptPageUnit    = "枚"
        , statsManuscriptLinesPrefix = "（"
        , statsManuscriptLinesSuffix = "行）"
        , statsReadingApproxPrefix   = "約 "
        , statsReadingMinUnit        = "分"
        , statsGoalLabel             = "目標文字数（この文書）"
        , statsGoalPlaceholder       = "例: 3000"
        , statsGoalApply             = "設定"
        , statsGoalClear             = "解除"
        , statsGoalInvalidError      = "目標文字数は 1〜10,000,000 の整数で入力してください。"
        , statsGoalAchieved          = "達成"
        , statsGoalBasisNote         = "実本文文字数（記法・ルビ記号除く）基準"
        }
    , editorToolsUi = EditorToolsMessages
        { displayInvisiblesLabel         = "不可視文字"
        , displayInvisiblesOff           = "非表示"
        , displayInvisiblesOn            = "表示"
        , actionFoldAll                  = "全折畳"
        , actionFoldAllTitle             = "見出し・コードブロックをすべて折りたたむ"
        , actionUnfoldAll                = "全展開"
        , actionUnfoldAllTitle           = "折りたたみをすべて展開する"
        , actionToggleOutline            = "アウトライン"
        , actionCloseOutline             = "アウトラインを閉じる"
        , outlinePanelHeading            = "アウトライン"
        , outlinePanelAriaLabel          = "見出しアウトライン"
        , outlineEmptyHint               = "見出し（# 〜 ######）がありません。"
        , outlineUntitledHeading         = "(見出しなし)"
        , outlineLinePrefix              = "L"
        , outlineCharCountUnit           = "字"
        , shortcutLabelToggleOutline     = "アウトラインパネルの開閉"
        , displayAdvancedToggle          = "詳細設定"
        , displayFontFamilyLabel         = "書体"
        , displayFontMono                = "等幅"
        , displayFontSans                = "ゴシック"
        , displayFontSerif               = "明朝"
        , displayLineHeightLabel         = "行間"
        , displayLineHeightTight         = "狭め"
        , displayLineHeightNormal        = "標準"
        , displayLineHeightRelaxed       = "広め"
        , displayContentWidthLabel       = "本文幅"
        , displayWidthFull               = "全幅"
        , displayWidthReadable           = "読書幅"
        , displayLineNumbersLabel        = "行番号"
        , displayLineNumbersOn           = "表示"
        , displayLineNumbersOff          = "非表示"
        , displayLineWrapLabel           = "折り返し"
        , displayTypewriterLabel         = "中央追従"
        , displayTypewriterAria          = "タイプライタースクロール"
        , displayToggleOn                = "ON"
        , displayToggleOff               = "OFF"
        , actionToggleZenMode            = "集中"
        , actionToggleZenModeTitle       = "集中（Zen）モードの切替"
        , actionExitZenMode              = "集中モード解除 (Esc)"
        , actionExitZenModeCompact       = "集中解除"
        , actionExitZenModeAria          = "集中モードを解除"
        , shortcutLabelToggleZenMode     = "集中（Zen）モードの切替"
        , actionCollapseSidebar          = "サイドバーを折りたたむ"
        , actionExpandSidebar            = "サイドバーを展開"
        , actionSidebarShort             = "サイドバー"
        , displayScrollSyncLabel         = "スクロール同期"
        , actionScrollSyncShort          = "同期"
        , actionScrollSyncAria           = "エディタとプレビューのスクロール同期"
        , splitResizerAriaLabel          = "エディタとプレビューの分割比率調整"
        , splitResizerTitle              = "ドラッグで幅調整・ダブルクリックで 50:50 にリセット"
        , displayPreviewWritingLabel     = "プレビュー組版"
        , displayWritingHorizontal       = "横書き"
        , displayWritingVertical         = "縦書き"
        , displayRememberViewModeLabel   = "表示モード記憶"
        , displayRememberViewModeHint    = "文書ごとに前回の表示モード（編集・分割・閲覧）をこの端末内のみに記憶します（サーバには保存されません）"
        , displayRememberViewModeOn      = "記憶する"
        , displayRememberViewModeOff     = "常に編集"
        , displayMarkdownGfmBreaksLabel  = "Markdown 改行"
        , displayMarkdownGfmBreaksHint   = "Markdown 段落内の単一改行をそのまま改行として描画するか設定します（標準時は日本語文字間の不要スペースを抑止）"
        , displayMarkdownGfmBreaksOff    = "標準"
        , displayMarkdownGfmBreaksOn     = "改行を反映"
        , displayVerticalIndentLabel     = "縦書き字下げ"
        , displayVerticalIndentHint      = "縦書きプレビュー時に各段落の先頭を 1 字下げ表示します（「『（ 等や全角空白始まりの段落は自動除外）"
        , displayVerticalIndentOff       = "オフ"
        , displayVerticalIndentOn        = "1字下げ"
        , previewTaskMarkDoneAria        = "タスクを完了にする"
        , previewTaskMarkUndoneAria      = "タスクを未完了に戻す"
        , actionVerticalPreview          = "縦書き"
        , actionVerticalPreviewCompact   = "縦書"
        , actionVerticalPreviewAria      = "縦書きプレビュー切替"
        , actionScrollSyncPausedVertical = "縦書きプレビュー表示中はスクロール同期を一時停止しています（クリックジャンプは利用可能）"
        , exportHtmlWritingLabel         = "HTML の書字方向"
        , exportHtmlWritingHorizontal    = "横書き（標準）"
        , exportHtmlWritingVertical      = "縦書き（小説・日本語文芸向け）"
        , shortcutLabelQuickSwitcher     = "文書クイックスイッチャー"
        , shortcutNoteQuickSwitcher      = "ブラウザ標準の印刷 (Ctrl+P / ⌘P) を維持しています。設定から任意のキーへ変更でき、ヘッダ・一覧からも開けます。"
        , actionPrintDocument            = "印刷"
        , noticePrintEditModeLongHint    = "長文を編集モードのまま印刷すると画面外の一部行が省略される場合があります。全文印刷にはプレビュー／分割表示または HTML 出力をお勧めします。"
        , extTransformParamProtectContext = "保護対象"
        , extTransformOptProtectCodeUrl   = "コード・URL・行頭字下げを保護"
        , extTransformOptProtectNone      = "すべて変換（保護なし）"
        , skipToMainContent               = "本文へスキップ"
        , tablistAuthModeAria             = "認証モードの切替"
        , tablistStatusAria               = "文書一覧の切替"
        , tablistEditorModeAria           = "表示モードの切替"
        , tablistRevisionDetailAria       = "履歴詳細の表示切替"
        , backlinksSectionTitle           = "バックリンク（この文書へのリンク）"
        , backlinksLoading                = "バックリンクを読み込み中..."
        , backlinksEmpty                  = "この文書を参照している文書はまだありません。"
        , backlinksOfflineBadge           = "オフラインキャッシュ"
        , backlinksRefreshLabel           = "再読込"
        , backlinksUnresolvedNoticePrefix = "リンク先の文書が見つかりません: "
        , exportPreviewHeading            = "変換結果プレビュー"
        , exportPreviewTruncatedPrefix    = "（先頭 "
        , exportPreviewTruncatedSuffix    = " 文字を表示中）"
        , exportWarningsHeading           = "投稿サイト互換チェック"
        , actionCopyRichHtml              = "リッチテキストをコピー (HTML)"
        , actionCopyHtmlSource            = "HTML ソースをコピー"
        , noticeRichHtmlCopied            = "リッチテキスト (HTML) をクリップボードへコピーしました。"
        , extQuickBarConfigTitle          = "拡張クイックバー配置"
        , extQuickBarConfigHint           = "有効な拡張の任意のコマンドをクイックバーへピン留め・並び替えできます。"
        , extQuickBarDefaultBadge         = "既定（各拡張の先頭コマンド）"
        , extQuickBarCustomBadge          = "カスタム配置"
        , extQuickBarEmptyHint            = "ピン留めされたコマンドがありません。下の拡張コマンドから「バーへ追加」を押すか、「既定に戻す」で復元できます。"
        , extQuickBarResetLabel           = "既定に戻す"
        , extQuickBarPinLabel             = "バーへ追加"
        , extQuickBarPinnedLabel          = "バー固定中"
        , extQuickBarMoveUpAria           = "クイックバーで左（先頭側）へ移動"
        , extQuickBarMoveDownAria         = "クイックバーで右（末尾側）へ移動"
        , extQuickBarUnpinAria            = "クイックバーから外す"
        , extQuickBarMaxLimitErr          = "クイックバーにピン留めできるコマンドは最大 32 件までです。"
        , extCatLint                      = "校正・診断"
        , extSaveHookToggleLabel          = "保存時に自動実行"
        , extSaveHookActiveBadge          = "保存時自動"
        , extSaveHookMaxLimitErr          = "保存前自動実行に登録できるコマンドは最大 16 件までです。"
        , extParamPromptOpenLabel         = "指定して実行"
        , extParamPromptTitlePrefix       = "パラメータを指定して実行: "
        , extParamPromptRunLabel          = "実行"
        , lintPanelTitle                  = "校正・診断結果"
        , lintPanelEmpty                  = "問題は見つかりませんでした。"
        , lintPanelRerunLabel             = "再チェック"
        , lintPanelFixAllLabel            = "すべて自動修正"
        , lintPanelClearLabel             = "クリア"
        , lintPanelCloseLabel             = "閉じる"
        , lintBadgeError                  = "エラー"
        , lintBadgeWarning                = "警告"
        , lintBadgeInfo                   = "情報"
        , lintJumpAriaPrefix              = "該当箇所へ移動: "
        , lintStatusBarPrefix             = "校正: "
        , lintNoticeFixApplied            = "自動修正を適用しました。"
        , lintNoticeFixAllPrefix          = "自動修正を "
        , lintNoticeFixAllSuffix          = " 件一括適用しました。"
        , overflowCatViewNav              = "表示・移動"
        , overflowCatEditTools            = "編集・ツール"
        , overflowCatMacros               = "マクロ"
        , overflowCatExportPrint          = "出力・印刷"
        , overflowCatDocActions           = "文書操作"
        , actionCloseAdvancedSettings     = "閉じる"
        , actionCloseAdvancedSettingsAria = "詳細設定を閉じる"
        , listBottomBarAria               = "文書一覧の操作バー"
        , actionQuickSwitcherCompact      = "切替"
        , kbAccessoryQuickActionsAria     = "クイック操作"
        , kbAccessorySearchAria           = "文書内検索を開く"
        , actionSearchCompact             = "検索"
        , kbAccessoryPreviewAria          = "プレビュー表示に切り替え"
        , displayThemeSepia               = "セピア"
        , displayThemeHighContrast        = "ハイコントラスト"
        , displayFontXLarge               = "XL"
        , displayLocaleLabel              = "言語"
        , displayLocaleAuto               = "自動"
        , displayLocaleJa                 = "日本語"
        , displayLocaleEn                 = "English"
        , cmdCycleLocale                  = "表示言語を切替"
        , cmdCycleLocaleDesc              = "自動 → 日本語 → English の順に UI 言語を切り替える"
        , mdTocHeading                    = "目次"
        , mdFrontmatterAria               = "文書メタデータ"
        , mdFootnotesAria                 = "脚注"
        , mdFootnoteBackAria              = "本文の脚注参照へ戻る"
        , mdBrokenWikiLinkPrefix          = "未一致の文書リンク: "
        }
    , paletteUi = PaletteUiMessages
        { actionOpenQuickSwitcher         = "クイック切替"
        , actionOpenQuickSwitcherAria     = "文書クイックスイッチャーを開く"
        , actionOpenCommandPaletteAria    = "コマンドパレットを開く"
        , tabQuickSwitcher                = "文書切替"
        , tabCommandPalette               = "コマンド"
        , quickSwitcherTitle              = "文書クイックスイッチャー"
        , quickSwitcherPlaceholder        = "タイトル・フォルダ・タグで文書を検索..."
        , quickSwitcherEmpty              = "一致する文書がありません。"
        , commandPaletteSearchPlaceholder = "操作・拡張コマンド・マクロを検索..."
        , statusMatchesSuffix             = " 件の候補"
        , statusKeyboardHint              = "↑↓ 選択 / Enter 実行 / Esc 閉じる"
        , listboxQuickSwitcherAria        = "文書候補一覧"
        , listboxCommandPaletteAria       = "コマンド候補一覧"
        , badgeCurrentDoc                 = "現在"
        , badgeRecentItem                 = "最近"
        , badgeOfflineCached              = "オフライン"
        , catDocument                     = "文書"
        , catEditor                       = "編集・パネル"
        , catView                         = "表示"
        , catSyncAccount                  = "同期・設定"
        , catExtension                    = "拡張機能"
        , catMacro                        = "マクロ"
        , cmdNewDocument                  = "新規文書を作成"
        , cmdNewDocumentDesc              = "新しい空の文書を作成する"
        , cmdSaveDocument                 = "現在の文書を保存"
        , cmdSaveDocumentDesc             = "編集中の文書をサーバへ明示保存する"
        , cmdOpenQuickSwitcher            = "文書クイックスイッチャーを開く"
        , cmdOpenQuickSwitcherDesc        = "タイトル・フォルダ・タグ検索で別の文書へ瞬時に切り替える"
        , cmdTogglePinDocument            = "現在の文書をピン留め／解除"
        , cmdTogglePinDocumentDesc        = "一覧の先頭に固定するピン留め状態を切り替える"
        , cmdDuplicateDocument            = "現在の文書を複製"
        , cmdDuplicateDocumentDesc        = "本文・形式・フォルダ・タグを引き継いで新規文書として複製する"
        , cmdMoveToTrash                  = "現在の文書をゴミ箱へ移動"
        , cmdMoveToTrashDesc              = "開いている文書をゴミ箱へ論理削除する"
        , cmdExportOriginal               = "原本エクスポート"
        , cmdExportOriginalDesc           = "現在の文書を Markdown / テキスト形式でダウンロードする"
        , cmdOpenExportModal              = "形式変換出力モーダルを開く"
        , cmdOpenExportModalDesc          = "スタンドアロン HTML や小説投稿サイト向けに形式変換・コピーする"
        , cmdImportDocument               = "ファイルからインポート"
        , cmdImportDocumentDesc           = "ローカルの .md / .txt ファイルを新規文書として読み込む"
        , cmdPrintDocument                = "現在の文書を印刷"
        , cmdPrintDocumentDesc            = "ブラウザの印刷／PDF 保存ダイアログを開く"
        , cmdToggleSearch                 = "文書内検索を開く"
        , cmdToggleSearchDesc             = "エディタ内の検索パネルを開く"
        , cmdToggleReplace                = "検索と置換を開く"
        , cmdToggleReplaceDesc            = "エディタ内の検索・置換パネルを開く"
        , cmdToggleMetadata               = "整理パネル（フォルダ・タグ）の開閉"
        , cmdToggleMetadataDesc           = "フォルダパス・タグ・形式の設定パネルを切り替える"
        , cmdToggleHistory                = "リビジョン履歴の開閉"
        , cmdToggleHistoryDesc            = "過去リビジョン一覧・差分比較・復元パネルを切り替える"
        , cmdToggleExtensions             = "拡張機能管理の開閉"
        , cmdToggleExtensionsDesc         = "同梱拡張機能の有効化・パラメータ設定パネルを切り替える"
        , cmdToggleOutline                = "ライブアウトラインの開閉"
        , cmdToggleOutlineDesc            = "Markdown 見出し一覧パネルを切り替える"
        , cmdFoldAll                      = "見出し・コードをすべて折りたたむ"
        , cmdFoldAllDesc                  = "Markdown 見出しセクションとコードブロックを一括折りたたみする"
        , cmdUnfoldAll                    = "折りたたみをすべて展開する"
        , cmdUnfoldAllDesc                = "エディタ内の折りたたみをすべて展開する"
        , cmdToggleTaskDone               = "タスク完了状態を切り替え ([ ] ↔ [x])"
        , cmdToggleTaskDoneDesc           = "選択中のタスクリスト項目の完了状態を切り替える"
        , cmdInsertTable                  = "Markdown テーブルを挿入"
        , cmdInsertTableDesc              = "3 列 × 2 行の GFM テーブル雛形をカーソル位置へ挿入する"
        , cmdTableAddRow                  = "テーブル: 下に行を追加"
        , cmdTableAddRowDesc              = "現在カーソルがある Markdown テーブル行の下へ空行を追加する"
        , cmdTableDeleteRow               = "テーブル: 現在の行を削除"
        , cmdTableDeleteRowDesc           = "現在カーソルがある Markdown テーブルのデータ行を削除する"
        , cmdTableAddColumn               = "テーブル: 右に列を追加"
        , cmdTableAddColumnDesc           = "現在カーソルがある Markdown テーブル列の右へ新しい列を追加する"
        , cmdTableDeleteColumn            = "テーブル: 現在の列を削除"
        , cmdTableDeleteColumnDesc        = "現在カーソルがある Markdown テーブル列を削除する"
        , cmdRenumberOrderedList          = "番号付きリストを連番に振り直す"
        , cmdRenumberOrderedListDesc      = "カーソル位置の番号付きリストを 1 から順に自動で振り直す"
        , cmdModeEdit                     = "表示モード: 編集"
        , cmdModeEditDesc                 = "エディタ単独の編集表示へ切り替える"
        , cmdModeSplit                    = "表示モード: 分割"
        , cmdModeSplitDesc                = "エディタとプレビューの分割表示へ切り替える"
        , cmdModePreview                  = "表示モード: プレビュー"
        , cmdModePreviewDesc              = "Markdown プレビュー表示へ切り替える"
        , cmdToggleVerticalPreview        = "縦書き／横書きプレビュー切替"
        , cmdToggleVerticalPreviewDesc    = "プレビューの縦書き（vertical-rl）と横書きを切り替える"
        , cmdToggleZenMode                = "集中（Zen）モード切替"
        , cmdToggleZenModeDesc            = "周囲の UI を隠して執筆へ集中する"
        , cmdToggleDesktopSidebar         = "サイドバー折りたたみ／展開"
        , cmdToggleDesktopSidebarDesc     = "PC 画面の文書一覧サイドバーの表示を切り替える"
        , cmdCycleTheme                   = "配色テーマを切替"
        , cmdCycleThemeDesc               = "自動 → ライト → ダーク → セピア → ハイコントラストの順に配色テーマを切り替える"
        , cmdCycleLayoutDensity           = "レイアウト密度を切替"
        , cmdCycleLayoutDensityDesc       = "自動 → 標準 → コンパクトの順に UI 密度を切り替える"
        , cmdToggleDisplaySettings        = "表示設定パネルの開閉"
        , cmdToggleDisplaySettingsDesc    = "テーマ・書体・行間・本文幅などの表示設定バーを切り替える"
        , cmdSyncNow                      = "今すぐ同期（手動同期）"
        , cmdSyncNowDesc                  = "未同期の保存キューをサーバへ再送する"
        , cmdOpenShortcutsHelp            = "ショートカット一覧を表示"
        , cmdOpenShortcutsHelpDesc        = "キーボードショートカットの確認・カスタマイズ画面を開く"
        , cmdOpenAccountSettings          = "アカウント設定を開く"
        , cmdOpenAccountSettingsDesc      = "表示名変更・パスワード変更・全端末ログアウトを開く"
        , cmdOpenVersionInfo              = "バージョン情報を表示"
        , cmdOpenVersionInfoDesc          = "クライアント／サーバのバージョンと Service Worker 状態を確認する"
        , cmdRunMacroSlotPrefix           = "マクロ実行: "
        , cmdRunMacroSlotDescPrefix       = "登録済みマクロスロットを 1 回再生 — "
        , cmdGoToLine                     = "指定行へジャンプ"
        , cmdGoToLineDesc                 = "行番号を指定してエディタ・プレビューの該当行へ移動する"
        , headingModeTitle                = "見出しへジャンプ (@)"
        , headingModePlaceholder          = "@見出し名で絞り込み..."
        , headingModeEmptyNoDoc           = "見出しジャンプは Markdown 文書を開いているときに利用できます。"
        , headingModeEmptyNoMatch         = "一致する見出しがありません。"
        , listboxHeadingsAria             = "見出し候補一覧"
        , goToLineModeTitle               = "指定行へジャンプ (:)"
        , goToLineModePlaceholder         = ":行番号を入力して Enter（例: :42）"
        , goToLinePromptNoDoc             = "行ジャンプは文書を開いているときに利用できます。"
        , goToLinePromptHintPrefix        = "1 〜 "
        , goToLinePromptHintSuffix        = " 行の範囲で入力してください（現在 "
        , goToLinePromptCurrentSuffix     = " 行目）"
        , goToLineConfirmPrefix           = "行 "
        , goToLineConfirmSuffix           = " へジャンプ"
        , goToLineClampedNotePrefix       = "（最終行 "
        , goToLineClampedNoteSuffix       = " へ移動）"
        , quickSwitcherLoadingLabel       = "全文書を検索中..."
        , quickSwitcherPrefixHint         = "@見出し  :行番号  >コマンド"
        , statusCursorJumpAria            = "クリックして指定行へジャンプ"
        }
    , organizeUi = OrganizeUiMessages
        { actionPinDocument              = "ピン留め"
        , actionUnpinDocument            = "ピン解除"
        , actionDocRowMenuAria           = "文書の操作メニュー"
        , docRowMenuAria                 = "文書操作メニュー"
        , badgePinned                    = "ピン留め"
        , actionDuplicateDocument        = "複製"
        , actionDuplicating              = "複製中..."
        , duplicateTitleSuffix           = " のコピー"
        , duplicateUntitledLabel         = "無題のコピー"
        , noticeDocumentPinned           = "文書をピン留めしました。"
        , noticeDocumentUnpinned         = "文書のピン留めを解除しました。"
        , noticePinQueuedOffline         = "オフラインのためピン留め変更を保存キューへ記録しました。オンライン復帰時に自動同期されます。"
        , noticeDocumentDuplicated       = "文書を複製しました。"
        , noticeDuplicatedOffline        = "オフラインのためローカルへ文書を複製しました。オンライン復帰時に自動同期されます。"
        , errOfflinePinNotCached         = "オフラインのため、ローカルキャッシュに本文がない文書のピン留めは変更できません。"
        , errOfflineDuplicateNotCached   = "オフラインのため、ローカルキャッシュに本文がない文書は複製できません。"
        , filterRootUnfoldered           = "未分類 (ルート)"
        , folderTreeAriaLabel            = "フォルダ階層"
        , folderTreeAllLabel             = "すべて"
        , folderTreeExpandAria           = "フォルダを展開: "
        , folderTreeCollapseAria         = "フォルダを折りたたむ: "
        , folderTreeDirectSuffix         = "直下"
        , folderTreeTotalSuffix          = "配下合計"
        , mergeMetaPinnedLabel           = "ピン留め"
        , mergeMetaPinnedTrue            = "ピン留め"
        , mergeMetaPinnedFalse           = "通常"
        , sortDeletedDesc                = "削除が新しい順"
        , sortDeletedAsc                 = "削除が古い順"
        , docDeletedAtPrefix             = "削除: "
        , searchQuerySyntaxHint          = "スペース区切りで複数語 AND、-語句 で除外（タイトル・本文・フォルダ・タグ対象）"
        , filterFormatLabel              = "形式"
        , filterAllFormats               = "すべての形式"
        , filterPinnedOnly               = "ピン留めのみ"
        , filterUntaggedOnly             = "タグなし"
        , filterAddTagPlaceholder        = "+ タグ追加"
        , filterAddTagAria               = "絞り込みタグを追加"
        , filterRemoveTagAriaPrefix      = "タグ絞り込みを解除: "
        , filterTagModeAria              = "複数タグの結合条件"
        , filterTagModeAnd               = "AND"
        , filterTagModeOr                = "OR"
        , searchHitCountSuffix           = "件一致"
        , searchHitLinePrefix            = "L"
        , savedSearchesHeading           = "保存済み検索"
        , actionOpenSaveSearch           = "現在の条件を保存"
        , savedSearchNamePlaceholder     = "検索条件の名前…"
        , actionSaveSearchConfirm        = "保存"
        , actionCancelSaveSearch         = "キャンセル"
        , actionDeleteSavedSearchAria    = "保存済み検索を削除: "
        , noticeSavedSearchSaved         = "検索条件を保存しました。"
        , noticeSavedSearchDeleted       = "保存済み検索を削除しました。"
        , noticeSavedSearchLimitReached  = "保存済み検索は最大 32 件まで保存できます。"
        , noticeSavedSearchNameEmpty     = "保存済み検索の名前を入力してください。"
        , previewSearchRegexDisabled     = "プレビュー表示中は正規表現検索は利用できません（通常一致・大文字小文字・単語単位に対応）"
        , actionToggleBulkSelect         = "複数選択"
        , actionExitBulkSelect           = "終了"
        , bulkSelectedCountSuffix        = "件選択"
        , actionBulkSelectAll            = "全選択"
        , actionBulkClearSelection       = "解除"
        , actionBulkMoveFolder           = "移動"
        , actionBulkMoveToRoot           = "ルートへ"
        , actionBulkAddTags              = "タグ追加"
        , actionBulkRemoveTags           = "タグ削除"
        , actionBulkPin                  = "ピン留め"
        , actionBulkUnpin                = "ピン解除"
        , actionBulkSoftDelete           = "ゴミ箱へ"
        , actionBulkRestore              = "復元"
        , actionBulkPermanentDelete      = "完全削除"
        , bulkFolderInputPlaceholder     = "移動先フォルダ（空でルート）"
        , bulkTagsInputPlaceholder       = "タグ（カンマ区切り）"
        , actionBulkApply                = "適用"
        , bulkSelectLimitNotice          = "一括操作の対象上限（200 件）に達しました。"
        , bulkDocCheckboxAriaPrefix      = "一括操作の対象に含める: "
        , confirmBulkPermanentDelTitle   = "選択した文書を完全に削除しますか？"
        , confirmBulkPermanentDelPrefix  = "選択中の "
        , confirmBulkPermanentDelSuffix  = " 件のゴミ箱内文書を完全に削除します。この操作は取り消せません。"
        , noticeBulkMovedSuffix          = " 件の文書を移動しました。"
        , noticeBulkTagsAddedSuffix      = " 件の文書へタグを追加しました。"
        , noticeBulkTagsRemovedSuffix    = " 件の文書からタグを削除しました。"
        , noticeBulkPinnedSuffix         = " 件の文書をピン留めしました。"
        , noticeBulkUnpinnedSuffix       = " 件の文書のピンを解除しました。"
        , noticeBulkSoftDeletedSuffix    = " 件の文書をゴミ箱へ移動しました。"
        , noticeBulkRestoredSuffix       = " 件の文書を復元しました。"
        , noticeBulkPermanentDelSuffix   = " 件の文書を完全に削除しました。"
        , noticeBulkNoEligible           = "対象となる文書がありませんでした。"
        , errBulkRequiresOnline          = "一括操作・フォルダ管理・タグ管理はオンライン時のみ利用できます。"
        , actionCreateDocInFolderAria    = "このフォルダ配下に新規作成: "
        , actionManageFolderAria         = "フォルダを管理: "
        , folderManageTitlePrefix        = "フォルダ管理: "
        , folderRenamePlaceholder        = "新しいフォルダパス"
        , actionFolderRename             = "名前変更"
        , actionFolderDeleteMoveRoot     = "ルートへ退避して削除"
        , actionFolderDeleteTrash        = "配下をゴミ箱へ"
        , actionFolderDeleteTrashConfirm = "配下をゴミ箱へ確定"
        , noticeFolderRenamedSuffix      = " 件の文書のフォルダ名を変更しました。"
        , noticeFolderDeletedRootSuffix  = " 件の文書をルートへ退避しました。"
        , noticeFolderDeletedTrashSuffix = " 件の文書をゴミ箱へ移動しました。"
        , actionToggleTagManager         = "タグ管理"
        , tagManagerHeading              = "タグ一括管理"
        , tagRenamePlaceholder           = "新しいタグ名（既存名で統合）"
        , actionTagRename                = "変更・統合"
        , actionTagDelete                = "削除"
        , actionTagDeleteConfirm         = "削除を確定"
        , noticeTagRenamedSuffix         = " 件の文書のタグを変更・統合しました。"
        , noticeTagDeletedSuffix         = " 件の文書からタグを削除しました。"
        , valBatchDocumentsEmpty         = "対象文書を 1 件以上選択してください"
        , valBatchDocumentsTooMany       = "一度に操作できる文書数の上限を超えています"
        , valBatchTagsEmpty              = "対象タグを 1 件以上入力してください"
        , valFolderRenameSame            = "変更前と変更後のフォルダパスが同じです"
        , valFolderRenameDescendant      = "フォルダを自身の配下へ移動することはできません"
        , valTagRenameSame               = "変更前と変更後のタグ名が同じです"
        }
    , backupZipUi = BackupZipUiMessages
        { actionOpenBackupZipModal          = "復元・ZIP"
        , actionOpenBackupZipModalAria      = "JSON バックアップ復元とフォルダ階層 ZIP 一括出力を開く"
        , modalTitle                        = "バックアップ復元・ZIP 一括出力"
        , modalLead                         = "フォルダ階層と YAML Frontmatter を保持した ZIP 一括出力、または JSON / ZIP バックアップからの復元インポートを実行できます。"
        , zipSectionTitle                   = "フォルダ階層 ZIP 一括出力"
        , zipSectionDesc                    = "各文書のフォルダ階層をディレクトリ構造へ展開し、タイトル・タグ・ピン留め等の YAML Frontmatter を付与した .md / .txt ファイル群を ZIP 出力します。"
        , zipScopeLabel                     = "出力対象範囲"
        , zipScopeAllActive                 = "稼働中のすべての文書"
        , zipScopeCurrentFilter             = "現在の絞込条件に一致する文書"
        , zipScopeTrashHint                 = "ゴミ箱タブ表示中のため「稼働中のすべての文書」を出力対象とします。"
        , actionStartZipExport              = "ZIP を出力"
        , actionZipExporting                = "ZIP 出力中..."
        , noticeZipExportEmpty              = "ZIP 出力対象の文書がありません。"
        , noticeZipExportCancelled          = "ZIP 一括エクスポートをキャンセルしました。"
        , noticeZipExportDonePrefix         = "全 "
        , noticeZipExportDoneSuffix         = " 件の文書をフォルダ階層 ZIP へ出力しました。"
        , restoreSectionTitle               = "JSON / ZIP バックアップ復元インポート"
        , restoreSectionDesc                = "JSON バックアップ (.json) またはフォルダ階層 ZIP (.zip) を読み込み、タイトル・本文・形式・フォルダ・タグ・ピン留め状態を維持して新規文書として復元します（モーダルや画面へのドラッグ＆ドロップにも対応）。"
        , actionPickBackupFile              = "JSON / ZIP ファイルを選択"
        , actionChangeBackupFile            = "別のファイルを選択"
        , actionClearBackupFile             = "クリア"
        , restoreLoadingExisting            = "既存文書との重複を確認しています..."
        , restorePreviewFileLabel           = "選択ファイル: "
        , restorePreviewTotalLabel          = "総件数"
        , restorePreviewValidLabel          = "復元可能"
        , restorePreviewImportCountLabel    = "作成予定"
        , restorePreviewSkipLabel           = "重複スキップ"
        , restorePreviewInvalidLabel        = "検証エラー"
        , restoreIssuesHeading              = "検証エラーとなったエントリ:"
        , restoreIssuesMorePrefix           = "他 "
        , restoreIssuesMoreSuffix           = " 件のエラー"
        , restorePolicyLabel                = "既存文書との重複時の扱い"
        , restorePolicyCreateAll            = "すべて新規文書として取り込む（安全・既定）"
        , restorePolicySkipDuplicate        = "既存の稼働中文書と重複するエントリをスキップ（タイトル・フォルダ・形式一致）"
        , actionStartRestore                = "復元を実行"
        , actionRestoring                   = "復元中..."
        , restoreOfflineHint                = "オフライン中です。復元した文書はローカルに作成され、オンライン復帰後に自動同期されます。"
        , restoreNoImportableHint           = "作成対象の文書がありません（すべて重複スキップまたは検証エラーです）。"
        , restoreReportHeading              = "復元結果"
        , restoreReportCreatedLabel         = "作成"
        , restoreReportSkippedLabel         = "重複スキップ"
        , restoreReportFailedLabel          = "失敗"
        , restoreReportRemainingLabel       = "未処理"
        , restoreReportQuotaStopped         = "サーバの保存上限（文書件数または容量クォータ）に達したため、残りの復元を安全に中断しました。"
        , restoreReportCancelled            = "復元インポートをキャンセルしました。"
        , restoreReportOfflineStopped       = "通信エラーが発生したため、残りの復元を中断しました。"
        , noticeRestoreDonePrefix           = "バックアップから "
        , noticeRestoreDoneSuffix           = " 件の文書を復元しました。"
        , noticeRestorePartialSuffix        = " 件を作成して中断しました（詳細はモーダル内を確認してください）。"
        , errBackupFileTooLarge             = "バックアップファイルが上限 (50 MiB) を超えています。"
        , errBackupMalformedJson            = "JSON バックアップファイルの形式が不正です。"
        , errBackupMissingVersion           = "バックアップ JSON に version フィールドがありません。"
        , errBackupUnsupportedVersionPrefix = "未対応のバックアップバージョン (version: "
        , errBackupUnsupportedVersionSuffix = ") です。現在は version 1 のみ対応しています。"
        , errBackupMissingDocuments         = "バックアップ JSON に documents 配列がありません。"
        , errBackupEmptyDocuments           = "バックアップ JSON に復元対象の文書が含まれていません。"
        , errBackupTooManyDocumentsPrefix   = "バックアップ内の文書件数が上限 ("
        , errBackupTooManyDocumentsSuffix   = " 件) を超えています。"
        , errEntryNotObject                 = "文書エントリが JSON オブジェクトではありません"
        , errEntryMissingFieldPrefix        = "必須フィールド不足: "
        , errEntryInvalidFieldPrefix        = "フィールド書式不正: "
        , cmdOpenBackupZipModal             = "バックアップ復元・ZIP 一括出力を開く"
        , cmdOpenBackupZipModalDesc         = "フォルダ階層 ZIP 一括出力および JSON / ZIP バックアップ復元インポートを開く"
        , errZipEncrypted                   = "暗号化（パスワード付き）ZIP アーカイブはインポートできません。"
        , errZipUnsupportedMethod           = "未対応の圧縮方式が含まれる ZIP アーカイブです（無圧縮・Deflate のみ対応）。"
        , errZipBomb                        = "安全上の理由により ZIP 読み込みを中断しました（異常な圧縮比または展開後サイズ上限超過）。"
        , errZipPathTraversal               = "不正なファイルパス（パストラバーサル・絶対パス・シンボリックリンク等）を含む ZIP は取り込めません。"
        , errZipMalformed                   = "ZIP アーカイブの構造が破損しているか未対応形式（ZIP64 等）です。"
        , errZipEmpty                       = "ZIP アーカイブ内に取り込み可能なファイルが含まれていません。"
        , errZipTooManyEntriesPrefix        = "ZIP 内のファイル数が上限 ("
        , errZipTooManyEntriesSuffix        = " 件) を超えています。"
        , errZipEntryUnsupportedType        = "未対応のファイル形式（.md / .txt のみ対応）"
        , errZipEntryTooLarge               = "1 文書の上限サイズ (5 MiB) を超えています"
        , errZipEntryCorrupt                = "ZIP エントリが破損しています（CRC 不一致または展開エラー）"
        , errZipEntryInvalidUtf8            = "UTF-8 テキストとして読み込めませんでした"
        , errZipEntryUnsupportedMethod      = "未対応の ZIP 圧縮方式です"
        , importFrontmatterLabel            = "通常 .md インポート時に YAML Frontmatter を復元"
        , importFrontmatterHint             = "オンにすると .md ファイル先頭の YAML Frontmatter（タイトル・フォルダ・タグ・ピン留め）をメタデータへ反映して本文から取り除きます。"
        , dropOverlayTitle                  = "ファイルをドロップしてインポート"
        , dropOverlayDesc                   = ".md / .txt は新規文書へ取り込み、.json / .zip はバックアップ復元プレビューを開きます"
        , errDropUnsupportedPrefix          = "未対応のファイル形式です（対応: .md / .txt / .json / .zip）: "
        , errDropUnsupportedFile            = "未対応のファイル形式です"
        , errDropMixedBackup                = "バックアップファイル (.json / .zip) は他のファイルと混ぜず 1 件ずつドロップしてください。"
        , multiImportProgressPrefix         = "ファイルをインポート中..."
        , noticeMultiImportCancelled        = "複数ファイルのインポートをキャンセルしました。"
        , noticeMultiImportQuotaStopped     = "サーバの保存上限（文書件数または容量クォータ）に達したため、残りのファイルインポートを中断しました。"
        , noticeMultiImportOfflineStopped   = "通信エラーが発生したため、残りのファイルインポートを中断しました。"
        , noticeMultiImportPartialSuffix    = " 件を取り込んで中断しました"
        , jsonBackupSectionTitle            = "JSON バックアップ出力（完全バックアップ選択肢）"
        , jsonBackupSectionDesc             = "全文書を復元可能な JSON 形式でダウンロードします。任意でゴミ箱内の文書やリビジョン履歴も同梱できます。"
        , jsonBackupIncludeTrashedLabel     = "ゴミ箱の文書も含める"
        , jsonBackupIncludeRevisionsLabel   = "リビジョン履歴も含める（オンライン専用・各文書最大 200 版）"
        , jsonBackupRevisionsOfflineHint    = "オフライン中はキャッシュ済み本文のみ出力できます（リビジョン履歴はオンライン時のみ選択可能）。"
        , actionStartJsonBackup             = "JSON バックアップをダウンロード"
        , previewTrashedBadgePrefix         = "ゴミ箱由来: "
        , previewRevisionsBadgePrefix       = "同梱履歴: "
        , previewRevisionsBadgeUnit         = " 版"
        }
    , diffUi = DiffUiMessages
        { actionOpenDiffBeforeSave      = "差分確認"
        , actionOpenDiffBeforeSaveTitle = "直近の保存内容と現在の未保存ドラフトの差分を確認する"
        , saveDiffModalTitle            = "保存前の変更差分"
        , saveDiffModalLead             = "直近の保存版と現在の未保存ドラフトの差分を確認し、そのまま保存できます。"
        , saveDiffOfflineLead           = "オフライン中です。ローカルキャッシュ版との差分を確認し、未同期保存キューへ保存できます。"
        , saveDiffNoChanges             = "直近の保存内容から変更はありません。"
        , saveDiffBodyUnchanged         = "本文に変更はありません（メタデータのみ変更されています）。"
        , saveDiffMetaHeading           = "メタデータの変更"
        , saveDiffMetaTitle             = "タイトル"
        , saveDiffMetaFormat            = "形式"
        , saveDiffMetaFolder            = "フォルダ"
        , saveDiffMetaTags              = "タグ"
        , saveDiffMetaRootFolder        = "（ルート）"
        , saveDiffMetaNoTags            = "（なし）"
        , actionSaveFromDiff            = "この内容で保存"
        , actionSaveFromDiffOffline     = "この内容でオフライン保存"
        , diffModeGroupAria             = "差分表示レイアウト切替"
        , diffModeUnifiedLabel          = "統合 (Unified)"
        , diffModeSideBySideLabel       = "並べて比較"
        , diffModeSbsDisabledTitle      = "狭幅画面 (< 900px) またはコンパクト表示では統合 (Unified) 表示に自動切替されます"
        , diffModeFallbackNote          = "狭幅・コンパクト表示のため統合表示へ自動切替中"
        , diffContextLabel              = "前後行数"
        , diffContextOptZero            = "変更のみ (0行)"
        , diffContextOptThree           = "前後 3 行 (標準)"
        , diffContextOptFive            = "前後 5 行"
        , diffContextOptTen             = "前後 10 行"
        , diffContextOptTwenty          = "前後 20 行"
        , diffContextOptFifty           = "前後 50 行"
        , diffContextOptFull            = "全文表示"
        , diffStatsLinesUnit            = "行"
        , diffSbsOldHeader              = "変更前"
        , diffSbsNewHeader              = "変更後"
        , cmdOpenDiffBeforeSave         = "保存前の差分を確認"
        , cmdOpenDiffBeforeSaveDesc     = "直近の保存内容と現在の未保存ドラフトの差分を確認しそのまま保存する"
        , saveDiffNoteLabel             = "リビジョンメモ（任意）"
        , saveDiffNotePlaceholder       = "この保存の変更点メモ（例: 第2章の会話を加筆）"
        , saveDiffLabelLabel            = "スナップショット名（任意）"
        , saveDiffLabelPlaceholder      = "例: 初稿完了 / v1.0"
        , saveDiffMetaOnlyNoRevHint     = "フォルダ・タグのみの変更では新しいリビジョンが作成されないため、メモ・スナップショット名は付与されません。"
        , historySearchPlaceholder      = "タイトル・メモ・ラベルで検索..."
        , historySearchAria             = "リビジョン履歴をキーワード検索"
        , historySearchSubmit           = "検索"
        , historySearchClear            = "クリア"
        , historyNamedOnlyLabel         = "名前付きのみ"
        , historyFilteredEmpty          = "条件に一致するリビジョンがありません。"
        , historyTabDraftDiff           = "編集中と比較"
        , historyDraftDiffTargetLabel   = "編集中"
        , historyDraftDiffHeading       = "選択リビジョン → 現在の編集内容"
        , historyDraftDiffUnchanged     = "選択リビジョンと現在の編集内容は同じです。"
        , historyDraftDiffBodyUnchanged = "本文は選択リビジョンと同じです（タイトルまたは形式のみ異なります）。"
        , historyDraftDiffRefresh       = "最新の下書きで再計算"
        , historyEditMetaAction         = "メモ・ラベル編集"
        , historyEditMetaSave           = "メモ・ラベルを保存"
        , historyEditMetaSaving         = "保存中..."
        , historyNoteLabel              = "メモ"
        , historySnapshotLabel          = "スナップショット名"
        , historyActionFork             = "別文書として複製"
        , historyActionForking          = "複製中..."
        , historyActionCopyBody         = "本文コピー"
        , historyActionExportBody       = "ダウンロード"
        , historyForkTitleSuffixPrefix  = " (r"
        , historyForkTitleSuffixSuffix  = " から複製)"
        , historyForkDefaultNoteSuffix  = " から複製"
        , noticeRevisionMetaSaved       = "リビジョンのメモ・スナップショット名を保存しました。"
        , noticeRevisionForked          = "選択リビジョンから新しい文書を作成しました。"
        , noticeRevisionBodyCopied      = "選択リビジョンの本文をクリップボードにコピーしました。"
        , valRevisionNoteEmpty          = "リビジョンメモが空です"
        , valRevisionNoteTooLong        = "リビジョンメモの文字数上限超過"
        , valRevisionNoteControlChar    = "リビジョンメモに改行や制御文字は使用できません"
        , valSnapshotLabelEmpty         = "スナップショット名が空です"
        , valSnapshotLabelTooLong       = "スナップショット名の文字数上限超過"
        , valSnapshotLabelControlChar   = "スナップショット名に改行や制御文字は使用できません"
        , actionOpenDraftCenter         = "下書き"
        , actionOpenDraftCenterAria     = "ドラフトセンター（未保存ドラフト・未同期キュー・競合一覧）を開く"
        , cmdOpenDraftCenter            = "ドラフトセンターを開く"
        , cmdOpenDraftCenterDesc        = "全フォルダ横断で未保存ドラフト・未同期キュー・競合を一望・同期・破棄します"
        , draftCenterTitle              = "ドラフトセンター"
        , draftCenterLead               = "すべてのフォルダ・ページを横断して、未保存ローカルドラフト・孤立ドラフト・未同期保存キュー・同期競合を確認・同期・破棄できます。"
        , draftCenterEmpty              = "未保存ドラフト・未同期キュー・同期競合はありません。すべての文書が同期済みです。"
        , draftCenterStatDrafts         = "未保存ドラフト"
        , draftCenterStatOrphans        = "孤立ドラフト"
        , draftCenterStatPending        = "未同期キュー"
        , draftCenterStatConflicts      = "同期競合"
        , draftCenterSecDrafts          = "未保存ローカルドラフト"
        , draftCenterSecOrphans         = "孤立ドラフト（サーバ上から削除済み）"
        , draftCenterSecPending         = "未同期保存キュー（オフライン保存済み）"
        , draftCenterSecConflicts       = "同期競合（解決が必要）"
        , draftCenterCurrentBadge       = "編集中"
        , draftCenterLocalCreateBadge   = "ローカル新規"
        , draftCenterActionOpen         = "開く"
        , draftCenterActionDiscard      = "破棄"
        , draftCenterActionSyncAll      = "今すぐ一括同期"
        , draftCenterActionDiscardAll   = "未保存ドラフトをすべて破棄"
        , draftCenterConfirmDiscardAll  = "本当に全件破棄する"
        , noticeDraftsAllDiscarded      = "未保存ローカルドラフトをすべて破棄しました。"
        , noticeDraftDiscardedOne       = "未保存ローカルドラフトを破棄しました。"
        , mergeTabResolveLabel          = "競合の解決"
        , mergeTabPreviewLabel          = "結果プレビュー"
        , mergeCompareOursTheirsLabel   = "ローカル vs サーバ"
        , mergeCompareFromBaseLabel     = "Base からの差分対比"
        , mergeCompareBaseToOursLabel   = "Base → ローカルの変更"
        , mergeCompareBaseToTheirsLabel = "Base → サーバの変更"
        , mergePreviewVsServerLabel     = "サーバ最新版との差分"
        , mergePreviewVsBaseLabel       = "共通祖先 (Base) との差分"
        , mergePreviewUnresolvedWarn    = "未解決の競合ブロックが残っています（プレビューでは競合マーカーを仮表示しています）。"
        , mergePreviewNoDiff            = "比較基準とマージ結果の本文は一致しています。"
        , mergeActionPrevConflict       = "前の競合"
        , mergeActionNextConflictStep   = "次の競合"
        , mergeKeyboardGuide            = "キーボード: N/P（または Alt+↓/↑）移動 · 1:ローカル 2:サーバ 3:両方(自→サ) 4:両方(サ→自) 5:Base · E:手動編集"
        , mergeCustomInsertOurs         = "ローカルを貼付"
        , mergeCustomInsertTheirs       = "サーバを貼付"
        , mergeCustomInsertBoth         = "両方を貼付"
        , mergeCustomInsertBase         = "Base を貼付"
        , mergeActionSaveAsNew          = "別文書として保存"
        , mergeActionSavingAsNew        = "別文書を保存中..."
        , mergeSaveAsNewTitleSuffix     = " (マージ保存)"
        , mergeSaveAsNewNoteSuffix      = " との 3-way マージ結果を別文書として保存"
        , noticeMergeSavedAsNew         = "3-way マージ結果を新しい文書として保存しました。"
        , displayIdleAutoSaveLabel      = "アイドル自動保存"
        , displayIdleAutoSaveHint       = "既定はオフ（明示的保存のみ）。有効にすると入力停止から指定時間後に未保存変更がある場合のみ自動保存します。"
        , displayIdleAutoSaveOff        = "オフ"
        , displayIdleAutoSave30s        = "30秒"
        , displayIdleAutoSave60s        = "60秒"
        , displayIdleAutoSave120s       = "2分"
        , idleAutoSaveRevisionNote      = "アイドル自動保存"
        }
    , prefsSyncUi = PrefsSyncUiMessages
        { syncSectionTitle                    = "設定・カーソル位置のマルチ端末同期"
        , syncSectionDesc                     = "拡張機能設定・カスタムショートカット・キーボードマクロ・文書別カーソル位置・共通表示設定を同一アカウントの別端末と自動同期します。"
        , syncStatusLabel                     = "同期状態"
        , syncStatusIdle                      = "未同期"
        , syncStatusSyncing                   = "同期中..."
        , syncStatusSynced                    = "同期済み"
        , syncStatusPending                   = "未送信あり"
        , syncStatusError                     = "同期エラー"
        , syncVersionPrefix                   = "v"
        , syncActionNow                       = "今すぐ同期"
        , syncActionSyncing                   = "同期中..."
        , syncDisplayToggleLabel              = "表示設定を同期"
        , syncDisplayAccountLabel             = "この端末で共通表示設定を同期"
        , syncDisplayOn                       = "同期する"
        , syncDisplayOff                      = "この端末のみ"
        , syncDisplayHint                     = "テーマ・文字サイズ・言語・書体・行間・本文幅・行番号・折り返し・タイプライター・不可視文字・スクロール同期・縦書き設定を端末間で同期します。レイアウト密度・操作バー配置・サイドバー開閉・分割比率は常にこの端末固有として保持されます。"
        , syncDisplayLocalOnlyNote            = "現在この端末では表示設定を同期せず独立保持しています（拡張・ショートカット・マクロ・カーソル位置の同期は継続されます）。"
        , syncOfflineHint                     = "オフライン中です。設定変更はローカルに保存され、オンライン復帰時に自動同期されます。"
        , syncOfflineTag                      = "オフライン"
        , actionExportMacrosJson              = "JSON エクスポート"
        , actionImportMacrosJson              = "JSON インポート"
        , actionExportShortcutsJson           = "JSON エクスポート"
        , actionImportShortcutsJson           = "JSON インポート"
        , transferBarAriaMacros               = "マクロ定義の JSON エクスポート・インポート"
        , transferBarAriaShortcuts            = "ショートカット定義の JSON エクスポート・インポート"
        , noticeMacrosExported                = "マクロ定義を JSON ファイルへエクスポートしました。"
        , noticeMacrosImportedPrefix          = "マクロを "
        , noticeMacrosImportedSuffix          = " 件インポートしました。"
        , noticeMacrosSkippedPrefix           = "（除外: "
        , noticeMacrosSkippedSlotsUnit        = " スロット"
        , noticeMacrosSkippedStepsUnit        = " ステップ"
        , noticeMacrosSkippedSuffix           = "）"
        , noticeShortcutsExported             = "ショートカット定義を JSON ファイルへエクスポートしました。"
        , noticeShortcutsImportedPrefix       = "カスタムショートカットを "
        , noticeShortcutsImportedSuffix       = " 件インポートしました。"
        , noticeShortcutsImportedDefault      = "既定のショートカット設定（カスタム 0 件）をインポートしました。"
        , noticeShortcutsSkippedPrefix        = "（対象外・競合のため "
        , noticeShortcutsSkippedSuffix        = " 件を除外）"
        , errTransferFileTooLarge             = "定義ファイルが上限 (256 KiB) を超えています。"
        , errTransferInvalidJson              = "JSON ファイルの形式が不正です。"
        , errTransferWrongKindMacros          = "マクロ定義ファイルではありません（種別が一致しません）。"
        , errTransferWrongKindShortcuts       = "ショートカット定義ファイルではありません（種別が一致しません）。"
        , errTransferUnsupportedVersionPrefix = "未対応の定義バージョン (version: "
        , errTransferUnsupportedVersionSuffix = ") です。現在は version 1 のみ対応しています。"
        , errTransferEmptyMacros              = "取り込める有効なマクロスロットが含まれていません。"
        , errTransferEmptyShortcuts           = "現在の環境で有効なショートカット定義が含まれていません。"
        , errTransferInvalidPayload           = "定義ファイルの必須項目または上限値が不正です。"
        }
    , templateUi                     = TemplateUiMessages
        { actionOpenTemplateModal        = "テンプレート"
        , actionOpenTemplateModalAria    = "テンプレートから新規作成・管理"
        , cmdOpenTemplateModal           = "テンプレートから新規作成・管理"
        , cmdOpenTemplateModalDesc       = "登録済みテンプレートを使って新規文書を作成・編集します"
        , cmdCreateFromTemplatePrefix    = "テンプレート作成: "
        , modalTitle                     = "文書テンプレート"
        , modalLead                      = "登録済みテンプレートから変数展開つきで新規文書を作成できます。"
        , offlineReadOnlyHint            = "オフライン中はキャッシュ済みテンプレートからの新規作成のみ利用できます（登録・編集・削除はオンライン復帰後）。"
        , loadingLabel                   = "テンプレートを読み込み中..."
        , emptyListHint                  = "登録済みテンプレートはまだありません。下のフォームまたは現在開いている文書から登録できます。"
        , countPrefix                    = "登録数: "
        , createTitleLabel               = "新規文書のタイトル（任意 / {{title}} へ展開）"
        , createTitlePlaceholder         = "未入力時はテンプレートの既定タイトルを使用"
        , variableHint                   = "対応変数: {{date}} / {{datetime}} / {{time}} / {{year}} / {{month}} / {{day}} / {{title}}"
        , previewHeading                 = "展開プレビュー"
        , previewTitlePrefix             = "タイトル: "
        , actionTogglePreview            = "プレビュー"
        , actionCreateDoc                = "この雛形で作成"
        , actionEditTemplate             = "編集"
        , actionDeleteTemplate           = "削除"
        , actionConfirmDeleteTemplate    = "削除確定"
        , badgeNoFolder                  = "現在フォルダ / ルート"
        , formHeadingCreate              = "新しいテンプレートを登録"
        , formHeadingEdit                = "テンプレートを編集"
        , actionFillFromCurrentDoc       = "現在の文書を取り込む"
        , labelName                      = "テンプレート名（必須）"
        , placeholderName                = "例: 日報、議事録、小説第1話"
        , labelTitlePattern              = "タイトル雛形（任意）"
        , placeholderTitlePattern        = "例: {{date}} 日報 - {{title}}"
        , labelFormat                    = "記法フォーマット"
        , labelFolder                    = "既定フォルダ（任意・未指定時は現在フォルダ）"
        , placeholderFolder              = "例: work/daily"
        , labelTags                      = "既定タグ（任意・カンマ区切り）"
        , placeholderTags                = "例: 日報, 仕事"
        , labelBodyPattern               = "本文雛形"
        , placeholderBodyPattern         = "# {{title}}\n\n日時: {{datetime}}\n"
        , actionSaveCreate               = "テンプレートを登録"
        , actionSaveUpdate               = "変更を保存"
        , actionSavingTemplate           = "保存中..."
        , actionCancelEdit               = "編集をやめる"
        , noticeTemplateCreated          = "テンプレートを登録しました。"
        , noticeTemplateUpdated          = "テンプレートを更新しました。"
        , noticeTemplateDeleted          = "テンプレートを削除しました。"
        , noticeDocCreatedFromTemplate   = "テンプレートから新規文書を作成しました。"
        , noticeDocCreatedOfflineTpl     = "オフラインでテンプレートから新規文書を作成しました（オンライン復帰時に自動同期されます）。"
        , noticeFilledFromCurrentDoc     = "現在の文書内容をフォームへ取り込みました。"
        , errTemplateRequiresOnline      = "テンプレートの登録・編集・削除はオンライン時のみ実行できます。"
        , errTemplateNotFoundLocal       = "選択されたテンプレートが見つかりません。"
        , valEmptyTemplateName           = "テンプレート名を入力してください"
        , valTemplateNameTooLong         = "テンプレート名が文字数上限を超えています"
        , valTemplateNameControlChar     = "テンプレート名に改行や制御文字は使用できません"
        , valTemplateTitleTooLong        = "タイトル雛形が文字数上限を超えています"
        , valTemplateTitleControlChar    = "タイトル雛形に改行や制御文字は使用できません"
        , valTemplateBodyTooLarge        = "テンプレート本文がサイズ上限 (64 KiB) を超えています。"
        , valTemplateIdInvalid           = "テンプレート ID の形式が不正です"
        }
    , accountStorageUi               = AccountStorageUiMessages
        { storageSectionTitle          = "ストレージ使用量・クォータ"
        , storageLoading               = "使用量を読み込み中..."
        , storageRefreshAction         = "再読込"
        , storageDocsLabel             = "文書数"
        , storageBytesLabel            = "サーバ保存容量"
        , storageRevisionsLimitLabel   = "1 文書あたりの履歴上限"
        , storageQuotaWarning80        = "使用量が上限の 80% を超えています。不要な文書の削除やゴミ箱の整理をおすすめします。"
        , storageQuotaDanger95         = "使用量が上限の 95% 以上に達しています。新規作成・保存ができなくなる前に容量を空けてください。"
        , localCacheTitle              = "ブラウザローカルキャッシュ (IndexedDB)"
        , localCacheLoading            = "ローカルキャッシュを集計中..."
        , localCacheSafeNote           = "※ 手動クリアで消去されるのはオフライン閲覧用の文書キャッシュのみです。未保存ドラフト・未同期キュー・競合退避は保護されます。"
        , localCacheClearAction        = "ローカルキャッシュをクリア"
        , localCacheClearing           = "キャッシュをクリア中..."
        , localCacheClearConfirm       = "キャッシュ消去を確定"
        , localCacheOfflineHint        = "※ オフライン中のため、オフライン閲覧用キャッシュの手動クリアはオンライン復帰後に実行してください。"
        , noticeLocalCacheCleared      = "ブラウザのローカル文書キャッシュをクリアしました（未保存ドラフト・未同期キューは保護されています）。"
        , trashRetentionSectionTitle   = "ゴミ箱の自動期限削除"
        , trashRetentionDesc           = "ゴミ箱へ移動してから指定日数が経過した文書を自動的に完全削除します（ゴミ箱閲覧時・新規作成時・定期メンテ時に反映）。"
        , trashRetentionGroupAria      = "ゴミ箱自動削除の保持期間"
        , trashRetentionOff            = "無効"
        , trashRetention7Days          = "7日"
        , trashRetention30Days         = "30日"
        , trashRetention90Days         = "90日"
        , trashRetentionWarning        = "※ 有効化して保存すると、すでに保持期限を過ぎているゴミ箱内の文書は即座に完全削除されます。"
        , trashRetentionSaveAction     = "保持期間を保存"
        , trashRetentionSaving         = "保存中..."
        , noticeTrashRetentionSavedOff = "ゴミ箱の自動期限削除を無効にしました。"
        , trashExpiryBadgeToday        = "本日中に期限切れ"
        , valTrashRetentionOutOfRange   = "ゴミ箱の保持日数は 1〜3650 日の範囲で指定してください"
        , accountOfflineBanner          = "オフラインモードで閲覧中です。プロフィール・表示設定の同期切替・ローカルキャッシュ状況を確認できます（アカウント変更・セッション管理・退会はオンライン復帰後に実行してください）。"
        , accountCreatedAtLabel         = "登録日時: "
        , storageOfflineHint            = "オフライン中のためサーバ側のストレージ使用量は取得できません。オンライン復帰後に「再読込」を押してください。"
        , sessionsOfflineHint           = "オフライン中のためログイン中端末一覧を取得・操作できません。"
        , sessionsLoading               = "ログイン中の端末を読み込み中..."
        , sessionsRefreshAction         = "再読込"
        , sessionsEmpty                 = "有効なセッションが見つかりませんでした。"
        , sessionCurrentBadge           = "現在の端末"
        , sessionUnknownDevice          = "不明なブラウザ / 端末"
        , sessionCreatedLabel           = "ログイン: "
        , sessionLastAccessLabel        = "最終アクセス: "
        , sessionExpiresLabel           = "有効期限: "
        , sessionIpCreatedLabel         = "作成元 IP: "
        , sessionIpLastSeenLabel        = "最終 IP: "
        , sessionRevokeOneAction        = "サインアウト"
        , sessionRevokingOne            = "サインアウト中..."
        , sessionRevokeOthersAction     = "現在の端末以外をすべてサインアウト"
        , sessionRevokeOthersConfirm    = "他端末の一括サインアウトを確定"
        , sessionRevokingOthers         = "他端末をサインアウト中..."
        , noticeSessionRevoked          = "選択した端末をサインアウトしました。"
        , noticeOtherSessionsRevokedNone = "現在の端末以外にログイン中のセッションはありませんでした。"
        , deleteAccountSectionTitle     = "アカウントの削除（退会）"
        , deleteAccountWarning          = "アカウントを削除すると、すべての文書・ゴミ箱・リビジョン履歴・テンプレート・同期設定・ログインセッションが完全に削除され、元に戻せません。必要な文書は事前にバックアップをエクスポートしてください。"
        , deleteAccountPasswordLabel    = "現在のパスワード（本人確認）"
        , deleteAccountRequestAction    = "アカウントを削除する..."
        , deleteAccountConfirmPrompt    = "本当にこのアカウントとすべてのデータを完全に削除しますか？この操作は取り消せません。"
        , deleteAccountConfirmAction    = "アカウントを完全に削除"
        , deleteAccountDeleting         = "アカウントを削除中..."
        , noticeAccountDeleted          = "アカウントとすべてのデータを完全に削除しました。"
        , valSessionIdInvalid           = "セッション ID の形式が不正です"
        }
    , shareUi = ShareUiMessages
        { actionOpenShareModal          = "公開共有リンク"
        , cmdOpenShareModalDesc         = "現在の文書の読み取り専用公開リンク・有効期限・パスコードを管理する"
        , modalTitle                    = "公開共有リンク管理"
        , modalLead                     = "ランダムな高エントロピー URL で、この文書をアカウント不要の読み取り専用ページとして共有できます。フォルダ・タグ・リビジョン履歴・他文書は一切公開されません。"
        , loadingStatus                 = "共有状態を読み込み中..."
        , statusInactive                = "非公開"
        , statusActive                  = "公開中（読み取り専用）"
        , statusExpired                 = "有効期限切れ（現在アクセス不可）"
        , statusPasscodeBadge           = "パスコード保護あり"
        , statusNoPasscodeBadge         = "パスコードなし"
        , urlLabel                      = "公開閲覧 URL"
        , actionCopyUrl                 = "URL をコピー"
        , actionCopiedUrl               = "コピー済み"
        , actionOpenInNewTab            = "新しいタブで開く"
        , expiryLabel                   = "有効期限"
        , expiryGroupAria               = "公開共有リンクの有効期限"
        , expiryKeep                    = "現在の期限を維持"
        , expiryNever                   = "無期限"
        , expiry24h                     = "24時間"
        , expiry7d                      = "7日間"
        , expiry30d                     = "30日間"
        , currentExpiresLabel           = "現在の有効期限: "
        , currentExpiresNever           = "無期限"
        , passcodeLabel                 = "パスコード（任意・4文字以上）"
        , passcodePlaceholderNew        = "未入力のままにするとパスコードなしで共有"
        , passcodePlaceholderReplace    = "変更する場合のみ新しいパスコードを入力"
        , passcodeHint                  = "パスコードは Argon2id でハッシュ化されサーバに保存されます（総当たり対策レート制限付き）。"
        , clearPasscodeLabel            = "設定中のパスコード保護を解除する"
        , actionCreateShare             = "公開リンクを作成"
        , actionUpdateShare             = "共有設定を保存"
        , actionSavingShare             = "保存中..."
        , actionRotateLink              = "リンクを再発行"
        , actionRotateLinkConfirm       = "再発行を確定（旧リンク失効）"
        , rotateConfirmPrompt           = "新しいランダム URL を発行すると、現在の公開リンクは即座に無効になります。続行しますか？"
        , actionStopSharing             = "公開を停止"
        , actionStopSharingConfirm      = "公開停止を確定"
        , stopConfirmPrompt             = "公開を停止すると、この共有リンクからは閲覧できなくなります。続行しますか？"
        , noticeShareCreated            = "読み取り専用の公開共有リンクを作成しました。"
        , noticeShareUpdated            = "公開共有リンクの設定を更新しました。"
        , noticeShareRotated            = "公開共有リンクを再発行し、旧リンクを無効化しました。"
        , noticeShareStopped            = "文書の公開共有を停止しました。"
        , noticeShareUrlCopied          = "公開共有 URL をクリップボードにコピーしました。"
        , errShareRequiresOnline        = "公開共有リンクの管理はオンラインかつ保存済みの文書でのみ利用できます。"
        , errShareTrashedDocument       = "ゴミ箱内の文書は公開共有できません。先に復元してください。"
        , errShareCopyFailed            = "クリップボードへのコピーに失敗しました。URL 欄から手動でコピーしてください。"
        , publicReadOnlyBadge           = "読み取り専用共有"
        , publicActionOpenApp           = "TamaTsuzura を開く"
        , publicActionToggleWriting     = "縦書き"
        , publicActionToggleWritingH    = "横書き"
        , publicActionToggleWritingAria = "公開閲覧の横書き・縦書きを切り替え"
        , publicLoadingMessage          = "共有文書を読み込み中..."
        , publicNotFoundTitle           = "共有文書が見つかりません"
        , publicNotFoundMessage         = "この公開リンクは無効、停止済み、または有効期限が切れています。"
        , publicLoadErrorTitle          = "共有文書を読み込めませんでした"
        , publicActionRetry             = "再試行"
        , publicPasscodeTitle           = "パスコード保護された共有文書"
        , publicPasscodeLead            = "この文書を閲覧するには共有元のパスコードを入力してください。"
        , publicPasscodeLabel           = "パスコード"
        , publicPasscodePlaceholder     = "パスコードを入力"
        , publicActionUnlock            = "文書を表示"
        , publicUnlocking               = "確認中..."
        , publicInvalidPasscode         = "パスコードが正しくありません。"
        , publicUpdatedLabel            = "最終更新: "
        , publicExpiresLabel            = "公開期限: "
        , valShareTokenInvalid          = "公開共有トークンの形式が不正です"
        , valSharePasscodeEmpty         = "パスコードを入力してください"
        , valSharePasscodeTooShort      = "パスコード文字数不足"
        , valSharePasscodeTooLong       = "パスコード長上限超過"
        , valSharePasscodeNullChar      = "パスコードに NUL 文字は使用できません"
        , valShareExpiryInPast          = "有効期限は現在より後の日時を指定してください"
        }
    }

-- | 文書フォーマットをユーザー向け表示文字列へ変換する。
formatDocumentFormat :: UiMessages -> DocumentFormat -> Text
formatDocumentFormat msgs FormatMarkdown  = msgs.formatMarkdownLabel
formatDocumentFormat msgs FormatPlainText = msgs.formatPlainTextLabel

-- | 拡張カテゴリをユーザー向け表示文字列へ変換する。
formatExtensionCategory :: UiMessages -> ExtensionCategory -> Text
formatExtensionCategory msgs CategoryFormatting    = msgs.extensionsCatFormatting
formatExtensionCategory msgs CategoryMarkdown      = msgs.extensionsCatMarkdown
formatExtensionCategory msgs CategoryTextTransform = msgs.extensionsCatTextTransform
formatExtensionCategory msgs CategoryLint          = msgs.editorToolsUi.extCatLint

-- | 拡張コマンド実行エラーをユーザー向けの表示文言へ整形する。
formatExtensionError :: UiMessages -> ExtensionError -> Text
formatExtensionError msgs err = case err of
    ExtensionUnsupportedFormat{} ->
        msgs.errExtensionUnsupportedFmt
    ExtensionCommandFailed detail
        | detail == "no_headings" ->
            msgs.errExtensionFailedPrefix <> " (" <> msgs.errExtensionTocNoHeadings <> ")"
        | otherwise ->
            msgs.errExtensionFailedPrefix <> " (" <> detail <> ")"
    ExtensionCommandNotFound{} ->
        msgs.errExtensionNotFound

-- | 同梱拡張の表示名を 'UiMessages' から解決する (未知の拡張は既定メタデータへフォールバック)。
localizeExtensionName :: UiMessages -> ExtensionMetadata -> Text
localizeExtensionName msgs meta = case meta.extensionId of
    ExtensionId "trim-trailing-spaces"          -> msgs.extTrimName
    ExtensionId "markdown-formatter"            -> msgs.extMdName
    ExtensionId "text-transform"                -> msgs.extTransformName
    ExtensionId "ruby-tools"                    -> msgs.extRubyName
    ExtensionId "japanese-manuscript-formatter"
        | isEnglishMessages msgs                -> "Japanese Manuscript Formatter"
    ExtensionId "markdown-table-tools"
        | isEnglishMessages msgs                -> "Markdown Table Tools"
    ExtensionId "markdown-structure-tools"
        | isEnglishMessages msgs                -> "Markdown Structure Tools"
    ExtensionId "japanese-prose-lint"
        | isEnglishMessages msgs                -> "Japanese Prose Lint"
    _                                           -> toText meta.name

-- | 同梱拡張の説明文を 'UiMessages' から解決する (未知の拡張は既定メタデータへフォールバック)。
localizeExtensionDescription :: UiMessages -> ExtensionMetadata -> Text
localizeExtensionDescription msgs meta = case meta.extensionId of
    ExtensionId "trim-trailing-spaces"          -> msgs.extTrimDesc
    ExtensionId "markdown-formatter"            -> msgs.extMdDesc
    ExtensionId "text-transform"                -> msgs.extTransformDesc
    ExtensionId "ruby-tools"                    -> msgs.extRubyDesc
    ExtensionId "japanese-manuscript-formatter"
        | isEnglishMessages msgs                -> "Adds/removes paragraph fullwidth indentation, normalizes ellipsis/dashes and !/? spacing, and unifies Japanese punctuation (selection-aware, code-safe)."
    ExtensionId "markdown-table-tools"
        | isEnglishMessages msgs                -> "Aligns GFM tables with East Asian character width support and converts between CSV/TSV and Markdown tables."
    ExtensionId "markdown-structure-tools"
        | isEnglishMessages msgs                -> "Shifts heading levels, converts inline links to reference links, strips Markdown syntax, and syncs YAML Frontmatter with document metadata."
    ExtensionId "japanese-prose-lint"
        | isEnglishMessages msgs                -> "Detects unmatched brackets, ra-nuki verb forms, repeated sentence endings, long sentences, spelling variants, and custom watchwords with inline underlines and Quick Fixes."
    _                                           -> meta.description

-- | 同梱拡張コマンドの表示ラベルを 'UiMessages' から解決する。
localizeCommandLabel :: UiMessages -> ExtensionId -> ExtensionCommandInfo -> Text
localizeCommandLabel msgs extId cmd = case (extId, cmd.commandId) of
    (ExtensionId "trim-trailing-spaces",          CommandId "trim")                      -> msgs.extTrimCmdTrimLabel
    (ExtensionId "trim-trailing-spaces",          CommandId "normalize-blank-lines")     -> msgs.extTrimCmdBlankLabel
    (ExtensionId "markdown-formatter",            CommandId "format-markdown")           -> msgs.extMdCmdFormatLabel
    (ExtensionId "markdown-formatter",            CommandId "insert-toc")                -> msgs.extMdCmdTocLabel
    (ExtensionId "text-transform",                CommandId "sort-lines")                -> msgs.extTransformCmdSortLabel
    (ExtensionId "text-transform",                CommandId "dedupe-lines")              -> msgs.extTransformCmdDedupeLabel
    (ExtensionId "text-transform",                CommandId "normalize-fullwidth-alnum") -> msgs.extTransformCmdAlnumLabel
    (ExtensionId "text-transform",                CommandId "prefix-suffix-lines")
        | isEnglishMessages msgs                                                         -> "Add prefix/suffix to lines"
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby")            -> msgs.extRubyCmdNormLabel
    (ExtensionId "ruby-tools",                    CommandId "strip-ruby")                -> msgs.extRubyCmdStripLabel
    (ExtensionId "japanese-manuscript-formatter", CommandId "add-paragraph-indent")
        | isEnglishMessages msgs                                                         -> "Add paragraph indent"
    (ExtensionId "japanese-manuscript-formatter", CommandId "remove-paragraph-indent")
        | isEnglishMessages msgs                                                         -> "Remove paragraph indent"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols")
        | isEnglishMessages msgs                                                         -> "Normalize ellipsis, dashes & !/? spacing"
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation")
        | isEnglishMessages msgs                                                         -> "Unify Japanese punctuation"
    (ExtensionId "markdown-table-tools",          CommandId "align-tables")
        | isEnglishMessages msgs                                                         -> "Align GFM tables"
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table")
        | isEnglishMessages msgs                                                         -> "CSV / TSV -> Markdown table"
    (ExtensionId "markdown-table-tools",          CommandId "table-to-csv-tsv")
        | isEnglishMessages msgs                                                         -> "Markdown table -> CSV / TSV"
    (ExtensionId "markdown-structure-tools",      CommandId "shift-headings")
        | isEnglishMessages msgs                                                         -> "Shift heading levels"
    (ExtensionId "markdown-structure-tools",      CommandId "inline-to-ref-links")
        | isEnglishMessages msgs                                                         -> "Convert to reference links"
    (ExtensionId "markdown-structure-tools",      CommandId "strip-markdown")
        | isEnglishMessages msgs                                                         -> "Strip Markdown syntax"
    (ExtensionId "markdown-structure-tools",      CommandId "sync-frontmatter-to-meta")
        | isEnglishMessages msgs                                                         -> "Frontmatter -> Document metadata"
    (ExtensionId "markdown-structure-tools",      CommandId "sync-meta-to-frontmatter")
        | isEnglishMessages msgs                                                         -> "Document metadata -> Frontmatter"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose")
        | isEnglishMessages msgs                                                         -> "Run Japanese prose lint"
    _                                                                                    -> toText cmd.label

-- | 同梱拡張コマンドの説明文を 'UiMessages' から解決する。
localizeCommandDescription :: UiMessages -> ExtensionId -> ExtensionCommandInfo -> Text
localizeCommandDescription msgs extId cmd = case (extId, cmd.commandId) of
    (ExtensionId "trim-trailing-spaces",          CommandId "trim")                      -> msgs.extTrimCmdTrimDesc
    (ExtensionId "trim-trailing-spaces",          CommandId "normalize-blank-lines")     -> msgs.extTrimCmdBlankDesc
    (ExtensionId "markdown-formatter",            CommandId "format-markdown")           -> msgs.extMdCmdFormatDesc
    (ExtensionId "markdown-formatter",            CommandId "insert-toc")                -> msgs.extMdCmdTocDesc
    (ExtensionId "text-transform",                CommandId "sort-lines")                -> msgs.extTransformCmdSortDesc
    (ExtensionId "text-transform",                CommandId "dedupe-lines")              -> msgs.extTransformCmdDedupeDesc
    (ExtensionId "text-transform",                CommandId "normalize-fullwidth-alnum") -> msgs.extTransformCmdAlnumDesc
    (ExtensionId "text-transform",                CommandId "prefix-suffix-lines")
        | isEnglishMessages msgs                                                         -> "Prepends and/or appends text to each line in the document or selection (prompts for parameters)."
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby")            -> msgs.extRubyCmdNormDesc
    (ExtensionId "ruby-tools",                    CommandId "strip-ruby")                -> msgs.extRubyCmdStripDesc
    (ExtensionId "japanese-manuscript-formatter", CommandId "add-paragraph-indent")
        | isEnglishMessages msgs                                                         -> "Prepends a fullwidth space to prose paragraphs while protecting dialogue, headings, and code blocks."
    (ExtensionId "japanese-manuscript-formatter", CommandId "remove-paragraph-indent")
        | isEnglishMessages msgs                                                         -> "Removes leading fullwidth spaces from paragraphs while protecting code blocks and Frontmatter."
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols")
        | isEnglishMessages msgs                                                         -> "Pairs ellipses and dashes evenly and inserts fullwidth space after ! and ?."
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation")
        | isEnglishMessages msgs                                                         -> "Unifies Japanese punctuation styles across prose while protecting code and URLs."
    (ExtensionId "markdown-table-tools",          CommandId "align-tables")
        | isEnglishMessages msgs                                                         -> "Aligns GFM Markdown table columns accounting for fullwidth/CJK character widths."
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table")
        | isEnglishMessages msgs                                                         -> "Converts CSV or TSV in the selection or document into an aligned GFM table."
    (ExtensionId "markdown-table-tools",          CommandId "table-to-csv-tsv")
        | isEnglishMessages msgs                                                         -> "Converts GFM tables in the selection or document into CSV or TSV."
    (ExtensionId "markdown-structure-tools",      CommandId "shift-headings")
        | isEnglishMessages msgs                                                         -> "Demotes or promotes all ATX headings by one level (clamped to H1-H6)."
    (ExtensionId "markdown-structure-tools",      CommandId "inline-to-ref-links")
        | isEnglishMessages msgs                                                         -> "Converts inline [text](url) links into numbered reference links and bottom definitions."
    (ExtensionId "markdown-structure-tools",      CommandId "strip-markdown")
        | isEnglishMessages msgs                                                         -> "Removes Markdown formatting (headings, emphasis, links, list markers) into plain text."
    (ExtensionId "markdown-structure-tools",      CommandId "sync-frontmatter-to-meta")
        | isEnglishMessages msgs                                                         -> "Applies leading YAML Frontmatter title / folder / tags to document metadata."
    (ExtensionId "markdown-structure-tools",      CommandId "sync-meta-to-frontmatter")
        | isEnglishMessages msgs                                                         -> "Inserts or updates leading YAML Frontmatter from document metadata while preserving custom keys."
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose")
        | isEnglishMessages msgs                                                         -> "Checks Japanese prose for unmatched brackets, ra-nuki verbs, repeated endings, long sentences, variants, and watchwords."
    _                                                                                    -> cmd.description

-- | 同梱拡張パラメータの表示ラベルを 'UiMessages' から解決する。
localizeParamLabel :: UiMessages -> ExtensionId -> CommandId -> ExtensionParamSpec -> Text
localizeParamLabel msgs extId cmdId spec = case (extId, cmdId, spec.paramKey) of
    (ExtensionId "trim-trailing-spaces",          CommandId "normalize-blank-lines",     "max_blank_lines")         -> msgs.extTrimParamMaxBlanks
    (ExtensionId "markdown-formatter",            CommandId "format-markdown",           "list_marker")             -> msgs.extMdParamMarker
    (ExtensionId "markdown-formatter",            CommandId "insert-toc",                "max_depth")               -> msgs.extMdParamMaxDepth
    (ExtensionId "text-transform",                CommandId "sort-lines",                "order")                   -> msgs.extTransformParamOrder
    (ExtensionId "text-transform",                CommandId "normalize-fullwidth-alnum", "protect_context")         -> msgs.editorToolsUi.extTransformParamProtectContext
    (ExtensionId "text-transform",                CommandId "prefix-suffix-lines",       "prefix")
        | isEnglishMessages msgs                                                                                    -> "Line prefix"
    (ExtensionId "text-transform",                CommandId "prefix-suffix-lines",       "suffix")
        | isEnglishMessages msgs                                                                                    -> "Line suffix"
    (ExtensionId "text-transform",                CommandId "prefix-suffix-lines",       "skip_blank")
        | isEnglishMessages msgs                                                                                    -> "Skip blank lines"
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "ruby_style")              -> msgs.extRubyParamStyle
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "bouten_mode")             -> msgs.extRubyParamBouten
    (ExtensionId "ruby-tools",                    CommandId "strip-ruby",                "strip_bouten")            -> msgs.extRubyParamStripBouten
    (ExtensionId "japanese-manuscript-formatter", CommandId "add-paragraph-indent",      "skip_dialogue")
        | isEnglishMessages msgs                                                                                    -> "Dialogue / bracket lines"
    (ExtensionId "japanese-manuscript-formatter", CommandId "remove-paragraph-indent",   "mode")
        | isEnglishMessages msgs                                                                                    -> "Removal scope"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "convert_ascii_ellipsis")
        | isEnglishMessages msgs                                                                                    -> "... / ・・・ conversion"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "dash_char")
        | isEnglishMessages msgs                                                                                    -> "Dash character"
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation",         "style")
        | isEnglishMessages msgs                                                                                    -> "Punctuation style"
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table",          "delimiter")
        | isEnglishMessages msgs                                                                                    -> "Input delimiter"
    (ExtensionId "markdown-table-tools",          CommandId "table-to-csv-tsv",          "delimiter")
        | isEnglishMessages msgs                                                                                    -> "Output format"
    (ExtensionId "markdown-structure-tools",      CommandId "shift-headings",            "direction")
        | isEnglishMessages msgs                                                                                    -> "Shift direction"
    (ExtensionId "markdown-structure-tools",      CommandId "inline-to-ref-links",       "include_images")
        | isEnglishMessages msgs                                                                                    -> "Image links"
    (ExtensionId "markdown-structure-tools",      CommandId "strip-markdown",            "keep_ruby")
        | isEnglishMessages msgs                                                                                    -> "Ruby & emphasis dots"
    (ExtensionId "markdown-structure-tools",      CommandId "sync-frontmatter-to-meta",  "remove_frontmatter")
        | isEnglishMessages msgs                                                                                    -> "Remove Frontmatter after applying"
    (ExtensionId "markdown-structure-tools",      CommandId "sync-meta-to-frontmatter",  "include_empty_fields")
        | isEnglishMessages msgs                                                                                    -> "Include empty folder / tags"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose",       "max_sentence_chars")
        | isEnglishMessages msgs                                                                                    -> "Long sentence threshold (chars)"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose",       "max_consecutive_endings")
        | isEnglishMessages msgs                                                                                    -> "Repeated sentence endings threshold"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose",       "check_ranuki")
        | isEnglishMessages msgs                                                                                    -> "Check ra-nuki verb forms"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose",       "check_variants")
        | isEnglishMessages msgs                                                                                    -> "Check spelling variants"
    (ExtensionId "japanese-prose-lint",           CommandId "lint-japanese-prose",       "custom_ng_words")
        | isEnglishMessages msgs                                                                                    -> "Custom watchwords (comma-separated)"
    _                                                                                                               -> spec.label

-- | 同梱拡張パラメータ選択肢の表示ラベルを 'UiMessages' から解決する。
localizeParamOptionLabel :: UiMessages -> ExtensionId -> CommandId -> Text -> ExtensionParamOption -> Text
localizeParamOptionLabel msgs extId cmdId pKey opt = case (extId, cmdId, pKey, opt.value) of
    (ExtensionId "trim-trailing-spaces",          CommandId "normalize-blank-lines",     "max_blank_lines", "1")                -> msgs.extTrimOptBlank1
    (ExtensionId "trim-trailing-spaces",          CommandId "normalize-blank-lines",     "max_blank_lines", "2")                -> msgs.extTrimOptBlank2
    (ExtensionId "markdown-formatter",            CommandId "format-markdown",           "list_marker",     "-")                -> msgs.extMdOptHyphen
    (ExtensionId "markdown-formatter",            CommandId "format-markdown",           "list_marker",     "*")                -> msgs.extMdOptAsterisk
    (ExtensionId "markdown-formatter",            CommandId "insert-toc",                "max_depth",       "2")                -> msgs.extMdOptDepth2
    (ExtensionId "markdown-formatter",            CommandId "insert-toc",                "max_depth",       "3")                -> msgs.extMdOptDepth3
    (ExtensionId "markdown-formatter",            CommandId "insert-toc",                "max_depth",       "4")                -> msgs.extMdOptDepth4
    (ExtensionId "text-transform",                CommandId "sort-lines",                "order",           "asc")              -> msgs.extTransformOptAsc
    (ExtensionId "text-transform",                CommandId "sort-lines",                "order",           "desc")             -> msgs.extTransformOptDesc
    (ExtensionId "text-transform",                CommandId "normalize-fullwidth-alnum", "protect_context", "code_url_indent")  -> msgs.editorToolsUi.extTransformOptProtectCodeUrl
    (ExtensionId "text-transform",                CommandId "normalize-fullwidth-alnum", "protect_context", "none")             -> msgs.editorToolsUi.extTransformOptProtectNone
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "ruby_style",      "aozora_auto")      -> msgs.extRubyOptAozoraAuto
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "ruby_style",      "aozora_explicit")  -> msgs.extRubyOptAozoraExplicit
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "ruby_style",      "half_pipe_aozora") -> msgs.extRubyOptHalfPipe
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "ruby_style",      "markdown_brace")   -> msgs.extRubyOptBrace
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "bouten_mode",     "keep_kakuyomu")    -> msgs.extRubyOptBoutenKeep
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "bouten_mode",     "ruby_dots")        -> msgs.extRubyOptBoutenDots
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "bouten_mode",     "aozora_note")      -> msgs.extRubyOptBoutenNote
    (ExtensionId "ruby-tools",                    CommandId "normalize-ruby",            "bouten_mode",     "strip")            -> msgs.extRubyOptBoutenStrip
    (ExtensionId "ruby-tools",                    CommandId "strip-ruby",                "strip_bouten",    "false")            -> msgs.extRubyOptKeepBouten
    (ExtensionId "ruby-tools",                    CommandId "strip-ruby",                "strip_bouten",    "true")             -> msgs.extRubyOptStripBouten
    (ExtensionId "japanese-manuscript-formatter", CommandId "add-paragraph-indent",      "skip_dialogue",   "true")
        | isEnglishMessages msgs                                                                                                -> "Skip dialogue (standard manuscript)"
    (ExtensionId "japanese-manuscript-formatter", CommandId "add-paragraph-indent",      "skip_dialogue",   "false")
        | isEnglishMessages msgs                                                                                                -> "Indent dialogue too"
    (ExtensionId "japanese-manuscript-formatter", CommandId "remove-paragraph-indent",   "mode",            "single")
        | isEnglishMessages msgs                                                                                                -> "Remove 1 leading space"
    (ExtensionId "japanese-manuscript-formatter", CommandId "remove-paragraph-indent",   "mode",            "all")
        | isEnglishMessages msgs                                                                                                -> "Remove all leading fullwidth spaces"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "convert_ascii_ellipsis", "true")
        | isEnglishMessages msgs                                                                                                -> "Convert to …… and pair evenly"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "convert_ascii_ellipsis", "false")
        | isEnglishMessages msgs                                                                                                -> "Pair … only"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "dash_char",       "horizontal_bar")
        | isEnglishMessages msgs                                                                                                -> "― (Horizontal bar)"
    (ExtensionId "japanese-manuscript-formatter", CommandId "normalize-novel-symbols",   "dash_char",       "em_dash")
        | isEnglishMessages msgs                                                                                                -> "— (Em dash)"
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation",         "style",           "touten_kuten")
        | isEnglishMessages msgs                                                                                                -> "「、」「。」 (Standard Japanese)"
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation",         "style",           "comma_period")
        | isEnglishMessages msgs                                                                                                -> "「，」「．」 (Academic / Technical)"
    (ExtensionId "japanese-manuscript-formatter", CommandId "unify-punctuation",         "style",           "comma_kuten")
        | isEnglishMessages msgs                                                                                                -> "「，」「。」 (Horizontal hybrid)"
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table",          "delimiter",       "auto")
        | isEnglishMessages msgs                                                                                                -> "Auto-detect (TSV if tabs present)"
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table",          "delimiter",       "csv")
        | isEnglishMessages msgs                                                                                                -> "CSV (comma-separated)"
    (ExtensionId "markdown-table-tools",          CommandId "csv-tsv-to-table",          "delimiter",       "tsv")
        | isEnglishMessages msgs                                                                                                -> "TSV (tab-separated)"
    (ExtensionId "markdown-table-tools",          CommandId "table-to-csv-tsv",          "delimiter",       "csv")
        | isEnglishMessages msgs                                                                                                -> "CSV (comma-separated)"
    (ExtensionId "markdown-table-tools",          CommandId "table-to-csv-tsv",          "delimiter",       "tsv")
        | isEnglishMessages msgs                                                                                                -> "TSV (tab-separated)"
    (ExtensionId "markdown-structure-tools",      CommandId "shift-headings",            "direction",       "demote")
        | isEnglishMessages msgs                                                                                                -> "Demote 1 level (# -> ##)"
    (ExtensionId "markdown-structure-tools",      CommandId "shift-headings",            "direction",       "promote")
        | isEnglishMessages msgs                                                                                                -> "Promote 1 level (## -> #)"
    (ExtensionId "markdown-structure-tools",      CommandId "inline-to-ref-links",       "include_images",  "false")
        | isEnglishMessages msgs                                                                                                -> "Regular links only"
    (ExtensionId "markdown-structure-tools",      CommandId "inline-to-ref-links",       "include_images",  "true")
        | isEnglishMessages msgs                                                                                                -> "Include ![alt](url) images"
    (ExtensionId "markdown-structure-tools",      CommandId "strip-markdown",            "keep_ruby",       "true")
        | isEnglishMessages msgs                                                                                                -> "Keep ruby & emphasis dots"
    (ExtensionId "markdown-structure-tools",      CommandId "strip-markdown",            "keep_ruby",       "false")
        | isEnglishMessages msgs                                                                                                -> "Strip ruby & emphasis dots too"
    _                                                                                                                           -> opt.label

-- | 同梱拡張テキストパラメータのプレースホルダを 'UiMessages' から解決する (M70 Phase 3)。
localizeParamPlaceholder :: UiMessages -> ExtensionId -> CommandId -> Text -> Maybe Text -> Maybe Text
localizeParamPlaceholder msgs extId cmdId pKey mDefault
    | not (isEnglishMessages msgs) = mDefault
    | otherwise = case (extId, cmdId, pKey) of
        (ExtensionId "text-transform",      CommandId "prefix-suffix-lines", "prefix")          -> Just "e.g. > "
        (ExtensionId "text-transform",      CommandId "prefix-suffix-lines", "suffix")          -> Just "e.g. ;"
        (ExtensionId "japanese-prose-lint", CommandId "lint-japanese-prose", "custom_ng_words") -> Just "e.g. very,extremely"
        _                                                                                       -> mDefault

-- | 拡張コマンドの実行完了サマリを解決する。
-- 拡張自身が非空の動的サマリ ('ExtensionResult.summary') を返した場合はそれを優先し、
-- 'Nothing' または空白のみの場合に限り 'UiMessages' の既定文言へフォールバックする。
localizeExtensionSummary :: UiMessages -> ExtensionId -> CommandId -> Map Text Text -> Maybe Text -> Text
localizeExtensionSummary msgs extId cmdId cmdParams mFallback =
    case mFallback of
        Just custom
            | not (Txt.null (Txt.strip custom)) -> Txt.strip custom
        _ -> case (extId, cmdId) of
            (ExtensionId "trim-trailing-spaces", CommandId "trim")                      -> msgs.extTrimCmdTrimSummary
            (ExtensionId "trim-trailing-spaces", CommandId "normalize-blank-lines")     -> msgs.extTrimCmdBlankSummary
            (ExtensionId "markdown-formatter",   CommandId "format-markdown")           -> msgs.extMdCmdFormatSummary
            (ExtensionId "markdown-formatter",   CommandId "insert-toc")                -> msgs.extMdCmdTocSummary
            (ExtensionId "text-transform",       CommandId "sort-lines") ->
                if Map.lookup "order" cmdParams == Just "desc"
                    then msgs.extTransformCmdSortDescSummary
                    else msgs.extTransformCmdSortAscSummary
            (ExtensionId "text-transform",       CommandId "dedupe-lines")              -> msgs.extTransformCmdDedupeSummary
            (ExtensionId "text-transform",       CommandId "normalize-fullwidth-alnum") -> msgs.extTransformCmdAlnumSummary
            (ExtensionId "ruby-tools",           CommandId "normalize-ruby")            -> msgs.extRubyCmdNormSummary
            (ExtensionId "ruby-tools",           CommandId "strip-ruby") ->
                if Map.lookup "strip_bouten" cmdParams == Just "true"
                    then msgs.extRubyCmdStripAllSummary
                    else msgs.extRubyCmdStripRubySummary
            _                                                                           -> msgs.noticeExtensionApplied

-- | ドメイン検証エラーをユーザー向けの表示文言へ整形する。
formatValidationError :: UiMessages -> ValidationError -> Text
formatValidationError msgs err = case err of
    TitleTooLong actual limit ->
        withLimit msgs.valTitleTooLong actual limit
    TitleContainsControlChar ->
        withDetail msgs.valTitleControlChar
    BodyTooLarge{} ->
        msgs.errPayloadTooLarge
    EmptyTag ->
        withDetail msgs.valEmptyTag
    TagTooLong actual limit ->
        withLimit msgs.valTagTooLong actual limit
    TagContainsControlChar{} ->
        withDetail msgs.valTagControlChar
    TooManyTags actual limit ->
        withLimit msgs.valTooManyTags actual limit
    EmptyFolderPath ->
        withDetail msgs.valEmptyFolder
    FolderPathTooLong actual limit ->
        withLimit msgs.valFolderTooLong actual limit
    FolderPathTooDeep actual limit ->
        withLimit msgs.valFolderTooDeep actual limit
    InvalidFolderPathSegment{} ->
        withDetail msgs.valFolderInvalidSegment
    SearchQueryTooLong actual limit ->
        withLimit msgs.valSearchTooLong actual limit
    SearchQueryContainsControlChar ->
        withDetail msgs.valSearchControlChar
    UsernameTooShort actual minLen ->
        withMinLimit msgs.valUsernameTooShort actual minLen
    UsernameTooLong actual maxLen ->
        withLimit msgs.valUsernameTooLong actual maxLen
    InvalidUsernameFormat{} ->
        withDetail msgs.valUsernameInvalidFormat
    DisplayNameTooLong actual maxLen ->
        withLimit msgs.valDisplayNameTooLong actual maxLen
    DisplayNameContainsControlChar ->
        withDetail msgs.valDisplayNameControlChar
    EmptyPassword ->
        withDetail msgs.valEmptyPassword
    PasswordTooShort actual minLen ->
        withMinLimit msgs.valPasswordTooShort actual minLen
    PasswordTooLong actual maxBytes ->
        withLimit msgs.valPasswordTooLong actual maxBytes
    PasswordContainsNullChar ->
        withDetail msgs.valPasswordNullChar
    EmptyBatchDocuments ->
        withDetail msgs.organizeUi.valBatchDocumentsEmpty
    TooManyBatchDocuments actual limit ->
        withLimit msgs.organizeUi.valBatchDocumentsTooMany actual limit
    EmptyBatchTags ->
        withDetail msgs.organizeUi.valBatchTagsEmpty
    FolderRenameSamePath{} ->
        withDetail msgs.organizeUi.valFolderRenameSame
    FolderRenameIntoDescendant{} ->
        withDetail msgs.organizeUi.valFolderRenameDescendant
    TagRenameSameName{} ->
        withDetail msgs.organizeUi.valTagRenameSame
    EmptyTemplateId ->
        withDetail msgs.templateUi.valTemplateIdInvalid
    TemplateIdTooLong{} ->
        withDetail msgs.templateUi.valTemplateIdInvalid
    InvalidTemplateIdChar{} ->
        withDetail msgs.templateUi.valTemplateIdInvalid
    EmptyTemplateName ->
        withDetail msgs.templateUi.valEmptyTemplateName
    TemplateNameTooLong actual limit ->
        withLimit msgs.templateUi.valTemplateNameTooLong actual limit
    TemplateNameContainsControlChar ->
        withDetail msgs.templateUi.valTemplateNameControlChar
    TemplateTitleTooLong actual limit ->
        withLimit msgs.templateUi.valTemplateTitleTooLong actual limit
    TemplateTitleContainsControlChar ->
        withDetail msgs.templateUi.valTemplateTitleControlChar
    TemplateBodyTooLarge{} ->
        msgs.templateUi.valTemplateBodyTooLarge
    TrashRetentionDaysOutOfRange{} ->
        msgs.accountStorageUi.valTrashRetentionOutOfRange
    EmptySessionId ->
        msgs.accountStorageUi.valSessionIdInvalid
    SessionIdTooLong{} ->
        msgs.accountStorageUi.valSessionIdInvalid
    InvalidSessionIdChar{} ->
        msgs.accountStorageUi.valSessionIdInvalid
    EmptyShareToken ->
        msgs.shareUi.valShareTokenInvalid
    ShareTokenTooShort{} ->
        msgs.shareUi.valShareTokenInvalid
    ShareTokenTooLong{} ->
        msgs.shareUi.valShareTokenInvalid
    InvalidShareTokenChar{} ->
        msgs.shareUi.valShareTokenInvalid
    EmptySharePasscode ->
        withDetail msgs.shareUi.valSharePasscodeEmpty
    SharePasscodeTooShort actual minLen ->
        withMinLimit msgs.shareUi.valSharePasscodeTooShort actual minLen
    SharePasscodeTooLong actual maxBytes ->
        withLimit msgs.shareUi.valSharePasscodeTooLong actual maxBytes
    SharePasscodeContainsNullChar ->
        withDetail msgs.shareUi.valSharePasscodeNullChar
    ShareExpiryInPast ->
        withDetail msgs.shareUi.valShareExpiryInPast
    EmptyRevisionNote ->
        withDetail msgs.diffUi.valRevisionNoteEmpty
    RevisionNoteTooLong actual limit ->
        withLimit msgs.diffUi.valRevisionNoteTooLong actual limit
    RevisionNoteContainsControlChar ->
        withDetail msgs.diffUi.valRevisionNoteControlChar
    EmptySnapshotLabel ->
        withDetail msgs.diffUi.valSnapshotLabelEmpty
    SnapshotLabelTooLong actual limit ->
        withLimit msgs.diffUi.valSnapshotLabelTooLong actual limit
    SnapshotLabelContainsControlChar ->
        withDetail msgs.diffUi.valSnapshotLabelControlChar
    _ ->
        withDetail (Txt.pack (show err))
  where
    withDetail :: Text -> Text
    withDetail detail = msgs.errValidationPrefix <> " (" <> detail <> ")"

    withLimit :: Text -> Int -> Int -> Text
    withLimit label actual limit =
        withDetail (label <> ": " <> Txt.pack (show actual) <> "/" <> Txt.pack (show limit))

    withMinLimit :: Text -> Int -> Int -> Text
    withMinLimit label actual minLen =
        withDetail (label <> ": " <> Txt.pack (show actual) <> "/" <> Txt.pack (show minLen))

-- | 'ApiClientError' をユーザー向けの分かりやすい表示文言へ整形する。
formatApiClientError :: UiMessages -> ApiClientError -> Text
formatApiClientError msgs (ClientValidationError vErr) =
    formatValidationError msgs vErr
formatApiClientError msgs (ClientNetworkError detail) =
    msgs.errNetworkPrefix <> " (" <> detail <> ")"
formatApiClientError msgs (ClientApiError _status apiErr) = case apiErr.code of
    ErrUnauthorized       -> msgs.errUnauthorizedMessage
    ErrForbidden          -> msgs.errForbiddenMessage
    ErrNotFound           -> msgs.errNotFoundMessage
    ErrConflict           -> msgs.errConflictMessage
    ErrPayloadTooLarge    -> msgs.errPayloadTooLarge
    ErrRateLimited        -> msgs.errRateLimitedMessage
    ErrValidation         -> msgs.errValidationPrefix <> " (" <> apiErr.message <> ")"
    ErrMethodNotAllowed   -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
    ErrInternalServer     -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
    ErrServiceUnavailable -> msgs.errServerPrefix <> " (" <> apiErr.message <> ")"
formatApiClientError msgs (ClientHttpError status detail)
    | Txt.null detail = msgs.errServerPrefix <> " (HTTP " <> Txt.pack (show status) <> ")"
    | otherwise       = msgs.errServerPrefix <> " (HTTP " <> Txt.pack (show status) <> ": " <> detail <> ")"
formatApiClientError msgs ClientDecodeError{} =
    msgs.errDecodeMessage
formatApiClientError msgs ClientAuthMismatch{} =
    msgs.errSessionSwitchedOtherTab

-- | ログイン API (@POST /api/auth/login@) のエラーをログイン画面向けの日本語文言へ整形する。
-- HTTP 401 を「セッション切れ」ではなく「ユーザー名またはパスワード不一致」として案内する。
formatLoginApiError :: UiMessages -> ApiClientError -> Text
formatLoginApiError msgs (ClientApiError status apiErr)
    | status == 401 || apiErr.code == ErrUnauthorized = msgs.errInvalidCredentials
    | status == 429 || apiErr.code == ErrRateLimited  = msgs.errRateLimitedMessage
formatLoginApiError msgs (ClientHttpError 401 _) =
    msgs.errInvalidCredentials
formatLoginApiError msgs (ClientHttpError 429 _) =
    msgs.errRateLimitedMessage
formatLoginApiError msgs err =
    formatApiClientError msgs err

-- | 新規ユーザー登録 API (@POST /api/auth/register@) のエラーを登録画面向けの日本語文言へ整形する。
-- HTTP 409 をユーザー名重複、HTTP 403 を登録不可・拒否として分かりやすく案内する。
formatRegisterApiError :: UiMessages -> ApiClientError -> Text
formatRegisterApiError msgs (ClientApiError status apiErr)
    | status == 409 || apiErr.code == ErrConflict  = msgs.errUsernameAlreadyExists
    | status == 403 || apiErr.code == ErrForbidden = msgs.errRegistrationDisabled
formatRegisterApiError msgs (ClientHttpError 409 _) =
    msgs.errUsernameAlreadyExists
formatRegisterApiError msgs (ClientHttpError 403 _) =
    msgs.errRegistrationDisabled
formatRegisterApiError msgs err =
    formatApiClientError msgs err

-- | 'FileImportError' をユーザー向けの表示文言へ整形する。
formatFileImportError :: UiMessages -> FileImportError -> Text
formatFileImportError msgs err = case err of
    ImportFileErrorWithName fn inner
        | Txt.null (Txt.strip fn) -> formatFileImportError msgs inner
        | otherwise               -> Txt.strip fn <> ": " <> formatFileImportError msgs inner
    ImportFileTooLarge{} ->
        msgs.errPayloadTooLarge
    ImportInvalidUtf8{} ->
        msgs.errImportInvalidUtf8
    ImportValidationFailed vErr ->
        formatValidationError msgs vErr
    ImportReadFailed detail ->
        msgs.errImportFailedPrefix <> " (" <> detail <> ")"

-- | 外部投稿サイト向け形式変換の互換警告種別をロケールに応じたユーザー向けメッセージへ整形する (M67 Phase 3 / M70 Phase 3)。
formatExportSiteWarning :: UiMessages -> ExportSiteWarningKind -> Text
formatExportSiteWarning msgs warn
    | isEnglishMessages msgs = case warn of
        WarnNarouRubyBaseTooLong cnt ->
            formatCountEn cnt "ruby base exceeds" "ruby bases exceed" <> " Shosetsuka ni Narou's 10-character limit."
        WarnNarouRubyReadingTooLong cnt ->
            formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " Shosetsuka ni Narou's 20-character limit."
        WarnNarouKakuyomuBoutenUnsupported cnt ->
            formatCountEn cnt "Kakuyomu emphasis-dot span" "Kakuyomu emphasis-dot spans" <> " (《《...》》) remain, which Narou does not support. Consider converting to per-character ruby dots or stripping them."
        WarnKakuyomuRubyBaseTooLong cnt ->
            formatCountEn cnt "ruby base exceeds" "ruby bases exceed" <> " Kakuyomu's 10-character guideline."
        WarnKakuyomuRubyReadingTooLong cnt ->
            formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " Kakuyomu's 20-character guideline."
        WarnAozoraRubyLongReading cnt ->
            formatCountEn cnt "ruby reading exceeds" "ruby readings exceed" <> " 20 characters (watch for typesetting issues)."
        WarnAozoraKakuyomuBoutenUnsupported cnt ->
            formatCountEn cnt "non-standard Kakuyomu emphasis-dot span" "non-standard Kakuyomu emphasis-dot spans" <> " (《《...》》) remain for Aozora Bunko format."
        WarnPlainNoBoutenMarkupRemains cnt ->
            formatCountEn cnt "emphasis-dot span" "emphasis-dot spans" <> " (《《...》》) remain."
        WarnLongBodyChars actual limit ->
            "Converted body has " <> formatCountEn actual "character" "characters" <> " (exceeds site episode guideline of " <> Txt.pack (show limit) <> ")."
    | otherwise = case warn of
        WarnNarouRubyBaseTooLong cnt ->
            "小説家になろうのルビ親文字上限（10文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
        WarnNarouRubyReadingTooLong cnt ->
            "小説家になろうのルビ読み上限（20文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
        WarnNarouKakuyomuBoutenUnsupported cnt ->
            "小説家になろう非対応のカクヨム傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。傍点変換を「1文字ルビ展開」または「除去」にすることを推奨します。"
        WarnKakuyomuRubyBaseTooLong cnt ->
            "カクヨムのルビ親文字目安上限（10文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
        WarnKakuyomuRubyReadingTooLong cnt ->
            "カクヨムのルビ読み目安上限（20文字）を超える箇所が " <> Txt.pack (show cnt) <> " 件あります。"
        WarnAozoraRubyLongReading cnt ->
            "ルビ読みが 20 文字を超える長い箇所が " <> Txt.pack (show cnt) <> " 件あります（組版崩れにご注意ください）。"
        WarnAozoraKakuyomuBoutenUnsupported cnt ->
            "青空文庫形式では非標準のカクヨム傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。"
        WarnPlainNoBoutenMarkupRemains cnt ->
            "傍点記法（《《…》》）が " <> Txt.pack (show cnt) <> " 件残っています。"
        WarnLongBodyChars actual limit ->
            "変換後の本文が " <> Txt.pack (show actual) <> " 文字あります（対象サイトの 1 話目安上限 " <> Txt.pack (show limit) <> " 文字を超過）。"

-- | 'BackupParseError' をユーザー向けの表示文言へ整形する。
formatBackupParseError :: BackupZipUiMessages -> BackupParseError -> Text
formatBackupParseError bUi err = case err of
    BackupFileTooLarge{} ->
        bUi.errBackupFileTooLarge
    BackupMalformedJson{} ->
        bUi.errBackupMalformedJson
    BackupMissingVersion ->
        bUi.errBackupMissingVersion
    BackupUnsupportedVersion ver ->
        bUi.errBackupUnsupportedVersionPrefix <> Txt.pack (show ver) <> bUi.errBackupUnsupportedVersionSuffix
    BackupMissingDocuments ->
        bUi.errBackupMissingDocuments
    BackupEmptyDocuments ->
        bUi.errBackupEmptyDocuments
    BackupTooManyDocuments _actual limit ->
        bUi.errBackupTooManyDocumentsPrefix <> Txt.pack (show limit) <> bUi.errBackupTooManyDocumentsSuffix
    BackupZipEncrypted ->
        bUi.errZipEncrypted
    BackupZipUnsupportedMethod{} ->
        bUi.errZipUnsupportedMethod
    BackupZipBomb{} ->
        bUi.errZipBomb
    BackupZipPathTraversal{} ->
        bUi.errZipPathTraversal
    BackupZipMalformed{} ->
        bUi.errZipMalformed
    BackupZipEmpty ->
        bUi.errZipEmpty
    BackupZipTooManyEntries _actual limit ->
        bUi.errZipTooManyEntriesPrefix <> Txt.pack (show limit) <> bUi.errZipTooManyEntriesSuffix

-- | 個別バックアップエントリの検証失敗診断を 1 行の日本語表示文言へ整形する。
formatBackupEntryIssue :: UiMessages -> BackupEntryIssue -> Text
formatBackupEntryIssue msgs issue =
    let bUi :: BackupZipUiMessages
        bUi = msgs.backupZipUi

        titleHint :: Text
        titleHint = case issue.rawTitle of
            Just raw | not (Txt.null (Txt.strip raw)) ->
                (if isEnglishMessages msgs then " " else "") <> formatQuoted msgs (Txt.take 32 (Txt.strip raw))
            _ -> ""

        detail :: Text
        detail = case issue.reason of
            BackupEntryNotObject ->
                bUi.errEntryNotObject
            BackupEntryMissingField fieldName ->
                bUi.errEntryMissingFieldPrefix <> fieldName
            BackupEntryInvalidField fieldName _ ->
                bUi.errEntryInvalidFieldPrefix <> fieldName
            BackupEntryValidationFailed vErr ->
                formatValidationError msgs vErr
            BackupEntryZipIssue code _ -> case code of
                "unsupported_file_type" -> bUi.errZipEntryUnsupportedType
                "entry_too_large"       -> bUi.errZipEntryTooLarge
                "invalid_utf8"          -> bUi.errZipEntryInvalidUtf8
                "unsupported_method"    -> bUi.errZipEntryUnsupportedMethod
                _                       -> bUi.errZipEntryCorrupt
    in  "#" <> Txt.pack (show issue.entryIndex) <> titleHint <> ": " <> detail

-- =============================================================================
-- M70 Phase 3: 多言語向け複数形・語順対応フォーマッタ
-- =============================================================================

-- | 英語向けの単数形／複数形カウント文字列を生成する (例: @1 document@, @3 documents@)。
formatCountEn :: Int -> Text -> Text -> Text
formatCountEn n singular plural =
    Txt.pack (show n) <> " " <> if n == 1 then singular else plural

-- | ロケールに応じた補足括弧を付与する（日本語: @（…）@ / 英語: @ (...)@）。
formatParen :: UiMessages -> Text -> Text
formatParen msgs inner
    | isEnglishMessages msgs = " (" <> inner <> ")"
    | otherwise              = "（" <> inner <> "）"

-- | ロケールに応じた引用符で囲む（日本語: @「…」@ / 英語: @"..."@）。
formatQuoted :: UiMessages -> Text -> Text
formatQuoted msgs inner
    | isEnglishMessages msgs = "\"" <> inner <> "\""
    | otherwise              = "「" <> inner <> "」"

-- | 文書一覧フィルタボタンの適用中件数付き aria-label を整形する。
formatFilterActiveAria :: UiMessages -> Text -> Int -> Text
formatFilterActiveAria msgs baseAria count
    | count <= 0             = baseAria
    | isEnglishMessages msgs = baseAria <> " (" <> Txt.pack (show count) <> " active)"
    | otherwise              = baseAria <> "（" <> Txt.pack (show count) <> msgs.filterActiveCountSuffix <> "）"

-- | マクロ管理モーダルの拡張実行ステップ表示ラベルを整形する。
formatMacroExtStepLabel :: UiMessages -> Text -> Text -> Maybe Int -> Text
formatMacroExtStepLabel msgs cmdLbl extLbl mParamCount
    | isEnglishMessages msgs =
        let argSuffix :: Text
            argSuffix = case mParamCount of
                Just n | n > 0 -> " [" <> formatCountEn n "arg" "args" <> "]"
                _              -> ""
        in  "Extension: " <> cmdLbl <> " (" <> extLbl <> ")" <> argSuffix
    | otherwise =
        let argSuffix :: Text
            argSuffix = case mParamCount of
                Just n | n > 0 -> " [引数 " <> Txt.pack (show n) <> "件]"
                _              -> ""
        in  "拡張: " <> cmdLbl <> " (" <> extLbl <> ")" <> argSuffix

-- | 文書一覧ヘッダの文書件数表示を整形する。
formatDocumentsCount :: UiMessages -> Int -> Text
formatDocumentsCount msgs n
    | isEnglishMessages msgs = formatCountEn n "doc" "docs"
    | otherwise              = Txt.pack (show n) <> msgs.documentsCountUnit

-- | 複数選択バーの選択中件数を整形する。
formatBulkSelectedCount :: UiMessages -> Int -> Text
formatBulkSelectedCount msgs n
    | isEnglishMessages msgs = Txt.pack (show n) <> " selected"
    | otherwise              = Txt.pack (show n) <> msgs.organizeUi.bulkSelectedCountSuffix

-- | 検索スニペットの一致件数バッジを整形する。
formatSearchHitCount :: UiMessages -> Int -> Text
formatSearchHitCount msgs n
    | isEnglishMessages msgs = formatCountEn n "match" "matches"
    | otherwise              = Txt.pack (show n) <> msgs.organizeUi.searchHitCountSuffix

-- | クイックスイッチャー／コマンドパレットの候補件数を整形する。
formatPaletteMatchesCount :: UiMessages -> Int -> Text
formatPaletteMatchesCount msgs n
    | isEnglishMessages msgs = formatCountEn n "match" "matches"
    | otherwise              = Txt.pack (show n) <> msgs.paletteUi.statusMatchesSuffix

-- | マクロ録画インジケータおよびスロットのステップ数表示を整形する。
formatRecStepsCount :: UiMessages -> Int -> Text
formatRecStepsCount msgs n
    | isEnglishMessages msgs = formatCountEn n "step" "steps"
    | otherwise              = Txt.pack (show n) <> msgs.macroUi.recStepsSuffix

-- | マクロ録画停止時の完了トースト文言を整形する。
formatMacroRecordStoppedNotice :: UiMessages -> Int -> Bool -> Text
formatMacroRecordStoppedNotice msgs stepCount truncated
    | isEnglishMessages msgs =
        let trunc :: Text
            trunc = if truncated then " (step limit reached; extra steps omitted)" else ""
        in  "Macro saved (" <> formatCountEn stepCount "step" "steps" <> ")." <> trunc
    | otherwise =
        let ui :: MacroUiMessages
            ui = msgs.macroUi
            trunc :: Text
            trunc = if truncated then ui.noticeRecordTruncatedSuffix else ""
        in  ui.noticeRecordStoppedPrefix <> Txt.pack (show stepCount) <> ui.noticeRecordStoppedSuffix <> trunc

-- | マクロ再生完了時の通知文言を停止理由と回数に応じて整形する。
formatMacroReplayNotice :: UiMessages -> Text -> Int -> Text -> Text
formatMacroReplayNotice msgs stopReason completed errDetail
    | isEnglishMessages msgs =
        let timesTxt :: Text
            timesTxt = formatCountEn completed "time" "times"
        in  case stopReason of
                "reached_end" ->
                    "Macro replayed " <> timesTxt <> " and reached the end of the document."
                "stalled" ->
                    "Macro stopped safely after " <> timesTxt <> " because no further progress was made."
                "search_wrapped" ->
                    "Macro stopped after " <> timesTxt <> " because search reached the end of matches."
                "max_iterations" ->
                    "Macro stopped at the safety limit (" <> timesTxt <> ")."
                "size_limit" ->
                    "Macro stopped after " <> timesTxt <> " because the 5 MiB document size limit was reached."
                "extension_error" ->
                    let detail :: Text
                        detail = if Txt.null (Txt.strip errDetail) then msgs.errExtensionFailedPrefix else Txt.strip errDetail
                    in  msgs.macroUi.noticeReplayExtErrorPrefix <> detail
                "cancelled" ->
                    msgs.macroUi.noticeReplayCancelled
                _ ->
                    "Macro replayed " <> timesTxt <> "."
    | otherwise =
        let ui :: MacroUiMessages
            ui = msgs.macroUi
            cntTxt :: Text
            cntTxt = Txt.pack (show completed)
        in  case stopReason of
                "reached_end" ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayReachedEndSuffix
                "stalled" ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayStalledSuffix
                "search_wrapped" ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySearchWrapped
                "max_iterations" ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayMaxIterSuffix
                "size_limit" ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplaySizeLimitSuffix
                "extension_error" ->
                    let detail :: Text
                        detail = if Txt.null (Txt.strip errDetail) then msgs.errExtensionFailedPrefix else Txt.strip errDetail
                    in  ui.noticeReplayExtErrorPrefix <> detail
                "cancelled" ->
                    ui.noticeReplayCancelled
                _ ->
                    ui.noticeReplayCompletedPrefix <> cntTxt <> ui.noticeReplayCompletedSuffix

-- | 一括操作の部分失敗件数サフィックスを整形する。
formatBulkFailNotice :: UiMessages -> Int -> Text
formatBulkFailNotice msgs failCount
    | failCount <= 0         = ""
    | isEnglishMessages msgs = " (" <> Txt.pack (show failCount) <> " failed)"
    | otherwise              = msgs.noticeBulkFailCountPrefix <> Txt.pack (show failCount) <> msgs.noticeBulkFailCountSuffix <> msgs.noticeBulkFailDetailClose

-- | 校正 Quick Fix 一括適用時の通知を整形する。
formatLintFixAllNotice :: UiMessages -> Int -> Text
formatLintFixAllNotice msgs appliedCount
    | isEnglishMessages msgs = "Applied " <> formatCountEn appliedCount "quick fix" "quick fixes" <> "."
    | otherwise              = msgs.editorToolsUi.lintNoticeFixAllPrefix <> Txt.pack (show appliedCount) <> msgs.editorToolsUi.lintNoticeFixAllSuffix

-- | 3-way マージの無競合折りたたみ行数を整形する。
formatMergeCleanFolded :: UiMessages -> Int -> Text
formatMergeCleanFolded msgs lineCount
    | isEnglishMessages msgs = "... " <> formatCountEn lineCount "unchanged line" "unchanged lines" <> " folded"
    | otherwise              = msgs.mergeCleanFoldedPrefix <> Txt.pack (show lineCount) <> msgs.mergeCleanFoldedSuffix

-- | 行ジャンププロンプトの行数範囲案内を整形する。
formatGoToLinePrompt :: UiMessages -> Int -> Int -> Text
formatGoToLinePrompt msgs totalLines currentLine
    | isEnglishMessages msgs =
        "Enter a line number from 1 to " <> Txt.pack (show totalLines) <> " (currently line " <> Txt.pack (show currentLine) <> ")"
    | otherwise =
        let pUi :: PaletteUiMessages
            pUi = msgs.paletteUi
        in  pUi.goToLinePromptHintPrefix <> Txt.pack (show totalLines) <> pUi.goToLinePromptHintSuffix <> Txt.pack (show currentLine) <> pUi.goToLinePromptCurrentSuffix

-- | 行ジャンプ確定ラベルを整形する（上限超過クランプ時は末尾行注記付き）。
formatGoToLineConfirm :: UiMessages -> Int -> Maybe Int -> Text
formatGoToLineConfirm msgs targetLine mClampedTo
    | isEnglishMessages msgs =
        let clampNote :: Text
            clampNote = case mClampedTo of
                Just lastLn -> " (moves to last line " <> Txt.pack (show lastLn) <> ")"
                Nothing     -> ""
        in  "Jump to line " <> Txt.pack (show targetLine) <> clampNote
    | otherwise =
        let pUi :: PaletteUiMessages
            pUi = msgs.paletteUi
            clampNote :: Text
            clampNote = case mClampedTo of
                Just lastLn -> pUi.goToLineClampedNotePrefix <> Txt.pack (show lastLn) <> pUi.goToLineClampedNoteSuffix
                Nothing     -> ""
        in  pUi.goToLineConfirmPrefix <> Txt.pack (show targetLine) <> pUi.goToLineConfirmSuffix <> clampNote

-- | バックアップ復元プレビューの省略エラー件数を整形する。
formatRestoreIssuesMore :: UiMessages -> Int -> Text
formatRestoreIssuesMore msgs remaining
    | isEnglishMessages msgs = "...and " <> formatCountEn remaining "more error" "more errors"
    | otherwise              = msgs.backupZipUi.restoreIssuesMorePrefix <> Txt.pack (show remaining) <> msgs.backupZipUi.restoreIssuesMoreSuffix

-- | 推定読了時間を整形する。
formatReadingTime :: UiMessages -> Int -> Text
formatReadingTime msgs mins
    | isEnglishMessages msgs = "~" <> formatCountEn mins "min" "mins"
    | otherwise              = msgs.writingStatsUi.statsReadingApproxPrefix <> Txt.pack (show mins) <> msgs.writingStatsUi.statsReadingMinUnit

-- | 400 字詰め原稿用紙換算の表示文字列を整形する。
formatManuscriptPages :: UiMessages -> Text -> Int -> Text
formatManuscriptPages msgs pagesTxt lineCount
    | isEnglishMessages msgs =
        let pageUnit :: Text
            pageUnit = if pagesTxt == "1" || pagesTxt == "1.0" then "page" else "pages"
        in  pagesTxt <> " " <> pageUnit <> " (" <> formatCountEn lineCount "line" "lines" <> ")"
    | otherwise =
        let sUi :: WritingStatsMessages
            sUi = msgs.writingStatsUi
        in  pagesTxt <> sUi.statsManuscriptPageUnit <> sUi.statsManuscriptLinesPrefix <> Txt.pack (show lineCount) <> sUi.statsManuscriptLinesSuffix

-- | バイト数を人間が読みやすい単位 (B / KiB / MiB / GiB) へ整形する。
formatStorageBytes :: Int64 -> Text
formatStorageBytes rawBytes
    | clamped < 1024 = Txt.pack (show clamped) <> " B"
    | clamped < 1024 * 1024 = formatScaledTenths clamped 1024 <> " KiB"
    | clamped < 1024 * 1024 * 1024 = formatScaledTenths clamped (1024 * 1024) <> " MiB"
    | otherwise = formatScaledHundredths clamped (1024 * 1024 * 1024) <> " GiB"
  where
    clamped :: Int64
    clamped = max 0 rawBytes

    formatScaledTenths :: Int64 -> Int64 -> Text
    formatScaledTenths n unit =
        let tenths :: Integer
            tenths = (toInteger n * 10 + toInteger unit `div` 2) `div` toInteger unit
            whole :: Integer
            frac :: Integer
            (whole, frac) = tenths `divMod` 10
        in  Txt.pack (show whole) <> "." <> Txt.pack (show frac)

    formatScaledHundredths :: Int64 -> Int64 -> Text
    formatScaledHundredths n unit =
        let hundredths :: Integer
            hundredths = (toInteger n * 100 + toInteger unit `div` 2) `div` toInteger unit
            whole :: Integer
            frac :: Integer
            (whole, frac) = hundredths `divMod` 100
            fracTxt :: Text
            fracTxt = if frac < 10 then "0" <> Txt.pack (show frac) else Txt.pack (show frac)
        in  Txt.pack (show whole) <> "." <> fracTxt

-- | 文書数クォータの使用状況 (稼働中＋ゴミ箱 / 上限) を整形する。
formatStorageDocsRatio :: UiMessages -> Int -> Int -> Int -> Text
formatStorageDocsRatio msgs activeDocs trashedDocs maxDocs
    | isEnglishMessages msgs =
        Txt.pack (show totalDocs)
            <> " / "
            <> Txt.pack (show maxDocs)
            <> " docs ("
            <> Txt.pack (show activeDocs)
            <> " active, "
            <> Txt.pack (show trashedDocs)
            <> " in Trash)"
    | otherwise =
        Txt.pack (show totalDocs)
            <> " / "
            <> Txt.pack (show maxDocs)
            <> " 件（稼働中 "
            <> Txt.pack (show activeDocs)
            <> "・ゴミ箱 "
            <> Txt.pack (show trashedDocs)
            <> "）"
  where
    totalDocs :: Int
    totalDocs = activeDocs + trashedDocs

-- | サーバ保存容量の内訳 (稼働中 / ゴミ箱 / 同期設定) を整形する。
formatStorageBytesBreakdown :: UiMessages -> Int64 -> Int64 -> Int64 -> Text
formatStorageBytesBreakdown msgs activeB trashedB prefsB
    | isEnglishMessages msgs =
        "Breakdown: Active "
            <> formatStorageBytes activeB
            <> " / Trash "
            <> formatStorageBytes trashedB
            <> " / Preferences "
            <> formatStorageBytes prefsB
    | otherwise =
        "内訳: 稼働中 "
            <> formatStorageBytes activeB
            <> " / ゴミ箱 "
            <> formatStorageBytes trashedB
            <> " / 設定 "
            <> formatStorageBytes prefsB

-- | 1 文書あたりの最大リビジョン履歴件数上限を整形する。
formatStorageRevisionLimit :: UiMessages -> Int -> Text
formatStorageRevisionLimit msgs maxRevs
    | isEnglishMessages msgs = "Up to " <> formatCountEn maxRevs "revision" "revisions" <> " / doc"
    | otherwise              = "最大 " <> Txt.pack (show maxRevs) <> " 件 / 文書"

-- | IndexedDB ローカルキャッシュ件数・容量と保護対象件数の要約を整形する。
formatLocalCacheSummary :: UiMessages -> Int -> Int64 -> Int -> Int -> Int -> Text
formatLocalCacheSummary msgs cachedCnt cachedB draftCnt pendingCnt conflictCnt
    | isEnglishMessages msgs =
        "Cached: "
            <> formatCountEn cachedCnt "doc" "docs"
            <> " ("
            <> formatStorageBytes cachedB
            <> ") / Protected: "
            <> formatCountEn draftCnt "draft" "drafts"
            <> ", "
            <> Txt.pack (show pendingCnt)
            <> " pending, "
            <> formatCountEn conflictCnt "conflict" "conflicts"
    | otherwise =
        "キャッシュ済み: "
            <> Txt.pack (show cachedCnt)
            <> " 件（"
            <> formatStorageBytes cachedB
            <> "） / 保護中: ドラフト "
            <> Txt.pack (show draftCnt)
            <> "・未同期 "
            <> Txt.pack (show pendingCnt)
            <> "・競合 "
            <> Txt.pack (show conflictCnt)

-- | ブラウザ @StorageManager.estimate()@ によるオリジン全体使用量・上限を整形する。
formatBrowserStorageEstimate :: UiMessages -> Int64 -> Int64 -> Text
formatBrowserStorageEstimate msgs usageB quotaB
    | isEnglishMessages msgs =
        "Browser origin estimate: " <> formatStorageBytes usageB <> " / " <> formatStorageBytes quotaB
    | otherwise =
        "ブラウザ全体割当（参考）: " <> formatStorageBytes usageB <> " / " <> formatStorageBytes quotaB

-- | ゴミ箱自動期限削除設定保存時の完了通知を整形する。
formatTrashRetentionSavedNotice :: UiMessages -> Maybe Int -> Text
formatTrashRetentionSavedNotice msgs Nothing = msgs.accountStorageUi.noticeTrashRetentionSavedOff
formatTrashRetentionSavedNotice msgs (Just days)
    | isEnglishMessages msgs =
        "Automatic Trash deletion set to " <> formatCountEn days "day" "days" <> "."
    | otherwise =
        "ゴミ箱の自動期限削除を " <> Txt.pack (show days) <> " 日後に設定しました。"

-- | プリセット以外のカスタム保持日数が設定されている場合のラベルを整形する。
formatTrashRetentionCustomLabel :: UiMessages -> Int -> Text
formatTrashRetentionCustomLabel msgs days
    | isEnglishMessages msgs = "Custom: " <> formatCountEn days "day" "days"
    | otherwise              = "カスタム: " <> Txt.pack (show days) <> "日"

-- | ゴミ箱文書一覧行に表示する自動削除までの残り日数バッジ文言を整形する。
formatTrashRemainingBadge :: UiMessages -> Int -> Text
formatTrashRemainingBadge msgs daysLeft
    | daysLeft <= 0          = msgs.accountStorageUi.trashExpiryBadgeToday
    | isEnglishMessages msgs = formatCountEn daysLeft "day" "days" <> " left"
    | otherwise              = "あと" <> Txt.pack (show daysLeft) <> "日で削除"

-- | 「現在の端末以外をすべてサインアウト」完了時の通知文言を整形する。
formatOtherSessionsRevokedNotice :: UiMessages -> Int -> Text
formatOtherSessionsRevokedNotice msgs count
    | count <= 0 = msgs.accountStorageUi.noticeOtherSessionsRevokedNone
    | isEnglishMessages msgs =
        "Signed out " <> formatCountEn count "other device" "other devices" <> " (this device remains signed in)."
    | otherwise =
        Txt.pack (show count) <> " 件の他端末セッションをサインアウトしました（現在の端末はログインを維持しています）。"
