{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | エディタツール・執筆統計・ショートカット・キーボードマクロ UI の日英メッセージカタログ。
module TamaTsuzura.Client.I18n.Editor
    ( EditorToolsUiMessages(..)
    , WritingStatsUiMessages(..)
    , ShortcutUiMessages(..)
    , MacroUiMessages(..)
    , jaEditorToolsUiMessages
    , enEditorToolsUiMessages
    , jaWritingStatsUiMessages
    , enWritingStatsUiMessages
    , jaShortcutUiMessages
    , enShortcutUiMessages
    , jaMacroUiMessages
    , enMacroUiMessages
    ) where

import           Data.Text (Text)

-- | 不可視文字可視化・コード折りたたみ・ライブアウトライン UI 用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data EditorToolsUiMessages = EditorToolsUiMessages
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
    , backlinksTruncatedNote          :: !Text
      -- ^ 上限件数超過によりバックリンク一覧が切り詰められた際の補足案内 (M80 RF-API-06)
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
    , settingsModalTitle              :: !Text
      -- ^ 統合設定モーダルのタイトル (M78 RF-UI-01)
    , settingsTablistAria             :: !Text
      -- ^ 統合設定モーダルのタブバー aria-label (M78 RF-UI-01)
    , settingsTabDisplay              :: !Text
      -- ^ 統合設定タブ: 表示・執筆 (M78 RF-UI-01)
    , settingsTabExtensions           :: !Text
      -- ^ 統合設定タブ: 拡張機能 (M78 RF-UI-01)
    , settingsTabShortcuts            :: !Text
      -- ^ 統合設定タブ: ショートカット (M78 RF-UI-01)
    , settingsTabAccount              :: !Text
      -- ^ 統合設定タブ: アカウント・同期 (M78 RF-UI-01)
    , settingsTabAbout                :: !Text
      -- ^ 統合設定タブ: アプリ情報 (M78 RF-UI-01)
    , settingsSecAppearance           :: !Text
      -- ^ 設定内見出し: 外観・レイアウト (M78 RF-UI-01)
    , settingsSecWriting              :: !Text
      -- ^ 設定内見出し: 執筆・エディタ (M78 RF-UI-01)
    , settingsSecPreview              :: !Text
      -- ^ 設定内見出し: プレビュー・執筆統計 (M78 RF-UI-01)
    , settingsSyncShortcutHint        :: !Text
      -- ^ 表示タブ内の同期設定ショートカット案内 (M78 RF-UI-01)
    , settingsSyncShortcutAction      :: !Text
      -- ^ 表示タブ内からアカウント・同期タブへ移動するボタン (M78 RF-UI-01)
    , settingsActionOpen              :: !Text
      -- ^ ヘッダの統合設定ボタンラベル (M78 RF-UI-01)
    , headerThemeCycleAria            :: !Text
      -- ^ ヘッダのクイックテーマ切替ボタン aria-label (M78 RF-UI-01)
    , actionUnifiedLauncher           :: !Text
      -- ^ 一本化ランチャーボタンラベル (M78 RF-UI-02)
    , actionUnifiedLauncherAria       :: !Text
      -- ^ 一本化ランチャーボタン aria-label (M78 RF-UI-02)
    , actionExportUnified             :: !Text
      -- ^ 文書単位エクスポート・形式変換統一ボタンラベル (M78 RF-UI-02)
    , actionBackupImportUnified       :: !Text
      -- ^ ワークスペース単位バックアップ・取込統一ボタンラベル (M78 RF-UI-02)
    , inspectorDrawerAria             :: !Text
      -- ^ 共通文書インスペクタドロワーの aria-label (M78 RF-UI-03)
    , inspectorToggleLabel            :: !Text
      -- ^ ツールバーの共通文書インスペクタ開閉ボタンラベル (M78 RF-UI-03)
    , inspectorTablistAria            :: !Text
      -- ^ 共通文書インスペクタのタブリスト aria-label (M78 RF-UI-03)
    , inspectorTabOutline             :: !Text
      -- ^ 文書インスペクタタブ: アウトライン (M78 RF-UI-03)
    , inspectorTabOrganize            :: !Text
      -- ^ 文書インスペクタタブ: 整理・リンク (M78 RF-UI-03)
    , inspectorTabDiagnostics         :: !Text
      -- ^ 文書インスペクタタブ: 校正 (M78 RF-UI-03)
    , inspectorCloseAria              :: !Text
      -- ^ 文書インスペクタを閉じるボタン aria-label (M78 RF-UI-03)
    , inspectorOutlinePlainTextHint   :: !Text
      -- ^ プレーンテキスト文書でアウトラインタブを選択した際の案内 (M78 RF-UI-03)
    , macroRepeatSectionTitle         :: !Text
      -- ^ マクロ管理モーダル内へ統合された繰り返し再生セクション見出し (M78 RF-UI-02)
    , actionMacroManagerUnified       :: !Text
      -- ^ ツールバーメニューのマクロ管理・繰返再生統一ボタンラベル (M78 RF-UI-02)
    , actionSaveSwrQueued             :: !Text
      -- ^ SWR セッション確認完了待ちの保存予約中ボタンラベル (M85 P-SYNC-03)
    , stateSwrVerifying               :: !Text
      -- ^ SWR セッション確認中ピルラベル (M85 P-SYNC-03)
    , tooltipSwrVerifying             :: !Text
      -- ^ SWR セッション確認中に一時ロックされる操作への補足ツールチップ (M85 P-SYNC-03)
    , actionResumeTyping              :: !Text
      -- ^ メモリ破棄復帰後に前回フォーカス済みエディタへ 1 タップで入力を再開するフローティングチップラベル (M85 P-STATE-05)
    } deriving (Eq)

-- | 執筆統計詳細ポップオーバー・選択文字数・原稿用紙換算・目標進捗 UI 用の独立文言レコード。
-- 巨大な 'UiMessages' へ直接フィールドを増やすことによる GHC Wasm バイナリ肥大化を避けるため分離している。
data WritingStatsUiMessages = WritingStatsUiMessages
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

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show EditorToolsUiMessages
deriving instance Show WritingStatsUiMessages
deriving instance Show ShortcutUiMessages
deriving instance Show MacroUiMessages
#endif

-- | 日本語のエディタツール UI 文言カタログ。
jaEditorToolsUiMessages :: EditorToolsUiMessages
jaEditorToolsUiMessages = EditorToolsUiMessages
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
    , backlinksTruncatedNote          = "上限（200件）を超えるバックリンクがあるため、最新200件のみ表示しています。"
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
    , settingsModalTitle              = "設定"
    , settingsTablistAria             = "設定カテゴリ"
    , settingsTabDisplay              = "表示・執筆"
    , settingsTabExtensions           = "拡張機能"
    , settingsTabShortcuts            = "ショートカット"
    , settingsTabAccount              = "アカウント・同期"
    , settingsTabAbout                = "アプリ情報"
    , settingsSecAppearance           = "外観・レイアウト"
    , settingsSecWriting              = "執筆・エディタ"
    , settingsSecPreview              = "プレビュー・執筆統計"
    , settingsSyncShortcutHint        = "マルチ端末同期の設定は「アカウント・同期」タブで変更できます。"
    , settingsSyncShortcutAction      = "同期設定を開く"
    , settingsActionOpen              = "設定"
    , headerThemeCycleAria            = "配色テーマを切り替え"
    , actionUnifiedLauncher           = "検索・コマンド"
    , actionUnifiedLauncherAria       = "文書クイック切替・コマンドパレットを開く"
    , actionExportUnified             = "エクスポート・変換"
    , actionBackupImportUnified       = "バックアップ・取込"
    , inspectorDrawerAria             = "文書インスペクタ"
    , inspectorToggleLabel            = "インスペクタ"
    , inspectorTablistAria            = "文書インスペクタのタブ"
    , inspectorTabOutline             = "アウトライン"
    , inspectorTabOrganize            = "整理・リンク"
    , inspectorTabDiagnostics         = "校正"
    , inspectorCloseAria              = "文書インスペクタを閉じる"
    , inspectorOutlinePlainTextHint   = "アウトラインは Markdown 文書で利用できます。"
    , macroRepeatSectionTitle         = "回数指定・末尾まで繰り返し再生"
    , actionMacroManagerUnified       = "マクロ管理・繰返"
    , actionSaveSwrQueued             = "確認後に保存…"
    , stateSwrVerifying               = "確認中…"
    , tooltipSwrVerifying             = "セッション確認中です（完了後に操作できます）"
    , actionResumeTyping              = "続きを入力"
    }

-- | 英語のエディタツール UI 文言カタログ。
enEditorToolsUiMessages :: EditorToolsUiMessages
enEditorToolsUiMessages = EditorToolsUiMessages
    { displayInvisiblesLabel          = "Invisibles"
    , displayInvisiblesOff            = "Hide"
    , displayInvisiblesOn             = "Show"
    , actionFoldAll                   = "Fold all"
    , actionFoldAllTitle              = "Fold all headings and code blocks"
    , actionUnfoldAll                 = "Unfold all"
    , actionUnfoldAllTitle            = "Unfold all folded regions"
    , actionToggleOutline             = "Outline"
    , actionCloseOutline              = "Close outline"
    , outlinePanelHeading             = "Outline"
    , outlinePanelAriaLabel           = "Heading outline"
    , outlineEmptyHint                = "No headings (# to ######)."
    , outlineUntitledHeading          = "(Untitled heading)"
    , outlineLinePrefix               = "L"
    , outlineCharCountUnit            = " ch"
    , shortcutLabelToggleOutline      = "Toggle outline panel"
    , displayAdvancedToggle           = "Advanced"
    , displayFontFamilyLabel          = "Font"
    , displayFontMono                 = "Mono"
    , displayFontSans                 = "Sans"
    , displayFontSerif                = "Serif"
    , displayLineHeightLabel          = "Line height"
    , displayLineHeightTight          = "Tight"
    , displayLineHeightNormal         = "Normal"
    , displayLineHeightRelaxed        = "Relaxed"
    , displayContentWidthLabel        = "Width"
    , displayWidthFull                = "Full"
    , displayWidthReadable            = "Readable"
    , displayLineNumbersLabel         = "Line nums"
    , displayLineNumbersOn            = "Show"
    , displayLineNumbersOff           = "Hide"
    , displayLineWrapLabel            = "Wrap"
    , displayTypewriterLabel          = "Typewriter"
    , displayTypewriterAria           = "Typewriter scroll"
    , displayToggleOn                 = "ON"
    , displayToggleOff                = "OFF"
    , actionToggleZenMode             = "Zen"
    , actionToggleZenModeTitle        = "Toggle Zen focus mode"
    , actionExitZenMode               = "Exit Zen (Esc)"
    , actionExitZenModeCompact        = "Exit Zen"
    , actionExitZenModeAria           = "Exit Zen focus mode"
    , shortcutLabelToggleZenMode      = "Toggle Zen focus mode"
    , actionCollapseSidebar           = "Collapse sidebar"
    , actionExpandSidebar             = "Expand sidebar"
    , actionSidebarShort              = "Sidebar"
    , displayScrollSyncLabel          = "Scroll sync"
    , actionScrollSyncShort           = "Sync"
    , actionScrollSyncAria            = "Sync editor and preview scrolling"
    , splitResizerAriaLabel           = "Resize editor and preview split ratio"
    , splitResizerTitle               = "Drag to resize; double-click to reset to 50:50"
    , displayPreviewWritingLabel      = "Writing mode"
    , displayWritingHorizontal        = "Horizontal"
    , displayWritingVertical          = "Vertical"
    , displayRememberViewModeLabel    = "Remember view"
    , displayRememberViewModeHint     = "Remembers each document's last view mode (Edit / Split / Preview) locally on this device only (not synced)"
    , displayRememberViewModeOn       = "Remember"
    , displayRememberViewModeOff      = "Always Edit"
    , displayMarkdownGfmBreaksLabel   = "MD line breaks"
    , displayMarkdownGfmBreaksHint    = "Render single newlines inside Markdown paragraphs as hard breaks (off suppresses extra spaces between CJK characters)"
    , displayMarkdownGfmBreaksOff     = "Standard"
    , displayMarkdownGfmBreaksOn      = "Hard breaks"
    , displayVerticalIndentLabel      = "Vertical indent"
    , displayVerticalIndentHint       = "Indents paragraphs by 1 em in vertical preview (auto-skips dialogue brackets and fullwidth spaces)"
    , displayVerticalIndentOff        = "Off"
    , displayVerticalIndentOn         = "1-em indent"
    , previewTaskMarkDoneAria         = "Mark task complete"
    , previewTaskMarkUndoneAria       = "Mark task incomplete"
    , actionVerticalPreview           = "Vertical"
    , actionVerticalPreviewCompact    = "Vert"
    , actionVerticalPreviewAria       = "Toggle vertical preview"
    , actionScrollSyncPausedVertical  = "Scroll sync is paused in vertical preview (click-to-jump still works)"
    , exportHtmlWritingLabel          = "HTML writing direction"
    , exportHtmlWritingHorizontal     = "Horizontal (standard)"
    , exportHtmlWritingVertical       = "Vertical (Japanese novel / prose)"
    , shortcutLabelQuickSwitcher      = "Document Quick Switcher"
    , shortcutNoteQuickSwitcher       = "Preserves native browser print (Ctrl+P / ⌘P). Customize to any key or open from the header/list."
    , actionPrintDocument             = "Print"
    , noticePrintEditModeLongHint     = "Printing long documents in Edit mode may omit off-screen lines. Use Preview/Split mode or HTML export for full-document printing."
    , skipToMainContent               = "Skip to main content"
    , tablistAuthModeAria             = "Switch authentication mode"
    , tablistStatusAria               = "Switch document list"
    , tablistEditorModeAria           = "Switch editor view mode"
    , tablistRevisionDetailAria       = "Switch revision detail tab"
    , backlinksSectionTitle           = "Backlinks (linking to this doc)"
    , backlinksLoading                = "Loading backlinks..."
    , backlinksEmpty                  = "No other documents link here yet."
    , backlinksOfflineBadge           = "Offline cache"
    , backlinksRefreshLabel           = "Reload"
    , backlinksTruncatedNote          = "Showing the 200 most recent backlinks (more exist)."
    , backlinksUnresolvedNoticePrefix = "Linked document not found: "
    , exportPreviewHeading            = "Converted Output Preview"
    , exportPreviewTruncatedPrefix    = " (showing first "
    , exportPreviewTruncatedSuffix    = " chars)"
    , exportWarningsHeading           = "Publishing Compatibility Check"
    , actionCopyRichHtml              = "Copy rich text (HTML)"
    , actionCopyHtmlSource            = "Copy HTML source"
    , noticeRichHtmlCopied            = "Copied rich text (HTML) to clipboard."
    , extQuickBarConfigTitle          = "Extension Quick Bar Layout"
    , extQuickBarConfigHint           = "Pin and reorder any commands from enabled extensions on the quick bar."
    , extQuickBarDefaultBadge         = "Default (first command per ext)"
    , extQuickBarCustomBadge          = "Custom layout"
    , extQuickBarEmptyHint            = "No pinned commands. Click \"Pin to bar\" on any command below or click \"Reset default\"."
    , extQuickBarResetLabel           = "Reset default"
    , extQuickBarPinLabel             = "Pin to bar"
    , extQuickBarPinnedLabel          = "Pinned"
    , extQuickBarMoveUpAria           = "Move left on quick bar"
    , extQuickBarMoveDownAria         = "Move right on quick bar"
    , extQuickBarUnpinAria            = "Unpin from quick bar"
    , extQuickBarMaxLimitErr          = "You can pin up to 32 commands on the quick bar."
    , extCatLint                      = "Lint & Proofread"
    , extSaveHookToggleLabel          = "Run on save"
    , extSaveHookActiveBadge          = "On save"
    , extSaveHookMaxLimitErr          = "You can enable up to 16 format-on-save commands."
    , extParamPromptOpenLabel         = "Run with args"
    , extParamPromptTitlePrefix       = "Run with parameters: "
    , extParamPromptRunLabel          = "Run"
    , lintPanelTitle                  = "Lint Diagnostics"
    , lintPanelEmpty                  = "No issues found."
    , lintPanelRerunLabel             = "Recheck"
    , lintPanelFixAllLabel            = "Fix all"
    , lintPanelClearLabel             = "Clear"
    , lintPanelCloseLabel             = "Close"
    , lintBadgeError                  = "Error"
    , lintBadgeWarning                = "Warning"
    , lintBadgeInfo                   = "Info"
    , lintJumpAriaPrefix              = "Jump to diagnostic: "
    , lintStatusBarPrefix             = "Lint: "
    , lintNoticeFixApplied            = "Applied quick fix."
    , lintNoticeFixAllPrefix          = "Applied "
    , lintNoticeFixAllSuffix          = " quick fix(es)."
    , overflowCatViewNav              = "View & Navigation"
    , overflowCatEditTools            = "Edit & Tools"
    , overflowCatMacros               = "Macros"
    , overflowCatExportPrint          = "Export & Print"
    , overflowCatDocActions           = "Document"
    , actionCloseAdvancedSettings     = "Close"
    , actionCloseAdvancedSettingsAria = "Close advanced display settings"
    , listBottomBarAria               = "Document list action bar"
    , actionQuickSwitcherCompact      = "Switch"
    , kbAccessoryQuickActionsAria     = "Quick actions"
    , kbAccessorySearchAria           = "Open Find in document"
    , actionSearchCompact             = "Find"
    , kbAccessoryPreviewAria          = "Switch to Preview"
    , displayThemeSepia               = "Sepia"
    , displayThemeHighContrast        = "High Contrast"
    , displayFontXLarge               = "XL"
    , displayLocaleLabel              = "Language"
    , displayLocaleAuto               = "Auto"
    , displayLocaleJa                 = "日本語"
    , displayLocaleEn                 = "English"
    , cmdCycleLocale                  = "Cycle UI language"
    , cmdCycleLocaleDesc              = "Cycle UI language: Auto -> Japanese -> English"
    , mdTocHeading                    = "Table of Contents"
    , mdFrontmatterAria               = "Document metadata"
    , mdFootnotesAria                 = "Footnotes"
    , mdFootnoteBackAria              = "Back to footnote reference"
    , mdBrokenWikiLinkPrefix          = "Unmatched document link: "
    , settingsModalTitle              = "Settings"
    , settingsTablistAria             = "Settings sections"
    , settingsTabDisplay              = "Display & Writing"
    , settingsTabExtensions           = "Extensions"
    , settingsTabShortcuts            = "Shortcuts"
    , settingsTabAccount              = "Account & Sync"
    , settingsTabAbout                = "About"
    , settingsSecAppearance           = "Appearance & Layout"
    , settingsSecWriting              = "Writing & Editor"
    , settingsSecPreview              = "Preview & Writing Stats"
    , settingsSyncShortcutHint        = "Manage multi-device sync preferences in the Account & Sync tab."
    , settingsSyncShortcutAction      = "Open Sync Settings"
    , settingsActionOpen              = "Settings"
    , headerThemeCycleAria            = "Cycle color theme"
    , actionUnifiedLauncher           = "Quick Open"
    , actionUnifiedLauncherAria       = "Open Quick Switcher & Command Palette"
    , actionExportUnified             = "Export / Convert"
    , actionBackupImportUnified       = "Backup & Import"
    , inspectorDrawerAria             = "Document Inspector"
    , inspectorToggleLabel            = "Inspector"
    , inspectorTablistAria            = "Document inspector tabs"
    , inspectorTabOutline             = "Outline"
    , inspectorTabOrganize            = "Organize & Links"
    , inspectorTabDiagnostics         = "Diagnostics"
    , inspectorCloseAria              = "Close document inspector"
    , inspectorOutlinePlainTextHint   = "Outline is available for Markdown documents."
    , macroRepeatSectionTitle         = "Repeat Playback"
    , actionMacroManagerUnified       = "Macros & Repeat"
    , actionSaveSwrQueued             = "Saving after check..."
    , stateSwrVerifying               = "Verifying..."
    , tooltipSwrVerifying             = "Verifying session (available once confirmed)"
    , actionResumeTyping              = "Continue typing"
    }

-- | 日本語の執筆統計 UI 文言カタログ。
jaWritingStatsUiMessages :: WritingStatsUiMessages
jaWritingStatsUiMessages = WritingStatsUiMessages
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

-- | 英語の執筆統計 UI 文言カタログ。
enWritingStatsUiMessages :: WritingStatsUiMessages
enWritingStatsUiMessages = WritingStatsUiMessages
    { statsSelectionPrefix           = "Sel"
    , statsMultiCursorUnit           = " cursors"
    , statsDetailButtonAria          = "Show writing statistics details"
    , statsPopoverTitle              = "Writing Statistics"
    , statsCloseAria                 = "Close writing statistics"
    , statsRowSelection              = "Selected"
    , statsRowTotalChars             = "Total characters (incl. newlines)"
    , statsRowNoSpaceChars           = "Without spaces & newlines"
    , statsRowNetBodyChars           = "Net body (excl. markup & ruby)"
    , statsRowManuscript400          = "400-char manuscript (20x20)"
    , statsRowKanjiRatio             = "Kanji ratio"
    , statsRowDialogueRatio          = "Dialogue ratio"
    , statsRowReadingTime            = "Est. reading time"
    , statsSpeedLabel                = "Reading speed"
    , statsSpeedUnit                 = " chars/min"
    , statsSelectionManuscriptPrefix = " (manuscript "
    , statsSelectionManuscriptSuffix = ")"
    , statsManuscriptPageUnit        = " pp."
    , statsManuscriptLinesPrefix     = " ("
    , statsManuscriptLinesSuffix     = " lines)"
    , statsReadingApproxPrefix       = "~"
    , statsReadingMinUnit            = " min"
    , statsGoalLabel                 = "Character goal (this doc)"
    , statsGoalPlaceholder           = "e.g. 3000"
    , statsGoalApply                 = "Set"
    , statsGoalClear                 = "Clear"
    , statsGoalInvalidError          = "Enter an integer goal between 1 and 10,000,000."
    , statsGoalAchieved              = "Goal met"
    , statsGoalBasisNote             = "Based on net body characters (excl. markup & ruby)"
    }

-- | 日本語のショートカットカスタマイズ UI 文言カタログ。
jaShortcutUiMessages :: ShortcutUiMessages
jaShortcutUiMessages = ShortcutUiMessages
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

-- | 英語のショートカットカスタマイズ UI 文言カタログ。
enShortcutUiMessages :: ShortcutUiMessages
enShortcutUiMessages = ShortcutUiMessages
    { editorPlaceholderPlain          = "Start typing here"
    , editorPlaceholderOpenParen      = " ("
    , editorPlaceholderCloseParen     = ")"
    , editorPlaceholderSep            = " / "
    , editorPlaceholderSaveAction     = " Save"
    , editorPlaceholderFindAction     = " Find"
    , editorPlaceholderHelpAction     = " Shortcuts"
    , shortcutsEditModeEnter          = "Customize"
    , shortcutsEditModeDone           = "Done editing"
    , shortcutsResetAll               = "Reset all defaults"
    , shortcutsActionChange           = "Change"
    , shortcutsActionDisable          = "Disable"
    , shortcutsActionClear            = "Clear"
    , shortcutsActionResetOne         = "Reset"
    , shortcutsActionCancelRecord     = "Cancel"
    , shortcutsActionConfirmOverwrite = "Overwrite & apply"
    , shortcutsActionConfirmReset     = "Clear conflict & reset"
    , shortcutsResetConflictSuffix    = " is already bound to another action. Resetting will disable/clear the conflicting binding."
    , shortcutsResetAllConfirmPrompt  = "Reset all custom keyboard shortcuts back to defaults?"
    , shortcutsResetAllConfirmAction  = "Reset all"
    , shortcutsBadgeCustomized        = "Custom"
    , shortcutsBadgeDisabled          = "Disabled"
    , shortcutsBadgeFixed             = "Fixed"
    , shortcutsBadgeUnassigned        = "Unassigned"
    , shortcutsBadgeExtInactive       = "Ext off"
    , shortcutsRecordingPrompt        = "Press a key combo... (Esc to cancel)"
    , shortcutsSectionExtensions      = "Extension Commands"
    , shortcutsExtensionsEmpty        = "No assignable extension commands."
    , shortcutsConflictPrefix         = "Conflict: "
    , shortcutsConflictMid            = " is already assigned to "
    , shortcutsConflictSuffix         = ". Overwriting will disable/clear the conflicting binding."
    , shortcutsNoteIndentFixed        = "Tab / Shift+Tab are always kept as fixed indent controls."
    , errShortcutMissingModifier      = "Letter, digit, and symbol keys require a modifier (Ctrl / ⌘ / Alt+Shift)."
    , errShortcutAltOnly              = "Alt (Option) alone cannot be assigned."
    , errShortcutAltShiftMac          = "Option+Shift cannot be assigned on macOS to preserve special-character input."
    , errShortcutBracketMod           = "[ / ] can only be combined with Ctrl / ⌘ alone (no Shift/Alt)."
    , errShortcutReservedKey          = "This key combination is reserved by the browser or OS."
    , errShortcutUnsupportedKey       = "This key cannot be assigned as a shortcut: "
    , errShortcutInvalidKey           = "Invalid key specification."
    , shortcutLabelNewDocument        = "New document"
    , shortcutLabelDiffBeforeSave     = "Review diff before save"
    , shortcutLabelToggleVertical     = "Toggle vertical / horizontal preview"
    , shortcutLabelToggleSidebar      = "Toggle sidebar"
    , shortcutLabelFoldAll            = "Fold all"
    , shortcutLabelUnfoldAll          = "Unfold all"
    , shortcutLabelToggleHistory      = "Toggle revision history panel"
    , shortcutLabelToggleMetadata     = "Toggle organize panel (folder/tags)"
    , shortcutsSearchPlaceholder      = "Search by action or key..."
    , shortcutsModifiedOnlyLabel      = "Modified only"
    , shortcutsReverseLookupStart     = "Lookup key"
    , shortcutsReverseLookupWaiting   = "Press key to inspect... (Esc to cancel)"
    , shortcutsReverseLookupActivePfx = "Matching key: "
    , shortcutsReverseLookupClear     = "Clear lookup"
    , shortcutsFilterEmpty            = "No shortcuts match the filter."
    , shortcutsSectionMacros          = "Keyboard Macros (Direct Slot Replay)"
    , shortcutsMacrosEmpty            = "No recorded macro slots available to bind."
    , shortcutsTouchEnableExtKbd      = "Enable external keyboard editing"
    , shortcutsTouchExtKbdHint        = "Enable shortcut customization when using a Bluetooth or external keyboard."
    }

-- | 日本語のキーボードマクロ UI 文言カタログ。
jaMacroUiMessages :: MacroUiMessages
jaMacroUiMessages = MacroUiMessages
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

-- | 英語のキーボードマクロ UI 文言カタログ。
enMacroUiMessages :: MacroUiMessages
enMacroUiMessages = MacroUiMessages
    { shortcutsCatMacro            = "Keyboard Macros"
    , shortcutLabelToggleRecord    = "Start / stop macro recording"
    , shortcutLabelPlayOnce        = "Replay macro (once)"
    , shortcutLabelPlayRepeat      = "Repeat macro / replay to end"
    , shortcutLabelManager         = "Manage macros & switch slots"
    , quickSlotDefaultName         = "Quick Slot"
    , actionStartRecord            = "Record macro"
    , actionStopRecord             = "Stop recording"
    , actionPlayOnce               = "Replay macro"
    , actionPlayRepeat             = "Repeat macro"
    , actionOpenManager            = "Manage macros"
    , recIndicatorLabel            = "REC"
    , recStepsSuffix               = " steps"
    , repeatModalTitle             = "Repeat Keyboard Macro"
    , repeatModalLead              = "Repeats the selected macro slot from the current cursor position (the entire replay can be undone with a single Undo)."
    , repeatSlotLabel              = "Macro slot"
    , repeatCountLabel             = "Repeat count (1-10000)"
    , repeatUntilEndLabel          = "Repeat until end of document (last line)"
    , repeatActionRun              = "Run"
    , repeatActionCancel           = "Cancel"
    , managerModalTitle            = "Keyboard Macro Manager"
    , managerModalLead             = "Save, switch, edit, and replay recorded macros across multiple slots (stored per user)."
    , managerEmptyNotice           = "No macros recorded yet. Start recording from the editor."
    , managerBadgeActive           = "Active"
    , managerSaveNewTitle          = "Save current macro as named slot"
    , managerSaveNewPlaceholder    = "Slot name (e.g. Format bullets)"
    , managerActionSaveNew         = "Save as"
    , managerActionSelect          = "Use"
    , managerActionPlay            = "Play"
    , managerActionRepeat          = "Repeat"
    , managerActionRename          = "Rename"
    , managerActionRenameApply     = "Apply"
    , managerActionRenameCancel    = "Cancel"
    , managerActionDelete          = "Delete"
    , managerActionClose           = "Close"
    , managerPreviewLabel          = "Recorded steps"
    , noticeRecordStarted          = "Macro recording started. Stop recording to save steps."
    , noticeRecordStoppedPrefix    = "Macro saved ("
    , noticeRecordStoppedSuffix    = " steps)."
    , noticeRecordEmpty            = "Recording stopped with no steps recorded."
    , noticeRecordTruncatedSuffix  = " (step limit reached; extra steps omitted)"
    , noticeReplayCompletedPrefix  = "Macro replayed "
    , noticeReplayCompletedSuffix  = " time(s)."
    , noticeReplayReachedEndSuffix = " time(s) to the end of the document."
    , noticeReplayStalledSuffix    = " time(s), then stopped safely (no further progress)."
    , noticeReplaySearchWrapped    = " time(s), then stopped (search reached end of matches)."
    , noticeReplayMaxIterSuffix    = " time(s); stopped at safety limit."
    , noticeReplaySizeLimitSuffix  = " time(s); stopped at 5 MiB document size limit."
    , noticeReplayExtErrorPrefix   = "Macro stopped due to extension error: "
    , noticeReplayEmpty            = "No macro steps recorded to replay."
    , noticeCannotRecordReadOnly   = "Cannot record or replay macros in read-only or preview mode."
    , noticeSlotSaved              = "Saved new macro slot."
    , noticeSlotRenamed            = "Renamed macro slot."
    , noticeSlotDeleted            = "Deleted macro slot."
    , errSlotNameRequired          = "Please enter a slot name."
    , errSlotLimitReached          = "Reached maximum of 32 macro slots. Delete unused slots first."
    , errInvalidRepeatCount        = "Enter an integer repeat count between 1 and 10000."
    , managerActionDuplicate       = "Duplicate"
    , managerDuplicateCopySuffix   = " (Copy)"
    , managerDeleteConfirmPrefix   = "Delete \""
    , managerDeleteConfirmSuffix   = "\"? (Any assigned shortcut will also be cleared.)"
    , managerDeleteConfirmAction   = "Confirm delete"
    , managerStepMoveUpAria        = "Move step up"
    , managerStepMoveDownAria      = "Move step down"
    , managerStepDeleteAria        = "Delete step"
    , managerEmptyStepsHint        = "No steps."
    , actionCancelReplay           = "Stop"
    , replayingIndicatorLabel      = "Replaying macro..."
    , noticeSlotDuplicated         = "Duplicated macro slot."
    , noticeReplayCancelled        = "Macro replay cancelled."
    }
