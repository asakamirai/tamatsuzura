{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | 'TamaTsuzura.Client.State.ClientState' を構成するドメイン別サブステート群 (M72 Phase 3)。
-- プレビュー・アウトライン・執筆統計・マルチ端末設定同期・ルーティング・ブリッジ同期・
-- 一括エクスポート／ゴミ箱・保存済み検索・ドラフトセンター・パレット・拡張ランタイムの
-- 各状態を独立した正格レコードとして分離し、認証切替・文書切替時のリセット漏れを防ぐ。
module TamaTsuzura.Client.State.SubStates
    ( -- * プレビュー・アウトラインキャッシュ
      defaultPreviewRenderLimit
    , PreviewCacheState(..)
    , emptyPreviewCacheState
    , resetPreviewCacheState
    , OutlineState(..)
    , emptyOutlineState
      -- * ブラウザブリッジ同期・一括操作・ドラフトセンター
    , BridgeSyncState(..)
    , emptyBridgeSyncState
    , BulkExportState(..)
    , emptyBulkExportState
    , resetBulkExportState
    , BulkTrashState(..)
    , emptyBulkTrashState
    , resetBulkTrashState
    , BulkExportOnlineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOfflineJob(..)
    , ZipExportOnlineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOfflineJob(..)
    , RestoreSource(..)
    , RestoreJobState(..)
    , MultiImportJobState(..)
    , BulkTrashJobState(..)
    , ActiveBatchJob(..)
    , DraftCenterState(..)
    , emptyDraftCenterState
    , resetDraftCenterState
      -- * 執筆統計・設定同期・ルーティング
    , WritingStatsState(..)
    , emptyWritingStatsState
    , resetWritingStatsState
    , setWritingGoals
    , PrefsSyncStatus(..)
    , maxPrefsConflictRetries
    , PrefsSyncState(..)
    , emptyPrefsSyncState
    , resetPrefsSyncState
    , RoutingState(..)
    , initialRoutingState
    , resetRoutingTransientState
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , initialWorkspaceLoadState
    , resetWorkspaceLoadForSession
      -- * 保存済み検索・クイックパレット・拡張ランタイム
    , PendingSearchJump(..)
    , SavedSearchState(..)
    , emptySavedSearchState
    , setSavedSearches
    , QuickPaletteState(..)
    , emptyQuickPaletteState
    , resetQuickPaletteState
    , setRecentDocIds
    , ExtensionParamPromptState(..)
    , ExtensionCatalogEntry(..)
    , defaultEnabledExtensions
    , ExtensionRuntimeState(..)
    , initialExtensionRuntimeState
    , resetExtensionRuntimeState
    , setEnabledExtensions
    , setExtensionParams
    , setPinnedQuickCommands
    , setSaveHookCommands
    ) where

import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.Api
    ( ApiClientError
    , AppBasePath
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry
    , ZipExportScope
    , ZipImportCandidate
    )
import           TamaTsuzura.Client.CodeHighlight
    ( CodeTokenKind
    )
import           TamaTsuzura.Client.EditorBridge
    ( DocLinkCandidate(..)
    , WritingStats(..)
    , defaultReadingSpeedCpm
    , emptyWritingStats
    )
import           TamaTsuzura.Client.Ids
    ( BackupRestoreTag
    , BulkExportTag
    , BulkStreamTag
    , BulkTrashTag
    , IdleAutoSaveTag
    , ImportSessionTag
    , JsHandle
    , MultiImportTag
    , PreviewDebounceTag
    , QuickSwitcherDebTag
    , QuickSwitcherReqTag
    , ReqSeq
    , SessionSeq
    , UserPrefsMutationTag
    , WikiLinkLookupTag
    , WritingStatsDebounceTag
    , ZipExportTag
    , ZipReaderTag
    , ZipStreamTag
    , initialReqSeq
    , nextReqSeq
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock(..)
    , OutlineHeading(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( PendingSyncSave
    )
import           TamaTsuzura.Client.QuickPalette
    ( PaletteCommandKey(..)
    , PaletteMode(..)
    )
import           TamaTsuzura.Client.Routing
    ( HistoryMode(..)
    )
import           TamaTsuzura.Common.Auth
    ( UserId
    , UserProfile
    )
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , TagSet
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch
    , SyncedDisplaySettings
    , UserPreferencesPayload
    , UserPreferencesResponse
    )
import           TamaTsuzura.Common.Revision
    ( RevisionDetail
    , RevisionSummary
    )
import           TamaTsuzura.Common.Search
    ( SearchMatchInfo
    )
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionDiagnostic(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

-- | 大容量 Markdown プレビューの既定初期描画ブロック数上限。
defaultPreviewRenderLimit :: Int
defaultPreviewRenderLimit = 250

-- | Markdown／プレーンテキストプレビューのデバウンス・メモ化キャッシュ状態。
data PreviewCacheState = PreviewCacheState
    { previewDebounceSeq      :: !(ReqSeq PreviewDebounceTag)
      -- ^ 分割プレビュー更新デバウンスの世代番号 (古いタイマー応答を無視する)
    , hasCachedPreview        :: !Bool
      -- ^ プレビュー AST キャッシュが現在文書で 1 回以上同期済みか (空文書での不要フォールバック防止)
    , cachedPreviewFormat     :: !DocumentFormat
      -- ^ メモ化済みプレビュー AST の文書形式 (Markdown / PlainText 切替時のキャッシュ再構築判定用)
    , cachedPreviewSource     :: !Text
      -- ^ メモ化済みプレビューの元本文テキスト
    , cachedPreviewBlocks     :: ![LocatedMarkdownBlock]
      -- ^ メモ化済みソース行範囲付きプレビュー AST (プレビュー表示中かつ本文・形式変更時のみ再パース)
    , cachedPreviewHeadings   :: ![OutlineHeading]
      -- ^ メモ化済みプレビュー全体見出し一覧 (@[TOC]@ 描画用。再描画ごとの 'extractOutlineHeadings' を回避; RF-CLH-07)
    , cachedPreviewCodeTokens :: !(Map (Maybe Text, Text) [(CodeTokenKind, Text)])
      -- ^ メモ化済みコードブロック構文ハイライトトークン列 (再描画ごとの 'tokenizeCodeBlock' を回避; RF-CLH-07)
    , previewRenderLimit      :: !Int
      -- ^ 大容量 Markdown プレビューの描画ブロック上限数 (VDOM 再描画負荷軽減用)
    } deriving (Eq)

-- | 初期状態の 'PreviewCacheState'。
emptyPreviewCacheState :: PreviewCacheState
emptyPreviewCacheState = PreviewCacheState
    { previewDebounceSeq      = initialReqSeq
    , hasCachedPreview        = False
    , cachedPreviewFormat     = FormatMarkdown
    , cachedPreviewSource     = ""
    , cachedPreviewBlocks     = []
    , cachedPreviewHeadings   = []
    , cachedPreviewCodeTokens = Map.empty
    , previewRenderLimit      = defaultPreviewRenderLimit
    }

-- | 世代番号を進めて古い遅延プレビュータイマーを無効化しつつキャッシュを初期化する。
resetPreviewCacheState :: PreviewCacheState -> PreviewCacheState
resetPreviewCacheState pc = emptyPreviewCacheState
    { previewDebounceSeq = nextReqSeq pc.previewDebounceSeq
    }

-- | ライブアウトライン見出しのメモ化キャッシュ状態。開閉自体は 'ClientState.inspectorTab' が管理する (M78 RF-UI-03)。
data OutlineState = OutlineState
    { hasCachedOutline        :: !Bool
      -- ^ ライブアウトライン見出しキャッシュが現在文書で 1 回以上同期済みか
    , cachedOutlineSource     :: !Text
      -- ^ メモ化済みライブアウトラインの元本文テキスト
    , cachedOutlineHeadings   :: ![OutlineHeading]
      -- ^ メモ化済みライブアウトライン見出し一覧 (アウトライン表示中かつ本文変更時のみ再抽出)
    , cachedOutlineCharCounts :: ![Int]
      -- ^ メモ化済みライブアウトラインの各見出しセクション配下の実本文文字数 (M67 Phase 3)
    } deriving (Eq)

-- | 初期状態の 'OutlineState'。
emptyOutlineState :: OutlineState
emptyOutlineState = OutlineState
    { hasCachedOutline        = False
    , cachedOutlineSource     = ""
    , cachedOutlineHeadings   = []
    , cachedOutlineCharCounts = []
    }

-- | ブラウザ側 JSFFI ブリッジとの重複送信抑止用直近同期スナップショット群。
data BridgeSyncState = BridgeSyncState
    { lastBeforeUnloadGuard       :: !Bool
      -- ^ 直近ブラウザ側へ同期した @beforeunload@ 離脱確認ガード値
    , lastSyncedDraftContextKey   :: !(Maybe (DocumentId, UserId, Text, DocumentFormat, Text, Text, UTCTime))
      -- ^ 直近ブラウザ側ドラフトブリッジへ同期した軽量ドラフト文脈キー (本文コピーなしで離脱時未送信分を同期フラッシュするため)
    , lastSyncedCursorContextKey  :: !(Maybe (UserId, DocumentId))
      -- ^ 直近ブラウザ側オフラインブリッジへ同期したカーソル回収文脈 @(ownerId, docId)@
    , lastSyncedDocumentTitle     :: !(Maybe Text)
      -- ^ 直近ブラウザ側へ同期したタブタイトル (@document.title@、変化時のみ更新して毎打鍵の DOM 書き換えを抑止)
    , lastSyncedDocLinkCandidates :: ![DocLinkCandidate]
      -- ^ 直近 CodeMirror 補完ブリッジへ同期した @[[文書タイトル]]@ 候補一覧 (M67 Phase 3)
    } deriving (Eq)

-- | 初期状態の 'BridgeSyncState'。
emptyBridgeSyncState :: BridgeSyncState
emptyBridgeSyncState = BridgeSyncState
    { lastBeforeUnloadGuard       = False
    , lastSyncedDraftContextKey   = Nothing
    , lastSyncedCursorContextKey  = Nothing
    , lastSyncedDocumentTitle     = Nothing
    , lastSyncedDocLinkCandidates = []
    }

-- | 全文書 JSON 一括エクスポートの進捗・ストリーミングハンドル・オプション状態。
data BulkExportState = BulkExportState
    { isBulkExporting           :: !Bool
      -- ^ 全文書一括エクスポート実行中フラグ
    , bulkExportSeq             :: !(ReqSeq BulkExportTag)
      -- ^ 一括エクスポートのキャンセル・世代管理用単調増加番号
    , bulkExportProgress        :: !(Maybe (Int, Int))
      -- ^ 一括エクスポートの進捗 (完了件数, 総件数)
    , bulkExportHandle          :: !(Maybe (JsHandle BulkStreamTag))
      -- ^ 進行中のストリーミング一括エクスポート JS ハンドル (キャンセル・異常終了時の解放用)
    , bulkExportOptions         :: !(Bool, Bool)
      -- ^ 実行中 JSON 一括エクスポート開始時に確定した @(includeTrashed, includeRevisions)@ オプション (M68 Phase 2)
    , bulkBatchFetchUnsupported :: !Bool
      -- ^ 進行中の一括エクスポートで @POST /api/documents/batch-fetch@ が 404 を返したため単一取得へ固定フォールバック中か (M77 RF-API-04)
    } deriving (Eq)

-- | 初期状態の 'BulkExportState'。
emptyBulkExportState :: BulkExportState
emptyBulkExportState = BulkExportState
    { isBulkExporting           = False
    , bulkExportSeq             = initialReqSeq
    , bulkExportProgress        = Nothing
    , bulkExportHandle          = Nothing
    , bulkExportOptions         = (False, False)
    , bulkBatchFetchUnsupported = False
    }

-- | 進行中の一括エクスポート世代番号を進めて安全初期化する。
resetBulkExportState :: BulkExportState -> BulkExportState
resetBulkExportState be = emptyBulkExportState
    { bulkExportSeq = nextReqSeq be.bulkExportSeq
    }

-- | ゴミ箱一括操作（一括復元／一括完全削除）および削除確認モーダルの状態。
data BulkTrashState = BulkTrashState
    { isBulkTrashMutating :: !Bool
      -- ^ ゴミ箱一括復元・一括完全削除実行中フラグ
    , bulkTrashSeq        :: !(ReqSeq BulkTrashTag)
      -- ^ ゴミ箱一括操作のキャンセル・世代管理番号
    , bulkTrashProgress   :: !(Maybe (Int, Int))
      -- ^ ゴミ箱一括操作の進捗 (完了件数, 総件数)
    , confirmEmptyTrash   :: !Bool
      -- ^ 「ゴミ箱を空にする」二段階確認ダイアログ表示中か
    , confirmSoftDelete   :: !(Maybe DocumentId)
      -- ^ 未保存変更付き文書のゴミ箱移動確認ダイアログ対象文書 ID
    } deriving (Eq)

-- | 初期状態の 'BulkTrashState'。
emptyBulkTrashState :: BulkTrashState
emptyBulkTrashState = BulkTrashState
    { isBulkTrashMutating = False
    , bulkTrashSeq        = initialReqSeq
    , bulkTrashProgress   = Nothing
    , confirmEmptyTrash   = False
    , confirmSoftDelete   = Nothing
    }

-- | 進行中のゴミ箱一括操作世代番号を進めて安全初期化する。
resetBulkTrashState :: BulkTrashState -> BulkTrashState
resetBulkTrashState bt = emptyBulkTrashState
    { bulkTrashSeq = nextReqSeq bt.bulkTrashSeq
    }

-- | オンライン JSON 一括エクスポートの進行フェーズ (M79 RF-CLH-05)。
data BulkExportOnlineStage
    = BulkOnlineCollecting ![DocumentSummary]
      -- ^ 文書一覧ページ収集中 (収集済みサマリ)
    | BulkOnlineStartingStream ![DocumentSummary] ![PendingSyncSave]
      -- ^ ストリーム開始要求中 (サーバサマリ, ローカル専用未同期)
    | BulkOnlineStreaming !(JsHandle BulkStreamTag) ![DocumentSummary] ![PendingSyncSave]
      -- ^ 単一文書取得またはストリーム追記中 (ハンドル, 残サマリ, ローカル専用未同期)
    | BulkOnlineBatchFetching !(JsHandle BulkStreamTag) ![DocumentSummary] ![DocumentSummary] ![PendingSyncSave]
      -- ^ バッチ取得中 (ハンドル, 要求バッチサマリ, 後続サマリ, ローカル専用未同期)
    | BulkOnlineLoadingRevs !(JsHandle BulkStreamTag) !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionSummary]
      -- ^ リビジョン一覧ページ取得中 (ハンドル, 対象文書, 残サマリ, ローカル専用未同期, 収集済みリビジョンサマリ)
    | BulkOnlineLoadingRevDetails !(JsHandle BulkStreamTag) !Document ![DocumentSummary] ![PendingSyncSave] ![RevisionDetail] ![RevisionNumber]
      -- ^ リビジョン詳細逐次取得中 (ハンドル, 対象文書, 残サマリ, ローカル専用未同期, 収集済み詳細, 残リビジョン番号)
    deriving (Eq)

-- | オンライン JSON 一括エクスポートの継続コンテキスト (M79 RF-CLH-05)。
data BulkExportOnlineJob = BulkExportOnlineJob
    { beoJobSeq     :: !(ReqSeq BulkExportTag)
      -- ^ 実行中エクスポートの世代番号
    , beoDoneCount  :: !Int
      -- ^ 完了済み文書件数
    , beoTotalCount :: !Int
      -- ^ 総予定文書件数
    , beoStage      :: !BulkExportOnlineStage
      -- ^ 現在の処理フェーズ
    } deriving (Eq)

-- | オフライン JSON 一括エクスポートの進行フェーズ (M79 RF-CLH-05)。
data BulkExportOfflineStage
    = BulkOfflineLoadingSummaries
      -- ^ キャッシュサマリ一覧読込中
    | BulkOfflineStartingStream ![DocumentId] ![PendingSyncSave]
      -- ^ ストリーム開始要求中 (対象文書 ID 一覧, ローカル専用未同期)
    | BulkOfflineStreaming !(JsHandle BulkStreamTag) !(Maybe DocumentId) ![DocumentId] ![PendingSyncSave]
      -- ^ キャッシュ読込またはストリーム追記中 (ハンドル, 読込中対象 ID, 残 ID 一覧, ローカル専用未同期)
    deriving (Eq)

-- | オフライン JSON 一括エクスポートの継続コンテキスト (M79 RF-CLH-05)。
data BulkExportOfflineJob = BulkExportOfflineJob
    { befJobSeq     :: !(ReqSeq BulkExportTag)
      -- ^ 実行中エクスポートの世代番号
    , befDoneCount  :: !Int
      -- ^ 完了済み文書件数
    , befTotalCount :: !Int
      -- ^ 総予定文書件数
    , befStage      :: !BulkExportOfflineStage
      -- ^ 現在の処理フェーズ
    } deriving (Eq)

-- | オンライン ZIP 一括エクスポートの進行フェーズ (M79 RF-CLH-05)。
data ZipExportOnlineStage
    = ZipOnlineCollecting ![DocumentSummary]
      -- ^ 文書一覧ページ収集中 (収集済みサマリ)
    | ZipOnlineStartingStream ![DocumentSummary] ![PendingSyncSave] !(Set Text)
      -- ^ ZIP ストリーム開始要求中 (サーバサマリ, ローカル専用未同期, 予約パス集合)
    | ZipOnlineStreaming !(JsHandle ZipStreamTag) !(Set Text) ![DocumentSummary] ![PendingSyncSave]
      -- ^ 単一文書取得またはエントリ追記中 (ハンドル, 予約パス集合, 残サマリ, ローカル専用未同期)
    | ZipOnlineBatchFetching !(JsHandle ZipStreamTag) !(Set Text) ![DocumentSummary] ![DocumentSummary] ![PendingSyncSave]
      -- ^ バッチ取得中 (ハンドル, 予約パス集合, 要求バッチサマリ, 後続サマリ, ローカル専用未同期)
    deriving (Eq)

-- | オンライン ZIP 一括エクスポートの継続コンテキスト (M79 RF-CLH-05)。
data ZipExportOnlineJob = ZipExportOnlineJob
    { zeoJobSeq     :: !(ReqSeq ZipExportTag)
      -- ^ 実行中 ZIP エクスポートの世代番号
    , zeoScope      :: !ZipExportScope
      -- ^ 開始時に確定した対象範囲
    , zeoDoneCount  :: !Int
      -- ^ 完了済み文書件数
    , zeoTotalCount :: !Int
      -- ^ 総予定文書件数
    , zeoStage      :: !ZipExportOnlineStage
      -- ^ 現在の処理フェーズ
    } deriving (Eq)

-- | オフライン ZIP 一括エクスポートの進行フェーズ (M79 RF-CLH-05)。
data ZipExportOfflineStage
    = ZipOfflineLoadingSummaries
      -- ^ キャッシュサマリ一覧読込中
    | ZipOfflineStartingStream ![DocumentId] ![PendingSyncSave] !(Set Text)
      -- ^ ZIP ストリーム開始要求中 (対象 ID 一覧, ローカル専用未同期, 予約パス集合)
    | ZipOfflineStreaming !(JsHandle ZipStreamTag) !(Set Text) !(Maybe DocumentId) ![DocumentId] ![PendingSyncSave]
      -- ^ キャッシュ読込またはエントリ追記中 (ハンドル, 予約パス集合, 読込中対象 ID, 残 ID 一覧, ローカル専用未同期)
    deriving (Eq)

-- | オフライン ZIP 一括エクスポートの継続コンテキスト (M79 RF-CLH-05)。
data ZipExportOfflineJob = ZipExportOfflineJob
    { zefJobSeq     :: !(ReqSeq ZipExportTag)
      -- ^ 実行中 ZIP エクスポートの世代番号
    , zefScope      :: !ZipExportScope
      -- ^ 開始時に確定した対象範囲
    , zefDoneCount  :: !Int
      -- ^ 完了済み文書件数
    , zefTotalCount :: !Int
      -- ^ 総予定文書件数
    , zefStage      :: !ZipExportOfflineStage
      -- ^ 現在の処理フェーズ
    } deriving (Eq)

-- | バックアップ復元インポートの入力元種別 (JSON バンドル / ZIP アーカイブ) と残キュー (M79 RF-CLH-05)。
-- JSON 復元と ZIP 復元のアイテム作成・永続化ハンドラを 1 系統へ統一する。
data RestoreSource
    = RestoreSourceJson ![BackupDocumentEntry]
      -- ^ JSON バックアップの未処理エントリ残キュー
    | RestoreSourceZip !(JsHandle ZipReaderTag) !(Maybe ZipImportCandidate) ![ZipImportCandidate]
      -- ^ ZIP アーカイブのリーダーハンドル・現在読込中候補・未処理候補残キュー
    deriving (Eq)

-- | JSON / ZIP バックアップ直列復元の継続コンテキスト (M79 RF-CLH-05)。
data RestoreJobState = RestoreJobState
    { rjJobSeq       :: !(ReqSeq BackupRestoreTag)
      -- ^ 実行中復元の世代番号
    , rjTotalCount   :: !Int
      -- ^ 作成予定総数
    , rjCreatedCount :: !Int
      -- ^ 作成成功件数
    , rjSkippedCount :: !Int
      -- ^ 衝突ポリシーによりスキップされた件数
    , rjFailedCount  :: !Int
      -- ^ 失敗件数
    , rjFirstError   :: !(Maybe Text)
      -- ^ 最初に発生したエラー詳細
    , rjSource       :: !RestoreSource
      -- ^ 復元元種別と未処理キュー
    } deriving (Eq)

-- | 複数テキストファイル逐次インポートの継続コンテキスト (M79 RF-CLH-05)。
data MultiImportJobState = MultiImportJobState
    { jobSeq           :: !(ReqSeq MultiImportTag)
      -- ^ 実行中逐次インポートの世代番号
    , handle           :: !(JsHandle ImportSessionTag)
      -- ^ JS 側逐次読込セッションハンドル
    , currentIndex     :: !Int
      -- ^ 現在処理中の 0 始まりファイル添字
    , totalFiles       :: !Int
      -- ^ 選択された総ファイル数
    , currentFileName  :: !Text
      -- ^ 現在作成中のファイル名 (エラー文言プレフィックス用)
    , targetFolder     :: !(Maybe FolderPath)
      -- ^ 取り込み先フォルダパス
    , targetTags       :: !TagSet
      -- ^ 取り込み時付与タグ集合
    , parseFrontmatter :: !Bool
      -- ^ YAML Frontmatter メタデータ解析を有効にするか
    } deriving (Eq)

-- | ゴミ箱一括操作 (一括復元 / 一括完全削除) の継続コンテキスト (M79 RF-CLH-05)。
data BulkTrashJobState = BulkTrashJobState
    { jobSeq       :: !(ReqSeq BulkTrashTag)
      -- ^ 実行中ゴミ箱一括操作の世代番号
    , isEmptyTrash :: !Bool
      -- ^ 'True' なら一括完全削除、'False' なら一括復元
    , totalCount   :: !Int
      -- ^ 対象文書総数
    , inFlightLen  :: !Int
      -- ^ 送信中バッチチャンクの件数
    , remainingIds :: ![DocumentId]
      -- ^ 未送信の残対象文書 ID 一覧
    , okAcc        :: ![DocumentId]
      -- ^ 処理成功済み文書 ID 蓄積リスト (逆順)
    , failCount    :: !Int
      -- ^ 失敗／スキップ累計件数
    } deriving (Eq)

-- | ワークスペース上で排他的に進行する非同期バッチループの継続状態 (M79 RF-CLH-05)。
-- アクション引数で 7〜11 個の継続引数をバケツリレーする設計を廃止し、状態側で一元保持する。
data ActiveBatchJob
    = JobBulkExportOnline  !BulkExportOnlineJob
    | JobBulkExportOffline !BulkExportOfflineJob
    | JobZipExportOnline   !ZipExportOnlineJob
    | JobZipExportOffline  !ZipExportOfflineJob
    | JobRestore           !RestoreJobState
    | JobMultiImport       !MultiImportJobState
    | JobBulkTrash         !BulkTrashJobState
    deriving (Eq)

-- | ドラフトセンターモーダルおよびオプトインのアイドル自動保存世代管理状態 (M68 Phase 2)。
data DraftCenterState = DraftCenterState
    { draftCenterOpen         :: !Bool
      -- ^ 全フォルダ横断ドラフトセンターモーダルを開いているか
    , confirmDiscardAllDrafts :: !Bool
      -- ^ ドラフトセンター内の「未保存ドラフトをすべて破棄」2 段階確認フラグ
    , idleAutoSaveSeq         :: !(ReqSeq IdleAutoSaveTag)
      -- ^ オプトインのアイドル自動保存タイマー世代番号 (再入力・保存・切替で無効化)
    } deriving (Eq)

-- | 初期状態の 'DraftCenterState'。
emptyDraftCenterState :: DraftCenterState
emptyDraftCenterState = DraftCenterState
    { draftCenterOpen         = False
    , confirmDiscardAllDrafts = False
    , idleAutoSaveSeq         = initialReqSeq
    }

-- | ドラフトセンター開閉・確認フラグを閉じ、アイドル自動保存世代番号を進める。
resetDraftCenterState :: DraftCenterState -> DraftCenterState
resetDraftCenterState dc = emptyDraftCenterState
    { idleAutoSaveSeq = nextReqSeq dc.idleAutoSaveSeq
    }

-- | 執筆統計ポップオーバー・文書別目標文字数・遅延メモ化キャッシュ状態。
data WritingStatsState = WritingStatsState
    { writingGoals             :: !(Map DocumentId Int)
      -- ^ 文書別の目標文字数マップ (IndexedDB @user_ext_prefs@ へユーザー別永続化)
    , statsPopoverOpen         :: !Bool
      -- ^ ステータスバーの執筆統計詳細ポップオーバーが開いているか
    , goalInput                :: !Text
      -- ^ 執筆統計ポップオーバー内の目標文字数入力欄の文字列
    , goalInputError           :: !(Maybe Text)
      -- ^ 目標文字数入力の検証エラー文言
    , cachedWritingStatsSource :: !Text
      -- ^ 'cachedWritingStats' の算出元となった本文スナップショット (同一本文での再計算を回避)
    , cachedWritingStatsFormat :: !DocumentFormat
      -- ^ 'cachedWritingStats' の算出元となった文書形式 (Markdown / PlainText 切替時の再計算判定用)
    , cachedWritingStatsSpeed  :: !Int
      -- ^ 'cachedWritingStats' の算出元となった読了速度 (字/分)
    , cachedWritingStats       :: !WritingStats
      -- ^ 遅延メモ化された詳細執筆統計 (ポップオーバー展開時または目標文字数設定時のみ更新)
    , writingStatsDebounceSeq  :: !(ReqSeq WritingStatsDebounceTag)
      -- ^ 非表示時の目標文字数向け執筆統計デバウンス世代番号 (古い遅延応答の破棄用)
    } deriving (Eq)

-- | 初期状態の 'WritingStatsState'。
emptyWritingStatsState :: WritingStatsState
emptyWritingStatsState = WritingStatsState
    { writingGoals             = Map.empty
    , statsPopoverOpen         = False
    , goalInput                = ""
    , goalInputError           = Nothing
    , cachedWritingStatsSource = ""
    , cachedWritingStatsFormat = FormatMarkdown
    , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
    , cachedWritingStats       = emptyWritingStats
    , writingStatsDebounceSeq  = initialReqSeq
    }

-- | 認証切替・ログアウト時にデバウンス世代番号を進めて執筆統計状態を安全初期化する。
resetWritingStatsState :: WritingStatsState -> WritingStatsState
resetWritingStatsState ws = emptyWritingStatsState
    { writingStatsDebounceSeq = nextReqSeq ws.writingStatsDebounceSeq
    }

-- | 文書別目標文字数マップのみを型安全に差し替える（同名フィールド曖昧性回避用）。
setWritingGoals :: Map DocumentId Int -> WritingStatsState -> WritingStatsState
setWritingGoals nextGoals ws = ws { writingGoals = nextGoals }

-- | ユーザー設定マルチ端末同期の現在ステータス (M54)。
data PrefsSyncStatus
    = PrefsSyncIdle
      -- ^ 未ログインまたは同期未開始
    | PrefsSyncSyncing
      -- ^ サーバと設定を送受信中
    | PrefsSyncSynced !Int !(Maybe UTCTime)
      -- ^ 同期済み (サーババージョン, 最終同期日時)
    | PrefsSyncPending
      -- ^ オフライン等で未送信のローカル設定変更が待機中
    | PrefsSyncError !Text
      -- ^ 同期エラー (競合リトライ上限到達・サイズ上限超過・通信障害等)
    deriving (Eq)

-- | ユーザー設定 @PUT@ の 409 競合時に自動プル→3-way マージ→再送信を行う最大回数。
maxPrefsConflictRetries :: Int
maxPrefsConflictRetries = 2

-- | マルチ端末ユーザー設定同期 (M54) の状態機械および 3-way マージ用ベースライン保持状態。
data PrefsSyncState = PrefsSyncState
    { userPrefsMutationSeq           :: !(ReqSeq UserPrefsMutationTag)
      -- ^ 拡張設定・カスタムショートカット・同期表示設定のローカル更新世代番号 (非同期読込の遅延到着による巻き戻し防止用)
    , prefsVersion                   :: !Int
      -- ^ サーバ側ユーザー設定同期の最終確定バージョン (0 は未保存)
    , prefsDirty                     :: !Bool
      -- ^ サーバ未送信のローカル設定変更があるか
    , prefsLastSyncedPayload         :: !(Maybe UserPreferencesPayload)
      -- ^ 直近同期確定時の共通祖先ペイロード (409 競合・オフライン復帰時の 3-way マージ用)
    , prefsLocalLoaded               :: !Bool
      -- ^ 現認証セッションで IndexedDB @user_ext_prefs@ 読込が完了したか
    , prefsLocalLoading              :: !Bool
      -- ^ 起動時の IndexedDB @user_ext_prefs@ 読込が現在進行中か (未完了中の上書き破壊を防止)
    , prefsLocalBasePayload          :: !(Maybe UserPreferencesPayload)
      -- ^ 初回サーバ同期前の 3-way マージ基準となるローカル初期スナップショット
    , prefsPreEditDisplay            :: !(Maybe SyncedDisplaySettings)
      -- ^ セッション内で初回表示設定編集を行う直前の 12 項目スナップショット (未編集項目のサーバ値保護用)
    , prefsUserDisplayLoadedOrEdited :: !Bool
      -- ^ 現認証セッションでユーザー固有表示設定が読込または明示編集済みか (ゲスト設定の誤同期防止)
    , prefsServerLoaded              :: !Bool
      -- ^ 現認証セッションで @GET /api/auth/preferences@ 読込が完了したか
    , prefsPendingServerResp         :: !(Maybe UserPreferencesResponse)
      -- ^ IndexedDB 読込完了前に到着したサーバ設定応答の保留バッファ
    , prefsPushInFlight              :: !Bool
      -- ^ @PUT /api/auth/preferences@ 実行中フラグ (単一直列化・連打集約ゲート)
    , prefsNeedPullAfterPush         :: !Bool
      -- ^ 進行中の設定 @PUT@ 完了後にサーバ設定再取得を行うべきか (表示設定同期の再有効化時)
    , prefsConflictRetries           :: !Int
      -- ^ 連続 409 競合に対する自動マージ再試行カウンタ (上限 'maxPrefsConflictRetries')
    , prefsSyncStatus                :: !PrefsSyncStatus
      -- ^ マルチ端末ユーザー設定同期の現在ステータス
    } deriving (Eq)

-- | 初期状態の 'PrefsSyncState'。
emptyPrefsSyncState :: PrefsSyncState
emptyPrefsSyncState = PrefsSyncState
    { userPrefsMutationSeq           = initialReqSeq
    , prefsVersion                   = 0
    , prefsDirty                     = False
    , prefsLastSyncedPayload         = Nothing
    , prefsLocalLoaded               = False
    , prefsLocalLoading              = False
    , prefsLocalBasePayload          = Nothing
    , prefsPreEditDisplay            = Nothing
    , prefsUserDisplayLoadedOrEdited = False
    , prefsServerLoaded              = False
    , prefsPendingServerResp         = Nothing
    , prefsPushInFlight              = False
    , prefsNeedPullAfterPush         = False
    , prefsConflictRetries           = 0
    , prefsSyncStatus                = PrefsSyncIdle
    }

-- | 認証切替・ログアウト時に更新世代番号を進めて設定同期状態を安全初期化する。
resetPrefsSyncState :: PrefsSyncState -> PrefsSyncState
resetPrefsSyncState ps = emptyPrefsSyncState
    { userPrefsMutationSeq = nextReqSeq ps.userPrefsMutationSeq
    }

-- | URL ディープリンク・History API 同期・アプリベースパスのルーティング状態。
data RoutingState = RoutingState
    { initialRoutePending          :: !Bool
      -- ^ 'Initialize' で発行した初期 URL パス読み取り ('InitialRouteLoaded') の到着待ちか
    , pendingDeepLinkDocId         :: !(Maybe DocumentId)
      -- ^ 起動時 URL (@/documents/<docId>@) から指定された保留中のディープリンク文書 ID
    , pendingRouteError            :: !(Maybe Text)
      -- ^ 起動時 URL 解析で検出したエラー文言 (認証ブートストラップ完了直後のリセットで消えないよう保持)
    , suppressInitialDraftAutoOpen :: !Bool
      -- ^ 起動時の不正 URL 復帰直後に既存ドラフト自動復元がエラーを打ち消して別文書へ遷移するのを抑止するフラグ
    , openingHistoryMode           :: !(Maybe HistoryMode)
      -- ^ 現在読み込み中 ('openingDocumentId') の文書オープン成功時に適用する History API 更新モード
    , openingFromDeepLink          :: !Bool
      -- ^ 現在読み込み中の文書オープンがディープリンクまたは @popstate@ 由来か (失敗時にルート URL へ復帰)
    , appBasePath                  :: !AppBasePath
      -- ^ 同一オリジンのアプリベースパス (文書一覧リンクの @href@ 生成に利用)
    } deriving (Eq)

-- | 指定アプリベースパスで初期化した 'RoutingState'。
initialRoutingState :: AppBasePath -> RoutingState
initialRoutingState initBasePath = RoutingState
    { initialRoutePending          = False
    , pendingDeepLinkDocId         = Nothing
    , pendingRouteError            = Nothing
    , suppressInitialDraftAutoOpen = False
    , openingHistoryMode           = Nothing
    , openingFromDeepLink          = False
    , appBasePath                  = initBasePath
    }

-- | 認証切替・ログアウト時に、起動時ディープリンク予約とアプリベースパスを維持したまま
-- 進行中ナビゲーションの一時ルーティング状態のみを初期化する。
resetRoutingTransientState :: RoutingState -> RoutingState
resetRoutingTransientState rt = rt
    { openingHistoryMode  = Nothing
    , openingFromDeepLink = False
    , pendingRouteError   = Nothing
    }

-- | キャッシュ先行表示 (Stale-While-Revalidate: SWR) の稼働状態 (M73 Phase 2)。
-- 将来的な SWR 無効化や設定切替へ移行しやすいよう、通常の認証状態から疎結合な独立値として管理する。
data SwrStatus
    = SwrInactive
      -- ^ SWR キャッシュ先行表示は非稼働
    | SwrActive !UserProfile !DocumentId
      -- ^ 有効期限内 @CachedAuthProfile@ の所有者および対象文書で先行表示中 (裏で認証・最新版を再検証中)
    deriving (Eq)

-- | 文書ダイレクト起動時のオンデマンド遅延ロードおよび初期化確定状態 (M73 Phase 1 / Phase 2)。
-- モバイル表示・PC サイドバー折りたたみ時の不要な一覧取得・VDOM 構築を抑止しつつ、
-- 必要な導線でのオンデマンド読込・未読込ログアウト保護・未認証時の @registrationEnabled@ 反映・
-- SWR キャッシュ先行表示・PWA スタンドアロン限定復帰を制御する。
data WorkspaceLoadState = WorkspaceLoadState
    { viewportNarrowResolved   :: !Bool
      -- ^ 初回の 'ViewportNarrowChanged' が到着済みか ('Initialize' 時のみ @False@ とし、純粋ビューテスト互換を維持)
    , displaySettingsResolved  :: !Bool
      -- ^ 初回の 'ClientPreferencesLoaded' が到着済みか (PC サイドバー折りたたみ状態の確定待ち)
    , healthFetched            :: !Bool
      -- ^ アプリ実行中に @GET /api/health@ の成功応答を 1 回以上受信済みか (未認証遷移時の @registrationEnabled@ 取得制御用)
    , pwaStandaloneMode        :: !Bool
      -- ^ PWA スタンドアロンモード (@display-mode: standalone@ / @navigator.standalone@) で起動しているか (M73 Phase 2)
    , pwaRestoreDocId          :: !(Maybe DocumentId)
      -- ^ PWA スタンドアロンモードでルート (@/@) 起動した際に復元対象として読み取った前回閲覧文書 ID
    , swrStatus                :: !SwrStatus
      -- ^ キャッシュ先行表示 (SWR) の稼働状態および先行表示中の所有者／対象文書 ID
    , swrPendingSave           :: !Bool
      -- ^ SWR 認証確認完了前 (@AuthAuthenticated@ 未確定) に押下された保存要求を認証確定後に自動実行するための待機フラグ
    , swrRevalidateDocPending  :: !Bool
      -- ^ SWR 同一ユーザー昇格後の裏 @GET /api/documents/\<id\>@ 最新版再検証が進行中か
    , bootAuthScrubPending     :: !Bool
      -- ^ 起動時 @GET /api/auth/me@ 成功後の別ユーザーキャッシュ・表示設定スクラブ ('BootCachedAuthScrubChecked') 待ち中か
    , workspaceBootstrapped    :: !Bool
      -- ^ 現認証セッションで初回ワークスペースブートストラップ (文書ファーストまたは一覧起動) を既に開始済みか
    , isDocumentFirstBoot      :: !Bool
      -- ^ 現認証セッションが文書ファースト起動 ('loadDocumentFirstWorkspace') で開始し、一覧・全件 IDB を遅延中か
    , pendingDocBootstrapId    :: !(Maybe DocumentId)
      -- ^ 文書ファースト起動で単一キー IDB 読込 ('DocumentLocalBootstrapLoaded') 完了待ち中の対象文書 ID
    , deferredDocLoadResp      :: !(Maybe (SessionSeq, DocumentId, Either ApiClientError Document))
      -- ^ 単一キー IDB 読込完了より先に到着した @GET /api/documents/\<id\>@ 応答の一時バッファ (到着順逆転レース防止)
    , listDataRequested        :: !Bool
      -- ^ 現認証セッションで文書一覧 ('documentSummaries') の初回取得を要求済みか
    , listDataLoaded           :: !Bool
      -- ^ 現認証セッションで文書一覧の初回取得が完了したか
    , tagsFoldersRequested     :: !Bool
      -- ^ 現認証セッションでタグ・フォルダ一覧の初回取得を要求済みか
    , templatesRequested       :: !Bool
      -- ^ 現認証セッションでテンプレート一覧の初回取得を要求済みか
    , fullOfflineStoreLoading  :: !Bool
      -- ^ 現認証セッションで全件オフラインストアの読込が進行中か
    , fullOfflineStoreLoaded   :: !Bool
      -- ^ 現認証セッションで全件オフラインストア (サマリ・ドラフト・カーソル・表示モード) の読込が完了したか
    , serverPrefsSyncRequested :: !Bool
      -- ^ 現認証セッションでサーバ設定 (@GET /api/auth/preferences@) 等のバックグラウンド同期を開始済みか
    , bgHydrationScheduled     :: !Bool
      -- ^ 文書ダイレクト起動後のアイドル／バックグラウンド補完が予約済みか
    , pendingLogoutAfterCheck  :: !Bool
      -- ^ 全オフラインストア未読込状態での 'RequestLogout' により、保護対象ローカルデータの IDB 確認待ち中か
    , logoutProtectedWarning   :: !Bool
      -- ^ 未読込ログアウト保護確認で保護対象データ検出または IDB 確認失敗となり、危険警告モーダル表示を強制中か
    , pendingWikiLinkTitle     :: !(Maybe Text)
      -- ^ 一覧未読込状態でプレビュー内 @[[文書タイトル]]@ がクリックされた際の解決待ち生タイトル
    , wikiLinkLookupSeq        :: !(ReqSeq WikiLinkLookupTag)
      -- ^ オンデマンド @[[文書タイトル]]@ 検索リクエストの世代番号
    } deriving (Eq)

-- | 既定の初期 'WorkspaceLoadState'。
-- ビューポート・表示設定確定フラグは純粋ビュー単体テスト互換のため @True@ とし、'Initialize' 開始時のみ @False@ へ倒す。
initialWorkspaceLoadState :: WorkspaceLoadState
initialWorkspaceLoadState = WorkspaceLoadState
    { viewportNarrowResolved   = True
    , displaySettingsResolved  = True
    , healthFetched            = False
    , pwaStandaloneMode        = False
    , pwaRestoreDocId          = Nothing
    , swrStatus                = SwrInactive
    , swrPendingSave           = False
    , swrRevalidateDocPending  = False
    , bootAuthScrubPending     = False
    , workspaceBootstrapped    = False
    , isDocumentFirstBoot      = False
    , pendingDocBootstrapId    = Nothing
    , deferredDocLoadResp      = Nothing
    , listDataRequested        = False
    , listDataLoaded           = False
    , tagsFoldersRequested     = False
    , templatesRequested       = False
    , fullOfflineStoreLoading  = False
    , fullOfflineStoreLoaded   = False
    , serverPrefsSyncRequested = False
    , bgHydrationScheduled     = False
    , pendingLogoutAfterCheck  = False
    , logoutProtectedWarning   = False
    , pendingWikiLinkTitle     = Nothing
    , wikiLinkLookupSeq        = initialReqSeq
    }

-- | 認証セッション切替・ログアウト時に、端末／アプリ単位の確定フラグ ('viewportNarrowResolved' /
-- 'displaySettingsResolved' / 'healthFetched') を保持したままセッション固有の遅延ロード状態を初期化する。
resetWorkspaceLoadForSession :: WorkspaceLoadState -> WorkspaceLoadState
resetWorkspaceLoadForSession wl = initialWorkspaceLoadState
    { viewportNarrowResolved  = wl.viewportNarrowResolved
    , displaySettingsResolved = wl.displaySettingsResolved
    , healthFetched           = wl.healthFetched
    , pwaStandaloneMode       = wl.pwaStandaloneMode
    , wikiLinkLookupSeq       = nextReqSeq wl.wikiLinkLookupSeq
    }

-- | 検索結果クリックで文書を開いた際にエディタ内検索連携＆先頭ヒット行ジャンプを適用する保留コンテキスト。
data PendingSearchJump = PendingSearchJump
    { psjDocId      :: !DocumentId
      -- ^ 対象文書 ID
    , psjSearchTerm :: !Text
      -- ^ エディタ内検索へ自動投入する先頭肯定語
    , psjTargetLine :: !(Maybe Int)
      -- ^ 本文内の先頭一致行番号 (1 始まり、未確定時は文書オープン後に本文から再算出)
    } deriving (Eq)

-- | サイドバー横断検索のスニペット・ジャンプ保留および保存済み検索（スマートビュー）状態 (M65)。
data SavedSearchState = SavedSearchState
    { listSearchMatches    :: !(Map DocumentId SearchMatchInfo)
      -- ^ サイドバー検索クエリ (@q@) 指定時の文書別本文一致スニペット・一致件数・先頭ヒット行マップ
    , pendingSearchJump    :: !(Maybe PendingSearchJump)
      -- ^ 検索結果クリック経由で文書を開いた際のエディタ内検索自動連携・先頭一致行ジャンプ保留状態
    , savedSearches        :: ![SavedSearch]
      -- ^ 保存済み検索（スマートビュー）一覧 (M54 同期＋IndexedDB 永続化対象)
    , savedSearchFormOpen  :: !Bool
      -- ^ サイドバー詳細フィルタ内の保存済み検索作成入力欄が開いているか
    , savedSearchNameInput :: !Text
      -- ^ 保存済み検索の名前入力欄の現在値
    } deriving (Eq)

-- | 初期状態の 'SavedSearchState'。
emptySavedSearchState :: SavedSearchState
emptySavedSearchState = SavedSearchState
    { listSearchMatches    = Map.empty
    , pendingSearchJump    = Nothing
    , savedSearches        = []
    , savedSearchFormOpen  = False
    , savedSearchNameInput = ""
    }

-- | 保存済み検索一覧のみを型安全に差し替える（同名フィールド曖昧性回避用）。
setSavedSearches :: [SavedSearch] -> SavedSearchState -> SavedSearchState
setSavedSearches nextSearches ss = ss { savedSearches = nextSearches }

-- | 統合コマンドパレット・文書クイックスイッチャーおよび MRU 履歴状態 (M50 / M65)。
data QuickPaletteState = QuickPaletteState
    { commandPaletteOpen       :: !Bool
      -- ^ 統合コマンドパレット／文書クイックスイッチャーモーダルを開いているか
    , commandPaletteQuery      :: !Text
      -- ^ パレットの絞り込みクエリ
    , paletteMode              :: !PaletteMode
      -- ^ パレットの表示モード (コマンドパレット / 文書クイックスイッチャー)
    , paletteActiveIndex       :: !Int
      -- ^ パレット内のキーボード選択中候補インデックス (0 始まり)
    , recentDocIds             :: ![DocumentId]
      -- ^ 最近開いた文書 ID の MRU リスト (先頭が最新、最大 'maxRecentDocuments' 件)
    , localRecentLoaded        :: !Bool
      -- ^ 現認証セッションで IndexedDB @user_local_state@ の読込が完了したか (未読込中の上書き破壊防止)
    , recentCmdKeys            :: ![PaletteCommandKey]
      -- ^ 最近実行したコマンドキーの MRU リスト (先頭が最新、最大 'maxRecentCommands' 件)
    , quickSwitcherDocs        :: ![DocumentSummary]
      -- ^ クイックスイッチャー全件検索用にサーバから取得したアクティブ文書サマリ一覧
    , quickSwitcherSearchQuery :: !Text
      -- ^ 'quickSwitcherDocs' を取得した際の検索クエリ（本文一致候補の保持判定に使用）
    , quickSwitcherLoading     :: !Bool
      -- ^ クイックスイッチャー全件検索リクエスト実行中フラグ
    , quickSwitcherReqSeq      :: !(ReqSeq QuickSwitcherReqTag)
      -- ^ クイックスイッチャー全件検索リクエスト世代番号 (遅延応答の破棄用)
    , quickSwitcherDebSeq      :: !(ReqSeq QuickSwitcherDebTag)
      -- ^ クイックスイッチャー検索入力デバウンス世代番号
    } deriving (Eq)

-- | 初期状態の 'QuickPaletteState'。
emptyQuickPaletteState :: QuickPaletteState
emptyQuickPaletteState = QuickPaletteState
    { commandPaletteOpen       = False
    , commandPaletteQuery      = ""
    , paletteMode              = PaletteModeCommands
    , paletteActiveIndex       = 0
    , recentDocIds             = []
    , localRecentLoaded        = False
    , recentCmdKeys            = []
    , quickSwitcherDocs        = []
    , quickSwitcherSearchQuery = ""
    , quickSwitcherLoading     = False
    , quickSwitcherReqSeq      = initialReqSeq
    , quickSwitcherDebSeq      = initialReqSeq
    }

-- | 認証切替・ログアウト時に世代番号を進めてパレット／クイックスイッチャー状態を安全初期化する。
resetQuickPaletteState :: QuickPaletteState -> QuickPaletteState
resetQuickPaletteState qp = emptyQuickPaletteState
    { quickSwitcherReqSeq = nextReqSeq qp.quickSwitcherReqSeq
    , quickSwitcherDebSeq = nextReqSeq qp.quickSwitcherDebSeq
    }

-- | 最近開いた文書 ID MRU リストのみを型安全に差し替える（同名フィールド曖昧性回避用）。
setRecentDocIds :: [DocumentId] -> QuickPaletteState -> QuickPaletteState
setRecentDocIds nextIds qp = qp { recentDocIds = nextIds }

-- | 拡張コマンド実行時の対話パラメータ入力モーダル状態 (M69 Phase 2)。
data ExtensionParamPromptState = ExtensionParamPromptState
    { promptExtId  :: !ExtensionId
      -- ^ 実行対象の拡張機能 ID
    , promptCmdId  :: !CommandId
      -- ^ 実行対象のコマンド ID
    , promptValues :: !(Map Text Text)
      -- ^ モーダル内で編集中のパラメータ値マップ
    } deriving (Eq)

-- | Miso Model 内で保持する拡張機能の純粋カタログエントリ (メタデータ＋コマンドメタデータ)。
-- 実行関数を含めないことで 'ClientState' の 'Eq' / 'Show' 導出を維持する。
data ExtensionCatalogEntry = ExtensionCatalogEntry
    { metadata :: !ExtensionMetadata
      -- ^ 拡張機能の基本メタデータ
    , commands :: ![ExtensionCommandInfo]
      -- ^ 拡張機能が提供するコマンドメタデータ一覧
    } deriving (Eq)

-- | カタログから既定有効 (@defaultEnabled == True@) な拡張 ID 集合を算出する。
defaultEnabledExtensions :: [ExtensionCatalogEntry] -> Set ExtensionId
defaultEnabledExtensions entries =
    Set.fromList
        [ entry.metadata.extensionId
        | entry <- entries
        , entry.metadata.defaultEnabled
        ]

-- | 拡張機能の有効化／クイックバー設定・保存前フック・校正診断ランタイム状態 (M5 / M69 / M78)。
-- 拡張管理 UI の開閉は 'ClientState.settingsModalTab'、校正パネルの開閉は 'ClientState.inspectorTab' が管理する。
data ExtensionRuntimeState = ExtensionRuntimeState
    { enabledExtensions   :: !(Set ExtensionId)
      -- ^ 現在有効化されている拡張機能 ID の集合
    , pinnedQuickCommands :: !(Maybe [(ExtensionId, CommandId)])
      -- ^ 拡張クイックバーのピン留めコマンド順 ('Nothing' は既定の有効拡張先頭 1 件表示)
    , saveHookCommands    :: ![(ExtensionId, CommandId)]
      -- ^ オプトインの保存前自動整形 (Format on Save) コマンド順 (M69 Phase 2)
    , extensionParams     :: !(Map (ExtensionId, CommandId) (Map Text Text))
      -- ^ 拡張コマンドごとのユーザー設定パラメータ値
    , lintDiagnostics     :: ![ExtensionDiagnostic]
      -- ^ 直近の校正・診断コマンドが返した診断結果一覧 (M69 Phase 2)
    , lastLintCommand     :: !(Maybe (ExtensionId, CommandId))
      -- ^ Quick Fix 後や再チェック時に再実行する直近の診断コマンド (M69 Phase 2)
    , extParamPrompt      :: !(Maybe ExtensionParamPromptState)
      -- ^ 実行時対話パラメータ入力モーダルの状態 (M69 Phase 2)
    , extensionCatalog    :: ![ExtensionCatalogEntry]
      -- ^ 結線層から登録された拡張機能のカタログ (メタデータ＋コマンド一覧)
    } deriving (Eq)

-- | 拡張カタログから初期の 'ExtensionRuntimeState' を構築する。
initialExtensionRuntimeState :: [ExtensionCatalogEntry] -> ExtensionRuntimeState
initialExtensionRuntimeState catalog = ExtensionRuntimeState
    { enabledExtensions   = defaultEnabledExtensions catalog
    , pinnedQuickCommands = Nothing
    , saveHookCommands    = []
    , extensionParams     = Map.empty
    , lintDiagnostics     = []
    , lastLintCommand     = Nothing
    , extParamPrompt      = Nothing
    , extensionCatalog    = catalog
    }

-- | 認証切替・ログアウト時にカタログを保持したまま拡張ランタイム状態を初期化する。
resetExtensionRuntimeState :: ExtensionRuntimeState -> ExtensionRuntimeState
resetExtensionRuntimeState er = initialExtensionRuntimeState er.extensionCatalog

-- | 有効化済み拡張 ID 集合のみを型安全に差し替える（同名フィールド曖昧性回避用）。
setEnabledExtensions :: Set ExtensionId -> ExtensionRuntimeState -> ExtensionRuntimeState
setEnabledExtensions nextEnabled er = er { enabledExtensions = nextEnabled }

-- | 拡張コマンド別パラメータマップのみを型安全に差し替える（同名フィールド曖昧性回避用）。
setExtensionParams :: Map (ExtensionId, CommandId) (Map Text Text) -> ExtensionRuntimeState -> ExtensionRuntimeState
setExtensionParams nextParams er = er { extensionParams = nextParams }

-- | 拡張クイックバーのピン留めコマンド順のみを型安全に差し替える（同名フィールド曖昧性回避用）。
setPinnedQuickCommands :: Maybe [(ExtensionId, CommandId)] -> ExtensionRuntimeState -> ExtensionRuntimeState
setPinnedQuickCommands nextPins er = er { pinnedQuickCommands = nextPins }

-- | 保存前自動整形コマンド順のみを型安全に差し替える（同名フィールド曖昧性回避用）。
setSaveHookCommands :: [(ExtensionId, CommandId)] -> ExtensionRuntimeState -> ExtensionRuntimeState
setSaveHookCommands nextHooks er = er { saveHookCommands = nextHooks }

#ifndef WASM
deriving instance Show PreviewCacheState
deriving instance Show OutlineState
deriving instance Show BridgeSyncState
deriving instance Show BulkExportState
deriving instance Show BulkTrashState
deriving instance Show BulkExportOnlineStage
deriving instance Show BulkExportOnlineJob
deriving instance Show BulkExportOfflineStage
deriving instance Show BulkExportOfflineJob
deriving instance Show ZipExportOnlineStage
deriving instance Show ZipExportOnlineJob
deriving instance Show ZipExportOfflineStage
deriving instance Show ZipExportOfflineJob
deriving instance Show RestoreSource
deriving instance Show RestoreJobState
deriving instance Show MultiImportJobState
deriving instance Show BulkTrashJobState
deriving instance Show ActiveBatchJob
deriving instance Show DraftCenterState
deriving instance Show WritingStatsState
deriving instance Show PrefsSyncStatus
deriving instance Show PrefsSyncState
deriving instance Show RoutingState
deriving instance Show SwrStatus
deriving instance Show WorkspaceLoadState
deriving instance Show PendingSearchJump
deriving instance Show SavedSearchState
deriving instance Show QuickPaletteState
deriving instance Show ExtensionParamPromptState
deriving instance Show ExtensionCatalogEntry
deriving instance Show ExtensionRuntimeState
#endif
