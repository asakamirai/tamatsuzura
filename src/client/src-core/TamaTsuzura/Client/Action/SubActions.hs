{-# LANGUAGE CPP                #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | 'TamaTsuzura.Client.Action.ClientAction' を構成するドメイン別サブアクション型と
-- 網羅的アクション分類器 (M72 Phase 3)。
-- 巨大 ADT の肥大化を抑え、'mayAffectPreview'・'mayAffectWritingStats' 等における
-- 新規アクション分類の書き漏れをコンパイラ (-Werror=incomplete-patterns) で防止する。
module TamaTsuzura.Client.Action.SubActions
    ( -- * ドメイン別サブアクション型
      VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
      -- * 網羅的ドメイン別アクション分類器
    , versionInfoRequiresPendingBodyFlush
    , versionInfoMayAffectWorkspace
    , versionInfoShouldCloseOverflowMenus
    , exportModalRequiresPendingBodyFlush
    , exportModalShouldCloseOverflowMenus
    , accountSettingsMayAffectWorkspace
    , accountSettingsShouldCloseOverflowMenus
    , accountSettingsMayAffectDocLinkCandidates
    , macroShouldCloseOverflowMenus
    , backupZipMayAffectWorkspace
    , backupZipShouldCloseOverflowMenus
    , backupZipMayAffectDocLinkCandidates
    , revisionDiffRequiresPendingBodyFlush
    , revisionDiffMayAffectWorkspace
    , revisionDiffShouldCloseOverflowMenus
    , revisionDiffMayAffectDocLinkCandidates
    , draftCenterMergeRequiresPendingBodyFlush
    , draftCenterMergeMayAffectWorkspace
    , draftCenterMergeShouldCloseOverflowMenus
    , draftCenterMergeMayAffectDocLinkCandidates
    , shareActionMayAffectWorkspace
    , shareActionShouldCloseOverflowMenus
    , templateActionRequiresPendingBodyFlush
    , templateActionShouldCloseOverflowMenus
    , templateActionMayChangeSelectedDocument
    ) where

import           Data.Set                        (Set)
import           Data.Text                       (Text)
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
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( BackupOrZipPickResult(..)
    , ExportBoutenOption(..)
    , ExportTarget(..)
    , FilePickResult(..)
    , ZipEntryReadResult(..)
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlotId(..)
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , LocalCacheUsage(..)
    , PendingSyncSave(..)
    )
import           TamaTsuzura.Client.State
    ( DiffBeforeSaveContext(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , RevisionDetailTab(..)
    , ShareAction(..)
    , TemplateAction(..)
    )
import           TamaTsuzura.Common.Api
    ( BatchFetchDocumentsResponse(..)
    , DocumentListResponse(..)
    , SystemVersionInfo(..)
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , RevokeSessionsResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentSummary(..)
    , RevisionNumber
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Merge
    ( ConflictChoice(..)
    )
import           TamaTsuzura.Common.Quantity     (ConflictIndex)
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )

-- | バージョン情報・Service Worker 診断・キャッシュ再構築モーダルのサブアクション (M38 / M72 Phase 3)。
data VersionInfoAction
    = OpenVersionInfoModal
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
    deriving (Eq)

-- | 形式変換エクスポートモーダル・クリップボードコピー・単体エクスポートのサブアクション (M46 / M49 / M67 / M72 Phase 3)。
data ExportModalAction
    = ExportCurrentDocument
      -- ^ 現在編集中の文書を Markdown またはプレーンテキストとしてダウンロードする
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
    | ExportFinished !Text !(Either Text ())
      -- ^ エクスポート処理の結果受信 (ファイル名, 成否)
    deriving (Eq)

-- | アカウント設定モーダル（プロフィール・パスワード・ストレージ使用量・ゴミ箱保持期間・アクティブセッション・退会）のサブアクション (M13 / M71 / M72 Phase 3)。
data AccountSettingsAction
    = ToggleAccountSettings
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
    deriving (Eq)

-- | キーボードマクロ録画・再生・繰り返しモーダル・スロット管理・JSON 入出力のサブアクション (M43 / M54 / M69 / M72 Phase 3)。
data MacroAction
    = ToggleMacroRecording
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
    deriving (Eq)

-- | 全文書 JSON バックアップ・フォルダ階層 ZIP エクスポートおよび JSON/ZIP 復元モーダルのサブアクション (M52 / M66 / M68 / M72 Phase 3)。
data BackupZipAction
    = RequestBulkExport
      -- ^ 稼働中文書を JSON バックアップとして一括エクスポートする
    | CancelBulkExport
      -- ^ 実行中の一括エクスポートをキャンセルする
    | BulkExportPageLoaded !Int !Int ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ 一括エクスポート用の文書一覧ページ取得結果 (認証世代, 出力世代, 収集済みサマリ, 結果)
    | BulkExportDocLoaded !Int !Int !Int !Int !Int ![DocumentSummary] ![PendingSyncSave] !(Either ApiClientError Document)
      -- ^ 一括エクスポート用の単一文書本文取得結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 残サマリ, 未同期ローカル専用文書, 結果)
    | BulkExportBatchLoaded !Int !Int !Int !Int !Int ![DocumentSummary] ![DocumentSummary] ![PendingSyncSave] !(Either ApiClientError BatchFetchDocumentsResponse)
      -- ^ 一括エクスポート用の複数文書一括取得結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 要求バッチサマリ, 後続サマリ, 未同期ローカル専用文書, 結果)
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
    | ToggleBackupIncludeTrashed
      -- ^ JSON バックアップ出力オプション: ゴミ箱の文書も含める
    | ToggleBackupIncludeRevisions
      -- ^ JSON バックアップ出力オプション: リビジョン履歴も含める（オンライン専用）
    | BulkExportDocRevisionsLoaded !Int !Int !Int !Int !Int !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionSummary] !(Either ApiClientError RevisionListResponse)
      -- ^ 完全 JSON バックアップ用の単一文書リビジョン一覧ページ取得結果
    | BulkExportDocRevisionDetailLoaded !Int !Int !Int !Int !Int !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionDetail] ![RevisionNumber] !(Either ApiClientError RevisionDetail)
      -- ^ 完全 JSON バックアップ用の単一リビジョン詳細取得結果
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
    | ZipExportBatchLoaded !Int !Int !Int !Int !Int !(Set Text) ![DocumentSummary] ![DocumentSummary] ![PendingSyncSave] !(Either ApiClientError BatchFetchDocumentsResponse)
      -- ^ ZIP 出力用の複数文書一括取得結果 (認証世代, ZIP世代, JSハンドル, 完了件数, 総件数, 予約パス集合, 要求バッチサマリ, 後続サマリ, 未同期ローカル専用文書, 結果)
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
    | ToggleImportParseFrontmatter
      -- ^ 通常 @.md@ インポート時の任意 YAML Frontmatter メタデータ復元トグルを切り替える
    deriving (Eq)

-- | リビジョン履歴閲覧・2 版比較・保存前差分確認・メタデータ編集・複製のサブアクション (M4 / M7 / M53 / M68 / M72 Phase 3)。
data RevisionDiffAction
    = ToggleRevisionHistory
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
    | ExpandRevisionBody !Bool
      -- ^ 大容量リビジョン本文の表示文字数上限を拡張する ('True' で全表示)
    | ExpandRevisionDiff !Bool
      -- ^ 大容量リビジョン差分の表示行数上限を拡張する ('True' で全表示)
    deriving (Eq)

-- | ドラフトセンターおよび 3-way 競合マージモーダルのサブアクション (M7 / M68 / M72 Phase 3)。
data DraftCenterMergeAction
    = OpenConflictMerge !DocumentId
      -- ^ 競合退避レコードに対して 3-way マージ解決モーダルを開く
    | ConflictMergeLoaded !Int !Int !DocumentId !(Either ApiClientError Document) !(Either ApiClientError RevisionDetail)
      -- ^ 3-way マージ用のサーバ最新版・共通祖先リビジョン取得応答
    | SelectMergeChoice !ConflictIndex !ConflictChoice
      -- ^ 3-way マージ内の特定競合ブロックの解決方針を選択する
    | SelectMergeMetadataChoice !MetadataField !MetadataChoice
      -- ^ 3-way マージ内の特定メタデータ項目 (タイトル・形式・フォルダ・タグ) の採用方針を選択する
    | SelectAllMergeChoices !ConflictChoice
      -- ^ 3-way マージ内の全競合ブロックへ一括で解決方針を設定する
    | ToggleMergeCleanRegion !Int
      -- ^ 3-way マージ内の折りたたまれた無競合 ('MergeClean') ブロックを開閉する
    | JumpToNextUnresolvedConflict
      -- ^ 3-way マージ内の次の未解決競合カードへスクロール移動する
    | SaveResolvedMerge
      -- ^ 3-way マージ結果をサーバへ保存 (@PUT /api/documents/{id}@ with @base_revision@) する
    | ConflictMergeSaved !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ保存の応答受信 (認証世代, 文書 ID, 結果)
    | ConflictMergeReloaded !Int !Int !DocumentId !PendingSyncSave !(Either ApiClientError Document)
      -- ^ 連続 409 時の最新サーバ版再取得応答 (認証世代, マージ世代, 文書 ID, 編集維持済みローカル案, 最新サーバ文書)
    | CloseConflictMerge
      -- ^ 3-way マージ解決モーダルを閉じる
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
    | FocusMergeConflict !ConflictIndex
      -- ^ 3-way マージ内の指定競合ブロックをキーボード操作対象としてアクティブ化する
    | JumpToMergeConflictStep !Int
      -- ^ 3-way マージ内で次 (+1) または前 (-1) の競合ブロックへ移動しスクロールする
    | InsertConflictCustomTemplate !ConflictIndex !ConflictChoice
      -- ^ 3-way マージのカスタム手動編集欄へ指定候補（ローカル / サーバ / 両方 / Base）を貼り付ける
    | SaveMergedAsNewDocument
      -- ^ 解決済み 3-way マージ結果を別名の新規文書として保存 (@POST /api/documents@) する
    | MergedSavedAsNew !Int !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ結果の別文書保存 (@POST /api/documents@) 応答 (認証世代, 元競合文書 ID, 結果)
    deriving (Eq)

-- | 'VersionInfoAction' の実行前に未同期本文の同期回収が必要か判定する。
versionInfoRequiresPendingBodyFlush :: VersionInfoAction -> Bool
versionInfoRequiresPendingBodyFlush act = case act of
    OpenVersionInfoModal        -> False
    CloseVersionInfoModal       -> False
    RefreshVersionInfo          -> False
    VersionDiagnosticsLoaded{}  -> False
    ServerVersionLoadedResult{} -> False
    TriggerSwUpdateCheck        -> False
    SwUpdateCheckCompleted{}    -> False
    RequestRebuildAppCache      -> False
    CancelRebuildAppCache       -> False
    ConfirmRebuildAppCache      -> True
    AppCacheRebuildCompleted{}  -> False

-- | 'VersionInfoAction' が認証ワークスペース（選択中文書・プレビュー・執筆統計・リンク補完候補）を変化させ得るか判定する（401 失効・認証不整合を含む）。
versionInfoMayAffectWorkspace :: VersionInfoAction -> Bool
versionInfoMayAffectWorkspace act = case act of
    OpenVersionInfoModal        -> False
    CloseVersionInfoModal       -> False
    RefreshVersionInfo          -> False
    VersionDiagnosticsLoaded{}  -> False
    ServerVersionLoadedResult{} -> True
    TriggerSwUpdateCheck        -> False
    SwUpdateCheckCompleted{}    -> False
    RequestRebuildAppCache      -> False
    CancelRebuildAppCache       -> False
    ConfirmRebuildAppCache      -> False
    AppCacheRebuildCompleted{}  -> False

-- | 'VersionInfoAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
versionInfoShouldCloseOverflowMenus :: VersionInfoAction -> Bool
versionInfoShouldCloseOverflowMenus act = case act of
    OpenVersionInfoModal        -> True
    CloseVersionInfoModal       -> False
    RefreshVersionInfo          -> False
    VersionDiagnosticsLoaded{}  -> False
    ServerVersionLoadedResult{} -> False
    TriggerSwUpdateCheck        -> False
    SwUpdateCheckCompleted{}    -> False
    RequestRebuildAppCache      -> False
    CancelRebuildAppCache       -> False
    ConfirmRebuildAppCache      -> False
    AppCacheRebuildCompleted{}  -> False

-- | 'ExportModalAction' の実行前に未同期本文の同期回収が必要か判定する。
exportModalRequiresPendingBodyFlush :: ExportModalAction -> Bool
exportModalRequiresPendingBodyFlush act = case act of
    ExportCurrentDocument           -> True
    OpenExportModal                 -> True
    CloseExportModal                -> False
    SetExportTarget{}               -> False
    SetExportBoutenOption{}         -> False
    SetExportHtmlBoutenStyle{}      -> False
    SetExportHtmlWritingDirection{} -> False
    ToggleExportStripMarkdown       -> False
    ExecuteConvertedExport          -> True
    CopyConvertedExport             -> True
    ConvertedExportCopied{}         -> False
    CopyConvertedRichHtml           -> True
    ConvertedRichHtmlCopied{}       -> False
    ExportFinished{}                -> False

-- | 'ExportModalAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
exportModalShouldCloseOverflowMenus :: ExportModalAction -> Bool
exportModalShouldCloseOverflowMenus act = case act of
    ExportCurrentDocument           -> True
    OpenExportModal                 -> True
    CloseExportModal                -> False
    SetExportTarget{}               -> False
    SetExportBoutenOption{}         -> False
    SetExportHtmlBoutenStyle{}      -> False
    SetExportHtmlWritingDirection{} -> False
    ToggleExportStripMarkdown       -> False
    ExecuteConvertedExport          -> False
    CopyConvertedExport             -> False
    ConvertedExportCopied{}         -> False
    CopyConvertedRichHtml           -> False
    ConvertedRichHtmlCopied{}       -> False
    ExportFinished{}                -> False

-- | 'AccountSettingsAction' が認証ワークスペース（選択中文書・プレビュー・執筆統計）を変化させ得るか判定する（401 失効・退会・全セッション失効・ローカルキャッシュ消去を含む）。
accountSettingsMayAffectWorkspace :: AccountSettingsAction -> Bool
accountSettingsMayAffectWorkspace act = case act of
    ToggleAccountSettings                 -> False
    InputAccountDisplayName{}             -> False
    SubmitAccountProfile                  -> False
    AccountProfileUpdated{}               -> True
    InputCurrentPassword{}                -> False
    InputNewPassword{}                    -> False
    InputNewPasswordConfirm{}             -> False
    ToggleCurrentPasswordVisibility       -> False
    ToggleNewPasswordVisibility           -> False
    ToggleNewPasswordConfirmVisibility    -> False
    SubmitChangePassword                  -> False
    PasswordChanged{}                     -> True
    RequestRevokeAllSessions              -> False
    CancelRevokeAllSessions               -> False
    ConfirmRevokeAllSessions              -> False
    AllSessionsRevoked{}                  -> True
    RefreshStorageUsage                   -> False
    StorageUsageLoaded{}                  -> True
    LocalCacheUsageLoaded{}               -> False
    RequestClearLocalCache                -> False
    CancelClearLocalCache                 -> False
    ConfirmClearLocalCache                -> False
    LocalCacheCleared{}                   -> True
    SelectTrashRetentionDays{}            -> False
    SubmitTrashRetention                  -> False
    TrashRetentionSaved{}                 -> True
    RefreshActiveSessions                 -> False
    ActiveSessionsLoaded{}                -> True
    RevokeActiveSession{}                 -> False
    ActiveSessionRevoked{}                -> True
    RequestRevokeOtherSessions            -> False
    CancelRevokeOtherSessions             -> False
    ConfirmRevokeOtherSessions            -> False
    OtherSessionsRevoked{}                -> True
    InputDeleteAccountPassword{}          -> False
    ToggleDeleteAccountPasswordVisibility -> False
    RequestDeleteAccount                  -> False
    CancelDeleteAccount                   -> False
    ConfirmDeleteAccount                  -> False
    AccountDeleted{}                      -> True

-- | 'AccountSettingsAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
accountSettingsShouldCloseOverflowMenus :: AccountSettingsAction -> Bool
accountSettingsShouldCloseOverflowMenus act = case act of
    ToggleAccountSettings                 -> True
    InputAccountDisplayName{}             -> False
    SubmitAccountProfile                  -> False
    AccountProfileUpdated{}               -> False
    InputCurrentPassword{}                -> False
    InputNewPassword{}                    -> False
    InputNewPasswordConfirm{}             -> False
    ToggleCurrentPasswordVisibility       -> False
    ToggleNewPasswordVisibility           -> False
    ToggleNewPasswordConfirmVisibility    -> False
    SubmitChangePassword                  -> False
    PasswordChanged{}                     -> False
    RequestRevokeAllSessions              -> False
    CancelRevokeAllSessions               -> False
    ConfirmRevokeAllSessions              -> False
    AllSessionsRevoked{}                  -> False
    RefreshStorageUsage                   -> False
    StorageUsageLoaded{}                  -> False
    LocalCacheUsageLoaded{}               -> False
    RequestClearLocalCache                -> False
    CancelClearLocalCache                 -> False
    ConfirmClearLocalCache                -> False
    LocalCacheCleared{}                   -> False
    SelectTrashRetentionDays{}            -> False
    SubmitTrashRetention                  -> False
    TrashRetentionSaved{}                 -> False
    RefreshActiveSessions                 -> False
    ActiveSessionsLoaded{}                -> False
    RevokeActiveSession{}                 -> False
    ActiveSessionRevoked{}                -> False
    RequestRevokeOtherSessions            -> False
    CancelRevokeOtherSessions             -> False
    ConfirmRevokeOtherSessions            -> False
    OtherSessionsRevoked{}                -> False
    InputDeleteAccountPassword{}          -> False
    ToggleDeleteAccountPasswordVisibility -> False
    RequestDeleteAccount                  -> False
    CancelDeleteAccount                   -> False
    ConfirmDeleteAccount                  -> False
    AccountDeleted{}                      -> False

-- | 'AccountSettingsAction' が文書間リンク補完候補を変化させ得るか判定する（401 失効・認証不整合によるワークスペース初期化を含む）。
accountSettingsMayAffectDocLinkCandidates :: AccountSettingsAction -> Bool
accountSettingsMayAffectDocLinkCandidates act = case act of
    ToggleAccountSettings                 -> False
    InputAccountDisplayName{}             -> False
    SubmitAccountProfile                  -> False
    AccountProfileUpdated{}               -> True
    InputCurrentPassword{}                -> False
    InputNewPassword{}                    -> False
    InputNewPasswordConfirm{}             -> False
    ToggleCurrentPasswordVisibility       -> False
    ToggleNewPasswordVisibility           -> False
    ToggleNewPasswordConfirmVisibility    -> False
    SubmitChangePassword                  -> False
    PasswordChanged{}                     -> True
    RequestRevokeAllSessions              -> False
    CancelRevokeAllSessions               -> False
    ConfirmRevokeAllSessions              -> False
    AllSessionsRevoked{}                  -> True
    RefreshStorageUsage                   -> False
    StorageUsageLoaded{}                  -> True
    LocalCacheUsageLoaded{}               -> False
    RequestClearLocalCache                -> False
    CancelClearLocalCache                 -> False
    ConfirmClearLocalCache                -> False
    LocalCacheCleared{}                   -> True
    SelectTrashRetentionDays{}            -> False
    SubmitTrashRetention                  -> False
    TrashRetentionSaved{}                 -> True
    RefreshActiveSessions                 -> False
    ActiveSessionsLoaded{}                -> True
    RevokeActiveSession{}                 -> False
    ActiveSessionRevoked{}                -> True
    RequestRevokeOtherSessions            -> False
    CancelRevokeOtherSessions             -> False
    ConfirmRevokeOtherSessions            -> False
    OtherSessionsRevoked{}                -> True
    InputDeleteAccountPassword{}          -> False
    ToggleDeleteAccountPasswordVisibility -> False
    RequestDeleteAccount                  -> False
    CancelDeleteAccount                   -> False
    ConfirmDeleteAccount                  -> False
    AccountDeleted{}                      -> True

-- | 'MacroAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
macroShouldCloseOverflowMenus :: MacroAction -> Bool
macroShouldCloseOverflowMenus act = case act of
    ToggleMacroRecording          -> True
    StopMacroRecording            -> True
    PlayActiveMacroOnce           -> True
    PlayMacroSlotOnce{}           -> True
    OpenMacroRepeatModal{}        -> True
    CloseMacroRepeatModal         -> False
    UpdateMacroRepeatSlot{}       -> False
    UpdateMacroRepeatCountInput{} -> False
    ToggleMacroRepeatUntilEnd     -> False
    ExecuteMacroRepeat            -> False
    OpenMacroManagerModal         -> True
    CloseMacroManagerModal        -> False
    SelectMacroSlot{}             -> False
    UpdateMacroNewSlotName{}      -> False
    SaveActiveMacroAsNewSlot      -> False
    StartRenameMacroSlot{}        -> False
    UpdateMacroRenameInput{}      -> False
    ConfirmRenameMacroSlot        -> False
    CancelRenameMacroSlot         -> False
    DeleteMacroSlotAct{}          -> False
    RequestDeleteMacroSlot{}      -> False
    CancelDeleteMacroSlot         -> False
    DuplicateMacroSlotAct{}       -> False
    DeleteMacroStepAct{}          -> False
    MoveMacroStepAct{}            -> False
    CancelMacroReplay             -> False
    ExportMacrosJson              -> False
    MacrosJsonExported{}          -> False
    RequestImportMacrosJson       -> False
    MacrosJsonFilePicked{}        -> False

-- | 'BackupZipAction' が認証ワークスペース（選択中文書・プレビュー・執筆統計）を変化させ得るか判定する（401 失効・認証不整合を含む）。
backupZipMayAffectWorkspace :: BackupZipAction -> Bool
backupZipMayAffectWorkspace act = case act of
    RequestBulkExport                    -> False
    CancelBulkExport                     -> False
    BulkExportPageLoaded{}               -> True
    BulkExportDocLoaded{}                -> True
    BulkExportBatchLoaded{}              -> True
    BulkExportDocAppended{}              -> False
    BulkExportStreamStarted{}            -> False
    OfflineBulkExportLoaded{}            -> False
    OfflineBulkExportStreamStarted{}     -> False
    OfflineBulkExportDocLoaded{}         -> False
    OfflineBulkExportDocAppended{}       -> False
    BulkExportFinished{}                 -> True
    ToggleBackupIncludeTrashed           -> False
    ToggleBackupIncludeRevisions         -> False
    BulkExportDocRevisionsLoaded{}       -> True
    BulkExportDocRevisionDetailLoaded{}  -> True
    OpenBackupZipModal                   -> False
    CloseBackupZipModal                  -> False
    SetZipExportScope{}                  -> False
    RequestZipExport                     -> False
    CancelZipExport                      -> False
    ZipExportPageLoaded{}                -> True
    ZipExportStreamStarted{}             -> False
    ZipExportDocLoaded{}                 -> True
    ZipExportBatchLoaded{}               -> True
    ZipExportDocAppended{}               -> False
    OfflineZipExportLoaded{}             -> False
    OfflineZipExportStreamStarted{}      -> False
    OfflineZipExportDocLoaded{}          -> False
    OfflineZipExportDocAppended{}        -> False
    ZipExportFinished{}                  -> True
    RequestPickBackupJsonFile            -> False
    BackupJsonFilePicked{}               -> False
    BackupOrZipFilePicked{}              -> False
    ClearBackupRestoreFile               -> False
    SetBackupRestoreConflictPolicy{}     -> False
    BackupRestoreExistingPageLoaded{}    -> True
    BackupRestoreExistingOfflineLoaded{} -> False
    StartBackupRestore                   -> False
    CancelBackupRestore                  -> False
    BackupRestoreItemCompleted{}         -> True
    BackupRestoreOfflineItemSaved{}      -> False
    ZipRestoreEntryRead{}                -> False
    ZipRestoreItemCompleted{}            -> True
    ZipRestoreOfflineItemSaved{}         -> False
    ToggleImportParseFrontmatter         -> False

-- | 'BackupZipAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
backupZipShouldCloseOverflowMenus :: BackupZipAction -> Bool
backupZipShouldCloseOverflowMenus act = case act of
    RequestBulkExport                    -> True
    CancelBulkExport                     -> False
    BulkExportPageLoaded{}               -> False
    BulkExportDocLoaded{}                -> False
    BulkExportBatchLoaded{}              -> False
    BulkExportDocAppended{}              -> False
    BulkExportStreamStarted{}            -> False
    OfflineBulkExportLoaded{}            -> False
    OfflineBulkExportStreamStarted{}     -> False
    OfflineBulkExportDocLoaded{}         -> False
    OfflineBulkExportDocAppended{}       -> False
    BulkExportFinished{}                 -> False
    ToggleBackupIncludeTrashed           -> False
    ToggleBackupIncludeRevisions         -> False
    BulkExportDocRevisionsLoaded{}       -> False
    BulkExportDocRevisionDetailLoaded{}  -> False
    OpenBackupZipModal                   -> True
    CloseBackupZipModal                  -> False
    SetZipExportScope{}                  -> False
    RequestZipExport                     -> False
    CancelZipExport                      -> False
    ZipExportPageLoaded{}                -> False
    ZipExportStreamStarted{}             -> False
    ZipExportDocLoaded{}                 -> False
    ZipExportBatchLoaded{}               -> False
    ZipExportDocAppended{}               -> False
    OfflineZipExportLoaded{}             -> False
    OfflineZipExportStreamStarted{}      -> False
    OfflineZipExportDocLoaded{}          -> False
    OfflineZipExportDocAppended{}        -> False
    ZipExportFinished{}                  -> False
    RequestPickBackupJsonFile            -> False
    BackupJsonFilePicked{}               -> False
    BackupOrZipFilePicked{}              -> False
    ClearBackupRestoreFile               -> False
    SetBackupRestoreConflictPolicy{}     -> False
    BackupRestoreExistingPageLoaded{}    -> False
    BackupRestoreExistingOfflineLoaded{} -> False
    StartBackupRestore                   -> False
    CancelBackupRestore                  -> False
    BackupRestoreItemCompleted{}         -> False
    BackupRestoreOfflineItemSaved{}      -> False
    ZipRestoreEntryRead{}                -> False
    ZipRestoreItemCompleted{}            -> False
    ZipRestoreOfflineItemSaved{}         -> False
    ToggleImportParseFrontmatter         -> False

-- | 'BackupZipAction' が文書間リンク補完候補を変化させ得るか判定する（復元追加および 401 失効・認証不整合によるワークスペース初期化を含む）。
backupZipMayAffectDocLinkCandidates :: BackupZipAction -> Bool
backupZipMayAffectDocLinkCandidates act = case act of
    RequestBulkExport                    -> False
    CancelBulkExport                     -> False
    BulkExportPageLoaded{}               -> True
    BulkExportDocLoaded{}                -> True
    BulkExportBatchLoaded{}              -> True
    BulkExportDocAppended{}              -> False
    BulkExportStreamStarted{}            -> False
    OfflineBulkExportLoaded{}            -> False
    OfflineBulkExportStreamStarted{}     -> False
    OfflineBulkExportDocLoaded{}         -> False
    OfflineBulkExportDocAppended{}       -> False
    BulkExportFinished{}                 -> True
    ToggleBackupIncludeTrashed           -> False
    ToggleBackupIncludeRevisions         -> False
    BulkExportDocRevisionsLoaded{}       -> True
    BulkExportDocRevisionDetailLoaded{}  -> True
    OpenBackupZipModal                   -> False
    CloseBackupZipModal                  -> False
    SetZipExportScope{}                  -> False
    RequestZipExport                     -> False
    CancelZipExport                      -> False
    ZipExportPageLoaded{}                -> True
    ZipExportStreamStarted{}             -> False
    ZipExportDocLoaded{}                 -> True
    ZipExportBatchLoaded{}               -> True
    ZipExportDocAppended{}               -> False
    OfflineZipExportLoaded{}             -> False
    OfflineZipExportStreamStarted{}      -> False
    OfflineZipExportDocLoaded{}          -> False
    OfflineZipExportDocAppended{}        -> False
    ZipExportFinished{}                  -> True
    RequestPickBackupJsonFile            -> False
    BackupJsonFilePicked{}               -> False
    BackupOrZipFilePicked{}              -> False
    ClearBackupRestoreFile               -> False
    SetBackupRestoreConflictPolicy{}     -> False
    BackupRestoreExistingPageLoaded{}    -> True
    BackupRestoreExistingOfflineLoaded{} -> False
    StartBackupRestore                   -> False
    CancelBackupRestore                  -> False
    BackupRestoreItemCompleted{}         -> True
    BackupRestoreOfflineItemSaved{}      -> True
    ZipRestoreEntryRead{}                -> False
    ZipRestoreItemCompleted{}            -> True
    ZipRestoreOfflineItemSaved{}         -> True
    ToggleImportParseFrontmatter         -> False

-- | 'RevisionDiffAction' の実行前に未同期本文の同期回収が必要か判定する。
revisionDiffRequiresPendingBodyFlush :: RevisionDiffAction -> Bool
revisionDiffRequiresPendingBodyFlush act = case act of
    ToggleRevisionHistory           -> False
    RefreshRevisionHistory          -> False
    LoadMoreRevisions               -> False
    RevisionListLoaded{}            -> False
    SelectRevision{}                -> False
    RevisionDetailLoaded{}          -> False
    SetRevisionDetailTab RevTabBody      -> False
    SetRevisionDetailTab RevTabDiff      -> False
    SetRevisionDetailTab RevTabCompare   -> False
    SetRevisionDetailTab RevTabDraftDiff -> True
    SetCompareFromRevision{}        -> False
    SetCompareToRevision{}          -> False
    SetCompareContextLines{}        -> False
    SetDiffDisplayMode{}            -> False
    OpenDiffBeforeSaveModal         -> True
    CloseDiffBeforeSaveModal        -> False
    SetDiffBeforeSaveContext{}      -> False
    SetDiffBeforeSaveNote{}         -> False
    SetDiffBeforeSaveLabel{}        -> False
    ExpandDiffBeforeSave{}          -> False
    SaveFromDiffBeforeSave          -> True
    ToggleRevisionNamedOnly         -> False
    SetRevisionSearchInput{}        -> False
    SubmitRevisionSearch            -> False
    ClearRevisionSearch             -> False
    SetRevisionDetailContextLines{} -> False
    SetRevisionDraftDiffContext{}   -> True
    RefreshRevisionDraftDiff        -> True
    StartEditRevisionMeta{}         -> False
    CancelEditRevisionMeta          -> False
    SetEditRevisionNoteInput{}      -> False
    SetEditRevisionLabelInput{}     -> False
    SaveRevisionMeta                -> False
    RevisionMetaSaved{}             -> False
    ForkFromRevision{}              -> True
    RevisionForked{}                -> False
    CopyRevisionBody                -> False
    RevisionBodyCopied{}            -> False
    ExportRevisionBody              -> False
    CompareRevisions                -> False
    RevisionsCompared{}             -> False
    RequestRestoreRevision{}        -> False
    CancelRestoreRevision           -> False
    ConfirmRestoreRevision{}        -> False
    RevisionRestored{}              -> False
    ExpandRevisionBody{}            -> False
    ExpandRevisionDiff{}            -> False

-- | 'RevisionDiffAction' が選択中文書・プレビュー・執筆統計を変化させ得るか判定する。
revisionDiffMayAffectWorkspace :: RevisionDiffAction -> Bool
revisionDiffMayAffectWorkspace act = case act of
    ToggleRevisionHistory           -> False
    RefreshRevisionHistory          -> False
    LoadMoreRevisions               -> False
    RevisionListLoaded{}            -> True
    SelectRevision{}                -> False
    RevisionDetailLoaded{}          -> True
    SetRevisionDetailTab{}          -> False
    SetCompareFromRevision{}        -> False
    SetCompareToRevision{}          -> False
    SetCompareContextLines{}        -> False
    SetDiffDisplayMode{}            -> False
    OpenDiffBeforeSaveModal         -> False
    CloseDiffBeforeSaveModal        -> False
    SetDiffBeforeSaveContext{}      -> False
    SetDiffBeforeSaveNote{}         -> False
    SetDiffBeforeSaveLabel{}        -> False
    ExpandDiffBeforeSave{}          -> False
    SaveFromDiffBeforeSave          -> True
    ToggleRevisionNamedOnly         -> False
    SetRevisionSearchInput{}        -> False
    SubmitRevisionSearch            -> False
    ClearRevisionSearch             -> False
    SetRevisionDetailContextLines{} -> False
    SetRevisionDraftDiffContext{}   -> False
    RefreshRevisionDraftDiff        -> False
    StartEditRevisionMeta{}         -> False
    CancelEditRevisionMeta          -> False
    SetEditRevisionNoteInput{}      -> False
    SetEditRevisionLabelInput{}     -> False
    SaveRevisionMeta                -> False
    RevisionMetaSaved{}             -> True
    ForkFromRevision{}              -> False
    RevisionForked{}                -> True
    CopyRevisionBody                -> False
    RevisionBodyCopied{}            -> False
    ExportRevisionBody              -> False
    CompareRevisions                -> False
    RevisionsCompared{}             -> True
    RequestRestoreRevision{}        -> False
    CancelRestoreRevision           -> False
    ConfirmRestoreRevision{}        -> False
    RevisionRestored{}              -> True
    ExpandRevisionBody{}            -> False
    ExpandRevisionDiff{}            -> False

-- | 'RevisionDiffAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
revisionDiffShouldCloseOverflowMenus :: RevisionDiffAction -> Bool
revisionDiffShouldCloseOverflowMenus act = case act of
    ToggleRevisionHistory           -> True
    RefreshRevisionHistory          -> False
    LoadMoreRevisions               -> False
    RevisionListLoaded{}            -> False
    SelectRevision{}                -> False
    RevisionDetailLoaded{}          -> False
    SetRevisionDetailTab{}          -> False
    SetCompareFromRevision{}        -> False
    SetCompareToRevision{}          -> False
    SetCompareContextLines{}        -> False
    SetDiffDisplayMode{}            -> False
    OpenDiffBeforeSaveModal         -> True
    CloseDiffBeforeSaveModal        -> False
    SetDiffBeforeSaveContext{}      -> False
    SetDiffBeforeSaveNote{}         -> False
    SetDiffBeforeSaveLabel{}        -> False
    ExpandDiffBeforeSave{}          -> False
    SaveFromDiffBeforeSave          -> False
    ToggleRevisionNamedOnly         -> False
    SetRevisionSearchInput{}        -> False
    SubmitRevisionSearch            -> False
    ClearRevisionSearch             -> False
    SetRevisionDetailContextLines{} -> False
    SetRevisionDraftDiffContext{}   -> False
    RefreshRevisionDraftDiff        -> False
    StartEditRevisionMeta{}         -> False
    CancelEditRevisionMeta          -> False
    SetEditRevisionNoteInput{}      -> False
    SetEditRevisionLabelInput{}     -> False
    SaveRevisionMeta                -> False
    RevisionMetaSaved{}             -> False
    ForkFromRevision{}              -> True
    RevisionForked{}                -> False
    CopyRevisionBody                -> False
    RevisionBodyCopied{}            -> False
    ExportRevisionBody              -> False
    CompareRevisions                -> False
    RevisionsCompared{}             -> False
    RequestRestoreRevision{}        -> False
    CancelRestoreRevision           -> False
    ConfirmRestoreRevision{}        -> False
    RevisionRestored{}              -> False
    ExpandRevisionBody{}            -> False
    ExpandRevisionDiff{}            -> False

-- | 'RevisionDiffAction' が文書間リンク補完候補を変化させ得るか判定する（401 失効・認証不整合によるワークスペース初期化を含む）。
revisionDiffMayAffectDocLinkCandidates :: RevisionDiffAction -> Bool
revisionDiffMayAffectDocLinkCandidates act = case act of
    ToggleRevisionHistory           -> False
    RefreshRevisionHistory          -> False
    LoadMoreRevisions               -> False
    RevisionListLoaded{}            -> True
    SelectRevision{}                -> False
    RevisionDetailLoaded{}          -> True
    SetRevisionDetailTab{}          -> False
    SetCompareFromRevision{}        -> False
    SetCompareToRevision{}          -> False
    SetCompareContextLines{}        -> False
    SetDiffDisplayMode{}            -> False
    OpenDiffBeforeSaveModal         -> False
    CloseDiffBeforeSaveModal        -> False
    SetDiffBeforeSaveContext{}      -> False
    SetDiffBeforeSaveNote{}         -> False
    SetDiffBeforeSaveLabel{}        -> False
    ExpandDiffBeforeSave{}          -> False
    SaveFromDiffBeforeSave          -> False
    ToggleRevisionNamedOnly         -> False
    SetRevisionSearchInput{}        -> False
    SubmitRevisionSearch            -> False
    ClearRevisionSearch             -> False
    SetRevisionDetailContextLines{} -> False
    SetRevisionDraftDiffContext{}   -> False
    RefreshRevisionDraftDiff        -> False
    StartEditRevisionMeta{}         -> False
    CancelEditRevisionMeta          -> False
    SetEditRevisionNoteInput{}      -> False
    SetEditRevisionLabelInput{}     -> False
    SaveRevisionMeta                -> False
    RevisionMetaSaved{}             -> True
    ForkFromRevision{}              -> False
    RevisionForked{}                -> True
    CopyRevisionBody                -> False
    RevisionBodyCopied{}            -> False
    ExportRevisionBody              -> False
    CompareRevisions                -> False
    RevisionsCompared{}             -> True
    RequestRestoreRevision{}        -> False
    CancelRestoreRevision           -> False
    ConfirmRestoreRevision{}        -> False
    RevisionRestored{}              -> True
    ExpandRevisionBody{}            -> False
    ExpandRevisionDiff{}            -> False

-- | 'DraftCenterMergeAction' の実行前に未同期本文の同期回収が必要か判定する。
draftCenterMergeRequiresPendingBodyFlush :: DraftCenterMergeAction -> Bool
draftCenterMergeRequiresPendingBodyFlush act = case act of
    OpenConflictMerge{}                -> False
    ConflictMergeLoaded{}              -> False
    SelectMergeChoice{}                -> False
    SelectMergeMetadataChoice{}        -> False
    SelectAllMergeChoices{}            -> False
    ToggleMergeCleanRegion{}           -> False
    JumpToNextUnresolvedConflict       -> False
    SaveResolvedMerge                  -> False
    ConflictMergeSaved{}               -> False
    ConflictMergeReloaded{}            -> False
    CloseConflictMerge                 -> False
    OpenDraftCenter                    -> True
    CloseDraftCenter                   -> False
    DraftCenterOpenDocument{}          -> True
    DraftCenterDiscardDraft{}          -> True
    DraftCenterRequestDiscardAllDrafts -> False
    DraftCenterCancelDiscardAllDrafts  -> False
    DraftCenterConfirmDiscardAllDrafts -> True
    DraftCenterSyncNow                 -> False
    DraftCenterOpenMerge{}             -> False
    DraftCenterRecoverOrphan{}         -> True
    DraftCenterDiscardOrphan{}         -> False
    DraftCenterRecoverConflictAsNew{}  -> True
    DraftCenterDiscardConflict{}       -> False
    SetMergeViewTab{}                  -> False
    SetMergeCompareBaseline{}          -> False
    SetMergePreviewBaseline{}          -> False
    ExpandMergePreviewDiff{}           -> False
    FocusMergeConflict{}               -> False
    JumpToMergeConflictStep{}          -> False
    InsertConflictCustomTemplate{}     -> False
    SaveMergedAsNewDocument            -> True
    MergedSavedAsNew{}                 -> False

-- | 'DraftCenterMergeAction' が選択中文書・プレビュー・執筆統計を変化させ得るか判定する。
draftCenterMergeMayAffectWorkspace :: DraftCenterMergeAction -> Bool
draftCenterMergeMayAffectWorkspace act = case act of
    OpenConflictMerge{}                -> False
    ConflictMergeLoaded{}              -> True
    SelectMergeChoice{}                -> False
    SelectMergeMetadataChoice{}        -> False
    SelectAllMergeChoices{}            -> False
    ToggleMergeCleanRegion{}           -> False
    JumpToNextUnresolvedConflict       -> False
    SaveResolvedMerge                  -> True
    ConflictMergeSaved{}               -> True
    ConflictMergeReloaded{}            -> True
    CloseConflictMerge                 -> False
    OpenDraftCenter                    -> False
    CloseDraftCenter                   -> False
    DraftCenterOpenDocument{}          -> True
    DraftCenterDiscardDraft{}          -> True
    DraftCenterRequestDiscardAllDrafts -> False
    DraftCenterCancelDiscardAllDrafts  -> False
    DraftCenterConfirmDiscardAllDrafts -> True
    DraftCenterSyncNow                 -> False
    DraftCenterOpenMerge{}             -> False
    DraftCenterRecoverOrphan{}         -> True
    DraftCenterDiscardOrphan{}         -> False
    DraftCenterRecoverConflictAsNew{}  -> True
    DraftCenterDiscardConflict{}       -> False
    SetMergeViewTab{}                  -> False
    SetMergeCompareBaseline{}          -> False
    SetMergePreviewBaseline{}          -> False
    ExpandMergePreviewDiff{}           -> False
    FocusMergeConflict{}               -> False
    JumpToMergeConflictStep{}          -> False
    InsertConflictCustomTemplate{}     -> False
    SaveMergedAsNewDocument            -> False
    MergedSavedAsNew{}                 -> True

-- | 'DraftCenterMergeAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
draftCenterMergeShouldCloseOverflowMenus :: DraftCenterMergeAction -> Bool
draftCenterMergeShouldCloseOverflowMenus act = case act of
    OpenConflictMerge{}                -> False
    ConflictMergeLoaded{}              -> False
    SelectMergeChoice{}                -> False
    SelectMergeMetadataChoice{}        -> False
    SelectAllMergeChoices{}            -> False
    ToggleMergeCleanRegion{}           -> False
    JumpToNextUnresolvedConflict       -> False
    SaveResolvedMerge                  -> False
    ConflictMergeSaved{}               -> False
    ConflictMergeReloaded{}            -> False
    CloseConflictMerge                 -> False
    OpenDraftCenter                    -> True
    CloseDraftCenter                   -> False
    DraftCenterOpenDocument{}          -> False
    DraftCenterDiscardDraft{}          -> False
    DraftCenterRequestDiscardAllDrafts -> False
    DraftCenterCancelDiscardAllDrafts  -> False
    DraftCenterConfirmDiscardAllDrafts -> False
    DraftCenterSyncNow                 -> False
    DraftCenterOpenMerge{}             -> False
    DraftCenterRecoverOrphan{}         -> False
    DraftCenterDiscardOrphan{}         -> False
    DraftCenterRecoverConflictAsNew{}  -> False
    DraftCenterDiscardConflict{}       -> False
    SetMergeViewTab{}                  -> False
    SetMergeCompareBaseline{}          -> False
    SetMergePreviewBaseline{}          -> False
    ExpandMergePreviewDiff{}           -> False
    FocusMergeConflict{}               -> False
    JumpToMergeConflictStep{}          -> False
    InsertConflictCustomTemplate{}     -> False
    SaveMergedAsNewDocument            -> False
    MergedSavedAsNew{}                 -> False

-- | 'DraftCenterMergeAction' が文書間リンク補完候補を変化させ得るか判定する（401 失効・認証不整合によるワークスペース初期化を含む）。
draftCenterMergeMayAffectDocLinkCandidates :: DraftCenterMergeAction -> Bool
draftCenterMergeMayAffectDocLinkCandidates act = case act of
    OpenConflictMerge{}                -> False
    ConflictMergeLoaded{}              -> True
    SelectMergeChoice{}                -> False
    SelectMergeMetadataChoice{}        -> False
    SelectAllMergeChoices{}            -> False
    ToggleMergeCleanRegion{}           -> False
    JumpToNextUnresolvedConflict       -> False
    SaveResolvedMerge                  -> False
    ConflictMergeSaved{}               -> True
    ConflictMergeReloaded{}            -> True
    CloseConflictMerge                 -> False
    OpenDraftCenter                    -> False
    CloseDraftCenter                   -> False
    DraftCenterOpenDocument{}          -> False
    DraftCenterDiscardDraft{}          -> False
    DraftCenterRequestDiscardAllDrafts -> False
    DraftCenterCancelDiscardAllDrafts  -> False
    DraftCenterConfirmDiscardAllDrafts -> False
    DraftCenterSyncNow                 -> False
    DraftCenterOpenMerge{}             -> False
    DraftCenterRecoverOrphan{}         -> False
    DraftCenterDiscardOrphan{}         -> False
    DraftCenterRecoverConflictAsNew{}  -> False
    DraftCenterDiscardConflict{}       -> False
    SetMergeViewTab{}                  -> False
    SetMergeCompareBaseline{}          -> False
    SetMergePreviewBaseline{}          -> False
    ExpandMergePreviewDiff{}           -> False
    FocusMergeConflict{}               -> False
    JumpToMergeConflictStep{}          -> False
    InsertConflictCustomTemplate{}     -> False
    SaveMergedAsNewDocument            -> False
    MergedSavedAsNew{}                 -> True

-- | 'ShareAction' が認証ワークスペース（選択中文書・プレビュー・執筆統計・リンク補完候補）を変化させ得るか判定する（401 失効・認証不整合・公開ビュー離脱を含む）。
shareActionMayAffectWorkspace :: ShareAction -> Bool
shareActionMayAffectWorkspace act = case act of
    ShareActOpenModal                      -> False
    ShareActCloseModal                     -> False
    ShareActOriginLoaded{}                 -> False
    ShareActStatusLoaded{}                 -> True
    ShareActSelectExpiry{}                 -> False
    ShareActInputPasscode{}                -> False
    ShareActTogglePasscodeVisibility       -> False
    ShareActToggleClearPasscode{}          -> False
    ShareActSubmit                         -> False
    ShareActRequestRotate                  -> False
    ShareActCancelRotate                   -> False
    ShareActConfirmRotate                  -> False
    ShareActSaved{}                        -> True
    ShareActRequestStop                    -> False
    ShareActCancelStop                     -> False
    ShareActConfirmStop                    -> False
    ShareActDeleted{}                      -> True
    ShareActCopyUrl                        -> False
    ShareActUrlCopied{}                    -> False
    ShareActPublicLoaded{}                 -> False
    ShareActPublicInputPasscode{}          -> False
    ShareActPublicTogglePasscodeVisibility -> False
    ShareActPublicSubmitUnlock             -> False
    ShareActPublicUnlocked{}               -> False
    ShareActPublicToggleWritingDirection   -> False
    ShareActPublicRetry                    -> False
    ShareActPublicExit                     -> True

-- | 'ShareAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
shareActionShouldCloseOverflowMenus :: ShareAction -> Bool
shareActionShouldCloseOverflowMenus act = case act of
    ShareActOpenModal                      -> True
    ShareActCloseModal                     -> False
    ShareActOriginLoaded{}                 -> False
    ShareActStatusLoaded{}                 -> False
    ShareActSelectExpiry{}                 -> False
    ShareActInputPasscode{}                -> False
    ShareActTogglePasscodeVisibility       -> False
    ShareActToggleClearPasscode{}          -> False
    ShareActSubmit                         -> False
    ShareActRequestRotate                  -> False
    ShareActCancelRotate                   -> False
    ShareActConfirmRotate                  -> False
    ShareActSaved{}                        -> False
    ShareActRequestStop                    -> False
    ShareActCancelStop                     -> False
    ShareActConfirmStop                    -> False
    ShareActDeleted{}                      -> False
    ShareActCopyUrl                        -> False
    ShareActUrlCopied{}                    -> False
    ShareActPublicLoaded{}                 -> False
    ShareActPublicInputPasscode{}          -> False
    ShareActPublicTogglePasscodeVisibility -> False
    ShareActPublicSubmitUnlock             -> False
    ShareActPublicUnlocked{}               -> False
    ShareActPublicToggleWritingDirection   -> False
    ShareActPublicRetry                    -> False
    ShareActPublicExit                     -> False

-- | 'TemplateAction' の実行前に未同期本文の同期回収が必要か判定する。
templateActionRequiresPendingBodyFlush :: TemplateAction -> Bool
templateActionRequiresPendingBodyFlush act = case act of
    TplActOpenModal            -> False
    TplActCloseModal           -> False
    TplActReload               -> False
    TplActUpdateCreateTitle{}  -> False
    TplActTogglePreview{}      -> False
    TplActRequestCreateDoc{}   -> True
    TplActStartCreate          -> False
    TplActStartEdit{}          -> False
    TplActFillFromCurrentDoc   -> True
    TplActUpdateName{}         -> False
    TplActUpdateTitlePattern{} -> False
    TplActUpdateBodyPattern{}  -> False
    TplActUpdateFormat{}       -> False
    TplActUpdateFolder{}       -> False
    TplActUpdateTags{}         -> False
    TplActSubmitForm           -> False
    TplActRequestDelete{}      -> False
    TplActCancelDelete         -> False
    TplActConfirmDelete{}      -> False

-- | 'TemplateAction' の発火時にオーバーフローメニューを閉じるべきか判定する。
templateActionShouldCloseOverflowMenus :: TemplateAction -> Bool
templateActionShouldCloseOverflowMenus act = case act of
    TplActOpenModal            -> True
    TplActCloseModal           -> False
    TplActReload               -> False
    TplActUpdateCreateTitle{}  -> False
    TplActTogglePreview{}      -> False
    TplActRequestCreateDoc{}   -> True
    TplActStartCreate          -> False
    TplActStartEdit{}          -> False
    TplActFillFromCurrentDoc   -> False
    TplActUpdateName{}         -> False
    TplActUpdateTitlePattern{} -> False
    TplActUpdateBodyPattern{}  -> False
    TplActUpdateFormat{}       -> False
    TplActUpdateFolder{}       -> False
    TplActUpdateTags{}         -> False
    TplActSubmitForm           -> False
    TplActRequestDelete{}      -> False
    TplActCancelDelete         -> False
    TplActConfirmDelete{}      -> False

-- | 'TemplateAction' が選択中文書を変更し得るか判定する。
templateActionMayChangeSelectedDocument :: TemplateAction -> Bool
templateActionMayChangeSelectedDocument act = case act of
    TplActOpenModal            -> False
    TplActCloseModal           -> False
    TplActReload               -> False
    TplActUpdateCreateTitle{}  -> False
    TplActTogglePreview{}      -> False
    TplActRequestCreateDoc{}   -> True
    TplActStartCreate          -> False
    TplActStartEdit{}          -> False
    TplActFillFromCurrentDoc   -> False
    TplActUpdateName{}         -> False
    TplActUpdateTitlePattern{} -> False
    TplActUpdateBodyPattern{}  -> False
    TplActUpdateFormat{}       -> False
    TplActUpdateFolder{}       -> False
    TplActUpdateTags{}         -> False
    TplActSubmitForm           -> False
    TplActRequestDelete{}      -> False
    TplActCancelDelete         -> False
    TplActConfirmDelete{}      -> False

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show VersionInfoAction
deriving instance Show ExportModalAction
deriving instance Show MacroAction
deriving instance Show BackupZipAction
deriving instance Show RevisionDiffAction
deriving instance Show DraftCenterMergeAction

instance Show AccountSettingsAction where
    show ToggleAccountSettings = "ToggleAccountSettings"
    show (InputAccountDisplayName a1) = "InputAccountDisplayName" <> " " <> show a1
    show SubmitAccountProfile = "SubmitAccountProfile"
    show (AccountProfileUpdated a1 a2) = "AccountProfileUpdated" <> " " <> show a1 <> " " <> show a2
    show (InputCurrentPassword _) = "InputCurrentPassword \"<redacted>\""
    show (InputNewPassword _) = "InputNewPassword \"<redacted>\""
    show (InputNewPasswordConfirm _) = "InputNewPasswordConfirm \"<redacted>\""
    show ToggleCurrentPasswordVisibility = "ToggleCurrentPasswordVisibility"
    show ToggleNewPasswordVisibility = "ToggleNewPasswordVisibility"
    show ToggleNewPasswordConfirmVisibility = "ToggleNewPasswordConfirmVisibility"
    show SubmitChangePassword = "SubmitChangePassword"
    show (PasswordChanged a1 a2) = "PasswordChanged" <> " " <> show a1 <> " " <> show a2
    show RequestRevokeAllSessions = "RequestRevokeAllSessions"
    show CancelRevokeAllSessions = "CancelRevokeAllSessions"
    show ConfirmRevokeAllSessions = "ConfirmRevokeAllSessions"
    show (AllSessionsRevoked a1 a2) = "AllSessionsRevoked" <> " " <> show a1 <> " " <> show a2
    show RefreshStorageUsage = "RefreshStorageUsage"
    show (StorageUsageLoaded a1 a2 a3) = "StorageUsageLoaded" <> " " <> show a1 <> " " <> show a2 <> " " <> show a3
    show (LocalCacheUsageLoaded a1 a2) = "LocalCacheUsageLoaded" <> " " <> show a1 <> " " <> show a2
    show RequestClearLocalCache = "RequestClearLocalCache"
    show CancelClearLocalCache = "CancelClearLocalCache"
    show ConfirmClearLocalCache = "ConfirmClearLocalCache"
    show (LocalCacheCleared a1 a2) = "LocalCacheCleared" <> " " <> show a1 <> " " <> show a2
    show (SelectTrashRetentionDays a1) = "SelectTrashRetentionDays" <> " " <> show a1
    show SubmitTrashRetention = "SubmitTrashRetention"
    show (TrashRetentionSaved a1 a2 a3) = "TrashRetentionSaved" <> " " <> show a1 <> " " <> show a2 <> " " <> show a3
    show RefreshActiveSessions = "RefreshActiveSessions"
    show (ActiveSessionsLoaded a1 a2 a3) = "ActiveSessionsLoaded" <> " " <> show a1 <> " " <> show a2 <> " " <> show a3
    show (RevokeActiveSession a1) = "RevokeActiveSession" <> " " <> show a1
    show (ActiveSessionRevoked a1 a2 a3) = "ActiveSessionRevoked" <> " " <> show a1 <> " " <> show a2 <> " " <> show a3
    show RequestRevokeOtherSessions = "RequestRevokeOtherSessions"
    show CancelRevokeOtherSessions = "CancelRevokeOtherSessions"
    show ConfirmRevokeOtherSessions = "ConfirmRevokeOtherSessions"
    show (OtherSessionsRevoked a1 a2) = "OtherSessionsRevoked" <> " " <> show a1 <> " " <> show a2
    show (InputDeleteAccountPassword _) = "InputDeleteAccountPassword \"<redacted>\""
    show ToggleDeleteAccountPasswordVisibility = "ToggleDeleteAccountPasswordVisibility"
    show RequestDeleteAccount = "RequestDeleteAccount"
    show CancelDeleteAccount = "CancelDeleteAccount"
    show ConfirmDeleteAccount = "ConfirmDeleteAccount"
    show (AccountDeleted a1 a2) = "AccountDeleted" <> " " <> show a1 <> " " <> show a2
#endif
