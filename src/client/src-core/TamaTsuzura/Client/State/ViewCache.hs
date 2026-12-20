{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | View 層の計算ホットパスを状態側へメモ化するための純粋キャッシュ型群 (M75 Phase 3 / RF-CLH-07)。
-- エクスポート変換・バックアップ復元計画・3-way マージ事前差分・コマンドパレット候補・
-- 公開共有 Markdown AST・統一／並列差分パース＋文字単位インライン差分・一覧タイムスタンプ整形を
-- それぞれ厳格フィールド付きレコードとして保持し、モーダル閉鎖やセッション切替時に確実に解放する。
module TamaTsuzura.Client.State.ViewCache
    ( -- * ローカル日時整形（一覧キャッシュおよび View 共通）
      formatLocalTimestamp
      -- * エクスポート・バックアップ・マージ事前計算キャッシュ
    , ExportModalCache(..)
    , BackupPlanSourceKey(..)
    , BackupPlanCache(..)
    , MergePreviewCache(..)
      -- * コマンドパレット候補・公開共有 AST キャッシュ
    , PaletteCandidatesCache(..)
    , PublicShareRenderCache(..)
      -- * 差分パースおよびインライン差分描画キャッシュ
    , DiffRenderSlot(..)
    , DiffRenderKey(..)
    , DiffRenderedContent(..)
    , DiffRenderCache(..)
      -- * 文書一覧タイムスタンプ整形キャッシュ
    , DocTimestampsCache(..)
    , emptyDocTimestampsCache
      -- * 統合 View キャッシュ状態
    , ViewCacheState(..)
    , emptyViewCacheState
    , resetViewCacheState
    ) where

import           Data.Map.Strict                  (Map)
import qualified Data.Map.Strict                  as Map
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Data.Time.Clock                  (UTCTime)
import           Data.Time.Format                 (defaultTimeLocale, formatTime)
import           Data.Time.LocalTime              (minutesToTimeZone, utcToZonedTime)
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryIssue
    , BackupRestoreConflictPolicy
    )
import           TamaTsuzura.Client.CodeHighlight (CodeTokenKind)
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions
    , ExportSiteWarningKind
    , ExportSpec
    )
import           TamaTsuzura.Client.I18n          (ResolvedLocale)
import           TamaTsuzura.Client.Ids
    ( JsHandle
    , PublicShareFetchTag
    , ReqSeq
    , RevisionCompareTag
    , RevisionDetailTag
    , ZipReaderTag
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock
    , OutlineHeading
    )
import           TamaTsuzura.Client.QuickPalette
    ( EffectivePaletteInput
    , PaletteCommandKey
    , QuickCommandCandidate
    , QuickDocCandidate
    , QuickHeadingCandidate
    )
import           TamaTsuzura.Common.Diff          (ParsedDiff)
import           TamaTsuzura.Common.Document
    ( DocumentFormat
    , DocumentId
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    )
import           TamaTsuzura.Common.InlineDiff
    ( DiffDisplayMode
    , SideBySideHunkView
    , UnifiedHunkView
    )
import           TamaTsuzura.Common.Merge         (ConflictChoice)
import           TamaTsuzura.Common.Quantity      (ConflictIndex)
import           TamaTsuzura.Common.Share         (ShareToken)

-- | UTC タイムスタンプを指定タイムゾーンオフセット (分、JST は +540、有効範囲 -840〜+840) の
-- ローカル日時 (@YYYY-MM-DD HH:MM@) へ整形する。
formatLocalTimestamp :: Int -> UTCTime -> Text
formatLocalTimestamp offsetMins utc =
    let clamped :: Int
        clamped = max (-840) (min 840 offsetMins)

        tz      = minutesToTimeZone clamped
        zoned   = utcToZonedTime tz utc
    in  Txt.pack (formatTime defaultTimeLocale "%Y-%m-%d %H:%M" zoned)

-- | 形式変換エクスポートモーダル用の変換結果およびサイト別警告キャッシュ。
data ExportModalCache = ExportModalCache
    { emcDocId        :: !DocumentId
      -- ^ 対象文書 ID
    , emcDraftBodySeq :: !Int
      -- ^ 算出時点の本文変更世代番号 (O(1) 鮮度判定用)
    , emcGfmBreaks    :: !Bool
      -- ^ GFM 改行変換設定
    , emcTitle        :: !Text
      -- ^ 算出時点のタイトル入力値
    , emcFormat       :: !DocumentFormat
      -- ^ 算出時点の文書形式
    , emcOptions      :: !ExportConversionOptions
      -- ^ 算出時点の変換オプション
    , emcSpec         :: !ExportSpec
      -- ^ メモ化済みエクスポート変換結果
    , emcSiteWarnings :: ![ExportSiteWarningKind]
      -- ^ メモ化済み投稿サイト別警告一覧
    } deriving (Eq)

-- | バックアップ／ZIP 復元計画キャッシュの入力ソース識別キー。
data BackupPlanSourceKey
    = BackupSourceBundle !(Maybe UTCTime) !Int !Int !Int !Int !Int ![(DocumentTitle, Maybe FolderPath, DocumentFormat)]
      -- ^ JSON バックアップバンドル識別 @(exportedAt, totalCount, validCount, issueCount, trashedCount, revCount, validEntryKeys)@
    | BackupSourceZip !(JsHandle ZipReaderTag) !Int !Int !Int
      -- ^ ZIP アーカイブ識別 @(zipHandle, totalCount, validCount, issueCount)@
    deriving (Eq)

-- | バックアップ／ZIP 復元プレビュー計画キャッシュ。
-- 復元ループ実行中 (@isRestoring == True@) は復元開始前スナップショットを凍結維持し、
-- 1 件ごとの進捗更新に伴う @planBackupRestore@ / @planZipImport@ の O(N^2) 再計算を防止する。
data BackupPlanCache = BackupPlanCache
    { bpcPolicy            :: !BackupRestoreConflictPolicy
      -- ^ 衝突処理ポリシー
    , bpcSourceKey         :: !BackupPlanSourceKey
      -- ^ バックアップ JSON または ZIP の識別キー
    , bpcFileName          :: !(Maybe Text)
      -- ^ 選択ファイル名
    , bpcExistingFromModal :: !Bool
      -- ^ モーダル専用の全稼働中文書サマリ一覧を使用したか
    , bpcExistingSig       :: ![(DocumentId, DocumentTitle, Maybe FolderPath, DocumentFormat, Bool)]
      -- ^ 衝突判定に参照した既存文書サマリ署名一覧 @(id, title, folder, format, isTrashed)@ (復元実行中は凍結維持)
    , bpcFrozenForRestore  :: !Bool
      -- ^ 復元ループ実行中のため凍結保持されているか
    , bpcStats             :: !(Int, Int, Int, Int, [BackupEntryIssue])
      -- ^ メモ化済み @(総件数, 有効件数, 取込予定件数, スキップ件数, 問題一覧)@
    } deriving (Eq)

-- | 3-way マージモーダルの結果プレビュータブ用 Myers 差分キャッシュ。
data MergePreviewCache = MergePreviewCache
    { mpcDocId          :: !DocumentId
      -- ^ 対象文書 ID
    , mpcBaseRevision   :: !RevisionNumber
      -- ^ 共通祖先リビジョン番号
    , mpcServerRevision :: !RevisionNumber
      -- ^ サーバ側最新リビジョン番号
    , mpcVsBase         :: !Bool
      -- ^ 比較基準が共通祖先 (Base) か (@False@ はサーバ最新版)
    , mpcChoices        :: !(Map ConflictIndex ConflictChoice)
      -- ^ 競合ブロックごとの選択方針
    , mpcOursLabel      :: !Text
      -- ^ 未解決マーカー用ローカル側ラベル
    , mpcTheirsLabel    :: !Text
      -- ^ 未解決マーカー用サーバ側ラベル
    , mpcParsedDiff     :: !ParsedDiff
      -- ^ メモ化済み構造化差分
    , mpcAddedCount     :: !Int
      -- ^ 追加行数合計
    , mpcRemovedCount   :: !Int
      -- ^ 削除行数合計
    , mpcUnresolved     :: !Int
      -- ^ 未解決競合ブロック件数
    } deriving (Eq)

-- | コマンドパレット／文書クイックスイッチャー候補一覧キャッシュ。
-- キーボード上下選択 ('PaletteMoveSelection') のたびに候補生成・ファジーソートを再実行しないよう保持する。
data PaletteCandidatesCache = PaletteCandidatesCache
    { pccInput    :: !EffectivePaletteInput
      -- ^ 実効パレットモードおよびクエリ文字列
    , pccLocale   :: !ResolvedLocale
      -- ^ 候補ラベル生成時の確定ロケール
    , pccDocs     :: ![QuickDocCandidate]
      -- ^ メモ化済み文書クイックスイッチャー候補一覧
    , pccCommands :: ![QuickCommandCandidate PaletteCommandKey]
      -- ^ メモ化済みコマンド候補一覧 (アクションは 'PaletteCommandKey' から O(1) 復元)
    , pccHeadings :: ![QuickHeadingCandidate]
      -- ^ メモ化済み見出しジャンプ候補一覧
    } deriving (Eq)

-- | 公開共有閲覧ルート (@/shared/\<token\>@) のパース済み AST・見出し・コードハイライトキャッシュ。
data PublicShareRenderCache = PublicShareRenderCache
    { psrcToken      :: !(Maybe ShareToken)
      -- ^ 共有トークン
    , psrcFetchSeq   :: !(ReqSeq PublicShareFetchTag)
      -- ^ 取得世代番号
    , psrcUpdatedAt  :: !UTCTime
      -- ^ 共有文書の更新日時
    , psrcFormat     :: !DocumentFormat
      -- ^ 共有文書のフォーマット
    , psrcBlocks     :: ![LocatedMarkdownBlock]
      -- ^ メモ化済みソース行番号付きブロック AST
    , psrcHeadings   :: ![OutlineHeading]
      -- ^ メモ化済み見出し一覧 (@[TOC]@ 描画用)
    , psrcCodeTokens :: !(Map (Maybe Text, Text) [(CodeTokenKind, Text)])
      -- ^ メモ化済みコードブロック構文ハイライトトークンマップ
    } deriving (Eq)

-- | 差分描画キャッシュのスロット種別 (履歴詳細・2 版比較・ドラフト比較・保存前差分・マージ事前差分)。
data DiffRenderSlot
    = DiffSlotRevDetail
      -- ^ リビジョン履歴パネル「差分」タブ
    | DiffSlotRevCompare
      -- ^ リビジョン履歴パネル「2 版比較」タブ
    | DiffSlotRevDraft
      -- ^ リビジョン履歴パネル「編集中と比較」タブ
    | DiffSlotSaveDiff
      -- ^ 保存前差分確認モーダル
    | DiffSlotMergePreview
      -- ^ 3-way マージモーダル「結果プレビュー」タブ
    deriving (Eq, Ord)

-- | 差分描画キャッシュの軽量鮮度判定キー (本文文字列比較を行わずメタデータ＋世代番号＋先頭/末尾 32 文字の O(1) 署名で照合)。
data DiffRenderKey
    = DiffKeyRevDetail !(Maybe DocumentId) !RevisionNumber !Int !(ReqSeq RevisionDetailTag) !Text !Text !DiffDisplayMode !Int
      -- ^ @(docId, revision, detailContextLines, detailRequestSeq, head32, tail32, effMode, lineLimit)@
    | DiffKeyRevCompare !(Maybe DocumentId) !RevisionNumber !RevisionNumber !Int !(ReqSeq RevisionCompareTag) !Text !Text !DiffDisplayMode !Int
      -- ^ @(docId, fromRev, toRev, compareContextLines, compareRequestSeq, head32, tail32, effMode, lineLimit)@
    | DiffKeyRevDraft !(Maybe DocumentId) !(Maybe RevisionNumber) !Int !Int !Int !Int !DiffDisplayMode !Int
      -- ^ @(docId, selectedRev, ctxCode, addedCnt, removedCnt, draftBodySeq, effMode, lineLimit)@
    | DiffKeySaveDiff !(Maybe DocumentId) !(Maybe RevisionNumber) !Int !Int !Int !Int !DiffDisplayMode !Int
      -- ^ @(docId, docRev, ctxCode, addedCnt, removedCnt, draftBodySeq, effMode, lineLimit)@
    | DiffKeyMergePreview !DocumentId !RevisionNumber !RevisionNumber !Bool !(Map ConflictIndex ConflictChoice) !Text !Text !DiffDisplayMode !Int
      -- ^ @(docId, baseRev, serverRev, isVsBase, choices, oursLabel, theirsLabel, effMode, lineLimit)@
    deriving (Eq)

-- | パースおよび文字単位インライン差分適用済みの描画用差分データ。
data DiffRenderedContent
    = DiffRenderedEmpty
      -- ^ 差分が空の場合
    | DiffRenderedRaw !Text
      -- ^ パース失敗時のフォールバック生テキスト (表示上限まで切出し済み)
    | DiffRenderedUnified ![UnifiedHunkView] !Bool
      -- ^ Unified モード用ハンク一覧と省略フラグ
    | DiffRenderedSideBySide ![SideBySideHunkView] !Bool
      -- ^ Side-by-Side モード用ハンク一覧と省略フラグ
    deriving (Eq)

-- | スロット単位の差分パース＋インライン差分キャッシュエントリ。
data DiffRenderCache = DiffRenderCache
    { drcKey     :: !DiffRenderKey
      -- ^ キャッシュ鮮度キー
    , drcContent :: !DiffRenderedContent
      -- ^ 事前計算済み描画データ
    } deriving (Eq)

-- | 文書一覧行のローカルタイムスタンプ整形結果キャッシュ。
data DocTimestampsCache = DocTimestampsCache
    { dtcTzOffset      :: !Int
      -- ^ 整形時のタイムゾーンオフセット (分)
    , dtcDeletedPrefix :: !Text
      -- ^ ゴミ箱行の削除日時接頭辞 (ロケール切替検知用)
    , dtcEntries       :: !(Map DocumentId (UTCTime, Maybe UTCTime, Text))
      -- ^ 文書 ID ごとの @(updatedAt, deletedAt, 整形済み表示文字列)@
    } deriving (Eq)

-- | 初期状態の 'DocTimestampsCache'。
emptyDocTimestampsCache :: DocTimestampsCache
emptyDocTimestampsCache = DocTimestampsCache
    { dtcTzOffset      = 0
    , dtcDeletedPrefix = ""
    , dtcEntries       = Map.empty
    }

-- | View 層ホットパスの統合メモ化キャッシュ状態。
data ViewCacheState = ViewCacheState
    { vcDraftBodySeq  :: !Int
      -- ^ ドラフト本文・選択文書が変化し得る更新ごとに単調増加する軽量世代番号
    , vcExportModal   :: !(Maybe ExportModalCache)
      -- ^ 形式変換エクスポートモーダル計算キャッシュ
    , vcBackupPlan    :: !(Maybe BackupPlanCache)
      -- ^ バックアップ／ZIP 復元計画キャッシュ
    , vcMergePreview  :: !(Maybe MergePreviewCache)
      -- ^ 3-way マージ結果プレビュー差分キャッシュ
    , vcPalette       :: !(Maybe PaletteCandidatesCache)
      -- ^ コマンドパレット／クイックスイッチャー候補キャッシュ
    , vcPublicShare   :: !(Maybe PublicShareRenderCache)
      -- ^ 公開共有閲覧 AST・見出し・コードハイライトキャッシュ
    , vcDiffRender    :: !(Map DiffRenderSlot DiffRenderCache)
      -- ^ 差分パース＋文字単位インライン差分キャッシュ (スロット別)
    , vcDocTimestamps :: !DocTimestampsCache
      -- ^ 文書一覧行のローカル日時文字列キャッシュ
    } deriving (Eq)

-- | 初期状態の 'ViewCacheState'。
emptyViewCacheState :: ViewCacheState
emptyViewCacheState = ViewCacheState
    { vcDraftBodySeq  = 0
    , vcExportModal   = Nothing
    , vcBackupPlan    = Nothing
    , vcMergePreview  = Nothing
    , vcPalette       = Nothing
    , vcPublicShare   = Nothing
    , vcDiffRender    = Map.empty
    , vcDocTimestamps = emptyDocTimestampsCache
    }

-- | 認証セッション切替・ログアウト時に世代番号を進めつつ全 View キャッシュを解放する。
-- 公開共有キャッシュ ('vcPublicShare') は未認証共有閲覧用であり別途同期管理するため解放する。
resetViewCacheState :: ViewCacheState -> ViewCacheState
resetViewCacheState vc = emptyViewCacheState
    { vcDraftBodySeq = vc.vcDraftBodySeq + 1
    }

#ifndef WASM
deriving instance Show ExportModalCache
deriving instance Show BackupPlanSourceKey
deriving instance Show BackupPlanCache
deriving instance Show MergePreviewCache
deriving instance Show PaletteCandidatesCache
deriving instance Show PublicShareRenderCache
deriving instance Show DiffRenderSlot
deriving instance Show DiffRenderKey
deriving instance Show DiffRenderedContent
deriving instance Show DiffRenderCache
deriving instance Show DocTimestampsCache
deriving instance Show ViewCacheState
#endif
