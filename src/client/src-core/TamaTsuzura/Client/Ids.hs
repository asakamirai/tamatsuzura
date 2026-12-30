{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | クライアント MVU ループおよび JSFFI 境界で用いる世代番号・JS ストリームハンドルの型安全ラッパ (M79 RF-CLH-05)。
-- 生の 'Int' ではなくファントム型付き 'newtype' として表現することで、認証世代・リクエスト世代・
-- JS ハンドル・進捗件数等の引数取り違えをコンパイル時に防止する。
module TamaTsuzura.Client.Ids
    ( -- * 認証セッション世代番号
      SessionSeq(..)
    , initialSessionSeq
    , nextSessionSeq
    , mkSessionSeq
      -- * リクエスト・デバウンス・バッチ世代番号
    , ReqSeq(..)
    , initialReqSeq
    , nextReqSeq
    , mkReqSeq
      -- * JS ストリーム／リーダーハンドル
    , JsHandle(..)
    , mkJsHandle
      -- * JS ハンドル用ファントムタグ
    , BulkStreamTag
    , ZipStreamTag
    , ZipReaderTag
    , ImportSessionTag
      -- * バッチ・非同期リクエスト世代用ファントムタグ
    , BulkExportTag
    , ZipExportTag
    , BackupRestoreTag
    , RestoreExistingTag
    , MultiImportTag
    , BulkTrashTag
    , NoticeTag
    , VersionFetchTag
    , SessionsFetchTag
    , DocStorageUsageTag
    , ShareFetchTag
    , PublicShareFetchTag
    , DocsListTag
    , ListSearchDebounceTag
    , DocRefreshTag
    , SyncRetryTag
    , MergeTag
    , TemplatesFetchTag
    , BacklinksTag
    , RevisionListTag
    , RevisionDetailTag
    , RevisionCompareTag
    , RevisionPruneTag
    , PreviewDebounceTag
    , WritingStatsDebounceTag
    , IdleAutoSaveTag
    , UserPrefsMutationTag
    , WikiLinkLookupTag
    , QuickSwitcherReqTag
    , QuickSwitcherDebTag
    ) where

-- | 認証セッションの単調増加世代番号。
-- ログイン・ログアウト・401 失効・アカウント切替のたびに単調増加し、古いセッション由来の非同期応答を棄却する。
newtype SessionSeq = SessionSeq
    { unWrap :: Int
      -- ^ 内部連番 (比較・ログ用途のみ。直接算術演算は行わない)
    } deriving (Eq, Ord)

-- | 起動時の初期認証セッション世代番号。
initialSessionSeq :: SessionSeq
initialSessionSeq = SessionSeq 0

-- | 認証セッション世代番号を 1 進める。
nextSessionSeq :: SessionSeq -> SessionSeq
nextSessionSeq s = SessionSeq (s.unWrap + 1)

-- | 明示的な整数値から 'SessionSeq' を構築する (テスト・初期化用)。
mkSessionSeq :: Int -> SessionSeq
mkSessionSeq = SessionSeq

-- | ファントム型 @tag@ で種別を区別する単調増加リクエスト／タイマー世代番号。
-- 異なる非同期フローの世代番号同士や進捗カウント ('Int') との取り違えを型検査で排除する。
newtype ReqSeq tag = ReqSeq
    { unWrap :: Int
      -- ^ 内部連番
    } deriving (Eq, Ord)

-- | 初期リクエスト世代番号。
initialReqSeq :: ReqSeq tag
initialReqSeq = ReqSeq 0

-- | リクエスト世代番号を 1 進める。
nextReqSeq :: ReqSeq tag -> ReqSeq tag
nextReqSeq s = ReqSeq (s.unWrap + 1)

-- | 明示的な整数値から 'ReqSeq' を構築する (テスト・初期化用)。
mkReqSeq :: Int -> ReqSeq tag
mkReqSeq = ReqSeq

-- | ファントム型 @tag@ で種別を区別する JS ブリッジ側ストリーム／セッションハンドル。
-- JSON 出力ストリーム・ZIP 出力ストリーム・ZIP 読込リーダー・複数ファイル取込セッションの混同を型検査で防ぐ。
newtype JsHandle tag = JsHandle
    { unWrap :: Int
      -- ^ JS 側管理テーブルのハンドル番号
    } deriving (Eq, Ord)

-- | JSFFI から受け取った整数ハンドルを型付き 'JsHandle' へ包む。
mkJsHandle :: Int -> JsHandle tag
mkJsHandle = JsHandle

-- | JSON 一括エクスポートストリームハンドルのファントムタグ。
data BulkStreamTag

-- | ZIP 一括エクスポートストリームハンドルのファントムタグ。
data ZipStreamTag

-- | ZIP 復元オンデマンドリーダーハンドルのファントムタグ。
data ZipReaderTag

-- | 複数ファイル逐次インポートセッションハンドルのファントムタグ。
data ImportSessionTag

-- | JSON 一括エクスポート世代番号のファントムタグ。
data BulkExportTag

-- | ZIP 一括エクスポート世代番号のファントムタグ。
data ZipExportTag

-- | JSON / ZIP バックアップ復元世代番号のファントムタグ。
data BackupRestoreTag

-- | バックアップ復元前既存サマリ取得世代番号のファントムタグ。
data RestoreExistingTag

-- | 複数ファイル逐次インポート世代番号のファントムタグ。
data MultiImportTag

-- | ゴミ箱一括操作世代番号のファントムタグ。
data BulkTrashTag

-- | 自動消去トースト通知世代番号のファントムタグ。
data NoticeTag

-- | バージョン情報取得世代番号のファントムタグ。
data VersionFetchTag

-- | アクティブセッション一覧取得世代番号のファントムタグ。
data SessionsFetchTag

-- | 文書別ストレージ使用量ランキング取得世代番号のファントムタグ。
data DocStorageUsageTag

-- | 公開共有リンク取得世代番号のファントムタグ。
data ShareFetchTag

-- | 公開共有閲覧取得世代番号のファントムタグ。
data PublicShareFetchTag

-- | 文書一覧取得世代番号のファントムタグ。
data DocsListTag

-- | サイドバー検索デバウンス世代番号のファントムタグ。
data ListSearchDebounceTag

-- | 選択中文書再取得世代番号のファントムタグ。
data DocRefreshTag

-- | オフライン同期再試行タイマー世代番号のファントムタグ。
data SyncRetryTag

-- | 3-way 競合マージ取得世代番号のファントムタグ。
data MergeTag

-- | テンプレート一覧取得世代番号のファントムタグ。
data TemplatesFetchTag

-- | バックリンク取得世代番号のファントムタグ。
data BacklinksTag

-- | リビジョン一覧取得世代番号のファントムタグ。
data RevisionListTag

-- | リビジョン詳細取得世代番号のファントムタグ。
data RevisionDetailTag

-- | リビジョン 2 版比較取得世代番号のファントムタグ。
data RevisionCompareTag

-- | 過去リビジョン削除プレビュー (dry-run) 世代番号のファントムタグ (M93)。
data RevisionPruneTag

-- | 分割プレビューデバウンス世代番号のファントムタグ。
data PreviewDebounceTag

-- | 執筆統計デバウンス世代番号のファントムタグ。
data WritingStatsDebounceTag

-- | アイドル自動保存タイマー世代番号のファントムタグ。
data IdleAutoSaveTag

-- | ユーザー設定ローカル変更世代番号のファントムタグ。
data UserPrefsMutationTag

-- | Wiki リンク検索解決世代番号のファントムタグ。
data WikiLinkLookupTag

-- | クイックスイッチャー検索リクエスト世代番号のファントムタグ。
data QuickSwitcherReqTag

-- | クイックスイッチャー検索デバウンス世代番号のファントムタグ。
data QuickSwitcherDebTag

#ifndef WASM
deriving instance Show SessionSeq
deriving instance Show (ReqSeq tag)
deriving instance Show (JsHandle tag)
#endif
