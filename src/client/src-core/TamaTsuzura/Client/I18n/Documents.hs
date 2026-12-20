{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | 文書整理・クイックパレット・テンプレート・公開共有 UI の日英メッセージカタログ。
module TamaTsuzura.Client.I18n.Documents
    ( OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , TemplateUiMessages(..)
    , ShareUiMessages(..)
    , jaOrganizeUiMessages
    , enOrganizeUiMessages
    , jaPaletteUiMessages
    , enPaletteUiMessages
    , jaTemplateUiMessages
    , enTemplateUiMessages
    , jaShareUiMessages
    , enShareUiMessages
    ) where

import           Data.Text (Text)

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
deriving instance Show OrganizeUiMessages
deriving instance Show PaletteUiMessages
deriving instance Show TemplateUiMessages
deriving instance Show ShareUiMessages
#endif

-- | 日本語の文書整理 UI 文言カタログ。
jaOrganizeUiMessages :: OrganizeUiMessages
jaOrganizeUiMessages = OrganizeUiMessages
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

-- | 英語の文書整理 UI 文言カタログ。
enOrganizeUiMessages :: OrganizeUiMessages
enOrganizeUiMessages = OrganizeUiMessages
    { actionPinDocument               = "Pin"
    , actionUnpinDocument             = "Unpin"
    , actionDocRowMenuAria            = "Document actions"
    , docRowMenuAria                  = "Document action menu"
    , badgePinned                     = "Pinned"
    , actionDuplicateDocument         = "Duplicate"
    , actionDuplicating               = "Duplicating..."
    , duplicateTitleSuffix            = " (Copy)"
    , duplicateUntitledLabel          = "Untitled (Copy)"
    , noticeDocumentPinned            = "Document pinned."
    , noticeDocumentUnpinned          = "Document unpinned."
    , noticePinQueuedOffline          = "Offline: pin change queued for automatic sync when online."
    , noticeDocumentDuplicated        = "Document duplicated."
    , noticeDuplicatedOffline         = "Offline: duplicated document locally. It will sync when online."
    , errOfflinePinNotCached          = "Offline: cannot toggle pin on a document whose body is not cached locally."
    , errOfflineDuplicateNotCached    = "Offline: cannot duplicate a document whose body is not cached locally."
    , filterRootUnfoldered            = "Unfiled (Root)"
    , folderTreeAriaLabel             = "Folder hierarchy"
    , folderTreeAllLabel              = "All"
    , folderTreeExpandAria            = "Expand folder: "
    , folderTreeCollapseAria          = "Collapse folder: "
    , folderTreeDirectSuffix          = "direct"
    , folderTreeTotalSuffix           = "total"
    , mergeMetaPinnedLabel            = "Pinned"
    , mergeMetaPinnedTrue             = "Pinned"
    , mergeMetaPinnedFalse            = "Normal"
    , sortDeletedDesc                 = "Deleted (newest)"
    , sortDeletedAsc                  = "Deleted (oldest)"
    , docDeletedAtPrefix              = "Deleted: "
    , searchQuerySyntaxHint           = "Space-separated words match all (AND); prefix with -term to exclude (title, body, folder, tags)"
    , filterFormatLabel               = "Format"
    , filterAllFormats                = "All formats"
    , filterPinnedOnly                = "Pinned only"
    , filterUntaggedOnly              = "Untagged"
    , filterAddTagPlaceholder         = "+ Add tag"
    , filterAddTagAria                = "Add tag filter"
    , filterRemoveTagAriaPrefix       = "Remove tag filter: "
    , filterTagModeAria               = "Multi-tag match mode"
    , filterTagModeAnd                = "AND"
    , filterTagModeOr                 = "OR"
    , searchHitCountSuffix            = " match(es)"
    , searchHitLinePrefix             = "L"
    , savedSearchesHeading            = "Saved Searches"
    , actionOpenSaveSearch            = "Save current filter"
    , savedSearchNamePlaceholder      = "Saved search name..."
    , actionSaveSearchConfirm         = "Save"
    , actionCancelSaveSearch          = "Cancel"
    , actionDeleteSavedSearchAria     = "Delete saved search: "
    , noticeSavedSearchSaved          = "Saved search created."
    , noticeSavedSearchDeleted        = "Saved search deleted."
    , noticeSavedSearchLimitReached   = "You can save up to 32 searches."
    , noticeSavedSearchNameEmpty      = "Enter a name for the saved search."
    , previewSearchRegexDisabled      = "Regular expression search is unavailable in Preview mode (plain, case-sensitive, and whole-word match are supported)"
    , actionToggleBulkSelect          = "Select"
    , actionExitBulkSelect            = "Done"
    , bulkSelectedCountSuffix         = " selected"
    , actionBulkSelectAll             = "Select all"
    , actionBulkClearSelection        = "Clear"
    , actionBulkMoveFolder            = "Move"
    , actionBulkMoveToRoot            = "To Root"
    , actionBulkAddTags               = "Add tags"
    , actionBulkRemoveTags            = "Remove tags"
    , actionBulkPin                   = "Pin"
    , actionBulkUnpin                 = "Unpin"
    , actionBulkSoftDelete            = "Trash"
    , actionBulkRestore               = "Restore"
    , actionBulkPermanentDelete       = "Delete"
    , bulkFolderInputPlaceholder      = "Destination folder (blank for root)"
    , bulkTagsInputPlaceholder        = "Tags (comma-separated)"
    , actionBulkApply                 = "Apply"
    , bulkSelectLimitNotice           = "Reached batch selection limit (200 documents)."
    , bulkDocCheckboxAriaPrefix       = "Select for batch action: "
    , confirmBulkPermanentDelTitle    = "Permanently delete selected documents?"
    , confirmBulkPermanentDelPrefix   = "Permanently delete "
    , confirmBulkPermanentDelSuffix   = " selected Trash document(s)? This cannot be undone."
    , noticeBulkMovedSuffix           = " document(s) moved."
    , noticeBulkTagsAddedSuffix       = " document(s) tagged."
    , noticeBulkTagsRemovedSuffix     = " document(s) untagged."
    , noticeBulkPinnedSuffix          = " document(s) pinned."
    , noticeBulkUnpinnedSuffix        = " document(s) unpinned."
    , noticeBulkSoftDeletedSuffix     = " document(s) moved to Trash."
    , noticeBulkRestoredSuffix        = " document(s) restored."
    , noticeBulkPermanentDelSuffix    = " document(s) permanently deleted."
    , noticeBulkNoEligible            = "No eligible documents were affected."
    , errBulkRequiresOnline           = "Batch operations, folder management, and tag management require an online connection."
    , actionCreateDocInFolderAria     = "Create new document in folder: "
    , actionManageFolderAria          = "Manage folder: "
    , folderManageTitlePrefix         = "Manage folder: "
    , folderRenamePlaceholder         = "New folder path"
    , actionFolderRename              = "Rename"
    , actionFolderDeleteMoveRoot      = "Move docs to Root & delete"
    , actionFolderDeleteTrash         = "Move contents to Trash"
    , actionFolderDeleteTrashConfirm  = "Confirm move to Trash"
    , noticeFolderRenamedSuffix       = " document(s) moved to renamed folder."
    , noticeFolderDeletedRootSuffix   = " document(s) moved to Root."
    , noticeFolderDeletedTrashSuffix  = " document(s) moved to Trash."
    , actionToggleTagManager          = "Manage Tags"
    , tagManagerHeading               = "Manage Tags"
    , tagRenamePlaceholder            = "New tag name (existing name merges)"
    , actionTagRename                 = "Rename / Merge"
    , actionTagDelete                 = "Delete"
    , actionTagDeleteConfirm          = "Confirm delete"
    , noticeTagRenamedSuffix          = " document(s) updated with renamed/merged tag."
    , noticeTagDeletedSuffix          = " document(s) had tag removed."
    , valBatchDocumentsEmpty          = "Select at least 1 document"
    , valBatchDocumentsTooMany        = "Exceeds maximum batch document count"
    , valBatchTagsEmpty               = "Enter at least 1 tag"
    , valFolderRenameSame             = "New folder path is identical to current path"
    , valFolderRenameDescendant       = "Cannot move a folder inside itself"
    , valTagRenameSame                = "New tag name is identical to current name"
    }

-- | 日本語のクイックスイッチャー・コマンドパレット UI 文言カタログ。
jaPaletteUiMessages :: PaletteUiMessages
jaPaletteUiMessages = PaletteUiMessages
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

-- | 英語のクイックスイッチャー・コマンドパレット UI 文言カタログ。
enPaletteUiMessages :: PaletteUiMessages
enPaletteUiMessages = PaletteUiMessages
    { actionOpenQuickSwitcher         = "Quick Switch"
    , actionOpenQuickSwitcherAria     = "Open Document Quick Switcher"
    , actionOpenCommandPaletteAria    = "Open Command Palette"
    , tabQuickSwitcher                = "Switch Doc"
    , tabCommandPalette               = "Commands"
    , quickSwitcherTitle              = "Document Quick Switcher"
    , quickSwitcherPlaceholder        = "Search by title, folder, or tag..."
    , quickSwitcherEmpty              = "No matching documents."
    , commandPaletteSearchPlaceholder = "Search actions, extension commands, or macros..."
    , statusMatchesSuffix             = " match(es)"
    , statusKeyboardHint              = "↑↓ Select / Enter Run / Esc Close"
    , listboxQuickSwitcherAria        = "Document suggestions"
    , listboxCommandPaletteAria       = "Command suggestions"
    , badgeCurrentDoc                 = "Current"
    , badgeRecentItem                 = "Recent"
    , badgeOfflineCached              = "Offline"
    , catDocument                     = "Document"
    , catEditor                       = "Edit & Panels"
    , catView                         = "View"
    , catSyncAccount                  = "Sync & Settings"
    , catExtension                    = "Extensions"
    , catMacro                        = "Macros"
    , cmdNewDocument                  = "New document"
    , cmdNewDocumentDesc              = "Create a new blank document"
    , cmdSaveDocument                 = "Save current document"
    , cmdSaveDocumentDesc             = "Explicitly save the open document to the server"
    , cmdOpenQuickSwitcher            = "Open Quick Switcher"
    , cmdOpenQuickSwitcherDesc        = "Jump to another document by title, folder, or tag"
    , cmdTogglePinDocument            = "Pin / unpin current document"
    , cmdTogglePinDocumentDesc        = "Toggle pinning the document to the top of the list"
    , cmdDuplicateDocument            = "Duplicate current document"
    , cmdDuplicateDocumentDesc        = "Create a copy keeping body, format, folder, and tags"
    , cmdMoveToTrash                  = "Move current document to Trash"
    , cmdMoveToTrashDesc              = "Soft-delete the open document to Trash"
    , cmdExportOriginal               = "Export original file"
    , cmdExportOriginalDesc           = "Download the open document as Markdown or plain text"
    , cmdOpenExportModal              = "Open Convert & Export"
    , cmdOpenExportModalDesc          = "Convert or copy as standalone HTML or novel-site text"
    , cmdImportDocument               = "Import from file"
    , cmdImportDocumentDesc           = "Load local .md / .txt files as new documents"
    , cmdPrintDocument                = "Print current document"
    , cmdPrintDocumentDesc            = "Open browser Print / Save as PDF dialog"
    , cmdToggleSearch                 = "Find in document"
    , cmdToggleSearchDesc             = "Open the in-document search panel"
    , cmdToggleReplace                = "Find and replace"
    , cmdToggleReplaceDesc            = "Open the search & replace panel"
    , cmdToggleMetadata               = "Toggle Organize panel (folder/tags)"
    , cmdToggleMetadataDesc           = "Show or hide folder path, tags, and format controls"
    , cmdToggleHistory                = "Toggle Revision History"
    , cmdToggleHistoryDesc            = "Show or hide past revisions, diff comparison, and restore"
    , cmdToggleExtensions             = "Toggle Manage Extensions"
    , cmdToggleExtensionsDesc         = "Show or hide bundled extension toggles and parameters"
    , cmdToggleOutline                = "Toggle live Outline"
    , cmdToggleOutlineDesc            = "Show or hide Markdown headings outline panel"
    , cmdFoldAll                      = "Fold all headings & code"
    , cmdFoldAllDesc                  = "Collapse all Markdown heading sections and code blocks"
    , cmdUnfoldAll                    = "Unfold all regions"
    , cmdUnfoldAllDesc                = "Expand all folded sections in the editor"
    , cmdToggleTaskDone               = "Toggle task completion ([ ] <-> [x])"
    , cmdToggleTaskDoneDesc           = "Toggle completion state on selected task list items"
    , cmdInsertTable                  = "Insert Markdown table"
    , cmdInsertTableDesc              = "Insert a 3x2 GFM table template at cursor"
    , cmdTableAddRow                  = "Table: add row below"
    , cmdTableAddRowDesc              = "Insert an empty row below the current Markdown table row"
    , cmdTableDeleteRow               = "Table: delete current row"
    , cmdTableDeleteRowDesc           = "Delete the current Markdown table data row"
    , cmdTableAddColumn               = "Table: add column right"
    , cmdTableAddColumnDesc           = "Insert a new column to the right of the current table cell"
    , cmdTableDeleteColumn            = "Table: delete current column"
    , cmdTableDeleteColumnDesc        = "Delete the current Markdown table column"
    , cmdRenumberOrderedList          = "Renumber ordered list"
    , cmdRenumberOrderedListDesc      = "Renumber the ordered list at cursor sequentially from 1"
    , cmdModeEdit                     = "View mode: Edit"
    , cmdModeEditDesc                 = "Switch to editor-only view"
    , cmdModeSplit                    = "View mode: Split"
    , cmdModeSplitDesc                = "Switch to side-by-side editor and preview"
    , cmdModePreview                  = "View mode: Preview"
    , cmdModePreviewDesc              = "Switch to rendered preview"
    , cmdToggleVerticalPreview        = "Toggle vertical / horizontal preview"
    , cmdToggleVerticalPreviewDesc    = "Switch preview between vertical-rl and horizontal layout"
    , cmdToggleZenMode                = "Toggle Zen focus mode"
    , cmdToggleZenModeDesc            = "Hide surrounding UI chrome for distraction-free writing"
    , cmdToggleDesktopSidebar         = "Toggle desktop sidebar"
    , cmdToggleDesktopSidebarDesc     = "Collapse or expand the document list sidebar on wide screens"
    , cmdCycleTheme                   = "Cycle color theme"
    , cmdCycleThemeDesc               = "Cycle theme: Auto -> Light -> Dark -> Sepia -> High Contrast"
    , cmdCycleLayoutDensity           = "Cycle layout density"
    , cmdCycleLayoutDensityDesc       = "Cycle density: Auto -> Standard -> Compact"
    , cmdToggleDisplaySettings        = "Toggle Display settings"
    , cmdToggleDisplaySettingsDesc    = "Show or hide theme, font, spacing, and display settings"
    , cmdSyncNow                      = "Sync now (manual)"
    , cmdSyncNowDesc                  = "Retry syncing pending offline saves to the server"
    , cmdOpenShortcutsHelp            = "Show keyboard shortcuts"
    , cmdOpenShortcutsHelpDesc        = "View and customize keyboard shortcuts"
    , cmdOpenAccountSettings          = "Open Account Settings"
    , cmdOpenAccountSettingsDesc      = "Change display name, password, or revoke sessions"
    , cmdOpenVersionInfo              = "Show Version Info"
    , cmdOpenVersionInfoDesc          = "Inspect client/server versions and Service Worker status"
    , cmdRunMacroSlotPrefix           = "Run macro: "
    , cmdRunMacroSlotDescPrefix       = "Replay saved macro slot once — "
    , cmdGoToLine                     = "Go to line"
    , cmdGoToLineDesc                 = "Jump to a line number in editor and preview"
    , headingModeTitle                = "Jump to Heading (@)"
    , headingModePlaceholder          = "@Filter headings..."
    , headingModeEmptyNoDoc           = "Open a Markdown document to jump to headings."
    , headingModeEmptyNoMatch         = "No matching headings."
    , listboxHeadingsAria             = "Heading suggestions"
    , goToLineModeTitle               = "Go to Line (:)"
    , goToLineModePlaceholder         = ":Enter line number and press Enter (e.g. :42)"
    , goToLinePromptNoDoc             = "Open a document to jump to a line."
    , goToLinePromptHintPrefix        = "Enter line 1-"
    , goToLinePromptHintSuffix        = " (currently line "
    , goToLinePromptCurrentSuffix     = ")"
    , goToLineConfirmPrefix           = "Jump to line "
    , goToLineConfirmSuffix           = ""
    , goToLineClampedNotePrefix       = " (moves to last line "
    , goToLineClampedNoteSuffix       = ")"
    , quickSwitcherLoadingLabel       = "Searching all documents..."
    , quickSwitcherPrefixHint         = "@Heading  :Line  >Command"
    , statusCursorJumpAria            = "Click to go to line"
    }

-- | 日本語の文書テンプレート UI 文言カタログ。
jaTemplateUiMessages :: TemplateUiMessages
jaTemplateUiMessages = TemplateUiMessages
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

-- | 英語の文書テンプレート UI 文言カタログ。
enTemplateUiMessages :: TemplateUiMessages
enTemplateUiMessages = TemplateUiMessages
    { actionOpenTemplateModal        = "Templates"
    , actionOpenTemplateModalAria    = "Create from template or manage templates"
    , cmdOpenTemplateModal           = "Create from / manage templates"
    , cmdOpenTemplateModalDesc       = "Create new documents from saved templates or edit templates"
    , cmdCreateFromTemplatePrefix    = "New from template: "
    , modalTitle                     = "Document Templates"
    , modalLead                      = "Create new documents from saved templates with automatic variable expansion."
    , offlineReadOnlyHint            = "Offline: you can create documents from cached templates (creating, editing, or deleting templates requires an online connection)."
    , loadingLabel                   = "Loading templates..."
    , emptyListHint                  = "No saved templates yet. Create one below or import from the currently open document."
    , countPrefix                    = "Saved: "
    , createTitleLabel               = "New document title (optional / expands {{title}})"
    , createTitlePlaceholder         = "Uses template default title when blank"
    , variableHint                   = "Variables: {{date}} / {{datetime}} / {{time}} / {{year}} / {{month}} / {{day}} / {{title}}"
    , previewHeading                 = "Expanded Preview"
    , previewTitlePrefix             = "Title: "
    , actionTogglePreview            = "Preview"
    , actionCreateDoc                = "Use template"
    , actionEditTemplate             = "Edit"
    , actionDeleteTemplate           = "Delete"
    , actionConfirmDeleteTemplate    = "Confirm delete"
    , badgeNoFolder                  = "Current folder / Root"
    , formHeadingCreate              = "Register New Template"
    , formHeadingEdit                = "Edit Template"
    , actionFillFromCurrentDoc       = "Fill from open doc"
    , labelName                      = "Template name (required)"
    , placeholderName                = "e.g. Daily log, Meeting notes, Chapter 1"
    , labelTitlePattern              = "Title pattern (optional)"
    , placeholderTitlePattern        = "e.g. {{date}} Daily Log - {{title}}"
    , labelFormat                    = "Format"
    , labelFolder                    = "Default folder (optional; uses current folder if blank)"
    , placeholderFolder              = "e.g. work/daily"
    , labelTags                      = "Default tags (optional, comma-separated)"
    , placeholderTags                = "e.g. daily, work"
    , labelBodyPattern               = "Body pattern"
    , placeholderBodyPattern         = "# {{title}}\n\nDate: {{datetime}}\n"
    , actionSaveCreate               = "Save template"
    , actionSaveUpdate               = "Save changes"
    , actionSavingTemplate           = "Saving..."
    , actionCancelEdit               = "Cancel edit"
    , noticeTemplateCreated          = "Template saved."
    , noticeTemplateUpdated          = "Template updated."
    , noticeTemplateDeleted          = "Template deleted."
    , noticeDocCreatedFromTemplate   = "Created new document from template."
    , noticeDocCreatedOfflineTpl     = "Offline: created document from template locally (will sync when online)."
    , noticeFilledFromCurrentDoc     = "Loaded open document into template form."
    , errTemplateRequiresOnline      = "Creating, editing, or deleting templates requires an online connection."
    , errTemplateNotFoundLocal       = "Selected template was not found."
    , valEmptyTemplateName           = "Enter a template name"
    , valTemplateNameTooLong         = "Template name exceeds maximum length"
    , valTemplateNameControlChar     = "Template name cannot contain line breaks or control characters"
    , valTemplateTitleTooLong        = "Title pattern exceeds maximum length"
    , valTemplateTitleControlChar    = "Title pattern cannot contain line breaks or control characters"
    , valTemplateBodyTooLarge        = "Template body exceeds the 64 KiB limit."
    , valTemplateIdInvalid           = "Invalid template ID format"
    }

-- | 日本語の公開共有リンク・公開閲覧 UI 文言カタログ。
jaShareUiMessages :: ShareUiMessages
jaShareUiMessages = ShareUiMessages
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

-- | 英語の公開共有リンク・公開閲覧 UI 文言カタログ。
enShareUiMessages :: ShareUiMessages
enShareUiMessages = ShareUiMessages
    { actionOpenShareModal          = "Public share link"
    , cmdOpenShareModalDesc         = "Manage read-only public share link, expiration, and passcode for this document"
    , modalTitle                    = "Public Share Link"
    , modalLead                     = "Share this document via a high-entropy URL as a read-only page without requiring sign-in. Folders, tags, revision history, and other documents are never exposed."
    , loadingStatus                 = "Loading share status..."
    , statusInactive                = "Not shared"
    , statusActive                  = "Active (Read-only)"
    , statusExpired                 = "Expired (Not accessible)"
    , statusPasscodeBadge           = "Passcode protected"
    , statusNoPasscodeBadge         = "No passcode"
    , urlLabel                      = "Public share URL"
    , actionCopyUrl                 = "Copy URL"
    , actionCopiedUrl               = "Copied"
    , actionOpenInNewTab            = "Open in new tab"
    , expiryLabel                   = "Expiration"
    , expiryGroupAria               = "Public share link expiration"
    , expiryKeep                    = "Keep current"
    , expiryNever                   = "No expiry"
    , expiry24h                     = "24 hours"
    , expiry7d                      = "7 days"
    , expiry30d                     = "30 days"
    , currentExpiresLabel           = "Current expiry: "
    , currentExpiresNever           = "No expiration"
    , passcodeLabel                 = "Passcode (optional, 4+ chars)"
    , passcodePlaceholderNew        = "Leave blank to share without a passcode"
    , passcodePlaceholderReplace    = "Enter a new passcode only if changing it"
    , passcodeHint                  = "Passcodes are hashed with Argon2id on the server and protected by rate limiting."
    , clearPasscodeLabel            = "Remove existing passcode protection"
    , actionCreateShare             = "Create share link"
    , actionUpdateShare             = "Save share settings"
    , actionSavingShare             = "Saving..."
    , actionRotateLink              = "Rotate link"
    , actionRotateLinkConfirm       = "Confirm rotate (invalidates old link)"
    , rotateConfirmPrompt           = "Generating a new random URL immediately invalidates the current public link. Continue?"
    , actionStopSharing             = "Stop sharing"
    , actionStopSharingConfirm      = "Confirm stop sharing"
    , stopConfirmPrompt             = "Stopping sharing immediately disables public access to this link. Continue?"
    , noticeShareCreated            = "Created read-only public share link."
    , noticeShareUpdated            = "Updated public share link settings."
    , noticeShareRotated            = "Rotated public share link and invalidated the previous URL."
    , noticeShareStopped            = "Stopped public sharing for this document."
    , noticeShareUrlCopied          = "Copied public share URL to clipboard."
    , errShareRequiresOnline        = "Managing public share links requires an online connection and a saved server document."
    , errShareTrashedDocument       = "Trashed documents cannot be shared. Restore the document first."
    , errShareCopyFailed            = "Failed to copy to clipboard. Copy the URL manually from the field above."
    , publicReadOnlyBadge           = "Read-only share"
    , publicActionOpenApp           = "Open TamaTsuzura"
    , publicActionToggleWriting     = "Vertical"
    , publicActionToggleWritingH    = "Horizontal"
    , publicActionToggleWritingAria = "Toggle horizontal or vertical writing direction"
    , publicLoadingMessage          = "Loading shared document..."
    , publicNotFoundTitle           = "Shared document not found"
    , publicNotFoundMessage         = "This public link is invalid, has been revoked, or has expired."
    , publicLoadErrorTitle          = "Could not load shared document"
    , publicActionRetry             = "Retry"
    , publicPasscodeTitle           = "Passcode-protected shared document"
    , publicPasscodeLead            = "Enter the passcode provided by the author to view this document."
    , publicPasscodeLabel           = "Passcode"
    , publicPasscodePlaceholder     = "Enter passcode"
    , publicActionUnlock            = "View document"
    , publicUnlocking               = "Verifying..."
    , publicInvalidPasscode         = "Incorrect passcode."
    , publicUpdatedLabel            = "Updated: "
    , publicExpiresLabel            = "Expires: "
    , valShareTokenInvalid          = "Invalid share token format"
    , valSharePasscodeEmpty         = "Enter a passcode"
    , valSharePasscodeTooShort      = "Passcode too short"
    , valSharePasscodeTooLong       = "Passcode exceeds maximum byte length"
    , valSharePasscodeNullChar      = "Passcode must not contain NUL characters"
    , valShareExpiryInPast          = "Expiration time must be in the future"
    }
