{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | 保存前差分・履歴検索・ドラフトセンター・3-way マージ UI の日英メッセージカタログ。
module TamaTsuzura.Client.I18n.Revisions
    ( DiffUiMessages(..)
    , jaDiffUiMessages
    , enDiffUiMessages
    ) where

import           Data.Text (Text)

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
    , historyActionPrune            :: !Text
      -- ^ リビジョン履歴パネル／設定内訳: 過去リビジョン削除モーダルを開くボタン (M93)
    , historyActionPruneBefore      :: !Text
      -- ^ リビジョン詳細: 選択中の版より古い履歴を削除するボタン (M93)
    , pruneModalTitle               :: !Text
      -- ^ 過去リビジョン削除モーダル見出し
    , pruneModalLead                :: !Text
      -- ^ 過去リビジョン削除モーダルの説明文
    , pruneModeGroupAria            :: !Text
      -- ^ 保持基準プリセット選択グループの aria-label
    , prunePresetKeep1              :: !Text
      -- ^ プリセット: 最新版のみ残す (1 版)
    , prunePresetKeep5              :: !Text
      -- ^ プリセット: 直近 5 版を残す
    , prunePresetKeep10             :: !Text
      -- ^ プリセット: 直近 10 版を残す
    , prunePresetKeep20             :: !Text
      -- ^ プリセット: 直近 20 版を残す
    , pruneCustomKeepLabel          :: !Text
      -- ^ カスタム保持件数入力ラベル
    , pruneCustomKeepApply          :: !Text
      -- ^ カスタム保持件数適用ボタン
    , pruneCustomKeepInvalid        :: !Text
      -- ^ カスタム保持件数バリデーションエラー
    , prunePreviewLoading           :: !Text
      -- ^ 削除見積もり読み込み中表示
    , prunePreviewNothing           :: !Text
      -- ^ 削除対象が 0 件のときの案内
    , pruneCautionIrreversible      :: !Text
      -- ^ 削除は取り消せないこと・SQLite 空き領域再利用／管理 CLI vacuum 案内
    , pruneActionConfirm            :: !Text
      -- ^ 本削除の確定ボタン
    , pruneActionExecuting          :: !Text
      -- ^ 本削除の実行中表示
    } deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show DiffUiMessages
#endif

-- | 日本語の差分・履歴・ドラフトセンター UI 文言カタログ。
jaDiffUiMessages :: DiffUiMessages
jaDiffUiMessages = DiffUiMessages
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
    , historyActionPrune            = "履歴を整理"
    , historyActionPruneBefore      = "この版より前を削除"
    , pruneModalTitle               = "過去リビジョンの削除"
    , pruneModalLead                = "古い過去リビジョンを削除してデータ使用量を削減します。最新版は常に保護され、残存リビジョンの閲覧・比較・復元はそのまま維持されます。"
    , pruneModeGroupAria            = "残すリビジョン件数の選択"
    , prunePresetKeep1              = "最新版のみ残す (1版)"
    , prunePresetKeep5              = "直近 5 版を残す"
    , prunePresetKeep10             = "直近 10 版を残す"
    , prunePresetKeep20             = "直近 20 版を残す"
    , pruneCustomKeepLabel          = "残す件数を指定"
    , pruneCustomKeepApply          = "見積もりを更新"
    , pruneCustomKeepInvalid        = "残すリビジョン件数は 1〜1000000 の整数で入力してください。"
    , prunePreviewLoading           = "削除対象と削減見込みを計算中..."
    , prunePreviewNothing           = "この条件で削除対象となる過去リビジョンはありません。"
    , pruneCautionIrreversible      = "削除された過去リビジョンは元に戻せません。削除後の空き領域は以降の書き込みで再利用されます（SQLite ファイル自体を縮小するには管理 CLI の vacuum を実行してください）。"
    , pruneActionConfirm            = "過去リビジョンを削除"
    , pruneActionExecuting          = "削除中..."
    }

-- | 英語の差分・履歴・ドラフトセンター UI 文言カタログ。
enDiffUiMessages :: DiffUiMessages
enDiffUiMessages = DiffUiMessages
    { actionOpenDiffBeforeSave      = "Review Diff"
    , actionOpenDiffBeforeSaveTitle = "Review diff between last saved version and current unsaved draft"
    , saveDiffModalTitle            = "Diff Before Save"
    , saveDiffModalLead             = "Review changes since the last saved revision and save directly."
    , saveDiffOfflineLead           = "Offline: review diff against cached version and queue for sync."
    , saveDiffNoChanges             = "No changes since the last save."
    , saveDiffBodyUnchanged         = "No body changes (only metadata changed)."
    , saveDiffMetaHeading           = "Metadata changes"
    , saveDiffMetaTitle             = "Title"
    , saveDiffMetaFormat            = "Format"
    , saveDiffMetaFolder            = "Folder"
    , saveDiffMetaTags              = "Tags"
    , saveDiffMetaRootFolder        = "(Root)"
    , saveDiffMetaNoTags            = "(none)"
    , actionSaveFromDiff            = "Save these changes"
    , actionSaveFromDiffOffline     = "Save offline"
    , diffModeGroupAria             = "Diff layout"
    , diffModeUnifiedLabel          = "Unified"
    , diffModeSideBySideLabel       = "Side-by-Side"
    , diffModeSbsDisabledTitle      = "Automatically switches to Unified on narrow (< 900px) or Compact layouts"
    , diffModeFallbackNote          = "Using Unified view on narrow/compact layout"
    , diffContextLabel              = "Context"
    , diffContextOptZero            = "Changes only (0)"
    , diffContextOptThree           = "3 lines (default)"
    , diffContextOptFive            = "5 lines"
    , diffContextOptTen             = "10 lines"
    , diffContextOptTwenty          = "20 lines"
    , diffContextOptFifty           = "50 lines"
    , diffContextOptFull            = "Full file"
    , diffStatsLinesUnit            = " lines"
    , diffSbsOldHeader              = "Before"
    , diffSbsNewHeader              = "After"
    , cmdOpenDiffBeforeSave         = "Review diff before saving"
    , cmdOpenDiffBeforeSaveDesc     = "Inspect changes since the last save and commit"
    , saveDiffNoteLabel             = "Revision note (optional)"
    , saveDiffNotePlaceholder       = "Summary of changes (e.g. Revised Ch. 2 dialogue)"
    , saveDiffLabelLabel            = "Snapshot label (optional)"
    , saveDiffLabelPlaceholder      = "e.g. First draft / v1.0"
    , saveDiffMetaOnlyNoRevHint     = "Folder/tag-only edits do not create a new revision, so note and snapshot label are not attached."
    , historySearchPlaceholder      = "Search title, note, or label..."
    , historySearchAria             = "Search revision history"
    , historySearchSubmit           = "Search"
    , historySearchClear            = "Clear"
    , historyNamedOnlyLabel         = "Named only"
    , historyFilteredEmpty          = "No matching revisions."
    , historyTabDraftDiff           = "vs. Draft"
    , historyDraftDiffTargetLabel   = "Current draft"
    , historyDraftDiffHeading       = "Selected revision -> Current draft"
    , historyDraftDiffUnchanged     = "Selected revision matches the current draft."
    , historyDraftDiffBodyUnchanged = "Body matches the selected revision (only title or format differs)."
    , historyDraftDiffRefresh       = "Recalculate from draft"
    , historyEditMetaAction         = "Edit note/label"
    , historyEditMetaSave           = "Save note/label"
    , historyEditMetaSaving         = "Saving..."
    , historyNoteLabel              = "Note"
    , historySnapshotLabel          = "Snapshot"
    , historyActionFork             = "Fork as new doc"
    , historyActionForking          = "Forking..."
    , historyActionCopyBody         = "Copy body"
    , historyActionExportBody       = "Download"
    , historyForkTitleSuffixPrefix  = " (forked from r"
    , historyForkTitleSuffixSuffix  = ")"
    , historyForkDefaultNoteSuffix  = " (forked)"
    , noticeRevisionMetaSaved       = "Saved revision note and snapshot label."
    , noticeRevisionForked          = "Created a new document from the selected revision."
    , noticeRevisionBodyCopied      = "Copied revision body to clipboard."
    , valRevisionNoteEmpty          = "Revision note is empty"
    , valRevisionNoteTooLong        = "Revision note exceeds maximum length"
    , valRevisionNoteControlChar    = "Revision note cannot contain line breaks or control characters"
    , valSnapshotLabelEmpty         = "Snapshot label is empty"
    , valSnapshotLabelTooLong       = "Snapshot label exceeds maximum length"
    , valSnapshotLabelControlChar   = "Snapshot label cannot contain line breaks or control characters"
    , actionOpenDraftCenter         = "Drafts"
    , actionOpenDraftCenterAria     = "Open Draft Center (unsaved drafts, pending queue, conflicts)"
    , cmdOpenDraftCenter            = "Open Draft Center"
    , cmdOpenDraftCenterDesc        = "Inspect, sync, or discard unsaved drafts, pending saves, and conflicts across all folders"
    , draftCenterTitle              = "Draft Center"
    , draftCenterLead               = "Review, sync, or discard unsaved local drafts, orphaned drafts, pending offline saves, and sync conflicts across all folders."
    , draftCenterEmpty              = "No unsaved drafts, pending saves, or conflicts. Everything is up to date."
    , draftCenterStatDrafts         = "Unsaved drafts"
    , draftCenterStatOrphans        = "Orphaned"
    , draftCenterStatPending        = "Pending sync"
    , draftCenterStatConflicts      = "Conflicts"
    , draftCenterSecDrafts          = "Unsaved Local Drafts"
    , draftCenterSecOrphans         = "Orphaned Drafts (deleted on server)"
    , draftCenterSecPending         = "Pending Save Queue (saved offline)"
    , draftCenterSecConflicts       = "Sync Conflicts (action required)"
    , draftCenterCurrentBadge       = "Open"
    , draftCenterLocalCreateBadge   = "New local"
    , draftCenterActionOpen         = "Open"
    , draftCenterActionDiscard      = "Discard"
    , draftCenterActionSyncAll      = "Sync all now"
    , draftCenterActionDiscardAll   = "Discard all unsaved drafts"
    , draftCenterConfirmDiscardAll  = "Confirm discard all"
    , noticeDraftsAllDiscarded      = "Discarded all unsaved local drafts."
    , noticeDraftDiscardedOne       = "Discarded unsaved local draft."
    , mergeTabResolveLabel          = "Resolve"
    , mergeTabPreviewLabel          = "Preview"
    , mergeCompareOursTheirsLabel   = "Local vs Server"
    , mergeCompareFromBaseLabel     = "Compare from Base"
    , mergeCompareBaseToOursLabel   = "Base -> Local changes"
    , mergeCompareBaseToTheirsLabel = "Base -> Server changes"
    , mergePreviewVsServerLabel     = "Diff vs Server latest"
    , mergePreviewVsBaseLabel       = "Diff vs Base"
    , mergePreviewUnresolvedWarn    = "Unresolved conflict blocks remain (conflict markers are shown provisionally in preview)."
    , mergePreviewNoDiff            = "Merged result matches the comparison baseline."
    , mergeActionPrevConflict       = "Prev conflict"
    , mergeActionNextConflictStep   = "Next conflict"
    , mergeKeyboardGuide            = "Keys: N/P (or Alt+↓/↑) navigate · 1:Local 2:Server 3:Both(L->S) 4:Both(S->L) 5:Base · E:Manual edit"
    , mergeCustomInsertOurs         = "Insert Local"
    , mergeCustomInsertTheirs       = "Insert Server"
    , mergeCustomInsertBoth         = "Insert Both"
    , mergeCustomInsertBase         = "Insert Base"
    , mergeActionSaveAsNew          = "Save as new doc"
    , mergeActionSavingAsNew        = "Saving as new..."
    , mergeSaveAsNewTitleSuffix     = " (Merged)"
    , mergeSaveAsNewNoteSuffix      = " — saved 3-way merge result as new document"
    , noticeMergeSavedAsNew         = "Saved 3-way merge result as a new document."
    , displayIdleAutoSaveLabel      = "Idle auto-save"
    , displayIdleAutoSaveHint       = "Off by default (explicit save only). When enabled, automatically saves unsaved changes after idle timeout."
    , displayIdleAutoSaveOff        = "Off"
    , displayIdleAutoSave30s        = "30s"
    , displayIdleAutoSave60s        = "60s"
    , displayIdleAutoSave120s       = "2m"
    , idleAutoSaveRevisionNote      = "Idle auto-save"
    , historyActionPrune            = "Prune history"
    , historyActionPruneBefore      = "Delete older"
    , pruneModalTitle               = "Prune Past Revisions"
    , pruneModalLead                = "Delete older revisions to reduce storage usage. The latest revision is always preserved, and remaining revisions stay viewable, comparable, and restorable."
    , pruneModeGroupAria            = "Select how many revisions to keep"
    , prunePresetKeep1              = "Latest only (1)"
    , prunePresetKeep5              = "Keep latest 5"
    , prunePresetKeep10             = "Keep latest 10"
    , prunePresetKeep20             = "Keep latest 20"
    , pruneCustomKeepLabel          = "Custom keep count"
    , pruneCustomKeepApply          = "Update estimate"
    , pruneCustomKeepInvalid        = "Enter an integer between 1 and 1000000."
    , prunePreviewLoading           = "Calculating deletion impact..."
    , prunePreviewNothing           = "No past revisions match this condition."
    , pruneCautionIrreversible      = "Deleted revisions cannot be recovered. Freed SQLite pages are reused on future writes (run 'tamatsuzura-admin vacuum' to shrink the physical database file)."
    , pruneActionConfirm            = "Delete past revisions"
    , pruneActionExecuting          = "Deleting..."
    }
