{-# LANGUAGE CPP                #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | 'TamaTsuzura.Client.Action.ClientAction' を構成するドメイン別サブアクション型群 (M72 Phase 3 / M79 RF-CLH-05)。
-- 'State.hs' に残置されていた 4 サブアクション型も含めて本モジュールへ集約し、
-- 認証世代 ('SessionSeq')・リクエスト世代 ('ReqSeq')・JS ハンドル ('JsHandle') をすべて型安全化する。
module TamaTsuzura.Client.Action.SubActions
    ( -- * ドメイン別サブアクション型
      ShortcutEditorAction(..)
    , BulkOrganizeAction(..)
    , TemplateAction(..)
    , ShareAction(..)
    , VersionInfoAction(..)
    , ExportModalAction(..)
    , AccountSettingsAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    ) where

import           Data.Set                        (Set)
import           Data.Text                       (Text)
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupRestoreConflictPolicy(..)
    , ZipExportScope(..)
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
import           TamaTsuzura.Client.Ids
    ( BackupRestoreTag
    , BulkExportTag
    , BulkStreamTag
    , JsHandle
    , MergeTag
    , MultiImportTag
    , PublicShareFetchTag
    , ReqSeq
    , RestoreExistingTag
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    , RevisionPruneTag
    , SessionSeq
    , SessionsFetchTag
    , DocStorageUsageTag
    , ShareFetchTag
    , TemplatesFetchTag
    , VersionFetchTag
    , ZipExportTag
    , ZipStreamTag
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
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutTarget(..)
    )
import           TamaTsuzura.Client.State
    ( BulkPanelMode(..)
    , DiffBeforeSaveContext(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsSource(..)
    , RevisionDetailTab(..)
    , SecretText(..)
    , ShareExpiryPreset(..)
    )
import           TamaTsuzura.Common.Api
    ( BatchFetchDocumentsResponse(..)
    , CreateDocumentRequest(..)
    , DocumentListResponse(..)
    , DocumentStatusFilter(..)
    , SystemVersionInfo(..)
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , DocumentStorageUsageListResponse(..)
    , RevokeSessionsResponse(..)
    , SessionId
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary
    , FolderPath
    , RevisionNumber
    , Tag
    )
import           TamaTsuzura.Common.InlineDiff   (DiffDisplayMode(..))
import           TamaTsuzura.Common.Merge
    ( ConflictChoice(..)
    )
import           TamaTsuzura.Common.Quantity     (ConflictIndex)
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsResponse(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareStatusResponse(..)
    , PublicSharedDocumentResponse(..)
    , ShareToken
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateId
    , TemplateListResponse(..)
    )

-- | ショートカット一覧モーダル内のカスタマイズ編集操作種別。
data ShortcutEditorAction
    = OpToggleEditMode
      -- ^ 閲覧モード / カスタマイズ編集モードを切り替える
    | OpStartRecording !ShortcutTarget
      -- ^ 指定操作に対するキー録音を開始する
    | OpCancelRecording
      -- ^ 進行中のキー録音をキャンセルする
    | OpConfirmConflict
      -- ^ 保留中の重複競合について上書きまたは既定復元を確定する
    | OpCancelConflict
      -- ^ 保留中の重複競合確認をキャンセルする
    | OpDisableTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを無効化 (拡張コマンドは割り当て解除) する
    | OpResetTarget !ShortcutTarget
      -- ^ 指定操作のショートカットを既定値へ戻す (他操作と競合する場合は確認バナーを提示)
    | OpRequestResetAll
      -- ^ 全カスタムショートカットの一括リセット確認バーを表示する
    | OpCancelResetAll
      -- ^ 全カスタムショートカットの一括リセット確認バーを閉じる
    | OpResetAll
      -- ^ すべてのカスタムショートカットを既定値へ一括リセットする
    | OpExportShortcutsJson
      -- ^ カスタムショートカット定義を JSON ファイルへエクスポートする
    | OpImportShortcutsJson
      -- ^ JSON ファイルからカスタムショートカット定義をインポートする
    | OpUpdateSearchQuery !Text
      -- ^ ショートカット一覧の検索クエリを更新する (M69 Phase 3)
    | OpToggleModifiedOnly
      -- ^ 変更済みショートカットのみ表示フィルタを切り替える (M69 Phase 3)
    | OpToggleReverseLookup
      -- ^ 押下キーによる逆引き検索モードの開始／キャンセルを切り替える (M69 Phase 3)
    | OpClearReverseLookup
      -- ^ キー逆引きフィルタを解除する (M69 Phase 3)
    | OpEnableTouchKeyboardCustomize
      -- ^ 狭幅タッチ端末で外部キーボード利用時のカスタマイズを明示有効化する (M69 Phase 3)
    | ShortcutsJsonExported !SessionSeq !(Either Text ())
      -- ^ ショートカット定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
    | ShortcutsJsonFilePicked !SessionSeq !FilePickResult
      -- ^ ショートカット定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
    deriving (Eq)

-- | 複数選択一括操作・フォルダ管理・タグ管理 UI アクションの集約型 (M66)。
data BulkOrganizeAction
    = BulkToggleSelectMode
      -- ^ 複数選択モードの ON/OFF 切替
    | BulkToggleDoc !DocumentId
      -- ^ 指定文書の選択状態トグル
    | BulkSelectAllVisible
      -- ^ 現在表示中の一覧文書を上限 (200 件) まで全選択
    | BulkClearSelection
      -- ^ 選択中文書をすべて解除
    | BulkSetPanel !BulkPanelMode
      -- ^ 移動／タグ追加／タグ削除インラインパネルの切替
    | BulkUpdateFolderInput !Text
      -- ^ 一括フォルダ移動先の入力値更新
    | BulkUpdateTagsInput !Text
      -- ^ 一括タグ追加／削除の入力値更新
    | BulkSubmitMoveFolder
      -- ^ 入力欄のフォルダへ選択文書を一括移動 (空欄時はルート)
    | BulkSubmitMoveToRoot
      -- ^ 選択文書をルート (未分類) へ一括移動
    | BulkSubmitAddTags
      -- ^ 入力欄のタグ群を選択文書へ一括追加
    | BulkSubmitRemoveTags
      -- ^ 入力欄のタグ群を選択文書から一括削除
    | BulkSubmitSetPinned !Bool
      -- ^ 選択文書のピン留め状態を一括設定
    | BulkSubmitSoftDelete
      -- ^ 選択文書を一括ゴミ箱移動
    | BulkSubmitRestore
      -- ^ 選択したゴミ箱文書を一括復元
    | BulkRequestPermanentDelete
      -- ^ 選択したゴミ箱文書の一括完全削除確認モーダルを開く
    | BulkCancelPermanentDelete
      -- ^ 一括完全削除確認モーダルを閉じる
    | BulkConfirmPermanentDelete
      -- ^ 選択したゴミ箱文書の一括完全削除を確定実行
    | BulkOpenFolderManage !FolderPath
      -- ^ 指定フォルダの管理インラインパネルを開く
    | BulkCloseFolderManage
      -- ^ フォルダ管理インラインパネルを閉じる
    | BulkUpdateFolderRenameInput !Text
      -- ^ フォルダリネーム先の入力値更新
    | BulkSubmitRenameFolder
      -- ^ フォルダの一括リネームを実行
    | BulkSubmitDeleteFolderRoot
      -- ^ フォルダ削除 (ルート退避) を実行
    | BulkRequestDeleteFolderTrash
      -- ^ フォルダ削除 (配下ゴミ箱移動) の確認状態へ遷移
    | BulkConfirmDeleteFolderTrash
      -- ^ フォルダ削除 (配下ゴミ箱移動) を確定実行
    | BulkToggleTagManager
      -- ^ タグ一括管理パネルの開閉
    | BulkSelectManageTag !Tag
      -- ^ 編集・削除対象のタグを選択
    | BulkCloseManageTag
      -- ^ タグ個別編集パネルを閉じる
    | BulkUpdateTagRenameInput !Text
      -- ^ タグリネーム／統合先の入力値更新
    | BulkSubmitRenameTag
      -- ^ タグの一括リネーム／統合を実行
    | BulkRequestDeleteTag
      -- ^ タグ一括削除の確認状態へ遷移
    | BulkConfirmDeleteTag
      -- ^ タグ一括削除を確定実行
    deriving (Eq)

-- | 文書テンプレートモーダルおよびパレット操作の集約アクション型 (M66 Phase 3)。
data TemplateAction
    = TemplateOpenModal
      -- ^ テンプレートモーダルを開く
    | TemplateCloseModal
      -- ^ テンプレートモーダルを閉じる
    | TemplateReload
      -- ^ サーバからテンプレート一覧を再取得する
    | TemplateUpdateCreateTitle !Text
      -- ^ 新規文書作成時の任意タイトル入力 (@{{title}}@ 変数用) を更新する
    | TemplateTogglePreview !TemplateId
      -- ^ 指定テンプレートの変数展開プレビュー表示を切り替える
    | TemplateRequestCreateDoc !TemplateId
      -- ^ 指定テンプレートから新規文書作成を要求する (未保存確認対応・オンライン／オフライン両対応)
    | TemplateStartCreate
      -- ^ テンプレート編集モードを解除し新規登録フォームへ戻す
    | TemplateStartEdit !TemplateId
      -- ^ 指定テンプレートを編集フォームへ読み込む
    | TemplateFillFromCurrentDoc
      -- ^ 現在開いている文書のタイトル・本文・形式・フォルダ・タグをフォームへ取り込む
    | TemplateUpdateName !Text
      -- ^ フォーム: テンプレート名を更新する
    | TemplateUpdateTitlePattern !Text
      -- ^ フォーム: タイトル雛形を更新する
    | TemplateUpdateBodyPattern !Text
      -- ^ フォーム: 本文雛形を更新する
    | TemplateUpdateFormat !DocumentFormat
      -- ^ フォーム: 記法フォーマットを更新する
    | TemplateUpdateFolder !Text
      -- ^ フォーム: 既定フォルダを更新する
    | TemplateUpdateTags !Text
      -- ^ フォーム: 既定タグを更新する
    | TemplateSubmitForm
      -- ^ フォームの内容を検証してテンプレートを登録または更新する
    | TemplateRequestDelete !TemplateId
      -- ^ 指定テンプレートの削除 2 段階確認を開始する
    | TemplateCancelDelete
      -- ^ テンプレート削除の確認状態を解除する
    | TemplateConfirmDelete !TemplateId
      -- ^ 指定テンプレートの削除を確定実行する
    | TemplatePreviewTimeLoaded !SessionSeq !UTCTime
      -- ^ テンプレートモーダル展開プレビュー用の現在 UTC 時刻取得完了 (認証セッション世代番号, 現在時刻)
    | TemplatesLoaded !SessionSeq !(ReqSeq TemplatesFetchTag) !(Either ApiClientError TemplateListResponse)
      -- ^ @GET /api/templates@ の結果受信 (認証セッション世代番号, テンプレート取得世代番号, 結果)
    | TemplateSaved !SessionSeq !Bool !(Either ApiClientError DocumentTemplate)
      -- ^ @POST /api/templates@ または @PUT /api/templates/{id}@ の結果受信 (認証世代, 更新か, 結果)
    | TemplateDeleted !SessionSeq !TemplateId !(Either ApiClientError ())
      -- ^ @DELETE /api/templates/{id}@ の結果受信 (認証世代, 削除対象テンプレート ID, 結果)
    | TemplateDocReadyToCreate !SessionSeq !CreateDocumentRequest
      -- ^ 変数展開済みのテンプレート新規文書リクエスト準備完了 (認証世代, 作成リクエスト)
    deriving (Eq)

-- | 公開共有リンク管理モーダルおよび公開閲覧ビューのサブアクション型 (M71 Phase 3)。
data ShareAction
    = ShareOpenModal
      -- ^ 現在選択中の文書の公開共有リンク管理モーダルを開く
    | ShareCloseModal
      -- ^ 公開共有リンク管理モーダルを閉じる
    | ShareOriginLoaded !SessionSeq !(ReqSeq ShareFetchTag) !Text
      -- ^ ブラウザの @window.location.origin@ 読み取り完了 (認証世代, モーダル世代番号, オリジン文字列)
    | ShareStatusLoaded !SessionSeq !(ReqSeq ShareFetchTag) !DocumentId !(Either ApiClientError DocumentShareStatusResponse)
      -- ^ @GET /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 対象文書 ID, 結果)
    | ShareSelectExpiry !ShareExpiryPreset
      -- ^ 有効期限プリセットを選択する
    | ShareInputPasscode !SecretText
      -- ^ 任意パスコード入力欄の値を更新する ('SecretText' により 'Show' 時は自動伏せ字)
    | ShareTogglePasscodeVisibility
      -- ^ パスコード入力欄の表示／非表示を切り替える
    | ShareToggleClearPasscode !Bool
      -- ^ 既存パスコード保護解除チェックボックスを切り替える
    | ShareSubmit
      -- ^ 公開リンクの新規作成または設定更新 (@POST /api/documents/{id}/share@) を送信する
    | ShareRequestRotate
      -- ^ トークン再発行（旧リンク失効）2 段階確認パネルを開く
    | ShareCancelRotate
      -- ^ トークン再発行 2 段階確認をキャンセルする
    | ShareConfirmRotate
      -- ^ トークン再発行を確定送信 (@rotate_token: true@) する
    | ShareSaved !SessionSeq !(ReqSeq ShareFetchTag) !DocumentId !Bool !(Either ApiClientError DocumentShareStatusResponse)
      -- ^ @POST /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 文書 ID, 再発行か, 結果)
    | ShareRequestStop
      -- ^ 公開停止 2 段階確認パネルを開く
    | ShareCancelStop
      -- ^ 公開停止 2 段階確認をキャンセルする
    | ShareConfirmStop
      -- ^ 公開停止を確定送信 (@DELETE /api/documents/{id}/share@) する
    | ShareDeleted !SessionSeq !(ReqSeq ShareFetchTag) !DocumentId !(Either ApiClientError ())
      -- ^ @DELETE /api/documents/{id}/share@ の応答受信 (認証世代, モーダル世代, 文書 ID, 結果)
    | ShareCopyUrl
      -- ^ 公開共有 URL をクリップボードへコピーする
    | ShareUrlCopied !SessionSeq !(ReqSeq ShareFetchTag) !(Either Text ())
      -- ^ 公開共有 URL コピー結果 (認証世代, モーダル世代, 結果)
    | SharePublicLoaded !(ReqSeq PublicShareFetchTag) !ShareToken !(Either ApiClientError PublicSharedDocumentResponse)
      -- ^ @GET /api/public/shared/{token}@ の応答受信 (ビュー世代, トークン, 結果)
    | SharePublicInputPasscode !SecretText
      -- ^ 公開閲覧ページのパスコード入力欄を更新する ('SecretText' により 'Show' 時は自動伏せ字)
    | SharePublicTogglePasscodeVisibility
      -- ^ 公開閲覧ページのパスコード入力欄表示／非表示を切り替える
    | SharePublicSubmitUnlock
      -- ^ 公開閲覧ページのパスコード解除 (@POST /api/public/shared/{token}/unlock@) を送信する
    | SharePublicUnlocked !(ReqSeq PublicShareFetchTag) !ShareToken !(Either ApiClientError PublicSharedDocumentResponse)
      -- ^ @POST /api/public/shared/{token}/unlock@ の応答受信 (ビュー世代, トークン, 結果)
    | SharePublicToggleWritingDirection
      -- ^ 公開閲覧ページの横書き／縦書き表示を切り替える
    | SharePublicRetry
      -- ^ 公開文書読み込みエラー時の再試行
    | SharePublicExit
      -- ^ 公開閲覧ページからアプリ本体 (@RouteHome@) へ戻る
    deriving (Eq)

-- | バージョン情報・Service Worker 診断・キャッシュ再構築モーダルのサブアクション (M38 / M72 Phase 3)。
data VersionInfoAction
    = OpenVersionInfoModal
      -- ^ ヘッダ「表示」設定パネル末尾から「バージョン情報」モーダルを開き、クライアント・SW・サーバ情報を取得する
    | CloseVersionInfoModal
      -- ^ 「バージョン情報」モーダルを閉じる
    | RefreshVersionInfo
      -- ^ 「バージョン情報」モーダル内でクライアント・SW・サーバ情報を再取得する
    | VersionDiagnosticsLoaded !(ReqSeq VersionFetchTag) !Ffi.ClientBuildInfo !Ffi.ServiceWorkerStatus !Ffi.RuntimeDiagnostics
      -- ^ クライアントメタデータ・Service Worker 稼働状態および実行時診断の取得完了 (取得世代, ビルド情報, SW 状態, 実行時診断)
    | CopyRuntimeDiagnostics
      -- ^ アプリ情報タブのパフォーマンス・メモリ診断テキストをクリップボードへコピーする (M83 P-PWA-05)
    | RuntimeDiagnosticsCopied !(ReqSeq VersionFetchTag) !(Either Text ())
      -- ^ 診断テキストコピーの完了通知 (取得世代, 成否)
    | ServerVersionLoadedResult !SessionSeq !(ReqSeq VersionFetchTag) !(Either ApiClientError SystemVersionInfo)
      -- ^ @GET /api/system/version@ の結果受信 (認証セッション世代, 取得世代, 結果)
    | TriggerSwUpdateCheck
      -- ^ 「バージョン情報」モーダル内から手動で @registration.update()@ を実行する
    | SwUpdateCheckCompleted !(ReqSeq VersionFetchTag) !Ffi.SwUpdateCheckResult
      -- ^ 手動 Service Worker 更新確認の完了通知 (取得世代, 判定結果と最新 SW 状態)
    | RequestRebuildAppCache
      -- ^ 「バージョン情報」モーダル内でキャッシュ再構築の確認ステップを開く
    | CancelRebuildAppCache
      -- ^ キャッシュ再構築の確認ステップをキャンセルする
    | ConfirmRebuildAppCache
      -- ^ キャッシュ再構築を確定し、SW 解除・キャッシュ消去・ページ再読み込みを実行する
    | AppCacheRebuildCompleted !(ReqSeq VersionFetchTag) !Ffi.CacheRebuildResult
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
    | ConvertedExportCopied !SessionSeq !(Either Text ())
      -- ^ 形式変換結果のクリップボードコピー完了結果受信 (認証世代番号, 成否)
    | CopyConvertedRichHtml
      -- ^ 形式変換エクスポートの HTML 出力をリッチテキスト (@text/html@ + プレーンテキスト) としてクリップボードへコピーする (M67 Phase 3)
    | ConvertedRichHtmlCopied !SessionSeq !(Either Text ())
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
      -- ^ @PUT /api/me/profile@ の送信
    | AccountProfileUpdated !SessionSeq !(Either ApiClientError UserProfile)
      -- ^ @PUT /api/me/profile@ の応答受信 (認証世代, 結果)
    | InputCurrentPassword !SecretText
      -- ^ 現在のパスワード入力変更 ('SecretText' により 'Show' 時は自動伏せ字)
    | InputNewPassword !SecretText
      -- ^ 新しいパスワード入力変更
    | InputNewPasswordConfirm !SecretText
      -- ^ 新しいパスワード確認入力変更
    | ToggleCurrentPasswordVisibility
      -- ^ 現在のパスワード表示/非表示切替
    | ToggleNewPasswordVisibility
      -- ^ 新しいパスワード表示/非表示切替
    | ToggleNewPasswordConfirmVisibility
      -- ^ 新しいパスワード確認表示/非表示切替
    | SubmitChangePassword
      -- ^ @PUT /api/me/password@ の送信
    | PasswordChanged !SessionSeq !(Either ApiClientError AuthSessionResponse)
      -- ^ @PUT /api/me/password@ の応答受信 (認証世代, 結果)
    | RequestRevokeAllSessions
      -- ^ 全端末セッション失効の確認ステップを開く
    | CancelRevokeAllSessions
      -- ^ 全端末セッション失効の確認ステップを閉じる
    | ConfirmRevokeAllSessions
      -- ^ @POST /api/auth/sessions/revoke-all@ を実行する
    | AllSessionsRevoked !SessionSeq !(Either ApiClientError RevokeSessionsResponse)
      -- ^ @POST /api/auth/sessions/revoke-all@ の応答受信 (認証世代, 結果)
    | RefreshStorageUsage
      -- ^ アカウント設定モーダルのストレージ使用量・ローカルキャッシュ使用量を再取得する (M71 Phase 1)
    | StorageUsageLoaded !SessionSeq !UTCTime !(Either ApiClientError StorageUsageResponse)
      -- ^ @GET /api/me/storage-usage@ の応答受信 (認証世代, 取得時刻 UTC, 結果)
    | ToggleDocumentStorageUsage
      -- ^ 文書別ストレージ使用量内訳 (過去リビジョン含む) のオンデマンド展開／折りたたみを切り替える (M92)
    | SelectDocumentStorageUsageStatus !DocumentStatusFilter
      -- ^ 文書別ストレージ使用量内訳の対象ステータスフィルタ (@all@ / @active@ / @trashed@) を切り替える
    | LoadMoreDocumentStorageUsage
      -- ^ 文書別ストレージ使用量内訳の次ページを追加取得する
    | DocumentStorageUsageLoaded !SessionSeq !(ReqSeq DocStorageUsageTag) !Bool !(Either ApiClientError DocumentStorageUsageListResponse)
      -- ^ @GET /api/me/storage-usage/documents@ の応答受信 (認証世代, 取得世代, 追加ページか, 結果)
    | OpenDocumentFromStorageUsage !DocumentId
      -- ^ 文書別ストレージ使用量一覧から設定モーダルを閉じて対象文書を開く
    | LocalCacheUsageLoaded !SessionSeq !(Either Text LocalCacheUsage)
      -- ^ IndexedDB ローカルキャッシュ使用量集計の応答受信 (認証世代, 結果)
    | RequestClearLocalCache
      -- ^ IndexedDB ローカルキャッシュ手動クリアの二段階確認を開く
    | CancelClearLocalCache
      -- ^ IndexedDB ローカルキャッシュ手動クリアの二段階確認を閉じる
    | ConfirmClearLocalCache
      -- ^ IndexedDB ローカル文書キャッシュのみを安全クリアする (未保存ドラフト・未同期キュー・競合退避は保護)
    | LocalCacheCleared !SessionSeq !(Either Text ())
      -- ^ IndexedDB ローカル文書キャッシュクリアの完了結果 (認証世代, 結果)
    | SelectTrashRetentionDays !(Maybe Int)
      -- ^ ゴミ箱自動期限削除の保持日数プリセット選択変更 ('Nothing' は無効)
    | SubmitTrashRetention
      -- ^ @PUT /api/me/trash-retention@ の送信
    | TrashRetentionSaved !SessionSeq !UTCTime !(Either ApiClientError TrashRetentionResponse)
      -- ^ @PUT /api/me/trash-retention@ の応答受信 (認証世代, 保存完了時刻 UTC, 保持日数と即時削除件数)
    | RefreshActiveSessions
      -- ^ アクティブセッション一覧 (@GET /api/auth/sessions@) を再取得する (M71 Phase 2)
    | ActiveSessionsLoaded !SessionSeq !(ReqSeq SessionsFetchTag) !(Either ApiClientError ActiveSessionListResponse)
      -- ^ @GET /api/auth/sessions@ の応答受信 (認証世代, セッション取得世代, 結果)
    | RevokeActiveSession !SessionId
      -- ^ 指定した非現在セッションを個別失効 (@DELETE /api/auth/sessions/{sessionId}@) する
    | ActiveSessionRevoked !SessionSeq !SessionId !(Either ApiClientError ())
      -- ^ @DELETE /api/auth/sessions/{sessionId}@ の応答受信 (認証世代, 対象セッション ID, 結果)
    | RequestRevokeOtherSessions
      -- ^ 「現在の端末以外をすべてサインアウト」の二段階確認ステップを開く
    | CancelRevokeOtherSessions
      -- ^ 「現在の端末以外をすべてサインアウト」の確認ステップを閉じる
    | ConfirmRevokeOtherSessions
      -- ^ @POST /api/auth/sessions/revoke-others@ を実行する
    | OtherSessionsRevoked !SessionSeq !(Either ApiClientError RevokeSessionsResponse)
      -- ^ @POST /api/auth/sessions/revoke-others@ の応答受信 (認証世代, 結果)
    | InputDeleteAccountPassword !SecretText
      -- ^ セルフサービスアカウント削除用の現在パスワード入力変更 ('SecretText' により 'Show' 時は自動伏せ字)
    | ToggleDeleteAccountPasswordVisibility
      -- ^ セルフサービスアカウント削除用パスワードの表示/非表示切替
    | RequestDeleteAccount
      -- ^ セルフサービスアカウント削除の最終確認ステップを開く (パスワード入力検証後)
    | CancelDeleteAccount
      -- ^ セルフサービスアカウント削除の確認ステップを閉じる
    | ConfirmDeleteAccount
      -- ^ @POST /api/me/delete@ を確定実行する
    | AccountDeleted !SessionSeq !(Either ApiClientError ())
      -- ^ @POST /api/me/delete@ の応答受信 (認証世代, 結果)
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
    | DeleteMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットを削除する (確定実行)
    | RequestDeleteMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットの 2 段階削除確認を表示する (M69 Phase 3)
    | CancelDeleteMacroSlot
      -- ^ マクロスロット削除確認をキャンセルする (M69 Phase 3)
    | DuplicateMacroSlot !MacroSlotId
      -- ^ 指定マクロスロットを別名複製する (M69 Phase 3)
    | DeleteMacroStep !MacroSlotId !Int
      -- ^ 指定マクロスロットの指定 0 始まりステップを削除する (M69 Phase 3)
    | MoveMacroStep !MacroSlotId !Int !Int
      -- ^ 指定マクロスロットの指定ステップを上下移動する (slotId, index, delta) (M69 Phase 3)
    | CancelMacroReplay
      -- ^ 進行中のマクロ再生を明示中断する (M69 Phase 3)
    | ExportMacrosJson
      -- ^ 登録済みキーボードマクロ定義を JSON ファイルへエクスポートする
    | MacrosJsonExported !SessionSeq !(Either Text ())
      -- ^ マクロ定義 JSON エクスポートの完了結果 (認証セッション世代番号, 結果)
    | RequestImportMacrosJson
      -- ^ キーボードマクロ定義 JSON ファイルの選択ダイアログを開く
    | MacrosJsonFilePicked !SessionSeq !FilePickResult
      -- ^ マクロ定義 JSON ファイル選択結果の受信 (認証セッション世代番号, 結果)
    deriving (Eq)

-- | 全文書 JSON バックアップ・フォルダ階層 ZIP エクスポートおよび JSON/ZIP 復元モーダルのサブアクション (M52 / M66 / M68 / M72 / M79 RF-CLH-05)。
-- 非同期バッチループの継続コンテキストは 'TamaTsuzura.Client.State.SubStates.ActiveBatchJob' 側へ移管し、
-- 全ステップ応答を 3〜4 引数の型安全アクションへ圧縮するとともに JSON/ZIP 復元完了ハンドラを単一化した。
data BackupZipAction
    = RequestBulkExport
      -- ^ 稼働中文書を JSON バックアップとして一括エクスポートする
    | CancelBulkExport
      -- ^ 実行中の一括エクスポートをキャンセルする
    | BulkExportPageLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either ApiClientError DocumentListResponse)
      -- ^ 一括エクスポート用の文書一覧ページ取得結果 (認証世代, 出力世代, 結果)
    | BulkExportStreamStarted !SessionSeq !(ReqSeq BulkExportTag) !(Either Text (JsHandle BulkStreamTag))
      -- ^ ストリーミング一括エクスポート開始結果 (認証世代, 出力世代, ハンドル結果)
    | BulkExportDocLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either ApiClientError Document)
      -- ^ 一括エクスポート用の単一文書本文取得結果 (認証世代, 出力世代, 結果)
    | BulkExportBatchLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either ApiClientError BatchFetchDocumentsResponse)
      -- ^ 一括エクスポート用の複数文書一括取得結果 (認証世代, 出力世代, 結果)
    | BulkExportDocAppended !SessionSeq !(ReqSeq BulkExportTag) !(Either Text ())
      -- ^ 一括エクスポート用の単一文書／バッチストリーム追記結果 (認証世代, 出力世代, 結果)
    | OfflineBulkExportLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either Text [CachedDocumentSummary])
      -- ^ オフライン一括エクスポート用のキャッシュサマリ一覧読込結果 (認証世代, 出力世代, 結果)
    | OfflineBulkExportStreamStarted !SessionSeq !(ReqSeq BulkExportTag) !(Either Text (JsHandle BulkStreamTag))
      -- ^ オフラインストリーミング一括エクスポート開始結果 (認証世代, 出力世代, ハンドル結果)
    | OfflineBulkExportDocLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either Text (Maybe CachedDocument))
      -- ^ オフライン一括エクスポート用の単一キャッシュ文書読込結果 (認証世代, 出力世代, 結果)
    | OfflineBulkExportDocAppended !SessionSeq !(ReqSeq BulkExportTag) !(Either Text ())
      -- ^ オフライン一括エクスポート用の単一文書ストリーム追記結果 (認証世代, 出力世代, 結果)
    | BulkExportFinished !SessionSeq !(Either ApiClientError (Either Text Int))
      -- ^ 全文書一括エクスポートの完了結果 (セッション世代番号, 認証エラー / 実行結果件数)
    | ToggleBackupIncludeTrashed
      -- ^ JSON バックアップ出力オプション: ゴミ箱の文書も含める
    | ToggleBackupIncludeRevisions
      -- ^ JSON バックアップ出力オプション: リビジョン履歴も含める（オンライン専用）
    | BulkExportDocRevisionsLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either ApiClientError RevisionListResponse)
      -- ^ 完全 JSON バックアップ用の単一文書リビジョン一覧ページ取得結果 (認証世代, 出力世代, 結果)
    | BulkExportDocRevisionDetailLoaded !SessionSeq !(ReqSeq BulkExportTag) !(Either ApiClientError RevisionDetail)
      -- ^ 完全 JSON バックアップ用の単一リビジョン詳細取得結果 (認証世代, 出力世代, 結果)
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
    | ZipExportPageLoaded !SessionSeq !(ReqSeq ZipExportTag) !(Either ApiClientError DocumentListResponse)
      -- ^ ZIP 出力用の文書一覧ページ取得結果 (認証世代, ZIP世代, 結果)
    | ZipExportStreamStarted !SessionSeq !(ReqSeq ZipExportTag) !(Either Text (JsHandle ZipStreamTag))
      -- ^ ZIP ストリーミング出力の開始結果 (認証世代, ZIP世代, ハンドル)
    | ZipExportDocLoaded !SessionSeq !(ReqSeq ZipExportTag) !(Either ApiClientError Document)
      -- ^ ZIP 出力用の単一文書本文取得結果 (認証世代, ZIP世代, 結果)
    | ZipExportBatchLoaded !SessionSeq !(ReqSeq ZipExportTag) !(Either ApiClientError BatchFetchDocumentsResponse)
      -- ^ ZIP 出力用の複数文書一括取得結果 (認証世代, ZIP世代, 結果)
    | ZipExportDocAppended !SessionSeq !(ReqSeq ZipExportTag) !(Either Text ())
      -- ^ ZIP 出力用の単一エントリ／バッチ追記結果 (認証世代, ZIP世代, 結果)
    | OfflineZipExportLoaded !SessionSeq !(ReqSeq ZipExportTag) !(Maybe (Set DocumentId)) !(Either Text [CachedDocumentSummary])
      -- ^ オフライン ZIP 出力用のキャッシュサマリ一覧および本文検索一致 ID 取得結果 (認証世代, ZIP世代, 本文一致 ID 集合, 結果)
    | OfflineZipExportStreamStarted !SessionSeq !(ReqSeq ZipExportTag) !(Either Text (JsHandle ZipStreamTag))
      -- ^ オフライン ZIP ストリーミング開始結果 (認証世代, ZIP世代, ハンドル)
    | OfflineZipExportDocLoaded !SessionSeq !(ReqSeq ZipExportTag) !(Either Text (Maybe CachedDocument))
      -- ^ オフライン ZIP 出力用の単一キャッシュ文書読込結果 (認証世代, ZIP世代, 結果)
    | OfflineZipExportDocAppended !SessionSeq !(ReqSeq ZipExportTag) !(Either Text ())
      -- ^ オフライン ZIP 出力用の単一エントリ追記結果 (認証世代, ZIP世代, 結果)
    | ZipExportFinished !SessionSeq !(ReqSeq ZipExportTag) !(Either ApiClientError (Either Text Int))
      -- ^ フォルダ階層 ZIP 一括エクスポートの完了結果 (認証世代, ZIP世代, 結果件数)
    | RequestPickBackupJsonFile
      -- ^ 復元対象の JSON / ZIP バックアップファイル選択ダイアログを開く
    | BackupJsonFilePicked !SessionSeq !FilePickResult
      -- ^ バックアップ JSON ファイル選択結果 (認証世代, 選択結果、後方互換・テスト用)
    | BackupOrZipFilePicked !SessionSeq !BackupOrZipPickResult
      -- ^ バックアップ JSON または ZIP ファイル選択・事前スキャン結果 (認証世代, 結果)
    | ClearBackupRestoreFile
      -- ^ 選択済みのバックアップファイルとプレビューをクリアする
    | SetBackupRestoreConflictPolicy !BackupRestoreConflictPolicy
      -- ^ バックアップ復元時の重複衝突ポリシーを切り替える
    | BackupRestoreExistingPageLoaded !SessionSeq !(ReqSeq RestoreExistingTag) ![DocumentSummary] !(Either ApiClientError DocumentListResponse)
      -- ^ 重複スキップ判定用の稼働中文書サマリ一覧取得結果 (オンライン)
    | BackupRestoreExistingOfflineLoaded !SessionSeq !(ReqSeq RestoreExistingTag) !(Either Text [CachedDocumentSummary])
      -- ^ 重複スキップ判定用のキャッシュサマリ一覧取得結果 (オフライン)
    | StartBackupRestore
      -- ^ 検証済み JSON / ZIP バックアップからの直列復元インポートを開始する
    | CancelBackupRestore
      -- ^ 進行中のバックアップ復元インポートを中断する
    | ZipRestoreEntryRead !SessionSeq !(ReqSeq BackupRestoreTag) !ZipEntryReadResult
      -- ^ ZIP 復元 1 件のオンデマンド本文展開結果 (認証世代, 復元世代, 展開結果)
    | RestoreItemCompleted !SessionSeq !(ReqSeq BackupRestoreTag) !(Either ApiClientError Document)
      -- ^ オンライン JSON / ZIP 復元 1 件作成完了応答 (認証世代, 復元世代, API結果)
    | RestoreOfflineItemSaved !SessionSeq !(ReqSeq BackupRestoreTag) !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン JSON / ZIP 復元 1 件永続化応答 (認証世代, 復元世代, 永続化結果)
    | ToggleImportParseFrontmatter
      -- ^ 通常 @.md@ インポート時の任意 YAML Frontmatter メタデータ復元トグルを切り替える
    | RequestImportDocument
      -- ^ ローカルファイルからのインポート開始要求 (未保存変更があれば確認ダイアログ)
    | ImportFilePicked !FilePickResult
      -- ^ ファイル選択ダイアログからの読み込み結果受信
    | DocumentImported !SessionSeq !Text !(Either ApiClientError Document)
      -- ^ インポートに伴う @POST /api/documents@ の結果受信 (認証セッション世代番号, 元ファイル名, 結果)
    | OfflineImportCreated !SessionSeq ![(Document, PendingSyncSave, CachedDocument)] !Int !(Maybe Text)
      -- ^ オフラインインポート (@local-*@) の作成・永続化完了応答 (認証世代, 作成レコード群, 失敗件数, 先頭エラー)
    | MultiImportFinished !SessionSeq !(Either ApiClientError ([Document], Int, Maybe Text))
      -- ^ 複数ファイル一括インポートの完了結果 (セッション世代番号, 認証エラー / (作成文書一覧, 失敗件数, 先頭エラー))
    | MultiImportFileRead !SessionSeq !(ReqSeq MultiImportTag) !FilePickResult
      -- ^ 複数ファイル逐次インポートの 1 ファイル読込結果 (認証世代, 逐次世代, 読込結果)
    | MultiImportItemCompleted !SessionSeq !(ReqSeq MultiImportTag) !(Either ApiClientError Document)
      -- ^ オンライン複数ファイル逐次インポートの 1 件作成完了応答 (認証世代, 逐次世代, API結果)
    | MultiImportOfflineItemSaved !SessionSeq !(ReqSeq MultiImportTag) !(Either Text (Document, PendingSyncSave, CachedDocument))
      -- ^ オフライン複数ファイル逐次インポートの 1 件永続化応答 (認証世代, 逐次世代, 永続化結果)
    | CancelMultiImport
      -- ^ 進行中の複数ファイル逐次インポートをキャンセルする
    | FileDropped !FileDropEvent
      -- ^ ワークスペースへのドラッグ＆ドロップ取り込みイベント受信
    | DropImportConfirmed !FilePickResult ![Text]
      -- ^ 未保存確認ダイアログ経由で承認されたドラッグ＆ドロップテキストファイルの取り込み実行
    deriving (Eq)

-- | リビジョン履歴閲覧・2 版比較・保存前差分確認・メタデータ編集・複製のサブアクション (M4 / M7 / M53 / M68 / M72 Phase 3)。
data RevisionDiffAction
    = ToggleRevisionHistory
      -- ^ リビジョン履歴パネルの開閉
    | RefreshRevisionHistory
      -- ^ 現在開いている文書のリビジョン履歴一覧を再取得する
    | LoadMoreRevisions
      -- ^ 現在開いている文書のリビジョン履歴の次ページを追加取得する
    | RevisionListLoaded !SessionSeq !(ReqSeq RevisionListTag) !DocumentId !Bool !(Either ApiClientError RevisionListResponse)
      -- ^ @GET /api/documents/{id}/revisions@ の結果受信 (認証世代, 一覧世代, 文書 ID, 追加読み込みフラグ, 結果)
    | SelectRevision !RevisionNumber
      -- ^ 履歴一覧から特定リビジョンを選択し詳細を取得する
    | RevisionDetailLoaded !SessionSeq !(ReqSeq RevisionDetailTag) !DocumentId !RevisionNumber !(Either ApiClientError RevisionDetail)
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
    | RevisionMetaSaved !SessionSeq !DocumentId !RevisionNumber !(Either ApiClientError RevisionSummary)
      -- ^ @PUT /api/documents/{id}/revisions/{revision}/metadata@ の結果受信 (M68 Phase 1)
    | ForkFromRevision !RevisionNumber
      -- ^ 選択中の過去リビジョンから別文書を新規作成（フォーク）する (M68 Phase 1)
    | RevisionForked !SessionSeq !(Either ApiClientError Document)
      -- ^ 過去版フォーク (@POST /api/documents@) の結果受信 (M68 Phase 1)
    | CopyRevisionBody
      -- ^ 選択中の過去リビジョン本文をクリップボードへコピーする (M68 Phase 1)
    | RevisionBodyCopied !SessionSeq !(Either Text ())
      -- ^ 過去リビジョン本文コピーの完了結果受信 (M68 Phase 1)
    | ExportRevisionBody
      -- ^ 選択中の過去リビジョン本文をローカルファイルとしてダウンロードする (M68 Phase 1)
    | CompareRevisions
      -- ^ 現在選択中の比較元・比較先リビジョンで比較 API を実行する
    | RevisionsCompared !SessionSeq !(ReqSeq RevisionCompareTag) !DocumentId !(Either ApiClientError RevisionCompareResponse)
      -- ^ @GET /api/documents/{id}/revisions/compare@ の結果受信 (認証世代, 比較世代, 文書 ID, 結果)
    | RequestRestoreRevision !RevisionNumber
      -- ^ 選択リビジョンへの復元確認ダイアログを表示する
    | CancelRestoreRevision
      -- ^ 過去リビジョン復元の確認ダイアログを閉じる
    | ConfirmRestoreRevision !RevisionNumber
      -- ^ 過去リビジョンへの復元を確定実行する (@POST /api/documents/{id}/revisions/{revision}/restore@)
    | RevisionRestored !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 過去リビジョン復元の結果受信 (認証世代, 文書 ID, 結果)
    | ExpandRevisionBody !Bool
      -- ^ 大容量リビジョン本文の表示文字数上限を拡張する ('True' で全表示)
    | ExpandRevisionDiff !Bool
      -- ^ 大容量リビジョン差分の表示行数上限を拡張する ('True' で全表示)
    | OpenPruneRevisionsModal !DocumentId !Text !RevisionNumber !PruneRevisionsSource !PruneRevisionsMode
      -- ^ 過去リビジョン削除モーダルを開き、@dry_run = true@ 見積もりを開始する (M93)
    | ClosePruneRevisionsModal
      -- ^ 過去リビジョン削除モーダルを閉じる (設定タブ起動時は設定モーダルへ復帰)
    | SelectPruneRevisionsMode !PruneRevisionsMode
      -- ^ 過去リビジョン削除の保持基準を切り替え、見積もりを再取得する
    | SetPruneCustomKeepInput !Text
      -- ^ カスタム保持件数入力欄を更新する
    | ApplyPruneCustomKeep
      -- ^ カスタム保持件数入力欄の値を検証して見積もりを再取得する
    | PruneRevisionsPreviewLoaded !SessionSeq !(ReqSeq RevisionPruneTag) !DocumentId !(Either ApiClientError PruneRevisionsResponse)
      -- ^ @dry_run = true@ 見積もり取得の結果受信
    | ConfirmPruneRevisions
      -- ^ 過去リビジョン削除を確定実行する (@dry_run = false@)
    | PruneRevisionsCompleted !SessionSeq !DocumentId !(Either ApiClientError PruneRevisionsResponse)
      -- ^ 過去リビジョン削除の本実行結果受信
    deriving (Eq)

-- | ドラフトセンターおよび 3-way 競合マージモーダルのサブアクション (M7 / M68 / M72 Phase 3)。
data DraftCenterMergeAction
    = OpenConflictMerge !DocumentId
      -- ^ 競合退避レコードに対して 3-way マージ解決モーダルを開く
    | ConflictMergeLoaded !SessionSeq !(ReqSeq MergeTag) !DocumentId !(Either ApiClientError Document) !(Either ApiClientError RevisionDetail)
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
    | ConflictMergeSaved !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ保存の応答受信 (認証世代, 文書 ID, 結果)
    | ConflictMergeReloaded !SessionSeq !(ReqSeq MergeTag) !DocumentId !PendingSyncSave !(Either ApiClientError Document)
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
    | MergedSavedAsNew !SessionSeq !DocumentId !(Either ApiClientError Document)
      -- ^ 3-way マージ結果の別文書保存 (@POST /api/documents@) 応答 (認証世代, 元競合文書 ID, 結果)
    deriving (Eq)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show ShortcutEditorAction
deriving instance Show BulkOrganizeAction
deriving instance Show TemplateAction
deriving instance Show ShareAction
deriving instance Show VersionInfoAction
deriving instance Show ExportModalAction
deriving instance Show AccountSettingsAction
deriving instance Show MacroAction
deriving instance Show BackupZipAction
deriving instance Show RevisionDiffAction
deriving instance Show DraftCenterMergeAction
#endif
