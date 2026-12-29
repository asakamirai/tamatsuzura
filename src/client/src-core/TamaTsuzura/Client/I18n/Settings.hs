{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | バージョン情報・マルチ端末設定同期・ストレージ／セッション管理 UI の日英メッセージカタログ。
module TamaTsuzura.Client.I18n.Settings
    ( VersionUiMessages(..)
    , PrefsSyncUiMessages(..)
    , AccountStorageUiMessages(..)
    , jaVersionUiMessages
    , enVersionUiMessages
    , jaPrefsSyncUiMessages
    , enPrefsSyncUiMessages
    , jaAccountStorageUiMessages
    , enAccountStorageUiMessages
    ) where

import           Data.Text (Text)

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
    , versionSectionRuntimeDiag         :: !Text
      -- ^ 折りたたみ可能なパフォーマンス・メモリ診断セクション見出し (M83 P-PWA-05)
    , versionFieldWasmStreaming         :: !Text
      -- ^ 項目ラベル: Wasm 読込経路
    , versionValueDirectStream          :: !Text
      -- ^ Wasm 読込経路: 直接ストリーミング (V8 コードキャッシュ対応)
    , versionValueFallbackStream        :: !Text
      -- ^ Wasm 読込経路: フォールバック
    , versionFieldWasmCompile           :: !Text
      -- ^ 項目ラベル: Wasm インスタンス化
    , versionFieldEditorBridgeLoad      :: !Text
      -- ^ 項目ラベル: エディタ JS 読込
    , versionFieldWasiInit              :: !Text
      -- ^ 項目ラベル: WASI 初期化
    , versionFieldBootIdbPrefetch       :: !Text
      -- ^ 項目ラベル: 並列 IDB 先読 (M83 Phase 2)
    , versionFieldHsStart               :: !Text
      -- ^ 項目ラベル: アプリ開始到達 (hs_start)
    , versionFieldFirstEditorReady      :: !Text
      -- ^ 項目ラベル: 初回編集可能到達
    , versionFieldFirstPreviewReady     :: !Text
      -- ^ 項目ラベル: 初回プレビュー到達 (M88 Phase 2)
    , versionFieldWasmMemory            :: !Text
      -- ^ 項目ラベル: Wasm リニアメモリ
    , versionFieldJsHeap                :: !Text
      -- ^ 項目ラベル: JS ヒープ (参考値)
    , versionFieldPageDiscard           :: !Text
      -- ^ 項目ラベル: 破棄復帰状態
    , versionFieldPwaMode               :: !Text
      -- ^ 項目ラベル: 起動モード
    , versionFieldStoragePersist        :: !Text
      -- ^ 項目ラベル: 永続ストレージ
    , versionValueYes                   :: !Text
      -- ^ はい / 該当
    , versionValueNo                    :: !Text
      -- ^ いいえ / 非該当
    , versionValuePersisted             :: !Text
      -- ^ 永続ストレージ: 保護済み
    , versionValueNotPersisted          :: !Text
      -- ^ 永続ストレージ: 未永続
    , versionValueStandalone            :: !Text
      -- ^ 起動モード: PWA スタンドアロン
    , versionValueBrowser               :: !Text
      -- ^ 起動モード: 通常ブラウザ
    , versionDiscardCountPrefix         :: !Text
      -- ^ セッション内破棄復帰回数の前置テキスト
    , versionDiscardCountSuffix         :: !Text
      -- ^ セッション内破棄復帰回数の後置テキスト
    , versionActionCopyDiag             :: !Text
      -- ^ 診断テキストコピーボタンラベル
    , versionDiagCopied                 :: !Text
      -- ^ 診断テキストコピー成功メッセージ
    , versionDiagCopyFailedPrefix       :: !Text
      -- ^ 診断テキストコピー失敗前置メッセージ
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
    , docStorageTitle              :: !Text
      -- ^ 文書別ストレージ使用量内訳カード見出し (M92)
    , docStorageShowAction         :: !Text
      -- ^ 文書別ストレージ使用量内訳を展開・取得するボタンラベル
    , docStorageHideAction         :: !Text
      -- ^ 文書別ストレージ使用量内訳を折りたたむボタンラベル
    , docStorageHint               :: !Text
      -- ^ オンデマンド取得かつ通常操作非影響である旨の補足文言
    , docStorageFilterAria         :: !Text
      -- ^ 文書別ストレージ使用量のステータスフィルタ @aria-label@
    , docStorageFilterAll          :: !Text
      -- ^ ステータスフィルタ: すべて
    , docStorageFilterActive       :: !Text
      -- ^ ステータスフィルタ: 稼働中
    , docStorageFilterTrashed      :: !Text
      -- ^ ステータスフィルタ: ゴミ箱
    , docStorageLoading            :: !Text
      -- ^ 文書別ストレージ使用量の初回読み込み中表示
    , docStorageEmpty              :: !Text
      -- ^ 該当文書が 0 件のときの表示文言
    , docStorageOfflineHint        :: !Text
      -- ^ オフライン時の文書別ストレージ使用量非対応案内
    , docStorageTrashedBadge       :: !Text
      -- ^ ゴミ箱内文書であることを示すバッジ文言
    , docStorageLoadMore           :: !Text
      -- ^ 次ページを追加取得するボタンラベル
    , docStorageLoadingMore        :: !Text
      -- ^ 次ページ追加取得中のボタンラベル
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

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show VersionUiMessages
deriving instance Show PrefsSyncUiMessages
deriving instance Show AccountStorageUiMessages
#endif

-- | 日本語のバージョン情報・Service Worker UI 文言カタログ。
jaVersionUiMessages :: VersionUiMessages
jaVersionUiMessages = VersionUiMessages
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
    , versionSectionRuntimeDiag         = "パフォーマンス・メモリ診断"
    , versionFieldWasmStreaming         = "Wasm 読込経路"
    , versionValueDirectStream          = "直接 Response ストリーミング"
    , versionValueFallbackStream        = "フォールバック読込"
    , versionFieldWasmCompile           = "Wasm インスタンス化"
    , versionFieldEditorBridgeLoad      = "エディタ JS 読込"
    , versionFieldWasiInit              = "WASI 初期化"
    , versionFieldBootIdbPrefetch       = "並列 IDB 先読"
    , versionFieldHsStart               = "アプリ開始 (hs_start)"
    , versionFieldFirstEditorReady      = "初回編集可能到達"
    , versionFieldFirstPreviewReady     = "初回プレビュー到達"
    , versionFieldWasmMemory            = "Wasm リニアメモリ"
    , versionFieldJsHeap                = "JS ヒープ（参考値）"
    , versionFieldPageDiscard           = "メモリ破棄からの復帰"
    , versionFieldPwaMode               = "起動モード"
    , versionFieldStoragePersist        = "永続ストレージ"
    , versionValueYes                   = "はい"
    , versionValueNo                    = "いいえ"
    , versionValuePersisted             = "保護済み (persisted)"
    , versionValueNotPersisted          = "未永続"
    , versionValueStandalone            = "PWA スタンドアロン"
    , versionValueBrowser               = "通常ブラウザ"
    , versionDiscardCountPrefix         = "（セッション内 "
    , versionDiscardCountSuffix         = " 回）"
    , versionActionCopyDiag             = "診断情報をコピー"
    , versionDiagCopied                 = "診断情報をクリップボードへコピーしました。"
    , versionDiagCopyFailedPrefix       = "診断情報のコピーに失敗しました: "
    }

-- | 英語のバージョン情報・Service Worker UI 文言カタログ。
enVersionUiMessages :: VersionUiMessages
enVersionUiMessages = VersionUiMessages
    { actionOpenVersionInfo             = "Version Info"
    , versionModalTitle                 = "Version Info"
    , versionModalLead                  = "Inspect the running client, connected server, and Service Worker status."
    , versionSectionClient              = "Client (Running)"
    , versionSectionServer              = "Server (Connected)"
    , versionSectionSw                  = "Service Worker & Updates"
    , versionFieldCommit                = "Commit"
    , versionFieldCommitDate            = "Commit date"
    , versionFieldBuiltAt               = "Built at"
    , versionFieldDeployedAt            = "Deployed at"
    , versionFieldCacheVersion          = "Cache version"
    , versionFieldSwState               = "Status"
    , versionFieldSwScope               = "Scope"
    , versionFieldSwPendingUpdate       = "Pending update"
    , versionFieldSwCaches              = "Active caches"
    , versionValueUnknown               = "—"
    , versionMatchBadge                 = "Client and server versions match."
    , versionMismatchCommitWarn         = "Client and server commits differ. Check for Service Worker updates or reload the page."
    , versionMismatchDeployWarn         = "Client and server deploy timestamps differ. Check for Service Worker updates or reload the page."
    , versionMismatchBothWarn           = "Client and server commits and deploy timestamps differ. Check for Service Worker updates or reload the page."
    , versionServerLoading              = "Loading server info..."
    , versionServerUnauthenticated      = "Available online after signing in."
    , versionServerOffline              = "Offline: server info unavailable."
    , versionServerErrorPrefix          = "Failed to load server info: "
    , versionSwStateActive              = "Active (controlling)"
    , versionSwStateRegistered          = "Registered (reload to activate)"
    , versionSwStateNotRegistered       = "Not registered"
    , versionSwStateUnsupported         = "Unsupported or non-HTTPS"
    , versionSwPendingWaiting           = "Available (apply via the update banner at top)"
    , versionSwPendingInstalling        = "Installing new version..."
    , versionSwPendingNone              = "None"
    , versionSwCachesNone               = "None"
    , versionActionRefresh              = "Refresh"
    , versionActionCheckSwUpdate        = "Check for updates"
    , versionActionCheckingSwUpdate     = "Checking..."
    , versionActionClose                = "Close"
    , versionSwCheckUpToDate            = "Checked for updates: client is up to date."
    , versionSwCheckUpdateAvailable     = "New version found. Apply it using the banner at the top."
    , versionSwCheckOffline             = "Offline: cannot check for updates."
    , versionSwCheckNotRegistered       = "Service Worker is not registered."
    , versionSwCheckUnsupported         = "Service Worker is not supported in this environment."
    , versionSwCheckFailedPrefix        = "Update check failed: "
    , versionActionRebuildCache         = "Rebuild cache"
    , versionActionRebuildingCache      = "Rebuilding..."
    , versionRebuildConfirmPrompt       = "Unregisters the Service Worker, clears app caches, and reloads the page. Local unsaved drafts and offline data remain safe."
    , versionRebuildUnsavedWarn         = "Note: You have unsaved or in-flight changes. Save first if possible."
    , versionRebuildConfirmAction       = "Rebuild & reload"
    , versionRebuildCancelAction        = "Cancel"
    , versionRebuildOutcomeReloading    = "Cache cleared. Reloading page..."
    , versionRebuildOutcomeOffline      = "Offline: cannot rebuild cache. Try again when online."
    , versionRebuildOutcomeFailedPrefix = "Failed to rebuild cache: "
    , versionSectionRuntimeDiag         = "Performance & Memory Diagnostics"
    , versionFieldWasmStreaming         = "Wasm streaming"
    , versionValueDirectStream          = "Direct Response streaming"
    , versionValueFallbackStream        = "Fallback loader"
    , versionFieldWasmCompile           = "Wasm instantiation"
    , versionFieldEditorBridgeLoad      = "Editor JS load"
    , versionFieldWasiInit              = "WASI init"
    , versionFieldBootIdbPrefetch       = "Parallel IDB preread"
    , versionFieldHsStart               = "App launch (hs_start)"
    , versionFieldFirstEditorReady      = "First editor ready"
    , versionFieldFirstPreviewReady     = "First preview ready"
    , versionFieldWasmMemory            = "Wasm linear memory"
    , versionFieldJsHeap                = "JS heap (approx.)"
    , versionFieldPageDiscard           = "Discarded recovery"
    , versionFieldPwaMode               = "Launch mode"
    , versionFieldStoragePersist        = "Persistent storage"
    , versionValueYes                   = "Yes"
    , versionValueNo                    = "No"
    , versionValuePersisted             = "Persisted"
    , versionValueNotPersisted          = "Not persisted"
    , versionValueStandalone            = "PWA standalone"
    , versionValueBrowser               = "Browser tab"
    , versionDiscardCountPrefix         = " ("
    , versionDiscardCountSuffix         = " in session)"
    , versionActionCopyDiag             = "Copy diagnostics"
    , versionDiagCopied                 = "Copied diagnostics to clipboard."
    , versionDiagCopyFailedPrefix       = "Failed to copy diagnostics: "
    }

-- | 日本語のマルチ端末設定同期・定義入出力 UI 文言カタログ。
jaPrefsSyncUiMessages :: PrefsSyncUiMessages
jaPrefsSyncUiMessages = PrefsSyncUiMessages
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

-- | 英語のマルチ端末設定同期・定義入出力 UI 文言カタログ。
enPrefsSyncUiMessages :: PrefsSyncUiMessages
enPrefsSyncUiMessages = PrefsSyncUiMessages
    { syncSectionTitle                    = "Multi-Device Preferences & Cursor Sync"
    , syncSectionDesc                     = "Automatically syncs extension settings, custom shortcuts, keyboard macros, per-document cursor positions, and common display settings across devices."
    , syncStatusLabel                     = "Sync status"
    , syncStatusIdle                      = "Not synced"
    , syncStatusSyncing                   = "Syncing..."
    , syncStatusSynced                    = "Synced"
    , syncStatusPending                   = "Pending"
    , syncStatusError                     = "Sync error"
    , syncVersionPrefix                   = "v"
    , syncActionNow                       = "Sync now"
    , syncActionSyncing                   = "Syncing..."
    , syncDisplayToggleLabel              = "Sync display"
    , syncDisplayAccountLabel             = "Sync display settings on this device"
    , syncDisplayOn                       = "Sync"
    , syncDisplayOff                      = "This device only"
    , syncDisplayHint                     = "Syncs theme, font size, language, font family, line height, content width, line numbers, word wrap, typewriter scroll, invisibles, scroll sync, and vertical preview across devices. Layout density, toolbar position, sidebar state, and split ratio always remain device-local."
    , syncDisplayLocalOnlyNote            = "Display settings are kept local on this device (extensions, shortcuts, macros, and cursor positions continue syncing)."
    , syncOfflineHint                     = "Offline: preference changes are saved locally and will sync automatically when online."
    , syncOfflineTag                      = "Offline"
    , actionExportMacrosJson              = "Export JSON"
    , actionImportMacrosJson              = "Import JSON"
    , actionExportShortcutsJson           = "Export JSON"
    , actionImportShortcutsJson           = "Import JSON"
    , transferBarAriaMacros               = "Export or import macro definitions as JSON"
    , transferBarAriaShortcuts            = "Export or import shortcut definitions as JSON"
    , noticeMacrosExported                = "Exported macro definitions to JSON."
    , noticeMacrosImportedPrefix          = "Imported "
    , noticeMacrosImportedSuffix          = " macro slot(s)."
    , noticeMacrosSkippedPrefix           = " (skipped: "
    , noticeMacrosSkippedSlotsUnit        = " slot(s)"
    , noticeMacrosSkippedStepsUnit        = " step(s)"
    , noticeMacrosSkippedSuffix           = ")"
    , noticeShortcutsExported             = "Exported shortcut definitions to JSON."
    , noticeShortcutsImportedPrefix       = "Imported "
    , noticeShortcutsImportedSuffix       = " custom shortcut(s)."
    , noticeShortcutsImportedDefault      = "Imported default shortcut settings (0 custom bindings)."
    , noticeShortcutsSkippedPrefix        = " (skipped "
    , noticeShortcutsSkippedSuffix        = " unsupported/conflicting)"
    , errTransferFileTooLarge             = "Definition file exceeds the 256 KiB limit."
    , errTransferInvalidJson              = "Malformed JSON file."
    , errTransferWrongKindMacros          = "Not a macro definition file (mismatched kind)."
    , errTransferWrongKindShortcuts       = "Not a shortcut definition file (mismatched kind)."
    , errTransferUnsupportedVersionPrefix = "Unsupported definition version (version: "
    , errTransferUnsupportedVersionSuffix = "). Only version 1 is supported."
    , errTransferEmptyMacros              = "No valid macro slots found to import."
    , errTransferEmptyShortcuts           = "No valid shortcut definitions for this environment."
    , errTransferInvalidPayload           = "Missing required fields or out-of-range limits in definition file."
    }

-- | 日本語のアカウントストレージ・セッション管理 UI 文言カタログ。
jaAccountStorageUiMessages :: AccountStorageUiMessages
jaAccountStorageUiMessages = AccountStorageUiMessages
    { storageSectionTitle          = "ストレージ使用量・クォータ"
    , storageLoading               = "使用量を読み込み中..."
    , storageRefreshAction         = "再読込"
    , storageDocsLabel             = "文書数"
    , storageBytesLabel            = "サーバ保存容量"
    , storageRevisionsLimitLabel   = "1 文書あたりの履歴上限"
    , storageQuotaWarning80        = "使用量が上限の 80% を超えています。不要な文書の削除やゴミ箱の整理をおすすめします。"
    , storageQuotaDanger95         = "使用量が上限の 95% 以上に達しています。新規作成・保存ができなくなる前に容量を空けてください。"
    , docStorageTitle              = "文書別の容量内訳（過去リビジョン含む）"
    , docStorageShowAction         = "内訳を表示"
    , docStorageHideAction         = "閉じる"
    , docStorageHint               = "過去リビジョンを含めた容量の大きい順に確認できます（展開時のみサーバから取得します）。"
    , docStorageFilterAria         = "文書別容量の対象ステータス"
    , docStorageFilterAll          = "すべて"
    , docStorageFilterActive       = "稼働中"
    , docStorageFilterTrashed      = "ゴミ箱"
    , docStorageLoading            = "文書別の容量を読み込み中..."
    , docStorageEmpty              = "該当する文書はありません。"
    , docStorageOfflineHint        = "オフライン中のため、過去リビジョンを含むサーバ側の文書別容量は取得できません。"
    , docStorageTrashedBadge       = "ゴミ箱"
    , docStorageLoadMore           = "さらに読み込む"
    , docStorageLoadingMore        = "読み込み中..."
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

-- | 英語のアカウントストレージ・セッション管理 UI 文言カタログ。
enAccountStorageUiMessages :: AccountStorageUiMessages
enAccountStorageUiMessages = AccountStorageUiMessages
    { storageSectionTitle          = "Storage Usage & Quotas"
    , storageLoading               = "Loading storage usage..."
    , storageRefreshAction         = "Refresh"
    , storageDocsLabel             = "Documents"
    , storageBytesLabel            = "Server storage"
    , storageRevisionsLimitLabel   = "Revision limit per document"
    , storageQuotaWarning80        = "Usage has exceeded 80% of your quota. Consider deleting unneeded documents or emptying Trash."
    , storageQuotaDanger95         = "Usage is at 95% or higher of your quota. Free up space before new documents or saves are blocked."
    , docStorageTitle              = "Per-document usage (incl. past revisions)"
    , docStorageShowAction         = "Show breakdown"
    , docStorageHideAction         = "Hide"
    , docStorageHint               = "Lists documents by largest total size including past revisions (fetched only on demand)."
    , docStorageFilterAria         = "Document status filter for storage usage"
    , docStorageFilterAll          = "All"
    , docStorageFilterActive       = "Active"
    , docStorageFilterTrashed      = "Trash"
    , docStorageLoading            = "Loading per-document storage usage..."
    , docStorageEmpty              = "No documents in this category."
    , docStorageOfflineHint        = "Per-document server storage usage (including past revisions) is unavailable while offline."
    , docStorageTrashedBadge       = "Trash"
    , docStorageLoadMore           = "Load more"
    , docStorageLoadingMore        = "Loading..."
    , localCacheTitle              = "Browser local cache (IndexedDB)"
    , localCacheLoading            = "Calculating local cache..."
    , localCacheSafeNote           = "Note: Clearing removes only offline read caches. Unsaved drafts, pending sync saves, and conflict backups are preserved."
    , localCacheClearAction        = "Clear local cache"
    , localCacheClearing           = "Clearing cache..."
    , localCacheClearConfirm       = "Confirm cache clear"
    , localCacheOfflineHint        = "Note: Clearing the offline document cache is disabled while offline so cached documents stay readable."
    , noticeLocalCacheCleared      = "Cleared browser document cache (unsaved drafts and pending saves were preserved)."
    , trashRetentionSectionTitle   = "Automatic Trash Deletion"
    , trashRetentionDesc           = "Automatically permanently deletes trashed documents after the chosen retention period (applied on Trash view, document creation, and scheduled maintenance)."
    , trashRetentionGroupAria      = "Trash auto-delete retention period"
    , trashRetentionOff            = "Off"
    , trashRetention7Days          = "7 days"
    , trashRetention30Days         = "30 days"
    , trashRetention90Days         = "90 days"
    , trashRetentionWarning        = "Note: Enabling and saving immediately permanently deletes any trashed documents already past the retention period."
    , trashRetentionSaveAction     = "Save retention"
    , trashRetentionSaving         = "Saving..."
    , noticeTrashRetentionSavedOff = "Disabled automatic Trash deletion."
    , trashExpiryBadgeToday        = "Expires today"
    , valTrashRetentionOutOfRange   = "Trash retention days must be between 1 and 3650"
    , accountOfflineBanner          = "Viewing in offline mode. Profile details, local display sync toggle, and browser cache status are available (profile edits, session actions, and account deletion require an online connection)."
    , accountCreatedAtLabel         = "Created: "
    , storageOfflineHint            = "Server storage usage is unavailable while offline. Press Refresh once back online."
    , sessionsOfflineHint           = "Active sessions cannot be loaded or revoked while offline."
    , sessionsLoading               = "Loading active sessions..."
    , sessionsRefreshAction         = "Refresh"
    , sessionsEmpty                 = "No active sessions found."
    , sessionCurrentBadge           = "This device"
    , sessionUnknownDevice          = "Unknown browser / device"
    , sessionCreatedLabel           = "Signed in: "
    , sessionLastAccessLabel        = "Last active: "
    , sessionExpiresLabel           = "Expires: "
    , sessionIpCreatedLabel         = "Created IP: "
    , sessionIpLastSeenLabel        = "Last IP: "
    , sessionRevokeOneAction        = "Sign out"
    , sessionRevokingOne            = "Signing out..."
    , sessionRevokeOthersAction     = "Sign out all other devices"
    , sessionRevokeOthersConfirm    = "Confirm sign out other devices"
    , sessionRevokingOthers         = "Signing out other devices..."
    , noticeSessionRevoked          = "Signed out the selected device."
    , noticeOtherSessionsRevokedNone = "No other active sessions were signed in."
    , deleteAccountSectionTitle     = "Delete Account"
    , deleteAccountWarning          = "Deleting your account permanently erases all documents, Trash, revision histories, templates, synced settings, and active sessions. This action cannot be undone. Export a backup first if needed."
    , deleteAccountPasswordLabel    = "Current password (required to confirm)"
    , deleteAccountRequestAction    = "Delete account..."
    , deleteAccountConfirmPrompt    = "Are you sure you want to permanently delete this account and all associated data? This cannot be undone."
    , deleteAccountConfirmAction    = "Permanently delete account"
    , deleteAccountDeleting         = "Deleting account..."
    , noticeAccountDeleted          = "Your account and all data have been permanently deleted."
    , valSessionIdInvalid           = "Invalid session ID format"
    }
